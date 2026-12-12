import 'dart:convert';
import 'package:flutter/services.dart';

/// Faithful Dart port of OpenAI / HuggingFace CLIP BPE Tokenizer
/// matching `Xenova/clip-vit-base-patch32` (`BOS = 49406`, `EOS = 49407`, `maxLen = 77`).
class ClipTokenizer {
  static const int contextLength = 77;
  static const int bosTokenId = 49406;
  static const int eosTokenId = 49407;

  static final RegExp _pat = RegExp(
    r"<\|startoftext\|>|<\|endoftext\|>|'s|'t|'re|'ve|'m|'ll|'d|[\p{L}]+|[\p{N}]|[^\s\p{L}\p{N}]+",
    unicode: true,
    caseSensitive: false,
  );
  static final RegExp _whitespaceRe = RegExp(r'\s+');

  final Map<String, int> _encoder = {};
  final Map<String, int> _bpeRanks = {};
  final Map<int, String> _byteEncoder = {};
  final Map<String, String> _cache = {};

  bool _initialized = false;
  bool get isInitialized => _initialized;

  /// Loads `vocab.json` and `merges.txt` from Flutter assets.
  Future<void> init({
    String vocabAssetPath = 'assets/tokenizer/vocab.json',
    String mergesAssetPath = 'assets/tokenizer/merges.txt',
  }) async {
    if (_initialized) return;
    final vocabJson = await rootBundle.loadString(vocabAssetPath);
    final mergesText = await rootBundle.loadString(mergesAssetPath);
    initFromStrings(vocabJson: vocabJson, mergesText: mergesText);
  }

  /// Synchronous initialization helper (also used by unit tests).
  void initFromStrings({
    required String vocabJson,
    required String mergesText,
  }) {
    if (_initialized) return;
    _buildByteEncoder();

    final vocabMap = jsonDecode(vocabJson) as Map<String, dynamic>;
    vocabMap.forEach((token, id) {
      _encoder[token] = (id as num).toInt();
    });

    final lines = mergesText.split('\n');
    var rank = 0;
    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      _bpeRanks[trimmed] = rank++;
    }

    _initialized = true;
  }

  /// Encodes [text] into CLIP token IDs starting with BOS (49406) and ending with EOS (49407).
  /// When [padToContextLength] is true, pads to length 77 with EOS (49407), matching CLIP's pad_token.
  List<int> encode(String text, {bool padToContextLength = false}) {
    if (!_initialized) {
      throw StateError('ClipTokenizer must be initialized before encode().');
    }

    final cleaned = text.trim().replaceAll(_whitespaceRe, ' ').toLowerCase();
    final ids = <int>[bosTokenId];

    for (final match in _pat.allMatches(cleaned)) {
      final token = match.group(0)!;
      final bytes = utf8.encode(token);
      final encodedChars = bytes.map((b) => _byteEncoder[b]!).join();
      final bpeOut = _bpe(encodedChars);
      for (final sub in bpeOut.split(' ')) {
        final id = _encoder[sub];
        if (id != null) {
          ids.add(id);
        }
        if (ids.length >= contextLength - 1) break;
      }
      if (ids.length >= contextLength - 1) break;
    }

    if (ids.length >= contextLength) {
      ids.length = contextLength;
      ids[contextLength - 1] = eosTokenId;
    } else {
      ids.add(eosTokenId);
    }

    if (padToContextLength && ids.length < contextLength) {
      final padded = List<int>.filled(contextLength, eosTokenId);
      for (var i = 0; i < ids.length; i++) {
        padded[i] = ids[i];
      }
      return padded;
    }

    return ids;
  }

  String _bpe(String token) {
    final cached = _cache[token];
    if (cached != null) return cached;

    if (token.isEmpty) return '';
    final chars = token.runes.map((r) => String.fromCharCode(r)).toList();
    if (chars.length == 1) {
      final single = '${chars.first}</w>';
      if (_encoder.containsKey(single)) {
        _cache[token] = single;
        return single;
      }
      _cache[token] = token;
      return token;
    }

    var word = List<String>.from(chars);
    word[word.length - 1] = '${word.last}</w>';

    var pairs = _getPairs(word);
    while (pairs.isNotEmpty) {
      String? bestPair;
      var bestRank = 0x7fffffff;
      for (final pair in pairs) {
        final rank = _bpeRanks[pair];
        if (rank != null && rank < bestRank) {
          bestRank = rank;
          bestPair = pair;
        }
      }
      if (bestPair == null) break;

      final splitIdx = bestPair.indexOf(' ');
      final first = bestPair.substring(0, splitIdx);
      final second = bestPair.substring(splitIdx + 1);

      final nextWord = <String>[];
      var i = 0;
      while (i < word.length) {
        final j = word.indexOf(first, i);
        if (j == -1) {
          nextWord.addAll(word.sublist(i));
          break;
        }
        if (j > i) {
          nextWord.addAll(word.sublist(i, j));
        }
        if (j + 1 < word.length && word[j] == first && word[j + 1] == second) {
          nextWord.add('$first$second');
          i = j + 2;
        } else {
          nextWord.add(word[j]);
          i = j + 1;
        }
      }
      word = nextWord;
      if (word.length == 1) break;
      pairs = _getPairs(word);
    }

    final result = word.join(' ');
    if (_cache.length > 4096) {
      _cache.clear();
    }
    _cache[token] = result;
    return result;
  }

  Set<String> _getPairs(List<String> word) {
    final pairs = <String>{};
    for (var i = 0; i < word.length - 1; i++) {
      pairs.add('${word[i]} ${word[i + 1]}');
    }
    return pairs;
  }

  void _buildByteEncoder() {
    if (_byteEncoder.isNotEmpty) return;
    final bs = <int>[];
    for (var b = 33; b <= 126; b++) {
      bs.add(b);
    }
    for (var b = 161; b <= 172; b++) {
      bs.add(b);
    }
    for (var b = 174; b <= 255; b++) {
      bs.add(b);
    }
    final cs = List<int>.from(bs);
    var n = 0;
    for (var b = 0; b < 256; b++) {
      if (!bs.contains(b)) {
        bs.add(b);
        cs.add(256 + n);
        n++;
      }
    }
    for (var i = 0; i < bs.length; i++) {
      _byteEncoder[bs[i]] = String.fromCharCode(cs[i]);
    }
  }
}
