import java.util.Base64
import java.net.URI
import java.io.File
import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val signingPath = System.getenv("SALON_SIGNING_PROPERTIES")
val signingProperties = Properties()
if (signingPath != null) {
    val source = file(signingPath)
    if (!File(signingPath).isAbsolute || !source.isFile) throw GradleException("Private signing properties must be an existing absolute file")
    FileInputStream(source).use { signingProperties.load(it) }
}
val releaseRequested = gradle.startParameter.taskNames.any { it.contains("release", ignoreCase = true) }
if (releaseRequested) {
    val defines = (project.findProperty("dart-defines") as? String).orEmpty().split(",")
        .filter { it.isNotBlank() }.map { String(Base64.getDecoder().decode(it), Charsets.UTF_8) }
    val api = defines.firstOrNull { it.startsWith("API_BASE_URL=") }?.substringAfter("=") ?: ""
    val uri = try { URI(api) } catch (_: Exception) { null }
    if (uri == null || uri.scheme != "https" || uri.host.isNullOrBlank() ||
        uri.host in listOf("localhost", "127.0.0.1", "10.0.2.2", "::1") ||
        uri.userInfo != null || uri.query != null || uri.fragment != null) {
        throw GradleException("Release requires an explicit HTTPS API_BASE_URL")
    }
}
if (releaseRequested && listOf("storeFile", "storePassword", "keyAlias", "keyPassword").any { signingProperties.getProperty(it).isNullOrBlank() }) {
    throw GradleException("Release signing is missing. Set SALON_SIGNING_PROPERTIES to a private properties file.")
}

android {
    namespace = "com.salon.salon_mobile"
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.salon.salon_mobile"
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
        if (signingPath != null) {
            create("release") {
                storeFile = file(signingProperties.getProperty("storeFile"))
                storePassword = signingProperties.getProperty("storePassword")
                keyAlias = signingProperties.getProperty("keyAlias")
                keyPassword = signingProperties.getProperty("keyPassword")
            }
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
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
