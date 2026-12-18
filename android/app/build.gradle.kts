plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val localPreview = providers.gradleProperty("vinylPreview").orNull == "true"

android {
    namespace = "app.vinylaudio.vinyl_audio_player"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "app.vinylaudio.vinyl_audio_player"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    packaging {
        jniLibs {
            // Prefer a smaller sideload download. Production keeps the platform's
            // mmap-friendly packaging and can be distributed as a split bundle.
            if (localPreview) useLegacyPackaging = true
            // JNI dependencies ship binaries for ABIs without Dart AOT code.
            // Do not advertise those ABIs on a single-target ARM64 build.
            if (providers.gradleProperty("target-platform").orNull == "android-arm64") {
                excludes.addAll(listOf("**/x86/**", "**/x86_64/**", "**/armeabi-v7a/**"))
            }
        }
    }

    buildTypes {
        release {
            // Local preview signing is opt-in. A production build stays unsigned.
            if (localPreview) {
                signingConfig = signingConfigs.getByName("debug")
            }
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

dependencies {
    testImplementation("junit:junit:4.13.2")
}
