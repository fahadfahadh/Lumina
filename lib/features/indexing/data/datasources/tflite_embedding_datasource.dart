import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:image/image.dart' as img;
import 'clip_tokenizer.dart';

/// Handles loading MobileCLIP-S0 TFLite models and running inference.
class TfliteEmbeddingDatasource {
  static const _imageModelPath = 'assets/models/mobileclip_s0_image.tflite';
  static const _textModelPath  = 'assets/models/mobileclip_s0_text.tflite';
  static const _inputSize = 224;

  // MobileCLIP-S0 / OpenCLIP normalization constants
  static const _meanR = 0.48145466;
  static const _meanG = 0.4578275;
  static const _meanB = 0.40821073;
  static const _stdR  = 0.26862954;
  static const _stdG  = 0.26130258;
  static const _stdB  = 0.27577711;

  Interpreter? _imageInterpreter;
  Interpreter? _textInterpreter;

  final ClipTokenizer _tokenizer = ClipTokenizer();

  bool get isImageLoaded => _imageInterpreter != null;
  bool get isTextLoaded  => _textInterpreter != null;

  /// Loads both TFLite interpreters and the CLIP tokenizer.
  Future<void> loadModels() async {
    final opts = InterpreterOptions()..threads = 2; // Keep threads low for background process

    _imageInterpreter = await Interpreter.fromAsset(_imageModelPath, options: opts);
    _textInterpreter = await Interpreter.fromAsset(_textModelPath, options: opts);

    await _tokenizer.init();
  }

  // ── Image Embedding ──────────────────────────────────────────────────

  /// Returns a normalised 512-D embedding vector for [imageBytes].
  /// To ensure ZERO UI jank, we move BOTH the nested-list array generation
  /// AND the inference into a single separate Isolate via fromAddress.
  Future<List<double>> embedImage(Uint8List imageBytes) async {
    if (_imageInterpreter == null) {
      throw StateError('Image interpreter not loaded.');
    }

    final address = _imageInterpreter!.address;

    return await Isolate.run(() {
      // Re-attach to the native interpreter pointer from the worker isolate
      final isolateInterpreter = Interpreter.fromAddress(address);

      // Preprocess internally so heavily nested arrays never cross isolate boundaries
      final input = _preprocessImage(imageBytes);
      if (input == null) return List.filled(512, 0.0);

      final output = [List<double>.filled(512, 0.0)];
      isolateInterpreter.run(input, output);

      return _l2Normalize(output[0]);
    });
  }

  static List<List<List<List<double>>>>? _preprocessImage(Uint8List imageBytes) {
    final decoded = img.decodeImage(imageBytes);
    if (decoded == null) return null;

    final resized = img.copyResize(
      decoded,
      width: _inputSize,
      height: _inputSize,
      interpolation: img.Interpolation.linear,
    );

    return List.generate(1, (_) =>
      List.generate(_inputSize, (y) =>
        List.generate(_inputSize, (x) {
          final pixel = resized.getPixel(x, y);
          return [
            (pixel.r / 255.0 - _meanR) / _stdR,
            (pixel.g / 255.0 - _meanG) / _stdG,
            (pixel.b / 255.0 - _meanB) / _stdB,
          ];
        }),
      ),
    );
  }

  // ── Text Embedding ───────────────────────────────────────────────────

  /// Encodes [query] with real CLIP BPE and returns a 512-D embedding.
  Future<List<double>> embedText(String query) async {
    if (_textInterpreter == null) {
      throw StateError('Text interpreter not loaded.');
    }

    // Tokenize
    final tokens = _tokenizer.encode(query);
    final input = [tokens];
    final output = [List<double>.filled(512, 0.0)];

    _textInterpreter!.run(input, output);
    return _l2Normalize(output[0]);
  }

  // ── Utilities ────────────────────────────────────────────────────────

  static List<double> _l2Normalize(List<double> v) {
    double norm = 0;
    for (final x in v) norm += x * x;
    if (norm < 1e-12) return v;
    final scale = 1.0 / math.sqrt(norm); // Needs sqrt for correct unit magnitudes
    return v.map((x) => x * scale).toList();
  }

  void dispose() {
    _imageInterpreter?.close();
    _textInterpreter?.close();
  }
}
