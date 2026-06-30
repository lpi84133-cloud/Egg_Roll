# ---------------------------------------------------------------
# Flutter engine + this app's own classes
# ---------------------------------------------------------------
-keep class io.flutter.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class com.eggroll.eggrollgame.** { *; }

# Play Core (deferred components) — we don't use it but Flutter references it.
-dontwarn com.google.android.play.core.**

# ---------------------------------------------------------------
# Firebase + Google services
# ---------------------------------------------------------------
-keep class com.google.firebase.** { *; }
-dontwarn com.google.firebase.**
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.android.gms.**

# ---------------------------------------------------------------
# AppsFlyer
# ---------------------------------------------------------------
-keep class com.appsflyer.** { *; }
-dontwarn com.appsflyer.**

# ---------------------------------------------------------------
# WebView Flutter
# ---------------------------------------------------------------
-keep class io.flutter.plugins.webviewflutter.** { *; }

# ---------------------------------------------------------------
# General Android JNI safety
# ---------------------------------------------------------------
-keepclasseswithmembernames class * {
    native <methods>;
}
-keep class * implements android.os.Parcelable {
    public static final android.os.Parcelable$Creator *;
}

# ---------------------------------------------------------------
# Strip noisy Android logging from release builds
# ---------------------------------------------------------------
-assumenosideeffects class android.util.Log {
    public static int v(...);
    public static int d(...);
    public static int i(...);
}
