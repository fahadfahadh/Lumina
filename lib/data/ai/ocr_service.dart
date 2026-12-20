import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:photo_manager/photo_manager.dart';

/// On-device offline OCR service powered by Google ML Kit Text Recognition.
/// Safely no-ops on desktop/test platforms where ML Kit is unavailable.
class OcrService {
  TextRecognizer? _recognizer;

  TextRecognizer? _ensureRecognizer() {
    if (!Platform.isAndroid && !Platform.isIOS) return null;
    return _recognizer ??= TextRecognizer(script: TextRecognitionScript.latin);
  }

  Future<String> extractTextFromFile(String filePath) async {
    final recognizer = _ensureRecognizer();
    if (recognizer == null || filePath.isEmpty) return '';
    try {
      final input = InputImage.fromFilePath(filePath);
      final result = await recognizer.processImage(input);
      return result.text.trim();
    } catch (e) {
      debugPrint('Lumina OCR skipped for $filePath: $e');
      return '';
    }
  }

  Future<String> extractTextFromAsset(AssetEntity asset) async {
    if (!Platform.isAndroid && !Platform.isIOS) return '';
    try {
      final file = await asset.file;
      if (file == null || !await file.exists()) return '';
      return await extractTextFromFile(file.path);
    } catch (e) {
      debugPrint('Lumina OCR failed reading asset ${asset.id}: $e');
      return '';
    }
  }

  Future<void> dispose() async {
    final rec = _recognizer;
    _recognizer = null;
    if (rec != null) {
      await rec.close();
    }
  }
}
