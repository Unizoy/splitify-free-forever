import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Push (phase 13, D-020): only when the owner has put the Firebase file in the git-ignored secrets/ folder.
// It is copied next to this script (also git-ignored) and the Google Services plugin turns it into resources,
// so Firebase.initializeApp() works without firebase_options.dart. Without it the app runs with push off.
val firebaseConfig = rootProject.file("../secrets/google-services.json")

// Side-by-side device builds (S-310): `-PsplitifyAppIdSuffix=.qa` (or the environment variable
// SPLITIFY_APP_ID_SUFFIX=.qa, which also reaches `flutter test/run` builds) installs the app as
// com.unizoy.splitify.qa next to an installed store build signed with another key, so a test run never has to
// uninstall that app and its data. Such builds have push off (google-services.json lists only the real id).
val appIdSuffix = ((findProperty("splitifyAppIdSuffix") as String?) ?: System.getenv("SPLITIFY_APP_ID_SUFFIX"))
    ?.trim()?.takeIf { it.isNotEmpty() }
if (appIdSuffix != null) logger.lifecycle("Splitify: side-by-side build, application id suffix $appIdSuffix")
if (firebaseConfig.exists() && appIdSuffix == null) {
    firebaseConfig.copyTo(file("google-services.json"), overwrite = true)
    apply(plugin = "com.google.gms.google-services")
    // Crash reports (W2-Y, S-436) ride on the same Firebase file. R8 mapping files are uploaded only when asked
    // (`-PsplitifyCrashlyticsUpload=true`, owner's release builds), so offline and contributor builds never need
    // the Firebase project; Dart stack traces work without them.
    apply(plugin = "com.google.firebase.crashlytics")
    val uploadMapping = (findProperty("splitifyCrashlyticsUpload") as String?)?.toBoolean() ?: false
    tasks.matching { it.name.startsWith("uploadCrashlyticsMappingFile") }.configureEach { enabled = uploadMapping }
}

// Release signing (phase 19, S-201): the first of secrets/release-key.properties and secrets/key.properties
// (both git-ignored) with storeFile, storePassword, keyAlias, keyPassword. storeFile may be absolute or relative to
// the properties file. Without either file, release builds are signed with the debug key so CI and contributors
// can still build them.
val releaseKeyFile = listOf("release-key.properties", "key.properties")
    .map { rootProject.file("../secrets/$it") }
    .firstOrNull { it.exists() }
val releaseKey = Properties().apply { releaseKeyFile?.inputStream()?.use { load(it) } }

// One-APK builds carry only the ABIs asked for (final QA, S-407): `--target-platform` filters Flutter's own
// libraries but not the plugins' (ML Kit text recognition + barcode ship armeabi-v7a, arm64-v8a, x86 and
// x86_64), so the universal phone APK (android-arm,android-arm64) also held ~7 MB of x86_64 libraries.
// `--split-per-abi` builds keep AGP's ABI splits instead (abiFilters and splits must not be combined), so
// the x86_64 split for the emulator stays. The Flutter Gradle plugin sets abiFilters to all its platforms when
// it is applied (`plugins {}`, before this block), so they are replaced here, not added to.
val flutterAbis = mapOf(
    "android-arm" to "armeabi-v7a",
    "android-arm64" to "arm64-v8a",
    "android-x64" to "x86_64",
    "android-x86" to "x86",
)
val splitPerAbi = (findProperty("split-per-abi") as String?)?.toBoolean() ?: false
val targetAbis = (findProperty("target-platform") as String?)
    ?.split(',')?.mapNotNull { flutterAbis[it.trim()] }?.takeIf { it.isNotEmpty() }

// Headless emulator under a Windows window-handle leak (round 5, S-481): any GPU context the app opens crashes the
// windowless emulator (exit 139), while Flutter's CPU renderer draws fine. SPLITIFY_SOFTWARE_RENDERING=1 makes
// debug and profile builds (device tests, captures) start with software rendering and Impeller off, through the
// engine's manifest flags. Release builds never read it (the engine ignores the flag in release anyway).
val softwareRendering = System.getenv("SPLITIFY_SOFTWARE_RENDERING") == "1"
if (softwareRendering) logger.lifecycle("Splitify: debug/profile builds use Flutter software rendering")

// Payment SMS suggestions (RECEIVE_SMS). Debug and profile builds always have them; release builds only with
// `-PsplitifySmsSuggestions=true` (or SPLITIFY_SMS_SUGGESTIONS=true). The standard release APK stays without any
// SMS permission: Play Protect's India fraud protection blocks sideloaded APKs that declare one (D-028), and a Play
// Store listing needs an approved SMS Permissions Declaration first.
val smsSuggestions = ((findProperty("splitifySmsSuggestions") as String?) ?: System.getenv("SPLITIFY_SMS_SUGGESTIONS"))
    ?.trim()?.toBooleanStrictOrNull() ?: false
if (smsSuggestions) logger.lifecycle("Splitify: release build WITH payment SMS suggestions (RECEIVE_SMS)")

android {
    namespace = "com.unizoy.splitify"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.unizoy.splitify" + (appIdSuffix ?: "")
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = 36
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Side-by-side test copies (.qa) also read payment SMS from ordinary phone numbers, so a synthetic SMS
        // from another phone can be used to try the feature; real builds accept bank sender IDs only.
        buildConfigField("boolean", "SMS_ANY_SENDER", (appIdSuffix != null).toString())
        if (!splitPerAbi && targetAbis != null) {
            ndk {
                abiFilters.clear()
                abiFilters.addAll(targetAbis)
            }
        }
    }

    signingConfigs {
        if (releaseKeyFile != null) {
            create("release") {
                storeFile = releaseKeyFile.parentFile.resolve(releaseKey.getProperty("storeFile"))
                storePassword = releaseKey.getProperty("storePassword")
                keyAlias = releaseKey.getProperty("keyAlias")
                keyPassword = releaseKey.getProperty("keyPassword")
            }
        }
    }

    // Compress the native libraries inside the APK (S-201): the APKs are downloaded from GitHub Releases, so
    // download size matters more than the small install-time cost of extracting them.
    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }

    if (softwareRendering) {
        listOf("debug", "profile").forEach { name ->
            sourceSets.findByName(name)?.manifest?.srcFile("src/softwareRendering/AndroidManifest.xml")
        }
    }
    if (!smsSuggestions) {
        sourceSets.getByName("release").manifest.srcFile("src/noSms/AndroidManifest.xml")
    }

    buildFeatures {
        buildConfig = true
    }

    testOptions {
        // Kotlin unit tests (src/test): the SMS parser and duplicate check are plain Kotlin.
        unitTests.isReturnDefaultValues = true
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (releaseKeyFile != null) "release" else "debug")
            // R8 shrinking + resource shrinking; keep rules in proguard-rules.pro.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    testImplementation("junit:junit:4.13.2")
}
