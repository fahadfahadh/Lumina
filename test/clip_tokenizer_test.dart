import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumina_gallery/data/clip/clip_tokenizer.dart';

void main() {
  group('ClipTokenizer', () {
    late ClipTokenizer tokenizer;

    setUpAll(() {
      final vocab = File('assets/tokenizer/vocab.json').readAsStringSync();
      final merges = File('assets/tokenizer/merges.txt').readAsStringSync();
      tokenizer = ClipTokenizer()
        ..initFromStrings(vocabJson: vocab, mergesText: merges);
    });

    test('encodes standard CLIP phrase with BOS and EOS tokens', () {
      final ids = tokenizer.encode('a photo of a dog');
      expect(ids, [49406, 320, 1125, 539, 320, 1929, 49407]);
    });

    test('pads to 77 tokens when padToContextLength is true', () {
      final padded = tokenizer.encode(
        'sunset mountains',
        padToContextLength: true,
      );
      expect(padded.length, ClipTokenizer.contextLength);
      expect(padded.first, ClipTokenizer.bosTokenId);
      expect(padded.last, ClipTokenizer.eosTokenId);
    });

    test('truncates long prompts cleanly at max 77 ending with EOS', () {
      final longPrompt = List.filled(100, 'landscape').join(' ');
      final ids = tokenizer.encode(longPrompt);
      expect(ids.length, ClipTokenizer.contextLength);
      expect(ids.first, ClipTokenizer.bosTokenId);
      expect(ids.last, ClipTokenizer.eosTokenId);
    });
  });
}
