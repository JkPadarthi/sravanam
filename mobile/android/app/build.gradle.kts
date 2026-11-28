import java.util.Properties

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

    // The upload key for Play. key.properties is gitignored and lives only in
    // this checkout (and on the build host); the keystore itself never enters
    // the repo. Play App Signing holds the signing key; this is the upload key.
    val keystoreProperties = Properties()
    val keystoreFile = rootProject.file("key.properties")
    if (keystoreFile.exists()) {
        keystoreFile.inputStream().use { keystoreProperties.load(it) }
    }

    // Sideloaded APKs keep the debug key so an install can upgrade the previous
    // one; only the Play bundle is signed with the upload key (PLAY_SIGNING=1 in
    // build-apk.sh). Play re-signs with its own app key anyway, so the two
    // identities are expected to differ.
    val playSigning = System.getenv("PLAY_SIGNING") == "1"

    signingConfigs {
        if (keystoreFile.exists()) {
            create("release") {
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // Without key.properties this falls back to the debug key so a
            // fresh clone can still build a sideloadable APK.
            signingConfig = if (playSigning && keystoreFile.exists()) {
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
    // Media3: ExoPlayer + the media session that produces the notification,
    // lock-screen controls and Bluetooth/headset handling. This is the same
    // stack audiobookshelf's Android playback uses.
    val media3 = "1.4.1"
    implementation("androidx.media3:media3-exoplayer:$media3")
    implementation("androidx.media3:media3-session:$media3")
    implementation("androidx.media3:media3-datasource:$media3")

    // NotificationCompat for the download notification. Media3 pulls androidx.core
    // in at runtime, but compiling against a transitive dependency breaks the day
    // Media3 changes its own; declared, it is ours.
    implementation("androidx.core:core-ktx:1.13.1")
}

flutter {
    source = "../.."
}
