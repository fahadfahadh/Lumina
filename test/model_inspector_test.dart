import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

void main() {
  test('Inspect TFLite shapes', () async {
    // We are running in the project root, so assets/models are available
    final imageModelPath = 'assets/models/mobileclip_s0_image.tflite';
    final textModelPath = 'assets/models/mobileclip_s0_text.tflite';

    final imageFile = File(imageModelPath);
    if (!imageFile.existsSync()) {
      print('Image model not found at $imageModelPath');
      return;
    }
    
    final imageInterpreter = Interpreter.fromFile(imageFile);
    print('Image Input Tensor shape: ${imageInterpreter.getInputTensor(0).shape}');
    print('Image Output Tensor shape: ${imageInterpreter.getOutputTensor(0).shape}');

    final textFile = File(textModelPath);
    if (textFile.existsSync()) {
      final textInterpreter = Interpreter.fromFile(textFile);
      print('Text Input Tensor shape: ${textInterpreter.getInputTensor(0).shape}');
      print('Text Output Tensor shape: ${textInterpreter.getOutputTensor(0).shape}');
    }
  });
}
