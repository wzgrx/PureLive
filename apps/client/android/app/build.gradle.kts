import java.security.MessageDigest

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.mystyle.purelive.astra"
    compileSdk = 37
    compileSdkMinor = 2
    buildToolsVersion = "37.0.0"
    ndkVersion = "30.0.16248370"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Isolated development sandbox for Astra.
        applicationId = "com.mystyle.purelive.astra"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = 37
        // Keep the same build number for universal and architecture-specific
        // packages so upgrades can switch between them in either direction.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }


}

// Keep every normal build isolated, including unsigned local release builds.
// Only the release packaging job may opt into the existing installation ID.
// The Kotlin namespace and every debug/profile application ID stay unchanged.
val releaseIdentity = providers.gradleProperty("pureliveReleaseIdentity").orElse("astra").get()
require(releaseIdentity == "astra" || releaseIdentity == "upgrade") {
    "pureliveReleaseIdentity must be astra or upgrade"
}
// Flutter defaults to these three architectures. Its non-split filter
// includes all three even when only one engine was built. Keep plugin
// libraries, the media runtime and the actual Flutter target set together.
val flutterAbis = mapOf(
    "android-arm" to "armeabi-v7a",
    "android-arm64" to "arm64-v8a",
    "android-x64" to "x86_64",
)
val targetAbis = providers.gradleProperty("target-platform").orNull
    ?.split(',')?.map { flutterAbis.getValue(it.trim()) }?.toSet() ?: flutterAbis.values.toSet()
val allApks = providers.gradleProperty("pureliveAllApks").orNull == "true"
androidComponents {
    finalizeDsl { app ->
        if (allApks) {
            require(app.splits.abi.isEnable && targetAbis == flutterAbis.values.toSet()) {
                "pureliveAllApks requires --split-per-abi and all three Flutter targets"
            }
            app.splits.abi.isUniversalApk = true
            app.packaging.jniLibs.excludes.add("lib/x86/**")
        } else if (!app.splits.abi.isEnable) {
            // AGP rejects an NDK filter combined with ABI splits.
            app.defaultConfig.ndk.abiFilters.apply {
                clear()
                addAll(targetAbis)
            }
        }
    }
    onVariants(selector().withBuildType("release")) { variant ->
        if (releaseIdentity == "upgrade") {
            // The last Neon x86_64 package was 6000 + the old 4000 ABI offset.
            require(flutter.versionCode > 10000) { "Upgrade build must exceed all Neon APK version codes" }
            variant.applicationId.set("com.mystyle.purelive")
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

// The media_kit Flutter libraries plugin loads mpv during registration.
// Use the upstream per-ABI JNI jars directly so Media3 sessions, including
// cold launches on TVs, do not initialize a second player. Resolve through
// Gradle's cache and verify the published digest before the jar reaches AGP.
abstract class VerifiedStreamArchive : DefaultTask() {
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.NONE)
    abstract val artifact: ConfigurableFileCollection

    @get:Input
    abstract val expected: Property<String>

    @get:OutputFile
    abstract val archive: RegularFileProperty

    @TaskAction
    fun verify() {
        val source = artifact.singleFile
        val digest = MessageDigest.getInstance("SHA-256")
        source.inputStream().buffered().use { input ->
            val block = ByteArray(65536)
            while (true) {
                val n = input.read(block)
                if (n < 0) break
                digest.update(block, 0, n)
            }
        }
        val actual = digest.digest().joinToString("") { "%02x".format(it.toInt() and 255) }
        check(actual == expected.get()) { "Unexpected media-kit Android artifact " + source.name }
        source.copyTo(archive.get().asFile, overwrite = true)
    }
}

val streamGroup = "com.github.media-kit.libmpv-android-video-build"
repositories {
    exclusiveContent {
        forRepository {
            ivy {
                name = "mediaKitAndroidStreamRelease"
                url = uri("https://github.com/media-kit/libmpv-android-video-build/releases/download")
                patternLayout { artifact("v[revision]/default-[artifact].[ext]") }
                metadataSources { artifact() }
            }
        }
        filter { includeGroup(streamGroup) }
    }
}
val streamDigests = mapOf(
    "arm64-v8a" to "2a906875af68be8c98c4a83c236bc24053f46e0accf62b115993ef1d740e98cc",
    "armeabi-v7a" to "a9926cb4f8f42032769d411390b812f08a10a8048c67518e1e325803468da047",
    "x86_64" to "afe9aed06498a04b9b9655b0ad812dd29f864dcb6f735ab7df3900082bcb713d",
)
streamDigests.forEach { (abi, sha) ->
    if (abi in targetAbis) {
        val binary = configurations.detachedConfiguration(
            dependencies.create("$streamGroup:$abi:1.1.11@jar")
        ).apply { isTransitive = false }
        val output = layout.buildDirectory.file("stream-libs/default-$abi.jar")
        val verified = tasks.register<VerifiedStreamArchive>("verifyStream" + abi.replace("-", "_")) {
            artifact.from(binary)
            expected.set(sha)
            archive.set(output)
        }
        dependencies.add("implementation", files(verified.flatMap { it.archive }))
    }
}

dependencies {
    implementation("androidx.webkit:webkit:1.18.0")
    implementation("io.github.thibaultbee.srtdroid:srtdroid-core:1.10.1")
    // Compile against the WebRTC types already shipped by the pinned Flutter plugin.
    compileOnly("io.github.webrtc-sdk:android:150.7871.09")
    val media3 = "1.11.1"
    implementation("androidx.media3:media3-datasource-okhttp:$media3")
    implementation("androidx.media3:media3-transformer:$media3")
    implementation("androidx.media3:media3-exoplayer:$media3")
    implementation("androidx.media3:media3-exoplayer-hls:$media3")
    implementation("androidx.media3:media3-exoplayer-dash:$media3")
    implementation("androidx.media3:media3-exoplayer-rtsp:$media3")
}
