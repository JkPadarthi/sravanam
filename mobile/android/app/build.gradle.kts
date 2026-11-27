plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.jkpadarthi.sravanam"

    // Pinned, not inherited. Play requires new apps to target API 36 (Android 16)
    // in 2026, and a value that moves with the Flutter SDK is a submission-time
    // surprise. Both platform 36 and build-tools 36.0.0 are installed on jengas.
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.jkpadarthi.sravanam"
        // just_audio and audio_service both need 21+; 24 matches the Flutter default.
        minSdk = 24
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // Signed with the debug key for sideloading. Play App Signing will
            // hold the real upload key; when the account is set up, add a
            // key.properties + signingConfig and never lose that keystore.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
