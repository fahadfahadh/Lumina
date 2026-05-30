# Flutter Native Rules
# Keep TensorFlow Lite classes
-keep class org.tensorflow.lite.** { *; }
-dontwarn org.tensorflow.lite.**

# Keep objectbox classes (just in case, ObjectBox usually provides its own consumer rules though)
-keep class io.objectbox.** { *; }
-dontwarn io.objectbox.**
