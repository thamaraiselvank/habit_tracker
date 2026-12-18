import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing. key.properties holds storeFile, storePassword, keyAlias and
// keyPassword and is never committed. It is looked up in this order:
//   1. the path in the HABIT_TRACKER_KEY_PROPERTIES environment variable
//   2. android/key.properties
//   3. <user home>/habit-tracker-keys/key.properties
// Without one, release builds fall back to the debug key (fine for local testing only).
val keyPropertiesFile = listOfNotNull(
    System.getenv("HABIT_TRACKER_KEY_PROPERTIES")?.let { file(it) },
    rootProject.file("key.properties"),
    file("${System.getProperty("user.home")}/habit-tracker-keys/key.properties"),
).firstOrNull { it.exists() }
val keyProperties = Properties().apply {
    keyPropertiesFile?.let { f -> FileInputStream(f).use { load(it) } }
}

android {
    namespace = "com.habittracker.habit_tracker"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.habittracker.habit_tracker"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keyPropertiesFile != null) {
            create("release") {
                storeFile = file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (keyPropertiesFile != null) {
                signingConfigs.getByName("release")
            } else {
                logger.warn("key.properties not found: signing the release build with the debug key")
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

flutter {
    source = "../.."
}
