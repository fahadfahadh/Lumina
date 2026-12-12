import 'dart:math' as math;
import 'dart:typed_data';
import 'package:image/image.dart' as img;

const int clipImageSize = 224;
const List<double> clipMean = [0.48145466, 0.4578275, 0.40821073];
const List<double> clipStd = [0.26862954, 0.26130258, 0.27577711];

/// Top-level Isolate-safe CLIP image preprocessing matching Zento's `clip_onnx.py`:
/// 1. Decode bytes + apply EXIF orientation
/// 2. Resize shortest side to 224 with cubic interpolation
/// 3. Center-crop 224x224
/// 4. Normalize with CLIP_MEAN / CLIP_STD into NCHW Float32List `[1, 3, 224, 224]`
Float32List? preprocessClipImageBytes(Uint8List encodedBytes) {
  final decoded = img.decodeImage(encodedBytes);
  if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
    return null;
  }

  final oriented = img.bakeOrientation(decoded);
  final w = oriented.width;
  final h = oriented.height;
  if (w <= 0 || h <= 0) return null;

  final int newW;
  final int newH;
  if (w < h) {
    newW = clipImageSize;
    newH = math.max(clipImageSize, (h * clipImageSize / w).round());
  } else {
    newH = clipImageSize;
    newW = math.max(clipImageSize, (w * clipImageSize / h).round());
  }

  final resized = img.copyResize(
    oriented,
    width: newW,
    height: newH,
    interpolation: img.Interpolation.cubic,
  );

  final left = (newW - clipImageSize) ~/ 2;
  final top = (newH - clipImageSize) ~/ 2;
  final cropped = img.copyCrop(
    resized,
    x: left,
    y: top,
    width: clipImageSize,
    height: clipImageSize,
  );

  const planeSize = clipImageSize * clipImageSize;
  final tensor = Float32List(3 * planeSize);

  final meanR = clipMean[0];
  final meanG = clipMean[1];
  final meanB = clipMean[2];
  final invStdR = 1.0 / clipStd[0];
  final invStdG = 1.0 / clipStd[1];
  final invStdB = 1.0 / clipStd[2];

  var idx = 0;
  for (var y = 0; y < clipImageSize; y++) {
    for (var x = 0; x < clipImageSize; x++) {
      final p = cropped.getPixel(x, y);
      final r = p.rNormalized;
      final g = p.gNormalized;
      final b = p.bNormalized;
      tensor[idx] = (r - meanR) * invStdR;
      tensor[planeSize + idx] = (g - meanG) * invStdG;
      tensor[2 * planeSize + idx] = (b - meanB) * invStdB;
      idx++;
    }
  }

  return tensor;
}

/// L2-normalizes a 512-D embedding vector into a unit Float32List.
Float32List l2NormalizeVector(List<num> raw) {
  final out = Float32List(raw.length);
  var sumSq = 0.0;
  for (var i = 0; i < raw.length; i++) {
    final v = raw[i].toDouble();
    out[i] = v;
    sumSq += v * v;
  }
  final norm = math.sqrt(sumSq);
  if (norm > 1e-12) {
    final inv = 1.0 / norm;
    for (var i = 0; i < out.length; i++) {
      out[i] = out[i] * inv;
    }
  }
  return out;
}
