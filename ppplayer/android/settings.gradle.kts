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
    id("com.android.application") version "9.0.0" apply false
    id("com.android.library") version "9.0.0" apply false
    id("org.jetbrains.kotlin.android") version "2.2.20" apply false
    id("org.gradle.toolchains.foojay-resolver-convention") version "0.10.0"
}

// The shared native module (android/media) and the watch build take their
// library versions from one catalog; the phone build uses the same file.
dependencyResolutionManagement {
    versionCatalogs {
        create("libs") { from(files("../../android/gradle/libs.versions.toml")) }
    }
}

rootProject.name = "Ultratube"
include(":app")
include(":ultratube-media")
project(":ultratube-media").projectDir = file("../../android/media")
// Auto-update module, vendored once in android/gl-updater (apps-hub/tools/sync-android.sh).
include(":gl-updater")
project(":gl-updater").projectDir = file("../../android/gl-updater")
