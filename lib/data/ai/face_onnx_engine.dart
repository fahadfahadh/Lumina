import 'dart:isolate';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:image/image.dart' as img;
import '../clip/clip_image_preprocessor.dart';

class DetectedFaceResult {
  final double bboxX;
  final double bboxY;
  final double bboxW;
  final double bboxH;
  final double confidence;
  final Float32List embedding128;

  const DetectedFaceResult({
    required this.bboxX,
    required this.bboxY,
    required this.bboxW,
    required this.bboxH,
    required this.confidence,
    required this.embedding128,
  });
}

class FaceBox {
  final double x1;
  final double y1;
  final double x2;
  final double y2;
  final double score;

  const FaceBox(this.x1, this.y1, this.x2, this.y2, this.score);

  double get width => math.max(0.0, x2 - x1);
  double get height => math.max(0.0, y2 - y1);
}

/// On-device Samsung-style facial detection & recognition engine (~10.4 MB total).
/// - Detector: OpenCV YuNet (`face_detection_yunet_2023mar.onnx`, 0.22 MB)
///   Expects BGR planar float32 in `[0..255]` with dynamic/static HxW inspection + letterboxing.
/// - Embedder: OpenCV SFace INT8 (`face_recognition_sface_2021dec_int8bq.onnx`, 10.17 MB)
///   Expects RGB planar float32 in `[0..255]` matching `FaceRecognizerSFImpl::feature` (`swapRB=true`).
class FaceOnnxEngine {
  static const int defaultDetectSize = 640;
  static const int dynamicDetectSize = 320;
  static const int embedSize = 112;
  static const int embeddingDim = 128;
  static const String _detAsset =
      'assets/models/face_detection_yunet_2023mar.onnx';
  static const String _recAsset =
      'assets/models/face_recognition_sface_2021dec_int8bq.onnx';

  final OnnxRuntime _ort = OnnxRuntime();
  OrtSession? _detSession;
  OrtSession? _recSession;
  int _detWidth = defaultDetectSize;
  int _detHeight = defaultDetectSize;
  Future<void>? _initFuture;

  Future<void> ensureInitialized() {
    _initFuture ??= _init();
    return _initFuture!;
  }

  Future<void> _init() async {
    try {
      final opts = OrtSessionOptions(
        intraOpNumThreads: 2,
        interOpNumThreads: 1,
        useArena: true,
      );
      _detSession = await _ort.createSessionFromAsset(_detAsset, options: opts);
      _recSession = await _ort.createSessionFromAsset(_recAsset, options: opts);

      // Inspect YuNet expected input dimensions so static 640x640 exports never crash ORT!
      try {
        final infos = await _detSession!.getInputInfo();
        for (final info in infos) {
          final shape = info['shape'];
          if (shape is List && shape.length >= 4) {
            final h = shape[2];
            final w = shape[3];
            if (h is int && h > 0 && w is int && w > 0) {
              _detHeight = h;
              _detWidth = w;
            } else {
              _detHeight = dynamicDetectSize;
              _detWidth = dynamicDetectSize;
            }
            break;
          }
        }
      } catch (e) {
        debugPrint('YuNet input shape inspection fallback to ${_detWidth}x$_detHeight: $e');
      }
    } catch (e) {
      _initFuture = null;
      rethrow;
    }
  }

  /// Detects all faces in compressed image bytes and computes L2-normalized 128-D embeddings.
  Future<List<DetectedFaceResult>> detectAndEmbedFaces(
    Uint8List imageBytes, {
    double scoreThreshold = 0.65,
    int maxFaces = 8,
  }) async {
    await ensureInitialized();
    final detSession = _detSession;
    final recSession = _recSession;
    if (detSession == null || recSession == null) return const [];

    final targetW = _detWidth;
    final targetH = _detHeight;

    // Decode & prepare zero-padded letterboxed BGR planar float32 tensor ([0..255])
    final prepared = await Isolate.run(
      () => _prepareYunetInput(imageBytes, targetW, targetH),
    );
    if (prepared == null) return const [];

    OrtValue? detInput;
    Map<String, OrtValue>? detOutputs;
    final boxes = <FaceBox>[];

    try {
      detInput = await OrtValue.fromList(
        prepared.detTensor,
        [1, 3, targetH, targetW],
      );
      final inputName = detSession.inputNames.isNotEmpty
          ? detSession.inputNames.first
          : 'input';
      detOutputs = await detSession.run({inputName: detInput});

      final outputMap = <String, List<double>>{};
      for (final entry in detOutputs.entries) {
        final raw = await entry.value.asFlattenedList();
        outputMap[entry.key] =
            raw.map((e) => (e as num).toDouble()).toList(growable: false);
      }

      boxes.addAll(
        decodeYunetOutputs(
          outputMap,
          scoreThreshold: scoreThreshold,
          inputW: targetW,
          inputH: targetH,
        ),
      );
    } finally {
      await detInput?.dispose();
      if (detOutputs != null) {
        for (final v in detOutputs.values) {
          await v.dispose();
        }
      }
    }

    if (boxes.isEmpty) return const [];
    final kept = applyNms(boxes, iouThreshold: 0.30).take(maxFaces).toList();
    if (kept.isEmpty) return const [];

    // Crop each face in original image coordinates into 112x112 RGB planar tensor
    final invScale = prepared.scale > 1e-6 ? (1.0 / prepared.scale) : 1.0;
    final origBoxes = kept
        .map(
          (b) => FaceBox(
            (b.x1 * invScale).clamp(0.0, prepared.origW.toDouble()),
            (b.y1 * invScale).clamp(0.0, prepared.origH.toDouble()),
            (b.x2 * invScale).clamp(0.0, prepared.origW.toDouble()),
            (b.y2 * invScale).clamp(0.0, prepared.origH.toDouble()),
            b.score,
          ),
        )
        .toList(growable: false);

    final cropTensors = await Isolate.run(
      () => _cropFacesForSface(imageBytes, origBoxes),
    );

    final results = <DetectedFaceResult>[];
    final recInputName =
        recSession.inputNames.isNotEmpty ? recSession.inputNames.first : 'data';

    for (var i = 0; i < origBoxes.length; i++) {
      final tensor = cropTensors[i];
      if (tensor == null) continue;
      final b = origBoxes[i];

      OrtValue? recInput;
      Map<String, OrtValue>? recOutputs;
      try {
        recInput = await OrtValue.fromList(
          tensor,
          [1, 3, embedSize, embedSize],
        );
        recOutputs = await recSession.run({recInputName: recInput});
        final outVal = recOutputs['fc1'] ?? recOutputs.values.first;
        final flat = (await outVal.asFlattenedList())
            .cast<num>()
            .take(embeddingDim)
            .toList(growable: false);
        final emb = l2NormalizeVector(flat);

        results.add(
          DetectedFaceResult(
            bboxX: (b.x1 / prepared.origW).clamp(0.0, 1.0),
            bboxY: (b.y1 / prepared.origH).clamp(0.0, 1.0),
            bboxW: (b.width / prepared.origW).clamp(0.0, 1.0),
            bboxH: (b.height / prepared.origH).clamp(0.0, 1.0),
            confidence: b.score,
            embedding128: emb,
          ),
        );
      } catch (e) {
        debugPrint('SFace embed skipped for face $i: $e');
      } finally {
        await recInput?.dispose();
        if (recOutputs != null) {
          for (final v in recOutputs.values) {
            await v.dispose();
          }
        }
      }
    }

    return results;
  }

  /// Decodes multi-stride (`8, 16, 32`) YuNet outputs into pixel boxes within `[inputW, inputH]`.
  static List<FaceBox> decodeYunetOutputs(
    Map<String, List<double>> out, {
    required double scoreThreshold,
    required int inputW,
    required int inputH,
  }) {
    final boxes = <FaceBox>[];
    for (final stride in const [8, 16, 32]) {
      final cls = out['cls_$stride'];
      final obj = out['obj_$stride'];
      final bbox = out['bbox_$stride'];
      if (cls == null || obj == null || bbox == null) continue;

      final cols = inputW ~/ stride;
      final rows = inputH ~/ stride;
      final count = rows * cols;

      for (var r = 0; r < rows; r++) {
        for (var c = 0; c < cols; c++) {
          final idx = r * cols + c;
          if (idx >= count || idx >= cls.length || idx >= obj.length) continue;

          final clsScore = cls[idx].clamp(0.0, 1.0);
          final objScore = obj[idx].clamp(0.0, 1.0);
          final score = math.sqrt(clsScore * objScore);
          if (score < scoreThreshold) continue;

          final bIdx = idx * 4;
          if (bIdx + 3 >= bbox.length) continue;

          final cx = (c + bbox[bIdx]) * stride;
          final cy = (r + bbox[bIdx + 1]) * stride;
          final w = math.exp(bbox[bIdx + 2].clamp(-10.0, 10.0)) * stride;
          final h = math.exp(bbox[bIdx + 3].clamp(-10.0, 10.0)) * stride;

          final x1 = (cx - w * 0.5).clamp(0.0, inputW.toDouble());
          final y1 = (cy - h * 0.5).clamp(0.0, inputH.toDouble());
          final x2 = (cx + w * 0.5).clamp(0.0, inputW.toDouble());
          final y2 = (cy + h * 0.5).clamp(0.0, inputH.toDouble());

          if (x2 - x1 >= 14 && y2 - y1 >= 14) {
            boxes.add(FaceBox(x1, y1, x2, y2, score));
          }
        }
      }
    }
    return boxes;
  }

  /// Applies greedy Non-Maximum Suppression over candidate face boxes.
  static List<FaceBox> applyNms(
    List<FaceBox> boxes, {
    required double iouThreshold,
  }) {
    final sorted = List<FaceBox>.from(boxes)
      ..sort((a, b) => b.score.compareTo(a.score));
    final kept = <FaceBox>[];

    for (final cand in sorted) {
      var suppress = false;
      for (final existing in kept) {
        if (_iou(cand, existing) > iouThreshold) {
          suppress = true;
          break;
        }
      }
      if (!suppress) kept.add(cand);
    }
    return kept;
  }

  static double _iou(FaceBox a, FaceBox b) {
    final ix1 = math.max(a.x1, b.x1);
    final iy1 = math.max(a.y1, b.y1);
    final ix2 = math.min(a.x2, b.x2);
    final iy2 = math.min(a.y2, b.y2);
    final iw = math.max(0.0, ix2 - ix1);
    final ih = math.max(0.0, iy2 - iy1);
    final inter = iw * ih;
    final union = a.width * a.height + b.width * b.height - inter;
    return union <= 0 ? 0.0 : inter / union;
  }

  Future<void> dispose() async {
    await _detSession?.close();
    await _recSession?.close();
    _detSession = null;
    _recSession = null;
    _initFuture = null;
  }
}

class _YunetPrep {
  final Float32List detTensor;
  final int origW;
  final int origH;
  final double scale;

  const _YunetPrep(this.detTensor, this.origW, this.origH, this.scale);
}

_YunetPrep? _prepareYunetInput(Uint8List bytes, int targetW, int targetH) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null || decoded.width <= 0 || decoded.height <= 0) return null;
  final oriented = img.bakeOrientation(decoded);

  final origW = oriented.width;
  final origH = oriented.height;
  final scale = math.min(targetW / origW, targetH / origH);
  final scaledW = math.max(1, math.min(targetW, (origW * scale).round()));
  final scaledH = math.max(1, math.min(targetH, (origH * scale).round()));

  final resized = img.copyResize(
    oriented,
    width: scaledW,
    height: scaledH,
    interpolation: img.Interpolation.linear,
  );

  // Zero-padded top-left letterbox buffer; YuNet expects BGR planar float32 in [0..255]
  final plane = targetW * targetH;
  final tensor = Float32List(3 * plane);
  for (var y = 0; y < scaledH; y++) {
    final rowOffset = y * targetW;
    for (var x = 0; x < scaledW; x++) {
      final p = resized.getPixel(x, y);
      final idx = rowOffset + x;
      tensor[idx] = p.b.toDouble();
      tensor[plane + idx] = p.g.toDouble();
      tensor[2 * plane + idx] = p.r.toDouble();
    }
  }
  return _YunetPrep(tensor, origW, origH, scale);
}

List<Float32List?> _cropFacesForSface(
  Uint8List bytes,
  List<FaceBox> origBoxes,
) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return List<Float32List?>.filled(origBoxes.length, null);
  final oriented = img.bakeOrientation(decoded);

  const plane = FaceOnnxEngine.embedSize * FaceOnnxEngine.embedSize;
  final out = <Float32List?>[];

  for (final b in origBoxes) {
    // Expand face box slightly for balanced forehead/chin framing
    final padX = b.width * 0.12;
    final padY = b.height * 0.12;
    final x1 = (b.x1 - padX).round().clamp(0, oriented.width - 2);
    final y1 = (b.y1 - padY).round().clamp(0, oriented.height - 2);
    final x2 = (b.x2 + padX).round().clamp(x1 + 1, oriented.width);
    final y2 = (b.y2 + padY).round().clamp(y1 + 1, oriented.height);

    final crop = img.copyCrop(
      oriented,
      x: x1,
      y: y1,
      width: x2 - x1,
      height: y2 - y1,
    );
    final resized = img.copyResize(
      crop,
      width: FaceOnnxEngine.embedSize,
      height: FaceOnnxEngine.embedSize,
      interpolation: img.Interpolation.linear,
    );

    final tensor = Float32List(3 * plane);
    var idx = 0;
    for (var y = 0; y < FaceOnnxEngine.embedSize; y++) {
      for (var x = 0; x < FaceOnnxEngine.embedSize; x++) {
        final p = resized.getPixel(x, y);
        // SFace expects RGB planar float32 in [0..255] (matches OpenCV swapRB=true)
        tensor[idx] = p.r.toDouble();
        tensor[plane + idx] = p.g.toDouble();
        tensor[2 * plane + idx] = p.b.toDouble();
        idx++;
      }
    }
    out.add(tensor);
  }
  return out;
}
