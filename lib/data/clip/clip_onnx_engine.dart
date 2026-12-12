import 'dart:collection';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'clip_image_preprocessor.dart';
import 'clip_tokenizer.dart';

/// On-device INT8 CLIP ViT-B/32 ONNX Runtime inference engine matching Zento's pipeline.
class ClipOnnxEngine {
  static const int embeddingDim = 512;
  static const String _visionAsset = 'assets/models/vision_model_quantized.onnx';
  static const String _textAsset = 'assets/models/text_model_quantized.onnx';

  final OnnxRuntime _ort = OnnxRuntime();
  final ClipTokenizer _tokenizer = ClipTokenizer();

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

    final opts = OrtSessionOptions(
      intraOpNumThreads: 2,
      interOpNumThreads: 1,
      useArena: false,
    );

    _visionSession = await _ort.createSessionFromAsset(_visionAsset, options: opts);
    _textSession = await _ort.createSessionFromAsset(_textAsset, options: opts);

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

  /// Encodes compressed thumbnail bytes into an L2-normalized 512-D embedding.
  Future<Float32List?> encodeImageBytes(Uint8List imageBytes) async {
    await ensureInitialized();
    final session = _visionSession;
    if (session == null) return null;

    final tensor = await Isolate.run(() => preprocessClipImageBytes(imageBytes));
    if (tensor == null) return null;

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
