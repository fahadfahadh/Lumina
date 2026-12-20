import 'dart:collection';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/foundation.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import '../lancedb/lancedb_repository.dart';
import 'clip_image_preprocessor.dart';
import 'clip_tokenizer.dart';

/// On-device INT8 CLIP ViT-B/32 ONNX Runtime inference engine matching Zento's pipeline.
class ClipOnnxEngine {
  static const int embeddingDim = 512;
  static const int _tensorLen = 3 * clipImageSize * clipImageSize;
  static const String _visionAsset = 'assets/models/vision_model_quantized.onnx';
  static const String _textAsset = 'assets/models/text_model_quantized.onnx';

  final LanceDbRepository? _nativeRepo;
  final OnnxRuntime _ort = OnnxRuntime();
  final ClipTokenizer _tokenizer = ClipTokenizer();

  bool _batchInferenceSupported = true;
  bool _nativePreprocessSupported = true;

  ClipOnnxEngine({LanceDbRepository? nativeRepo}) : _nativeRepo = nativeRepo;

  OrtSession? _visionSession;
  OrtSession? _textSession;
  String _visionInputName = 'pixel_values';
  String _visionOutputName = 'image_embeds';
  String _textInputName = 'input_ids';
  String _textOutputName = 'text_embeds';
  bool _textHasAttentionMask = false;
  int? _fixedTextLength;

  Future<void>? _initFuture;
  final LinkedHashMap<String, Float32List> _textCache = LinkedHashMap();

  bool get isReady => _visionSession != null && _textSession != null;

  /// Lazily initializes both INT8 ONNX sessions and CLIP BPE tokenizer.
  Future<void> ensureInitialized() {
    _initFuture ??= _initInternal();
    return _initFuture!;
  }

  Future<void> _initInternal() async {
    await _tokenizer.init();

    final visionThreads = Platform.numberOfProcessors >= 6 ? 4 : 2;
    final visionOpts = OrtSessionOptions(
      intraOpNumThreads: visionThreads,
      interOpNumThreads: 1,
      useArena: true,
    );
    final textOpts = OrtSessionOptions(
      intraOpNumThreads: 2,
      interOpNumThreads: 1,
      useArena: true,
    );

    _visionSession =
        await _ort.createSessionFromAsset(_visionAsset, options: visionOpts);
    _textSession =
        await _ort.createSessionFromAsset(_textAsset, options: textOpts);

    if (_visionSession!.inputNames.isNotEmpty) {
      _visionInputName = _visionSession!.inputNames.first;
    }
    _visionOutputName = _pickOutputName(
      _visionSession!.outputNames,
      preferred: 'image_embeds',
    );

    final textInputs = _textSession!.inputNames;
    if (textInputs.contains('input_ids')) {
      _textInputName = 'input_ids';
    } else if (textInputs.isNotEmpty) {
      _textInputName = textInputs.first;
    }
    _textHasAttentionMask = textInputs.contains('attention_mask');
    _textOutputName = _pickOutputName(
      _textSession!.outputNames,
      preferred: 'text_embeds',
    );

    final inputInfos = await _textSession!.getInputInfo();
    for (final info in inputInfos) {
      if (info['name'] == _textInputName) {
        final shape = info['shape'];
        if (shape is List && shape.length >= 2 && shape[1] is int && (shape[1] as int) > 0) {
          _fixedTextLength = shape[1] as int;
        }
      }
    }
  }

  String _pickOutputName(List<String> names, {required String preferred}) {
    if (names.contains(preferred)) return preferred;
    return names.first;
  }

  Future<({Float32List packedTensors, List<int> validIndices})>
      _preprocessBatch(List<Uint8List> imageBytesList) async {
    final repo = _nativeRepo;
    if (repo != null && _nativePreprocessSupported) {
      try {
        return await repo.preprocessClipBatch(imageBytesList);
      } catch (e) {
        debugPrint(
          'Native Rust CLIP batch preprocessing unavailable, falling back to Dart: $e',
        );
        _nativePreprocessSupported = false;
      }
    }

    return Isolate.run(() {
      final validTensors = <Float32List>[];
      final validIndices = <int>[];
      for (var i = 0; i < imageBytesList.length; i++) {
        final t = preprocessClipImageBytes(imageBytesList[i]);
        if (t != null) {
          validTensors.add(t);
          validIndices.add(i);
        }
      }
      final packed = Float32List(validTensors.length * _tensorLen);
      for (var i = 0; i < validTensors.length; i++) {
        packed.setRange(i * _tensorLen, (i + 1) * _tensorLen, validTensors[i]);
      }
      return (packedTensors: packed, validIndices: validIndices);
    });
  }

  /// Single-pass Rust analyze + CLIP batch encoding (vectors + sharpness + color metrics).
  Future<({List<Float32List?> vectors, List<ImageVisualMetrics?> metrics})>
      encodeAndAnalyzeImageBatch(List<Uint8List> imageBytesList) async {
    if (imageBytesList.isEmpty) {
      return (
        vectors: const <Float32List?>[],
        metrics: const <ImageVisualMetrics?>[],
      );
    }

    await ensureInitialized();
    final session = _visionSession;
    if (session == null) {
      return (
        vectors: List<Float32List?>.filled(imageBytesList.length, null),
        metrics: List<ImageVisualMetrics?>.filled(imageBytesList.length, null),
      );
    }

    Float32List packedTensors;
    List<int> validIndices;
    List<ImageVisualMetrics?> metrics;

    final repo = _nativeRepo;
    if (repo != null && _nativePreprocessSupported) {
      try {
        final analyzed = await repo.analyzeClipBatch(imageBytesList);
        packedTensors = analyzed.packedTensors;
        validIndices = analyzed.validIndices;
        metrics = analyzed.metricsByInputIndex;
      } catch (e) {
        debugPrint('analyzeClipBatch unavailable, falling back: $e');
        final pre = await _preprocessBatch(imageBytesList);
        packedTensors = pre.packedTensors;
        validIndices = pre.validIndices;
        metrics = List<ImageVisualMetrics?>.filled(imageBytesList.length, null);
      }
    } else {
      final pre = await _preprocessBatch(imageBytesList);
      packedTensors = pre.packedTensors;
      validIndices = pre.validIndices;
      metrics = List<ImageVisualMetrics?>.filled(imageBytesList.length, null);
    }

    final results = List<Float32List?>.filled(imageBytesList.length, null);
    final validCount = validIndices.length;
    if (validCount == 0) {
      return (vectors: results, metrics: metrics);
    }

    if (_batchInferenceSupported || validCount == 1) {
      OrtValue? inputTensor;
      Map<String, OrtValue>? outputs;
      try {
        inputTensor = await OrtValue.fromList(
          packedTensors,
          [validCount, 3, clipImageSize, clipImageSize],
        );
        outputs = await session.run({_visionInputName: inputTensor});
        final outVal = outputs[_visionOutputName] ?? outputs.values.first;
        final flat = (await outVal.asFlattenedList()).cast<num>();
        for (var k = 0; k < validCount; k++) {
          final start = k * embeddingDim;
          if (start + embeddingDim > flat.length) break;
          results[validIndices[k]] =
              l2NormalizeVector(flat.sublist(start, start + embeddingDim));
        }
        return (vectors: results, metrics: metrics);
      } catch (e) {
        debugPrint('Batched ONNX analyze fallback to sequential: $e');
        _batchInferenceSupported = false;
      } finally {
        await inputTensor?.dispose();
        if (outputs != null) {
          for (final v in outputs.values) {
            await v.dispose();
          }
        }
      }
    }

    for (var k = 0; k < validCount; k++) {
      final start = k * _tensorLen;
      final singleTensor = Float32List.sublistView(
        packedTensors,
        start,
        start + _tensorLen,
      );
      results[validIndices[k]] =
          await _runSingleVisionTensor(session, singleTensor);
    }
    return (vectors: results, metrics: metrics);
  }

  /// Parses negative terms (`"beach sunset -people -crowd"`) and produces a composite L2 vector.
  Future<Float32List> encodeCompositeQuery(String rawQuery) async {
    final tokens = rawQuery.trim().split(RegExp(r'\s+'));
    final posParts = <String>[];
    final negParts = <String>[];
    for (final tok in tokens) {
      if (tok.startsWith('-') && tok.length > 1) {
        negParts.add(tok.substring(1));
      } else if (tok.isNotEmpty) {
        posParts.add(tok);
      }
    }
    if (negParts.isEmpty || posParts.isEmpty) {
      return encodeText(rawQuery);
    }

    final posVec = await encodeText(posParts.join(' '));
    final out = Float32List.fromList(posVec);
    final weight = 0.45 / negParts.length;

    for (final neg in negParts) {
      final nVec = await encodeText(neg);
      for (var i = 0; i < out.length; i++) {
        out[i] -= weight * nVec[i];
      }
    }
    return l2NormalizeVector(out);
  }

  /// Encodes a batch of compressed thumbnail bytes into L2-normalized 512-D embeddings.
  /// Uses native Rust `rayon` preprocessing + dynamic batched ONNX Runtime inference,
  /// transparently falling back to sequential single-image inference if unsupported.
  Future<List<Float32List?>> encodeImageBatch(
    List<Uint8List> imageBytesList,
  ) async {
    if (imageBytesList.isEmpty) return const [];
    if (imageBytesList.length == 1) {
      return [await encodeImageBytes(imageBytesList.first)];
    }

    await ensureInitialized();
    final session = _visionSession;
    if (session == null) {
      return List<Float32List?>.filled(imageBytesList.length, null);
    }

    final results = List<Float32List?>.filled(imageBytesList.length, null);
    final pre = await _preprocessBatch(imageBytesList);
    final validCount = pre.validIndices.length;
    if (validCount == 0) return results;

    if (_batchInferenceSupported || validCount == 1) {
      OrtValue? inputTensor;
      Map<String, OrtValue>? outputs;
      try {
        inputTensor = await OrtValue.fromList(
          pre.packedTensors,
          [validCount, 3, clipImageSize, clipImageSize],
        );
        outputs = await session.run({_visionInputName: inputTensor});
        final outVal = outputs[_visionOutputName] ?? outputs.values.first;
        final flat = (await outVal.asFlattenedList()).cast<num>();

        for (var k = 0; k < validCount; k++) {
          final start = k * embeddingDim;
          if (start + embeddingDim > flat.length) break;
          final vec = flat.sublist(start, start + embeddingDim);
          results[pre.validIndices[k]] = l2NormalizeVector(vec);
        }
        return results;
      } catch (e) {
        debugPrint(
          'Batched ONNX vision inference failed ($validCount), falling back to sequential: $e',
        );
        _batchInferenceSupported = false;
      } finally {
        await inputTensor?.dispose();
        if (outputs != null) {
          for (final v in outputs.values) {
            await v.dispose();
          }
        }
      }
    }

    // Sequential fallback reusing the already-preprocessed tensors
    for (var k = 0; k < validCount; k++) {
      final start = k * _tensorLen;
      final singleTensor = Float32List.sublistView(
        pre.packedTensors,
        start,
        start + _tensorLen,
      );
      results[pre.validIndices[k]] =
          await _runSingleVisionTensor(session, singleTensor);
    }
    return results;
  }

  Future<Float32List?> _runSingleVisionTensor(
    OrtSession session,
    Float32List tensor,
  ) async {
    OrtValue? inputTensor;
    Map<String, OrtValue>? outputs;
    try {
      inputTensor = await OrtValue.fromList(
        tensor,
        [1, 3, clipImageSize, clipImageSize],
      );
      outputs = await session.run({_visionInputName: inputTensor});
      final outVal = outputs[_visionOutputName] ?? outputs.values.first;
      final flat = await outVal.asFlattenedList();
      final vec = flat.cast<num>().take(embeddingDim).toList(growable: false);
      return l2NormalizeVector(vec);
    } finally {
      await inputTensor?.dispose();
      if (outputs != null) {
        for (final v in outputs.values) {
          await v.dispose();
        }
      }
    }
  }

  /// Encodes compressed thumbnail bytes into an L2-normalized 512-D embedding.
  Future<Float32List?> encodeImageBytes(Uint8List imageBytes) async {
    await ensureInitialized();
    final session = _visionSession;
    if (session == null) return null;

    final pre = await _preprocessBatch([imageBytes]);
    if (pre.validIndices.isEmpty) return null;

    return _runSingleVisionTensor(session, pre.packedTensors);
  }

  /// Encodes a natural-language query into an L2-normalized 512-D embedding.
  Future<Float32List> encodeText(String query) async {
    final cleaned = query.trim();
    if (cleaned.isEmpty) {
      throw ArgumentError('Text query cannot be empty');
    }

    final cached = _textCache.remove(cleaned);
    if (cached != null) {
      _textCache[cleaned] = cached;
      return cached;
    }

    await ensureInitialized();
    final session = _textSession!;

    final padFixed = _fixedTextLength == ClipTokenizer.contextLength;
    final ids = _tokenizer.encode(cleaned, padToContextLength: padFixed);
    final seqLen = ids.length;

    OrtValue? idsTensor;
    OrtValue? maskTensor;
    Map<String, OrtValue>? outputs;
    try {
      // Int64List is required so flutter_onnxruntime creates an int64 tensor (not int32).
      idsTensor = await OrtValue.fromList(Int64List.fromList(ids), [1, seqLen]);
      final inputs = <String, OrtValue>{_textInputName: idsTensor};

      if (_textHasAttentionMask) {
        final mask = Int64List(seqLen);
        for (var i = 0; i < seqLen; i++) {
          mask[i] = 1;
        }
        maskTensor = await OrtValue.fromList(mask, [1, seqLen]);
        inputs['attention_mask'] = maskTensor;
      }

      outputs = await session.run(inputs);
      final outVal = outputs[_textOutputName] ?? outputs.values.first;
      final flat = await outVal.asFlattenedList();
      final vec = flat.cast<num>().take(embeddingDim).toList(growable: false);
      final normalized = l2NormalizeVector(vec);

      _textCache[cleaned] = normalized;
      if (_textCache.length > 64) {
        _textCache.remove(_textCache.keys.first);
      }
      return normalized;
    } finally {
      await idsTensor?.dispose();
      await maskTensor?.dispose();
      if (outputs != null) {
        for (final v in outputs.values) {
          await v.dispose();
        }
      }
    }
  }

  Future<void> dispose() async {
    await _visionSession?.close();
    await _textSession?.close();
    _visionSession = null;
    _textSession = null;
    _initFuture = null;
    _textCache.clear();
  }
}
