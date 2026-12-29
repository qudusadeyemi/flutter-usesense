plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
}

group = "com.usesense.flutter"
version = "2.11.1"

android {
    namespace = "com.usesense.flutter"
    compileSdk = 35

    defaultConfig {
        // 28, matching the native ai.usesense:sdk requirement (minSdk 28 since
        // SDK v4.1). Declaring a lower value here is dishonest — the release
        // manifest merge fails against the SDK's own minSdk. Consuming apps must
        // therefore also set minSdkVersion 28.
        minSdk = 28
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

// Kotlin JVM target lives in the top-level `kotlin {}` block, NOT inside
// `android { kotlinOptions { ... } }`. Newer Kotlin Gradle plugins (shipped
// with recent stable Flutter) mark `kotlinOptions`/`jvmTarget` as
// deprecation-level ERROR, and having `kotlinOptions` inside `android {}` also
// forces the `android` accessor to resolve to the deprecated LibraryExtension
// type — both become hard script-compilation errors. The compilerOptions DSL
// is the forward-compatible form.
kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // UseSense Android SDK — published to Maven Central at
    // central.sonatype.com/artifact/ai.usesense/sdk. 4.6.5 is the floor:
    // earlier builds could hang forever on "Finalizing Enrollment" because
    // the Play Integrity token request had no timeout and the signal upload
    // joined it unbounded, wedging the verification before a single request
    // was sent. Anything below this strands subjects on Android.
    // 4.6.6 is the floor: below it an upload that arrived incomplete was
    // reported as `provider`, so the runner told a subject holding a perfectly
    // good document that verification was "temporarily unavailable" and
    // offered a retry that re-sent identical bytes.
    // 4.6.7 is the floor: from it the runner reports whether the subject
    // scanned the document or chose a file, so failure guidance can name an
    // action they can actually take. Below it the server guesses from config.
    // 4.7.0 is the floor: below it frames_manifest reported a hardcoded
    // 640x480 regardless of what was captured. That is right for the legacy
    // path but wrong for v4, which captures 1280x720, and the server now
    // scales its screen-replay sharpness thresholds off that value, so
    // under-reporting made spoof detection more permissive on the better
    // capture path. 4.7.0 reports the real encoded size, caps frames at 960,
    // gzips the metadata, raises the 30s upload write timeout to 300s, and
    // emits real upload progress.
    // 4.8.0 is the floor: below it the Android SDK never ran its face mesh
    // pipeline, so no session uploaded a verification_package and the server
    // could not verify mesh integrity (it now excludes mesh for older Android
    // SDKs and applies the org's mesh policy from 4.8.0).
    // 4.9.0 is the floor: it adds server step-up round 2 (a second challenge
    // in the same session when a Step-up rule matches) and the camera-free
    // Device Trust step. Below it a step-up falls back to manual review and a
    // Device Trust step is settled from the network alone.
    // 4.9.1: capture screens take the org brand colour; a nonce-less
    // Device Trust step is re-read once, then fails cleanly.
    // 4.11.0: capture and result screens match iOS; code-wins branding
    // precedence; release builds (R8) no longer crash at the face step.
    // 4.13.1 is the floor: the guided capture redesign, the extra check, the
    // EVIDENCE-v1 upload, the covered-face model (about +15 MB) and BRAND-v1
    // (every capture screen follows BrandingConfig.appearance / copy). Below
    // it the appearance / copy this plugin forwards in session mode are
    // dropped.
    // 4.14.0 is the floor: step_events v2 (the first move of each challenge
    // step, for server replay detection), a closed-loop extra check that also
    // judges pitch, and branding fixes.
    // 4.15.0 is the floor: the headless silent device check for Your KYC
    // (UseSense.deviceCheck), bridged as UseSenseDeviceCheck.
    // 4.16.0 is the floor: SessionType.LIVENESS (liveness-only sessions),
    // UseSense.startVerificationWithToken (client token, no API key on the
    // device), the working embedded UseSenseFragment behind UseSenseView, and
    // callbacks on the remote enrolment / verification flows.
    // 4.16.1: R8 keep rules (face mesh, Play services, AGP 9 launch crash) and
    // one Flow end screen. Flutter release builds are minified by default.
    implementation("ai.usesense:sdk:4.16.1")

    // NOTE: do NOT declare io.flutter:flutter_embedding_* here. The Flutter
    // Gradle plugin injects it into every plugin subproject at build time
    // (PluginHandler.addApiDependencies -> "io.flutter:flutter_embedding_
    // $buildMode:1.0.0-$engineVersion"), pinned to the *consuming app's*
    // engine version and the matching build variant (debug/profile/release).
    // Hardcoding a coordinate here pins a fixed engine hash + the debug
    // variant, which breaks any integrator whose Flutter SDK differs from ours
    // ("inconsistent module metadata found ... bad version") and leaks the
    // debug embedding into release builds. The embedding API classes are on
    // the compile classpath via that injection.
}

// ---------------------------------------------------------------------------
// Human at Address (HaA SDK-40, SDK-41)
// ---------------------------------------------------------------------------

// The first ai.usesense:sdk release with the address module
// (com.usesense.sdk.address). Set to the next minor after the current pin
// (4.16.1), so no released version turns it on; the real number follows the
// native release (RELEASING.md, "Human at Address pins").
val addressModuleMinAndroid = "4.17.0"

fun versionParts(v: String): List<Int> = v.split('.').map { it.takeWhile(Char::isDigit).toIntOrNull() ?: 0 }

fun atLeast(v: String, min: String): Boolean {
    val a = versionParts(v)
    val b = versionParts(min)
    for (i in 0 until maxOf(a.size, b.size)) {
        val x = a.getOrElse(i) { 0 }
        val y = b.getOrElse(i) { 0 }
        if (x != y) return x > y
    }
    return true
}

// The pinned native version, read from the dependency above (one place to
// change: scripts/native_pins.py bumps that line).
val nativeAndroidPin: String =
    configurations.getByName("implementation").dependencies
        .firstOrNull { it.group == "ai.usesense" && it.name == "sdk" }?.version ?: "0.0.0"

// `-Pusesense.addressModule=true` (or false) overrides the pin, for example to
// build against a local candidate (publishToMavenLocal) before the release.
// Human at Address is optional: ai.usesense:sdk-address merges location
// permissions (background location included) into the app, which Play review
// requires an app to justify. So it is added only when the app's Dart code
// uses UseSenseAddress (or with the property above), as on iOS.
val appUsesAddress: Boolean =
    File(rootProject.projectDir.parentFile, "lib").walkTopDown().any { f ->
        f.isFile && f.extension == "dart" && f.readText().contains("UseSenseAddress")
    }
val addressModule: Boolean =
    (findProperty("usesense.addressModule") as String?)?.toBooleanStrictOrNull()
        ?: (atLeast(nativeAndroidPin, addressModuleMinAndroid) && appUsesAddress)

// The address module, released with the SDK at the same version.
if (addressModule) {
    dependencies { add("implementation", "ai.usesense:sdk-address:$nativeAndroidPin") }
}

// The current DSL type, not the deprecated `android.sourceSets` accessor: on
// newer Android Gradle plugins that accessor casts to a removed API type and
// the build fails before compiling anything.
extensions.configure<com.android.build.api.dsl.LibraryExtension>("android") {
    sourceSets.getByName("main").java.srcDir(if (addressModule) "src/addressOn/kotlin" else "src/addressOff/kotlin")
}

// SDK-41: UseSenseAddress.configure must run in the host's
// Application.onCreate. This check warns (never fails the build) when the
// app's Dart code uses UseSenseAddress but no native launch call is found.
// Skip it with `-Pusesense.skipAddressSetupCheck=true`.
val hostAndroidDir: File = rootProject.projectDir
val hostFlutterDir: File = hostAndroidDir.parentFile
val skipAddressSetupCheck = (findProperty("usesense.skipAddressSetupCheck") as String?) == "true"
val addressSetupCheck =
    tasks.register("checkUseSenseAddressSetup") {
        group = "verification"
        description = "Warns when UseSenseAddress is used from Dart without the native launch call (HaA SDK-41)."
        val libDir = File(hostFlutterDir, "lib")
        val appSrc = File(hostAndroidDir, "app/src/main")
        val moduleAvailable = addressModule
        val pin = nativeAndroidPin
        val skip = skipAddressSetupCheck
        onlyIf { !skip && libDir.isDirectory && appSrc.isDirectory }
        doLast {
            val usesAddress =
                libDir.walkTopDown().any { f ->
                    f.isFile && f.extension == "dart" && f.readText().contains("UseSenseAddress")
                }
            if (!usesAddress) return@doLast
            val sources =
                appSrc.walkTopDown()
                    .filter { it.isFile && (it.extension == "kt" || it.extension == "java") }
                    .toList()
            val configureCall = Regex("""UseSense(Flutter)?Address\s*\.\s*configure\s*\(""")
            val callers = sources.filter { configureCall.containsMatchIn(it.readText()) }
            val manifest = File(appSrc, "AndroidManifest.xml")
            // flutter create's android:name="${applicationName}" is the plain
            // android.app.Application filled in by Flutter's Gradle plugin:
            // no Application class of the app's own.
            val appName =
                if (manifest.isFile) {
                    Regex("""<application\b[^>]*?android:name\s*=\s*"([^"]*)"""")
                        .find(manifest.readText())?.groupValues?.get(1)
                } else {
                    null
                }
            val appClassDeclared = !appName.isNullOrBlank() && appName != "${'$'}{applicationName}"
            // Application, or the FlutterApplication / MultiDexApplication
            // subclasses hosts often extend.
            val appBase = """(android\.app\.|io\.flutter\.app\.|androidx\.multidex\.)?(Flutter|MultiDex)?Application"""
            val inApplication =
                callers.any { f ->
                    val text = f.readText()
                    Regex(""":\s*$appBase\s*\(""").containsMatchIn(text) ||
                        Regex("""extends\s+$appBase\b""").containsMatchIn(text)
                }
            val hint =
                "Add to your Application class (android/app/src/main/.../MainApplication.kt):\n" +
                    "    override fun onCreate() { super.onCreate(); UseSenseFlutterAddress.configure(this) }\n" +
                    "and name it in AndroidManifest.xml: <application android:name=\".MainApplication\" ...>.\n" +
                    "See the usesense_flutter README, \"Address checks (Human at Address)\"."
            when {
                callers.isEmpty() ->
                    logger.warn(
                        "w: usesense_flutter: your Dart code uses UseSenseAddress, but no " +
                            "UseSenseFlutterAddress.configure(...) call was found in android/app/src/main. " +
                            "Without it, background address observation does not resume after a restart " +
                            "or a reboot.\n$hint",
                    )
                !inApplication || !appClassDeclared ->
                    logger.warn(
                        "w: usesense_flutter: UseSenseFlutterAddress.configure(...) was found, but not in an " +
                            "Application.onCreate named in AndroidManifest.xml. It must run at process start, " +
                            "not in an activity.\n$hint",
                    )
            }
            if (!moduleAvailable) {
                logger.warn(
                    "w: usesense_flutter: the native UseSense SDK in this build ($pin) has no " +
                        "address module; UseSenseAddress calls report `unavailable`.",
                )
            }
        }
    }
tasks.matching { it.name == "preBuild" }.configureEach { dependsOn(addressSetupCheck) }
