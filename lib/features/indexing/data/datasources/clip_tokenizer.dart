import 'dart:convert';
import 'package:flutter/services.dart';

/// A faithful Dart port of OpenAI's CLIP BPE tokenizer.
///
/// References original Python implementation at:
///   https://github.com/openai/CLIP/blob/main/clip/simple_tokenizer.py
///
/// Usage:
///   final tokenizer = ClipTokenizer();
///   await tokenizer.init();
///   final ids = tokenizer.encode("a photo of a red ball");
///   // returns List<int> of length 77, padded with 0s
class ClipTokenizer {
  static const int _contextLength = 77;
  static const int _sotToken = 49406;
  static const int _eotToken = 49407;

  // vocab: token_string -> id
  final Map<String, int> _encoder = {};
  // decode: id -> token_string
  final Map<int, String> _decoder = {};
  // BPE merge ranks: (token_a, token_b) -> rank
  final Map<String, int> _bpeRanks = {};
  // byte -> unicode char mapping (from Python bytes_to_unicode)
  final Map<int, String> _byteEncoder = {};
  // Cache of bpe results
  final Map<String, String> _cache = {};

  bool _initialized = false;

  /// Must be called once before using [encode].
  /// Loads vocab.json and merges.txt from Flutter assets.
  Future<void> init() async {
    if (_initialized) return;

    // 1. Build byte encoder (matches Python bytes_to_unicode())
    _buildByteEncoder();

    // 2. Load vocab.json
    final vocabJson = await rootBundle.loadString('assets/tokenizer/vocab.json');
    final vocabMap = jsonDecode(vocabJson) as Map<String, dynamic>;
    vocabMap.forEach((token, id) {
      _encoder[token] = id as int;
      _decoder[id as int] = token;
    });

    // 3. Load merges.txt  (skip header line "#version: ...")
    final mergesText = await rootBundle.loadString('assets/tokenizer/merges.txt');
    final lines = mergesText.split('\n');
    int rank = 0;
    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      // Each line: "token_a token_b"
      _bpeRanks[trimmed] = rank++;
    }

    _initialized = true;
  }

  /// Encodes [text] into a List<int> of length 77 token IDs.
  /// Starts with SOT (49406), ends with EOT (49407), padded with 0.
  List<int> encode(String text) {
    assert(_initialized, 'ClipTokenizer.init() must be called first.');

    final tokens = <int>[_sotToken];

    // Lowercase + basic whitespace cleanup (matches Python simple_tokenizer)
    final cleaned = text.toLowerCase().trim();

    // Split on whitespace, process each word
    for (final word in cleaned.split(RegExp(r'\s+'))) {
      if (word.isEmpty) continue;
      // Append </w> marker to last char to denote word boundary
      final bpeWord = _bpe('$word</w>');
      for (final bpeToken in bpeWord.split(' ')) {
        final id = _encoder[bpeToken];
        if (id != null) tokens.add(id);
      }
    }

    tokens.add(_eotToken);

    // Truncate or pad to _contextLength
    final result = List<int>.filled(_contextLength, 0);
    final copyLen = tokens.length < _contextLength ? tokens.length : _contextLength;
    for (int i = 0; i < copyLen; i++) {
      result[i] = tokens[i];
    }
    // Ensure EOT is always within the sequence
    if (tokens.length >= _contextLength) {
      result[_contextLength - 1] = _eotToken;
    }
    return result;
  }

  // ── BPE Implementation ────────────────────────────────────────────────

  String _bpe(String token) {
    if (_cache.containsKey(token)) return _cache[token]!;

    // Build initial sequence of char-level symbols
    // Each char is encoded via _byteEncoder
    var word = <String>[];
    for (int i = 0; i < token.length; i++) {
      final byte = token.codeUnitAt(i);
      word.add(_byteEncoder[byte] ?? token[i]);
    }

    var pairs = _getPairs(word);
    if (pairs.isEmpty) {
      _cache[token] = token;
      return token;
    }

    while (true) {
      // Find lowest-rank pair
      String? bestPair;
      int bestRank = 0x7fffffff;
      for (final pair in pairs) {
        final rank = _bpeRanks[pair];
        if (rank != null && rank < bestRank) {
          bestRank = rank;
          bestPair = pair;
        }
      }
      if (bestPair == null) break;

      // Merge occurrences of bestPair in word
      final parts = bestPair.split(' ');
      final first = parts[0];
      final second = parts[1];
      final newWord = <String>[];
      int i = 0;
      while (i < word.length) {
        final j = _indexOf(word, first, i);
        if (j == -1) {
          newWord.addAll(word.sublist(i));
          break;
        }
        newWord.addAll(word.sublist(i, j));
        i = j;
        if (word[i] == first && i + 1 < word.length && word[i + 1] == second) {
          newWord.add('$first$second');
          i += 2;
        } else {
          newWord.add(word[i]);
          i += 1;
        }
      }
      word = newWord;
      if (word.length == 1) break;
      pairs = _getPairs(word);
    }

    final result = word.join(' ');
    _cache[token] = result;
    return result;
  }

  Set<String> _getPairs(List<String> word) {
    final pairs = <String>{};
    for (int i = 0; i < word.length - 1; i++) {
      pairs.add('${word[i]} ${word[i + 1]}');
    }
    return pairs;
  }

  int _indexOf(List<String> list, String value, int start) {
    for (int i = start; i < list.length; i++) {
      if (list[i] == value) return i;
    }
    return -1;
  }

  // ── Byte Encoder ──────────────────────────────────────────────────────

  /// Replicates Python's bytes_to_unicode():
  /// Maps the 256 byte values to unique printable Unicode characters.
  void _buildByteEncoder() {
    // Ranges that are already printable ASCII / Latin-1
    final bs = <int>[];
    // '!' (33) ... '~' (126)
    for (int b = 33; b <= 126; b++) bs.add(b);
    // '¡' (161) ... '¬' (172)
    for (int b = 161; b <= 172; b++) bs.add(b);
    // '®' (174) ... 'ÿ' (255)
    for (int b = 174; b <= 255; b++) bs.add(b);

    // Remaining bytes get mapped to characters starting at 256
    int n = 0;
    for (int b = 0; b < 256; b++) {
      if (!bs.contains(b)) {
        bs.add(b); // appended at end
        // Map to character 256+n
        _byteEncoder[b] = String.fromCharCode(256 + n);
        n++;
      }
    }

    // Map already-printable bytes to themselves
    for (int i = 0; i < bs.length - n; i++) {
      final b = bs[i];
      _byteEncoder[b] = String.fromCharCode(b);
    }
  }
}
