# Keep ONNX Runtime Java/JNI classes accessed reflectively from libonnxruntime4j_jni.so
-keep class ai.onnxruntime.** { *; }
-keep interface ai.onnxruntime.** { *; }
-keep class com.masicai.flutteronnxruntime.** { *; }

# Keep photo_manager plugin classes
-keep class com.fluttercandies.photo_manager.** { *; }

# Keep Google ML Kit Text Recognition classes
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.vision.** { *; }

# Suppress R8 missing-class errors for unused optional ML Kit OCR script packs (Latin only is bundled)
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
