import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

android {
    namespace = "com.notdev.vpn"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.notdev.vpn"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        // Match the Windows release name (e.g. 2.4.1-ND14). Bump the ND
        // revision together with NOTDEV_DEV_REVISION in desktop-smoke.yml.
        versionCode = 214
        versionName = "2.4.1-ND14"
        manifestPlaceholders["applicationLabel"] = "NotDev VPN"
    }

    signingConfigs {
        // android/key.properties + android/keystore/release.jks (both git-ignored).
        if (keystoreProperties.isNotEmpty()) {
            create("release") {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        debug {
            if (project.findProperty("dev") == "true") {
                applicationIdSuffix = ".dev"
                manifestPlaceholders["applicationLabel"] = "NotDev VPN Dev"
            }
        }
        release {
            // Falls back to the debug key on machines without key.properties.
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
        }
    }

    packaging {
        jniLibs {
            // Xray core ships as a large .so; keep it compressed in the APK.
            useLegacyPackaging = true
        }
    }
}

dependencies {
    // Xray core, built from xray/ (scripts/build_xray.sh)
    implementation(files("libs/xray.aar"))
    // FileProvider, for sharing exported settings files.
    implementation("androidx.core:core:1.13.1")
    testImplementation("junit:junit:4.13.2")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
