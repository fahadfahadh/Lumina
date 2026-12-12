# Keep ONNX Runtime Java/JNI classes accessed reflectively from libonnxruntime4j_jni.so
-keep class ai.onnxruntime.** { *; }
-keep interface ai.onnxruntime.** { *; }
-keep class com.masicai.flutteronnxruntime.** { *; }

# Keep photo_manager plugin classes
-keep class com.fluttercandies.photo_manager.** { *; }
