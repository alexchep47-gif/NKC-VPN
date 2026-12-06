# Flutter / Dart
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.**  { *; }
-keep class io.flutter.util.**  { *; }
-keep class io.flutter.view.**  { *; }
-keep class io.flutter.**  { *; }
-keep class io.flutter.plugins.**  { *; }

# Keep native methods
-keepclasseswithmembernames class * {
    native <methods>;
}

# Gson / JSON if used later
-keepattributes Signature
-keepattributes *Annotation*
-keepattributes EnclosingMethod

# Prevent stripping of enums and models
-keepclassmembers enum * {
    public static **[] values();
    public static ** valueOf(java.lang.String);
}
