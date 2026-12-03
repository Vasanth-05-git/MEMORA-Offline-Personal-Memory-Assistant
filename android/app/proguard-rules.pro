# Keep MEMORA native Kotlin classes, services, and BroadcastReceivers
-keep class com.memora.memora.** { *; }

# Keep Flutter & plugin JNI / reflection classes
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Keep ONNX Runtime / OpenWakeWord / Whisper / Llama native bindings
-keep class ai.onnxruntime.** { *; }
-dontwarn ai.onnxruntime.**
-dontwarn com.sun.jna.**
-dontwarn java.awt.**

