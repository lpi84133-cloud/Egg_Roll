import java.util.Properties
import java.io.File

plugins {
    id("com.android.application")
    // Kotlin support comes from Flutter's Built-in Kotlin — the Flutter
    // Gradle Plugin applies KGP internally, so we no longer declare
    // org.jetbrains.kotlin.android here. See:
    // https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin
    id("dev.flutter.flutter-gradle-plugin")
}

// Google-services plugin is applied lazily — only if a real
// google-services.json sits in `android/app/`. That keeps the build green
// before the operator hands over Firebase credentials.
val firebaseJson = File(projectDir, "google-services.json")
if (firebaseJson.exists()) {
    apply(plugin = "com.google.gms.google-services")
}

val keystoreProperties = Properties()
val keystoreFile = rootProject.file("key.properties")
val hasKeystore = keystoreFile.exists()
if (hasKeystore) {
    keystoreFile.inputStream().use { keystoreProperties.load(it) }
}

android {
    namespace = "com.eggroll.eggrollgame"
    // compileSdk pinned to 36 because some plugin transitive deps demand it
    // (see /.cursor/rules/gray_part_pitfalls.md §2).
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Required by flutter_local_notifications 18.x (java.time.* on API 24-25).
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.eggroll.eggrollgame"
        // minSdk=30 / targetSdk=35 match the TZ.
        minSdk = 30
        targetSdk = 35
        versionCode = 5
        versionName = "1.0.1"
    }

    // Keystore file is committed alongside the app for in-house builds; the
    // signing config still gracefully degrades to debug for CI / dev boxes
    // that don't have it.
    val inTreeKeystore = File(projectDir, "eggroll-release.jks")

    signingConfigs {
        create("release") {
            if (hasKeystore) {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            } else if (inTreeKeystore.exists()) {
                storeFile = inTreeKeystore
                storePassword = "eggroll2026"
                keyAlias = "eggroll"
                keyPassword = "eggroll2026"
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            signingConfig = if (hasKeystore || inTreeKeystore.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // Pull in java.time.* on older Android API levels.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

flutter {
    source = "../.."
}
