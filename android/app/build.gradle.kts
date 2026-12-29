import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing: put your own keystore's details in android/key.properties (never commit
// it; see docs/building.md). Without it, release builds are signed with the debug key.
val keyProps = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

fun signingKey(name: String): String = keyProps.getProperty(name)?.trim()?.takeIf { it.isNotEmpty() }
    ?: throw GradleException("android/key.properties: $name is missing (see docs/building.md, \"Updates and your signing key\")")

/** The keystore: a full path, one starting with ~/, or one relative to android/ (or android/app/). */
fun keystoreFile(): File {
    val path = signingKey("storeFile").replaceFirst(Regex("^~(?=[/\\\\])"), Regex.escapeReplacement(System.getProperty("user.home")))
    return listOf(rootProject.file(path), file(path)).firstOrNull { it.isFile }
        ?: throw GradleException("android/key.properties: no keystore at ${rootProject.file(path)} (on Windows, write storeFile with forward slashes)")
}

android {
    namespace = "io.github.nickhemeryckehevan.hevyfin"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications needs java.time on older Androids.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.nickhemeryckehevan.hevyfin"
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
        if (keyProps.isNotEmpty()) {
            create("release") {
                storeFile = keystoreFile()
                storePassword = signingKey("storePassword")
                keyAlias = signingKey("keyAlias")
                keyPassword = signingKey("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // Google TV's "Continue watching" row (Watch Next).
    implementation("androidx.tvprovider:tvprovider:1.0.0")
}
