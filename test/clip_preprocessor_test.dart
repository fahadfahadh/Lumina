import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:lumina_gallery/data/clip/clip_image_preprocessor.dart';

void main() {
  group('CLIP Image Preprocessor', () {
    test('produces 1x3x224x224 NCHW normalized tensor for portrait and landscape', () {
      for (final dims in [(400, 260), (260, 420)]) {
        final raw = img.Image(width: dims.$1, height: dims.$2);
        img.fill(raw, color: img.ColorRgb8(180, 120, 60));
        final pngBytes = Uint8List.fromList(img.encodePng(raw));

        final tensor = preprocessClipImageBytes(pngBytes);
        expect(tensor, isNotNull);
        expect(tensor!.length, 3 * clipImageSize * clipImageSize);
        for (final v in tensor) {
          expect(v.isFinite, isTrue);
        }
      }
    });

    test('l2NormalizeVector yields unit length', () {
      final norm = l2NormalizeVector([3.0, 4.0, 0.0, 0.0]);
      var sq = 0.0;
      for (final x in norm) {
        sq += x * x;
      }
      expect(math.sqrt(sq), closeTo(1.0, 1e-5));
      expect(norm[0], closeTo(0.6, 1e-5));
      expect(norm[1], closeTo(0.8, 1e-5));
    });
  });
}
