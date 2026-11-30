# Releasing the UseSense SDKs

Five SDKs ship together: Android (`ai.usesense:sdk`), iOS (`UseSenseSDK` +
`UseSenseMediaPipe`), web (`@usesense/web-sdk`), Flutter (`usesense_flutter`)
and React Native (`react-native-usesense`). Flutter and React Native are thin
wrappers over the native SDKs and must always pin the latest native versions.

## One batch, one update

Customers should update once per batch of work. Hold a release until every
change planned for that platform in the batch is merged, and release the
wrappers once, after the native SDKs they need are published.

## Order

1. **Native first.** Merge to `main`, check every version constant (Android:
   `gradle.properties` `sdkVersion` and `DeviceSignalCollector.SDK_VERSION`;
   iOS: both podspecs and `UseSense.version`), then push the tag `vX.Y.Z`.
   `release-android.yml` publishes to Maven Central; `release-ios.yml` builds
   the isolated MediaPipe bundle, creates the GitHub release and pushes both pods
   to CocoaPods trunk. Web: tag `vX.Y.Z` in `usesense-web-sdk` (npm).
2. **Wait for the registries.** Maven Central and the CocoaPods CDN version
   index lag the publish by minutes (the index file is cached for up to 10
   minutes). `python3 scripts/native_pins.py wait` in a wrapper waits for both.
3. **Wrappers.** Every hour, each wrapper's `bump-native-pins.yml` checks the
   registries. Once a newer native release is installable it opens (or
   refreshes) a `bot/native-pins` PR that moves every pin (Gradle, podspec,
   README, the React Native example `Podfile.lock`) to it, bumps the wrapper's
   patch version, adds a CHANGELOG line and starts CI on the branch. Merge it,
   then tag the wrapper (`release.yml`). To skip the wait, run the workflow by
   hand (Actions, Bump native SDK pins, Run workflow).

## Guards

- **`native-pins.yml`** (both wrappers): every PR, every push to `main` and
  daily, `scripts/native_pins.py check` fails if any native pin is behind the
  latest release. To ship a wrapper that intentionally lags, label the PR
  `native-pins-lag-ok`.
- Every place a wrapper names a native version is listed in `PINS` in
  `scripts/native_pins.py`. If you add another, add it there too, or the check
  reports it as missing.

## No stored tokens

The automation uses only each run's built-in `GITHUB_TOKEN` (scoped to that
repo, expires with the run). There is no personal or cross-repo token to leak.
A PR opened with `GITHUB_TOKEN` does not start `pull_request` workflows, so the
bump run starts `ci.yml` and `native-pins.yml` on its branch with
`workflow_dispatch`; their checks show on the PR.

Publishing stays in your hands: pushing a `v*` tag is what releases each SDK.
Protect `v*` tags and `main` in every SDK repo (Settings, Rules, Rulesets) so
only maintainers can tag or merge.

## Device test before publishing (required)

Nothing is published (no tag, no registry push) until the **release candidate itself** has passed on real phones. Unit tests and CI builds are not enough. They passed for every release that later failed on a phone:

- Android 4.16.0: under R8, no face mesh, and Play services read false. The cause was missing protobuf keep rules, and real people were rejected.
- Android 4.16.0 with AGP 9: a launch crash (ML Kit registrars).
- Flutter 2.11.0: every iOS start failed under UIScene.
- Web 4.16.1: double `complete` events, and a ring that never filled.

Customers pay for every update they have to ship (store review, user upgrades), and repeated updates lost us a customer. So each platform gets **one** release, tested first.

### How
1. Build the candidate **the way a customer does**:
   - a **release** build, with R8 / minify **on** for Android;
   - the native SDK from the candidate artifact (`publishToMavenLocal` with the release version, or the podspec and xcframework zip the release will publish), not a debug build of the repo;
   - wrappers pinned to the candidate native versions.
2. Run it on a **Galaxy A03** (Android) and an **iPhone** with a production sandbox key. Run every applicable step and **check each result on the server**: decision, face mesh tier, Play services / attestation, and the Flow run state in both KV and Postgres.

| Step | What to check |
|---|---|
| Liveness, full screen, client token | Face lines show. The ring fills. APPROVE or the expected review, and the face mesh tier is `pass`. |
| Liveness, embedded, client token | As above, inside the host screen. |
| Enrolment, embedded, API key | It is an `enrollment` session and an identity is created. |
| Enrolment, full screen | As above. |
| Run a Flow that ends in review (`flw_66502aee-...`, NIN `00000000001`) | Only the Flow's "Under review" screen shows, and the run is `awaiting_review` with one `review_pending`. |
| Web, Chrome on the A03 and Safari on the iPhone (web SDK only) | The ring fills, the order matches the apps, there is no magnified first frame, and `complete` fires once. |

3. Write the results (session and run ids) in the release PR. A failure means fix, rebuild the candidate, and test again. Never publish and patch later.

## Human at Address pins (the release that ships the address module)

The plugin's address bridge (`UseSenseAddress`, channel `com.usesense.flutter/address`)
is merged while the native SDKs with the address module are not released yet. The
pins stay on the released versions until then: never pin an unreleased native
version. The typed calls into the native module compile only when the pinned
version carries it (`src/addressOn` on Android, `USESENSE_ADDRESS` on iOS); before
that, every address call is a no-op (false, null, `opened: false`).

Planned versions (spec 8.14): **Android `ai.usesense:sdk` 4.18.0, iOS `UseSenseSDK`
4.16.0, Flutter `usesense_flutter` 2.13.0**. The real numbers follow the native
release: if the natives ship under other versions, use those everywhere below.

The two thresholds are set now to the next minor after the current pins
(Android `4.17.0` after `4.16.1`, iOS `4.15.0` after `4.14.1`), so no released
native version turns the module on by accident. They are placeholders: the real
numbers follow the native release, set them to the first version that carries the
module.

Raise every one of these in that release, in one PR:

| Where | Now | Raise to |
|---|---|---|
| `ios/usesense_flutter.podspec`, `s.dependency 'UseSenseSDK', '~> X.Y.Z'` | `~> 4.14.1` | `~> 4.16.0` |
| `ios/usesense_flutter.podspec`, `address_module_min_ios` (turns `USESENSE_ADDRESS` on) | `'4.15.0'` | the real first iOS version with the module |
| `android/build.gradle.kts`, `implementation("ai.usesense:sdk:X.Y.Z")` (exact pin) | `4.16.1` | `4.18.0` |
| `android/build.gradle.kts`, `addressModuleMinAndroid` (selects `src/addressOn`) | `"4.17.0"` | the real first Android version with the module |
| `pubspec.yaml` `version`, podspec `s.version`, `android/build.gradle.kts` `version` | `2.11.1` | `2.13.0` |
| `test/release_contract_test.dart` | checks the three package versions agree, the pins' shape, and that both address thresholds and both Android address source sets exist | no number to edit (it repeats none); run it after the bump |
| `README.md`, "Address checks (Human at Address)" note, and `CHANGELOG.md` | planned versions | the real versions |

`scripts/native_pins.py bump` (and the hourly `bump-native-pins.yml`) moves the two
pin lines once the natives are installable; the threshold constants are not in
`PINS`, so check them by hand. After the bump, confirm the address module is
compiled in:

- iOS: `pod ipc spec ios/usesense_flutter.podspec` shows
  `SWIFT_ACTIVE_COMPILATION_CONDITIONS` with `USESENSE_ADDRESS`.
- Android: `./gradlew :usesense_flutter:compileReleaseKotlin` in the example
  compiles `src/addressOn` (it only compiles against a native SDK that has
  `com.usesense.sdk.address`).

Before the native release you can build the plugin against a local candidate:
Android `-Pusesense.addressModule=true` with the candidate in `mavenLocal()`, iOS
`USESENSE_ADDRESS_MODULE=1 pod install` with the candidate pod.

Unchanged and not to be touched by this release: the iOS minimum (16.0, podspec
`s.platform` and the README) and CI. The release workflow registers the pub.dev
OIDC token only right before publishing, because a token attached to `pub get`
makes pub.dev answer 403 and `flutter pub get` reports "doesn't match any versions".

Device test (above) for this release adds: run a Flow with an observation step to
"You're all set" and check `FlowRunResult.awaitingObservation`, then
`UseSenseAddress.status()`, `open()` and `stop()` on both phones, with the native
launch call in place (Android `MainApplication`, iOS `AppDelegate`).
