# PhantomFS R8 / ProGuard rules
# Preserve Flutter embedding, native FFI/JNI entrypoints, sodium_libs, local_auth,
# and PhantomFS platform security channels.

# Keep PhantomFS Android native security bridge & sensor classes
-keep class dev.phantomfs.phantomfs.** { *; }

# Keep Flutter embedding & generated plugin registrant
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Preserve all native JNI / FFI methods and classes loaded by dart:ffi / libsodium
-keepclasseswithmembernames,includedescriptorclasses class * {
    native <methods>;
}

# sodium_libs / libsodium / Dart JNI wrapper symbols
-keep class com.github.dart_lang.jni.** { *; }
-keep class de.skycoder42.sodium_libs.** { *; }
-keep class com.firstfloorsoftware.sodium_libs.** { *; }
-keep class * implements com.sun.jna.Library { *; }
-keep class * extends com.sun.jna.Structure { *; }
-dontwarn com.sun.jna.**

# local_auth & AndroidX BiometricPrompt reflection/lifecycle hooks
-keep class io.flutter.plugins.localauth.** { *; }
-keep class androidx.biometric.** { *; }
-keep class androidx.fragment.app.** { *; }

# file_picker plugin symbols
-keep class com.mr.flutter.plugin.filepicker.** { *; }
