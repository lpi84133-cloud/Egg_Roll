pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.0.1" apply false
    // Kotlin Gradle Plugin is now provided by Flutter's Built-in Kotlin —
    // the Flutter Gradle Plugin applies KGP for us, so we no longer
    // declare org.jetbrains.kotlin.android here. See
    // https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin
    //
    // Google services plugin parses google-services.json at build time.
    // It's declared here but applied only inside :app so projects without
    // Firebase credentials still compile.
    id("com.google.gms.google-services") version "4.4.2" apply false
}

include(":app")
