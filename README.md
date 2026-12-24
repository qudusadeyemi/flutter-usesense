# usesense_flutter

Flutter plugin for [Sense](https://usesense.ai) human presence verification. Wraps native iOS and Android SDKs via [Pigeon](https://pub.dev/packages/pigeon) type-safe platform channels.

Sense verifies human presence through three pillars:

- **DeepSense** -- Device and channel integrity (attestation, runtime integrity, capture pipeline analysis)
- **LiveSense** -- Multimodal liveness detection (facial dynamics, visual integrity, presentation attack detection, audio authenticity)
- **MatchSense** -- Face matching and deduplication (1:N face search, 1:1 verification, cross-identity risk scoring)

**SenSei** is the adaptive AI orchestration layer that coordinates these pillars and returns a decision.

---

## Requirements

| Requirement | Minimum Version |
|-------------|----------------|
| Flutter | 3.22+ |
| Dart | 3.4+ |
| iOS | 16.0+ |
| Xcode | 15.0+ |
| Android | API 28+ (Android 9.0; native SDK requires API 28) |
| Hardware | Front-facing camera |

---

## Installation

Add `usesense_flutter` to your `pubspec.yaml`:

```yaml
dependencies:
  usesense_flutter: ^2.11.1
```

Then run:

```bash
flutter pub get
```

### iOS Setup

The iOS SDK is distributed via CocoaPods. The plugin's podspec declares the dependency automatically. Ensure your `ios/Podfile` targets iOS 16.0+ (the default Flutter `use_frameworks!` is fine):

```ruby
source 'https://cdn.cocoapods.org/'

platform :ios, '16.0'
```

> **On-device face mesh:** face capture only records frames when face mesh detects
> a face, so MediaPipe must be linked or the liveness step fails with **"No frames
> captured."** As of UseSenseSDK 4.4.0 (pinned by this plugin) MediaPipe is
> vendored and pulled in automatically: you do **not** add `MediaPipeTasksVision`,
> a `pre_install` Info.plist patch hook, or any linkage change. UseSenseSDK 4.4 is
> a `static_framework`, so it works under the default `use_frameworks!`.

Add camera and microphone usage descriptions to `ios/Runner/Info.plist`:

```xml
<key>NSCameraUsageDescription</key>
<string>Sense requires camera access for identity verification.</string>
<key>NSMicrophoneUsageDescription</key>
<string>Sense requires microphone access for audio-based liveness challenges.</string>
```

Then install pods:

```bash
cd ios && pod install
```

### Android Setup

The native Android SDK is published to Maven Central at `ai.usesense:sdk`.
`mavenCentral()` is already in every Android project's
`android/build.gradle.kts` by default, so no custom repository
declaration is required. The Flutter plugin pulls the native dep
transitively when you run `flutter pub get`.

> **Minimum SDK, required.** The native `ai.usesense:sdk` requires
> `minSdk 28` (Android 9.0). Set it in your app's `android/app/build.gradle`
> (or `build.gradle.kts`); a lower value fails the Android **release** build at
> manifest merge with `uses-sdk:minSdkVersion … cannot be smaller than version 28
> declared in library [ai.usesense:sdk]`:
>
> ```groovy
> android {
>     defaultConfig {
>         minSdkVersion 28
>     }
> }
> ```

If for some reason `mavenCentral()` has been removed from your
`android/build.gradle.kts`, add it back:

```kotlin
allprojects {
    repositories {
        google()
        mavenCentral()
    }
}
```

**Embedded capture (`UseSenseView`) only:** the view hosts the native
`UseSenseFragment`, so your `MainActivity` must be a `FragmentActivity`:

```kotlin
import io.flutter.embedding.android.FlutterFragmentActivity

class MainActivity : FlutterFragmentActivity()
```

The full-screen methods work with either `FlutterActivity` or
`FlutterFragmentActivity`.

Add the required permissions to `android/app/src/main/AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.CAMERA" />
<uses-permission android:name="android.permission.RECORD_AUDIO" />
<uses-permission android:name="android.permission.INTERNET" />
```

---

## Quick Start

```dart
import 'package:usesense_flutter/usesense_flutter.dart';

final useSense = UseSenseFlutter();

// 1. Initialize once at app startup
await useSense.initialize(
  UseSenseConfig(apiKey: 'pk_live_your_api_key'),
);

// 2. Subscribe to events before starting a session
useSense.onEvent.listen((event) {
  print('${event.type}: ${event.data}');
});

// 3. Run an enrollment session
try {
  final result = await useSense.startVerification(
    VerificationRequest(sessionType: SessionType.enrollment),
  );

  if (result.isApproved) {
    print('Verified. Identity: ${result.identityId}');
  }
} on UseSenseError catch (e) {
  print('Error ${e.code}: ${e.message}');
}

// 4. Clean up when done
useSense.dispose();
```

---

## Run a Flow

Flows are the main integration path: you build the steps (consent, forms, documents, face capture, registry checks, review) in the dashboard, and the native runner shows them. No API key ships in the app, and `initialize` is not needed.

**1. Your server starts the run** with its secret key and returns `flowRun.id` and `sdkToken` to the app:

```bash
curl -X POST https://api.usesense.ai/v1/flow-runs \
  -H "x-api-key: sk_..." -H "Content-Type: application/json" \
  -d '{"flowId":"YOUR_FLOW_ID","subject":{"externalRef":"user_123"},"mint_sdk_token":true}'
# 201 { "flowRun": { "id": "...", "state": "pending", ... }, "stepRuns": [], "sdkToken": "...", "expiresAt": "..." }
```

The token is bound to that run and expires after 30 minutes (`sdk_token_ttl_seconds`, 60 s to 24 h).

**2. The app runs it:**

```dart
import 'package:usesense_flutter/usesense_flutter.dart';

try {
  final FlowRunResult result = await UseSenseFlows.instance.runFlow(
    flowRunId: flowRunId,
    sdkToken: sdkToken,
  );
  // result.flowRunId, result.state, result.outcome (approve, reject, manualReview or null)
  if (result.state == FlowRunState.awaitingReview) {
    showUnderReview();
  } else {
    showDone();
  }
} on FlowError catch (e) {
  print('Flow error ${e.code.name}: ${e.message}');
}
```

`runFlow` presents the native full-screen runner (iOS `UseSenseFlows.run`, Android `UseSenseFlows.run`) and completes once. Optional parameters: `apiBaseUrl`, `appearance` and `copy` (see [White-labeling](#white-labeling-appearance--copy)).

**3. The result.** `FlowRunResult.state` is one of:

| `state` | Meaning |
|---------|---------|
| `completed` | The run finished; `outcome` holds the Flow's outcome. |
| `pending` | Only with `awaitingObservation` true: the address observation is set up and runs over the next nights. See [Address checks](#address-checks-human-at-address). |
| `awaitingReview` | Held for a human reviewer. The person sees the "Under review" screen. The final decision arrives later by webhook (`flow_run.completed`). |
| `cancelled` | The person left the run. |
| `errored` | A step failed and the Flow ended in error. |
| `abandoned` | The run timed out without the person finishing. |

The client result is for your UI only. Decide on your server, from the `flow_run.completed` webhook or `GET /v1/flow-runs/:id` with your API key.

**4. Errors.** `runFlow` throws a `FlowError` with a `code` (`FlowErrorCode`) and `message`:

| `code` | What to do |
|--------|------------|
| `tokenExpired`, `tokenInvalid` | Start a new run on your server and call `runFlow` again. |
| `networkUnavailable` | Let the person retry when they are back online. |
| `permissionDenied` | Camera access was refused; explain how to allow it. |
| `providerUnavailable` | A verification provider is down; retry later. |
| `unsupportedAction` | The Flow uses a step this SDK version cannot show; upgrade the plugin. |
| `cancelled`, `invalidInput`, `unknown` | `invalidInput` is shown inline by the runner; treat the rest as a failed attempt. Capture, upload and run timeouts from the native runner arrive as `unknown`. |

---

## Keep the API key off the device (client tokens)

Instead of shipping an API key in the app, your server creates the session
and gives the app a single-use client token:

1. Your server calls `POST /v1/sessions/create-token` with its secret key and
   the session details (`session_type`, `identity_id` for authentication,
   `external_user_id`, `metadata`, a reference image for photo match, ...).
   It returns `{ "client_token": "...", "expires_at": "..." }`.
2. The app passes the token to the SDK, which exchanges it
   (`POST /v1/sessions/exchange-token`) and runs the normal capture.

```dart
final clientToken = await myBackend.createUseSenseToken(); // your API

try {
  final result = await useSense.startVerificationWithToken(
    clientToken: clientToken,
    sessionType: SessionType.enrollment, // the type your server used
  );
  print(result.decision);
} on UseSenseError catch (e) {
  if (e.code == UseSenseError.invalidClientToken) {
    // e.serverCode: token_not_found, token_expired, token_already_used or
    // invalid_token. Tokens are single use: get a new one to try again.
  }
}
```

`initialize()` is optional for token sessions. When you call it, its
environment, base URL, branding and capture options apply; a token-only app
can pass `apiKey: ''` to set those without a key. The result, events and the
other errors are the same as `startVerification`.

---

## Embed the capture in your own screen (`UseSenseView`)

`UseSenseView` runs the verification inside your layout instead of a
full-screen modal. It uses the same screens, `BrandingConfig` (appearance and
copy, your code over the dashboard) and capture options from `initialize()`.

```dart
Scaffold(
  appBar: AppBar(title: const Text('Verify it is you')),
  body: UseSenseView(
    request: const VerificationRequest(sessionType: SessionType.enrollment),
    onResult: (result) => Navigator.of(context).pop(result),
    onError: (error) => showError(error), // same UseSenseError as startVerification
    onCancelled: () => Navigator.of(context).pop(),
  ),
)

// Or from a client token, with no API key on the device:
UseSenseView.withToken(
  clientToken: clientToken,
  sessionType: SessionType.authentication,
  onResult: ...,
)
```

- The verification starts when the widget is first built. Exactly one of
  `onResult`, `onError` or `onCancelled` fires; remove the widget (pop the
  route) in it.
- Disposing the widget mid-capture stops the camera and the session; no
  callback fires.
- Give it the space the camera should fill; full screen under your app bar
  works best.
- Camera and microphone permissions are requested by the capture, as in the
  full-screen flow.
- **Android:** `MainActivity` must extend `FlutterFragmentActivity` (see
  [Android Setup](#android-setup)); otherwise `onError` reports
  `unsupported_activity`. The view uses hybrid composition. The system back
  gesture goes to the capture while it runs: mid-capture it asks before
  leaving, otherwise it ends as cancelled.
- **iOS:** the capture has its own close button (`onCancelled`). A route pop
  is not intercepted; it disposes the view.

---

## White-labeling (Appearance & Copy)

Every capture screen, and the Flows runner, is customizable through two optional
inputs: `appearance` (`FlowAppearance`) and `copy` (`FlowCopy`). Pass them in session
mode on `BrandingConfig`, or per Flow run on `UseSenseFlows.instance.runFlow`. Per field, code
beats the dashboard (Flow, then org), which beats the built-in default. Every field is
optional; anything you omit keeps the dashboard value, then the Sense default.

You can also set this no-code in the dashboard (saved on your org or Flow, delivered to
every SDK and the hosted pages, no redeploy).

Customizable surfaces: colors (plus dark-mode overrides) and `mode`, typography, shape
and button style, logo, background, icons/illustrations, the loader, the camera accents
(`AppearanceCapture`: `ring`, `challenge`, `warning`; the camera itself stays dark), and
every subject-facing string, including the capture screens (`FlowCopy.capture`).

Session mode:

```dart
await useSense.initialize(
  UseSenseConfig(
    apiKey: 'pk_live_your_api_key',
    branding: BrandingConfig(
      appearance: FlowAppearance(
        mode: 'light',
        colors: AppearanceColors(primary: '#1F7A4D'),
        shape: AppearanceShape(buttonRadius: 10),
        capture: AppearanceCapture(ring: '#1F7A4D'),
      ),
      copy: FlowCopy(
        capture: {
          'primer': {'selfieTitle': 'A quick selfie for {app}'},
          'extraCheck': {'headTurnNext': 'Now to the {side}'},
        },
      ),
    ),
  ),
);
```

`FlowCopy.capture` takes nested groups of camelCase keys (`primer`, `guidance`,
`extraCheck`, `upload`, `result`, `errors`, `leave`). A missing or blank key keeps the
shipped English.

`FlowCopy.upload` (`UploadCopy`, wire path `copy.upload`) holds the words shown while
photos and files send: the thumbnail tray, the inline upload card and the face scan
upload sheet. Every key is optional; native SDKs before the upload update ignore it.

| Key | Default |
|---|---|
| `preparing` | Getting your photo ready |
| `sending` | Sending your {item} |
| `sendingSize` | {sent} of {total} |
| `checking` | Checking it can be read |
| `checkingPhoto` | Checking your photo |
| `checkingHint` | Usually under 10 seconds |
| `checkingHintLong` | This can take up to 20 seconds |
| `added` | Photo {n} added |
| `documentAdded` | Document received |
| `slow` | This is taking longer than usual |
| `verySlow` | Still sending. Keep waiting, or try again on a better connection. |
| `keepWaiting` | Keep waiting |
| `offline` | You're offline. Your photos are saved and will send when you're back online. |
| `failed` | Couldn't send this {item}. Your {item} is saved. |
| `retry` | Try again |
| `retake` | Retake photo {n} |
| `cancel` | Cancel |
| `waiting` | Finishing your uploads |
| `summary` | {added} added · {sending} sending · {waiting} waiting |
| `itemPhoto` | photo |
| `itemDocument` | document |
| `itemScan` | scan |

```dart
copy: FlowCopy(
  upload: UploadCopy(
    waiting: 'Almost there',
    sendingSize: '{sent} / {total}',
  ),
),
```

Flows:

```dart
await UseSenseFlows.instance.runFlow(
  flowRunId: flowRunId,
  sdkToken: sdkToken,
  appearance: FlowAppearance(
    colors: AppearanceColors(primary: '#E4002B'),
    shape: AppearanceShape(buttonStyle: 'outline'),
  ),
  copy: FlowCopy(
    result: ResultCopy(successTitle: "You're verified"),
  ),
);
```

Full reference: [`docs/WHITE_LABEL.md` in the web SDK](https://github.com/qudusadeyemi/usesense-web-sdk/blob/main/docs/WHITE_LABEL.md).

---

## Silent device check (Your KYC)

Keep your own KYC provider's SDK and run `UseSenseDeviceCheck` next to it. No UI, no
camera and no permission prompt: Sense scores the device and links the result to your
provider's result when it reaches your Your KYC connection.

1. **Your server** creates a check with your API key (never ship the key in the app):

   ```bash
   curl -X POST https://api.usesense.ai/v1/device-checks \
     -H "x-api-key: sk_your_key" -H "content-type: application/json" \
     -d '{ "user_ref": "cust_88211", "platform": "android" }'   # or "ios"
   # 201 { "deviceCheckId": "dc_...", "token": "dct_...", "nonce": "dn_...", "expiresAt": "..." }
   ```

2. **The app** runs the check around your provider, passing `deviceCheckId` into the
   provider's metadata (map it to **Device check id** on the connection), or use the same
   `user_ref` for both:

   ```dart
   final check = UseSenseDeviceCheck(
     deviceCheckId: created.deviceCheckId,
     token: created.token,
     nonce: created.nonce,
   );

   final started = await check.start(); // before your provider's SDK opens
   if (!started.ok) debugPrint('device check: ${started.error!.code}');

   await provider.start(metadata: {'device_check_id': created.deviceCheckId});

   await check.finish(); // after it closes
   await check.dispose();
   ```

`start()` and `finish()` never throw. They resolve to a `DeviceCheckResult` (`ok`, or an
`error` with a `DeviceCheckErrorCode`, `message` and `retryable`). The codes are the same on
iOS and Android: `invalidToken` and `tokenExpired` (create a new check; a token lasts 15
minutes), `nonceMismatch`, `invalidInput`, `outOfOrder` (start once, then finish once),
`notFound`, `unavailable`, `networkError`, `timeout` (retried once by the SDK already),
`invalidConfig`, `cancelled`. The app is never told the score; read it on your server with
`GET /v1/device-checks/:id`. Needs native SDKs iOS 4.13.1 and Android 4.15.0 or later (this
plugin pins newer ones).

## Address checks (Human at Address)

> **Needs the native SDKs with the address module** (Android `ai.usesense:sdk`
> 4.18.0 and iOS `UseSenseSDK` 4.16.0 are planned; the exact versions follow the
> native release). With an older native SDK, which this plugin version still
> pins, every `UseSenseAddress` call is a no-op and never throws:
> `isAvailable()` and `isActive()` are false, `status()` is null, `open()` gives
> `opened: false`, `setLinkScheme()`, `handleLink()` and `handleNotification()`
> are false, and `stop()` and `clear()` do nothing. The native launch lines below
> compile either way.

A Flow with an address observation step confirms that a person lives (or trades)
at the address they gave: over a few nights the phone notes, now and then and in
the background, whether it is at the address, or the person checks in. When the
setup is done, `runFlow` hands back a pending run:

```dart
final result = await UseSenseFlows.instance.runFlow(flowRunId: id, sdkToken: token);
if (result.awaitingObservation) {
  // state == FlowRunState.pending, pendingReason == 'awaiting_observation'.
  // The decision arrives later by webhook; decide what the person can do meanwhile.
}
```

### 1. The launch call (required, native code)

The module must start in native code when the process starts, before any
Flutter code runs: iOS relaunches the app in the background for location events
and background tasks, and Android restarts it after a reboot. Dart cannot do
this, so there is no `configure` in the Dart API.

**Android:** call it in your `Application.onCreate`. Create
`android/app/src/main/kotlin/<your package>/MainApplication.kt`:

```kotlin
package com.example.app

import android.app.Application
import com.usesense.flutter.UseSenseFlutterAddress

class MainApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        UseSenseFlutterAddress.configure(this)            // or configure(this, "acmebank") for reminder links
    }
}
```

and name it in `android/app/src/main/AndroidManifest.xml`:

```xml
<application android:name=".MainApplication" ...>
```

`UseSenseFlutterAddress` forwards to the native
`com.usesense.sdk.address.UseSenseAddress.configure`. (The plugin keeps the native
SDK off your app's compile classpath, so your app calls the plugin's class.)

**iOS:** call it in `application(_:didFinishLaunchingWithOptions:)`, on the main
thread, before returning. In `ios/Runner/AppDelegate.swift`:

```swift
import Flutter
import UIKit
import usesense_flutter

@main
@objc class AppDelegate: FlutterAppDelegate {   // keep the rest of your AppDelegate as it is
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UseSenseFlutterAddress.configure(launchOptions: launchOptions,
                                     deepLinkScheme: "acmebank",      // your scheme for address prompts
                                     accessWiFiInformation: false)    // true only with the entitlement
    // Lets the plugin open the progress screen when one of the module's notifications is tapped.
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
```

`UseSenseFlutterAddress.configure` forwards to the native
`UseSenseAddress.configure(launchOptions:deepLinkScheme:apiBaseURL:accessWiFiInformation:)`;
calling that directly after `import UseSenseSDK` works too.

**Build-time check.** When your Dart code uses `UseSenseAddress` and the launch
call is missing, the build warns (it never fails):

- Android: the plugin's `checkUseSenseAddressSetup` task (run before
  `preBuild`) scans `android/app/src/main` for `UseSenseFlutterAddress.configure(`
  (or `UseSenseAddress.configure(`) in an `Application` subclass named in
  `AndroidManifest.xml`. Skip it with `-Pusesense.skipAddressSetupCheck=true`.
- iOS: the pod's "UseSense address setup check" script phase scans `ios/Runner`
  for `UseSenseFlutterAddress.configure(launchOptions:` (or
  `UseSenseAddress.configure(launchOptions:`) and prints an Xcode warning. Skip
  it with the build setting or environment variable
  `USESENSE_SKIP_ADDRESS_SETUP_CHECK=1`.

### 2. Platform setup

Follow the native integration kits for the permissions, store declarations and
review material:

- **iOS:** `NSLocationWhenInUseUsageDescription`,
  `NSLocationAlwaysAndWhenInUseUsageDescription` (and optionally
  `NSMotionUsageDescription`) in `Info.plist`; `BGTaskSchedulerPermittedIdentifiers`
  with `ai.usesense.address.refresh` and `ai.usesense.address.upload`;
  `UIBackgroundModes` `fetch` and `processing` (never `location`). For reminder
  links, register your scheme as a URL type.
- **Android:** the SDK merges the background permissions into your manifest. Your
  app declares `ACCESS_FINE_LOCATION` and `ACCESS_COARSE_LOCATION`, and for
  reminder links an intent filter for your scheme on your activity. Apps that do
  not use observation can remove the background permissions with
  `tools:node="remove"`.

Until the store approves the build with these, mark the app id as not yet
`background_ready` in Sense (Developers, SDK and attestation); Sense then offers
check-ins only.

### 3. The Dart API

```dart
final address = UseSenseAddress.instance;

final status = await address.status();          // no network call; null when no check runs
// status.windowId, route ('passive' or 'check_in'), collecting, health
// ('working', 'degraded', 'not_working'); Android adds unitsConfirmed,
// unitsNeeded, nextAction, endsAt, queuedBursts; iOS adds claimId, expiresAt,
// notWorkingReason.

final closed = await address.open();            // progress screen, check-in, door capture,
                                                // "What's collected and how to stop"
// closed.opened is false when no check runs; closed.status is the status at close.

await address.stop();                           // stops the check on the phone and the server
await address.clear();                          // sign-out: forgets everything on the phone

// Reminder links (<your scheme>://prompt?...), for example from app_links:
await address.setLinkScheme('acmebank');        // if not given to the native configure
await address.handleLink(uri.toString());       // true for this app's link: the progress screen opens

// A tap on one of the module's notifications that opened the app:
await address.handleNotification();             // opens the progress screen; false otherwise
```

| Call | Android | iOS |
|------|---------|-----|
| `status()` | `UseSenseAddress.status(context)` | `UseSenseAddress.status()` |
| `isActive()` | `UseSenseAddress.isActive(context)` | `status() != nil` |
| `open()` | `UseSenseAddress.open(activity) { status -> }` | `UseSenseAddress.open(from:completion:)` |
| `stop()` | `UseSenseAddress.stop(context)` | `UseSenseAddress.stop(completion:)` |
| `clear()` | `UseSenseAddress.clear(context)` | `UseSenseAddress.clear(completion:)` |
| `setLinkScheme(scheme, {apiBaseUrl})` | `UseSenseAddress.configure(scheme)` (false when refused) | `UseSenseAddress.configure(deepLinkScheme:apiBaseURL:)`, `apiBaseURL` only when given (always true; a refused scheme is logged) |
| `handleLink(url, {apiBaseUrl})` | `UseSenseAddress.handle(activity, intent, apiBaseUrl)` | `UseSenseAddress.handle(url:)`, then `open(from:)` (iOS takes the API from `configure`) |
| `handleNotification()` | `UseSenseAddress.handleNotification(activity's newest intent)` | opens a tap the plugin received (see below) |

On iOS the plugin receives the module's notification taps when your
`AppDelegate` is the `UNUserNotificationCenter` delegate (the line above) and
opens the progress screen at once; if no screen is up yet it waits for
`handleNotification()`. Taps on anyone else's notifications are left to your app
and other plugins.

Errors are `AddressError` with an `AddressErrorCode`: `noActivity`,
`invalidArgument`, `networkUnavailable` and `tokenInvalid` (iOS `stop`),
`unknown`. A build without the address module is not an error (see the note at
the top of this section).

The calls travel over their own MethodChannel, `com.usesense.flutter/address`.

## Configuration Reference

Pass a `UseSenseConfig` to `initialize()`. Only `apiKey` is required; all other fields have sensible defaults.

```dart
await useSense.initialize(
  UseSenseConfig(
    apiKey: 'pk_live_your_api_key',
    environment: UseSenseEnvironment.production,
    branding: BrandingConfig(
      displayName: 'Acme Corp',
      logoUrl: 'https://acme.com/logo.png',
      primaryColor: '#4F46E5',
      buttonRadius: 8,
    ),
    googleCloudProjectNumber: 123456789, // Android Play Integrity
  ),
);
```

### UseSenseConfig

| Property | Type | Default | Description |
|----------|------|---------|-------------|
| `apiKey` | `String` | **required** | Your Sense API key. Production keys start with `pk_prod_*` / `sk_prod_*`; sandbox keys start with `pk_sandbox_*` / `sk_sandbox_*` / `dk_*`. |
| `environment` | `UseSenseEnvironment` | `.auto` | Backend environment. `.auto` detects from the key prefix. |
| `baseUrl` | `String?` | `null` | Override the default backend URL. Useful for on-premise deployments and staging. |
| `branding` | `BrandingConfig?` | `null` | UI customization for the verification screen. |
| `googleCloudProjectNumber` | `int?` | `null` | Google Cloud project number for Android Play Integrity attestation. |

### BrandingConfig

| Property | Type | Default | Description |
|----------|------|---------|-------------|
| `displayName` | `String?` | `null` | Organization name shown in the verification UI. |
| `logoUrl` | `String?` | `null` | URL to your logo image. |
| `primaryColor` | `String?` | `null` | Hex color string, e.g. `"#4F46E5"`. |
| `redirectUrl` | `String?` | `null` | URL to redirect after verification. |
| `buttonRadius` | `int?` | `null` | Corner radius for UI buttons. Null inherits the dashboard. |
| `fontFamily` | `String?` | `null` | Custom font family name. |
| `appearance` | `FlowAppearance?` | `null` | Full capture-screen theme (see White-labeling). Beats the fields above. |
| `copy` | `FlowCopy?` | `null` | Subject-facing strings, including `capture`. |

### UseSenseEnvironment

| Value | Description |
|-------|-------------|
| `sandbox` | Sandbox environment for development and testing. |
| `production` | Production environment for live users. |
| `auto` | Auto-detect from API key prefix (`pk_*` = production, `sk_*`/`dk_*` = sandbox). |

---

## Session Types

Sense supports two session types: **enrollment** (registering a new identity) and **authentication** (verifying a returning user).

### Enrollment

Creates a new identity. Use this the first time a user goes through verification.

```dart
final result = await useSense.startVerification(
  VerificationRequest(
    sessionType: SessionType.enrollment,
    externalUserId: 'user_12345',          // your internal user ID
    metadata: {'tier': 'premium'},          // optional metadata
  ),
);

// Store the identityId for future authentication sessions
final identityId = result.identityId;
```

### Authentication

Verifies a returning user against a previously enrolled identity. The `identityId` from the enrollment result is required.

```dart
final result = await useSense.startVerification(
  VerificationRequest(
    sessionType: SessionType.authentication,
    identityId: 'idt_abc123',  // from a prior enrollment result
  ),
);
```

### Liveness only

Checks that a real person is in front of the camera, and nothing else. No identity is created, no face is enrolled and no 1:N duplicate search runs. A liveness session costs 1 credit. Do not set `identityId`: the session fails with `UseSenseError.invalidConfig` (the server rejects it with a 400).

```dart
final result = await useSense.startVerification(
  const VerificationRequest(
    sessionType: SessionType.liveness,
    externalUserId: 'user_123', // optional, for your own records
  ),
);
```

### Remote Sessions

For server-initiated flows, use the remote methods with a pre-created session or enrollment ID from your backend. The future completes with the decision when the person finishes (`APPROVE`, `REJECT`, `MANUAL_REVIEW`, or `DISPUTED` when they dispute a remote verification), or throws `UseSenseError` (`sessionCancelled` when they leave):

```dart
// Remote enrollment
final result = await useSense.startRemoteEnrollment('enr_xyz789');

// Remote verification
final result = await useSense.startRemoteVerification('ses_abc456');
```

### VerificationRequest

| Property | Type | Default | Description |
|----------|------|---------|-------------|
| `sessionType` | `SessionType` | **required** | `.enrollment` or `.authentication`. |
| `externalUserId` | `String?` | `null` | Your internal user ID. Ties the session to a user in your system. |
| `identityId` | `String?` | `null` | **Required for authentication.** The identity ID returned from a prior enrollment. |
| `metadata` | `Map<String, String>?` | `null` | Arbitrary key-value pairs attached to the session. |

---

## Handling Results

`startVerification`, `startRemoteEnrollment`, and `startRemoteVerification` all return a `UseSenseResult`. The result contains a `decision` string and convenience getters.

> **IMPORTANT:** The SDK result is for **UI feedback only**. Scores are intentionally redacted from the client SDK for security. You must **never** use the SDK-side decision for access-control or trust decisions. The definitive verdict arrives at your backend via a signed webhook. See [Server-Side Webhook Verification](#server-side-webhook-verification).

### UseSenseResult

| Property | Type | Description |
|----------|------|-------------|
| `sessionId` | `String` | Unique session identifier. |
| `sessionType` | `String?` | `"enrollment"` or `"authentication"`. |
| `identityId` | `String?` | The identity ID (assigned on enrollment, verified on authentication). |
| `decision` | `String` | `"APPROVE"`, `"REJECT"`, or `"MANUAL_REVIEW"`. |
| `timestamp` | `String` | ISO 8601 timestamp of the decision. |
| `isApproved` | `bool` | `true` when `decision == "APPROVE"`. |
| `isRejected` | `bool` | `true` when `decision == "REJECT"`. |
| `isPendingReview` | `bool` | `true` when `decision == "MANUAL_REVIEW"`. |

### Decision Handling Example

```dart
final result = await useSense.startVerification(
  VerificationRequest(sessionType: SessionType.enrollment),
);

if (result.isApproved) {
  // Show success UI; wait for webhook confirmation on your backend
  // before granting access
  Navigator.of(context).pushReplacement(
    MaterialPageRoute(builder: (_) => VerificationPendingScreen(
      sessionId: result.sessionId,
    )),
  );
} else if (result.isRejected) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Verification unsuccessful. Please try again.')),
  );
} else if (result.isPendingReview) {
  Navigator.of(context).pushReplacement(
    MaterialPageRoute(builder: (_) => ManualReviewScreen(
      sessionId: result.sessionId,
    )),
  );
}
```

---

## Event Listening

The `onEvent` stream emits `UseSenseEvent` objects throughout a verification session. The `onCancelled` stream emits when the user dismisses the verification UI.

### Using StreamBuilder (Declarative)

```dart
StreamBuilder<UseSenseEvent>(
  stream: useSense.onEvent,
  builder: (context, snapshot) {
    if (!snapshot.hasData) return const SizedBox.shrink();
    final event = snapshot.data!;

    switch (event.type) {
      case UseSenseEventType.captureStarted:
        return const Text('Hold still...');
      case UseSenseEventType.uploadProgress:
        final progress = event.data?['progress'] as double? ?? 0;
        return LinearProgressIndicator(value: progress);
      case UseSenseEventType.decisionReceived:
        return const Text('Complete');
      default:
        return const SizedBox.shrink();
    }
  },
)
```

### Imperative Subscription

```dart
final subscription = useSense.onEvent.listen((event) {
  switch (event.type) {
    case UseSenseEventType.sessionCreated:
      log('Session created: ${event.data?['sessionId']}');
    case UseSenseEventType.challengeStarted:
      log('Challenge: ${event.data?['challengeType']}');
    case UseSenseEventType.uploadProgress:
      log('Upload: ${event.data?['progress']}');
    case UseSenseEventType.error:
      log('Error during session: ${event.data}');
    default:
      break;
  }
});

// Listen for user cancellation
final cancelSub = useSense.onCancelled.listen((_) {
  log('User cancelled verification');
});

// Clean up when done
subscription.cancel();
cancelSub.cancel();
```

### Event Types

| Event | Description | Data Fields |
|-------|-------------|-------------|
| `sessionCreated` | Session initialized on the server. | `sessionId` |
| `permissionsRequested` | Camera/microphone permissions requested. | |
| `permissionsGranted` | Permissions granted by user. | |
| `permissionsDenied` | Permissions denied by user. | |
| `captureStarted` | Camera capture has begun. | |
| `frameCaptured` | A video frame was captured. | |
| `captureCompleted` | Capture phase finished. | |
| `audioRecordStarted` | Audio recording began (speak_phrase challenge). | |
| `audioRecordCompleted` | Audio recording finished. | |
| `challengeStarted` | A liveness challenge started. | `challengeType` |
| `challengeCompleted` | A liveness challenge completed. | `challengeType` |
| `uploadStarted` | Data upload to server began. | per item: see below |
| `uploadProgress` | Upload progress update. | `progress` (0.0-1.0, face scan); per item: see below |
| `uploadCompleted` | Upload finished. | per item: see below |
| `uploadFailed` | An upload item could not be sent. The run stays open. | `item_id`, `kind`, `reason`, `retryable` |
| `completeStarted` | Server-side analysis started. | |
| `decisionReceived` | Decision returned from server. | `decision` |
| `imageQualityCheck` | Image quality assessment result. | |
| `error` | An error occurred during the session. | `code`, `message` |

#### Per-item upload events

From the native SDKs with the upload update, `uploadStarted`, `uploadProgress` and
`uploadCompleted` fire for every upload item (face scan, documents, proof of address,
frontage and door photos, door keyframes, video), not only the face scan, and
`uploadFailed` is new. `event.upload` reads the fields as a `UseSenseUploadInfo`:

| Field | Wire key | Type |
|---|---|---|
| `itemId` | `item_id` | `String?`, the same on every event for one item |
| `kind` / `kindName` | `kind` | `UploadItemKind` / `String?`: `face_scan`, `document`, `proof_of_address`, `frontage_photo`, `door_photo`, `door_keyframe`, `video` |
| `bytesSent` | `bytes_sent` | `int?` |
| `bytesTotal` | `bytes_total` | `int?` |
| `percent` | `percent` | `double?`, 0 to 100 |
| `reason` | `reason` | `String?` (`uploadFailed`) |
| `retryable` | `retryable` | `bool?` (`uploadFailed`) |

Older native SDKs send none of these fields: every value is then null and
`hasItem` is false. iOS sends the values as strings; `UseSenseUploadInfo` parses both.

```dart
useSense.onEvent.listen((event) {
  final upload = event.upload;
  if (upload == null || !upload.hasItem) return;
  if (event.type == UseSenseEventType.uploadFailed) {
    log('Upload ${upload.itemId} failed: ${upload.reason}');
  } else {
    log('${upload.kindName}: ${upload.percent?.round() ?? 0}%');
  }
});
```

---

## Error Handling

All verification methods throw `UseSenseError` on failure. Wrap calls in a `try`/`on` block.

```dart
try {
  final result = await useSense.startVerification(
    VerificationRequest(sessionType: SessionType.enrollment),
  );
  // handle result
} on UseSenseError catch (e) {
  if (e.isRetryable) {
    // Network errors, upload failures -- safe to retry
    showRetryDialog(e.message);
  } else {
    switch (e.code) {
      case UseSenseError.cameraPermissionDenied:
        openAppSettings();
      case UseSenseError.sessionExpired:
        // Sessions expire after 15 minutes; start a new one
        showExpiredMessage();
      case UseSenseError.quotaExceeded:
        contactSupport();
      case UseSenseError.sdkNotInitialized:
        await useSense.initialize(config);
      case UseSenseError.sessionCancelled:
        // User dismissed the UI; no action needed
        break;
      default:
        showGenericError(e.message);
    }
  }
}
```

### Error Code Reference

| Code | Constant | Retryable | Description |
|------|----------|-----------|-------------|
| 1001 | `cameraUnavailable` | No | Camera hardware not available on this device. |
| 1002 | `cameraPermissionDenied` | No | User denied camera permission. |
| 1003 | `microphonePermissionDenied` | No | User denied microphone permission. |
| 2001 | `networkError` | Yes | Network communication failure. |
| 2002 | `networkTimeout` | Yes | Network request timed out. |
| 3001 | `sessionExpired` | No | Session expired (15-minute limit). Start a new session. |
| 3002 | `uploadFailed` | Yes | Data upload to server failed. |
| 4001 | `captureFailed` | No | Camera frame capture failed. |
| 4002 | `encodingFailed` | No | Frame encoding failed. |
| 5001 | `invalidConfig` | No | Invalid SDK configuration (e.g. missing or malformed API key, blank client token). |
| 5002 | `invalidClientToken` | No | The client token was rejected; the reason is in `serverCode` (`token_not_found`, `token_expired`, `token_already_used`, `invalid_token`). Get a new token. |
| 6001 | `quotaExceeded` | No | Organization verification quota exceeded. |
| 7001 | `sdkNotInitialized` | No | `initialize()` was not called before a verification method. |
| 8001 | `sessionCancelled` | No | User cancelled the verification session. |

### UseSenseError Properties

| Property | Type | Description |
|----------|------|-------------|
| `code` | `int` | Numeric error code from the table above. |
| `message` | `String` | Human-readable error description. |
| `serverCode` | `String?` | Server-specific error code, if available. |
| `isRetryable` | `bool` | Whether the operation can be retried. |
| `details` | `Map<String, String>?` | Additional context about the error. |

---

## Server-Side Webhook Verification

> **CRITICAL:** The SDK result returned to the client is for UI feedback only. Verification scores are intentionally excluded from the client response. **Never** grant or deny access based on the SDK-side `decision` alone. The authoritative verdict is delivered to your backend via an HMAC-SHA256 signed webhook.

### How It Works

1. The SDK returns a `UseSenseResult` to your Flutter app with a preliminary `decision`.
2. Your app shows appropriate UI feedback (success, rejection, or pending review).
3. Sense sends a webhook `POST` request to your configured endpoint with the full session result, including scores and risk signals.
4. Your backend verifies the webhook signature and applies the final access-control decision.

### Webhook Payload Structure

```json
{
  "event": "session.completed",
  "session_id": "ses_abc123",
  "session_type": "enrollment",
  "identity_id": "idt_xyz789",
  "decision": "APPROVE",
  "timestamp": "2025-01-15T10:30:00Z",
  "scores": {
    "deep_sense": 0.95,
    "live_sense": 0.98,
    "match_sense": 0.92
  },
  "risk_signals": [],
  "metadata": {
    "tier": "premium"
  }
}
```

### Signature Verification

Every webhook includes an `X-UseSense-Signature` header containing an HMAC-SHA256 signature computed over the raw request body using your webhook secret.

#### Node.js

```javascript
const crypto = require('crypto');

function verifyWebhook(requestBody, signatureHeader, webhookSecret) {
  const expected = crypto
    .createHmac('sha256', webhookSecret)
    .update(requestBody, 'utf8')
    .digest('hex');

  return crypto.timingSafeEqual(
    Buffer.from(signatureHeader),
    Buffer.from(expected),
  );
}

// Express middleware
app.post('/webhooks/usesense', express.raw({ type: '*/*' }), (req, res) => {
  const signature = req.headers['x-usesense-signature'];
  if (!verifyWebhook(req.body, signature, process.env.USESENSE_WEBHOOK_SECRET)) {
    return res.status(401).send('Invalid signature');
  }

  const payload = JSON.parse(req.body);
  const { session_id, decision } = payload;

  // Apply your access-control logic here
  if (decision === 'APPROVE') {
    // Grant access
  }

  res.status(200).send('OK');
});
```

#### Python

```python
import hmac
import hashlib

def verify_webhook(request_body: bytes, signature: str, webhook_secret: str) -> bool:
    expected = hmac.new(
        webhook_secret.encode('utf-8'),
        request_body,
        hashlib.sha256,
    ).hexdigest()
    return hmac.compare_digest(signature, expected)

# Flask example
@app.route('/webhooks/usesense', methods=['POST'])
def handle_usesense_webhook():
    signature = request.headers.get('X-UseSense-Signature')
    if not verify_webhook(request.data, signature, os.environ['USESENSE_WEBHOOK_SECRET']):
        abort(401)

    payload = request.get_json()
    session_id = payload['session_id']
    decision = payload['decision']

    # Apply your access-control logic here
    if decision == 'APPROVE':
        # Grant access
        pass

    return 'OK', 200
```

#### Go

```go
package main

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"io"
	"net/http"
	"os"
)

func verifyWebhook(body []byte, signature, secret string) bool {
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write(body)
	expected := hex.EncodeToString(mac.Sum(nil))
	return hmac.Equal([]byte(signature), []byte(expected))
}

func webhookHandler(w http.ResponseWriter, r *http.Request) {
	body, _ := io.ReadAll(r.Body)
	signature := r.Header.Get("X-UseSense-Signature")
	secret := os.Getenv("USESENSE_WEBHOOK_SECRET")

	if !verifyWebhook(body, signature, secret) {
		http.Error(w, "Invalid signature", http.StatusUnauthorized)
		return
	}

	// Parse body and apply access-control logic
	w.WriteHeader(http.StatusOK)
}
```

---

## Sandbox vs Production

| | Sandbox | Production |
|-|---------|------------|
| API key prefix | `sk_*` or `dk_*` | `pk_*` |
| Environment | `UseSenseEnvironment.sandbox` | `UseSenseEnvironment.production` |
| Real verification | No (simulated responses) | Yes |
| Billing | Not charged | Counted against quota |
| Use case | Development and testing | Live end users |

When `environment` is set to `.auto` (the default), the SDK detects sandbox vs. production from the API key prefix.

```dart
// Sandbox -- for development
await useSense.initialize(
  UseSenseConfig(apiKey: 'sk_test_your_sandbox_key'),
);

// Production -- for live users
await useSense.initialize(
  UseSenseConfig(apiKey: 'pk_live_your_production_key'),
);
```

---

## Troubleshooting

### `sdkNotInitialized` error (code 7001)

`initialize()` must be called and awaited before calling any verification method. Verify that initialization completed without error.

### Camera permission denied on Android

Ensure `<uses-permission android:name="android.permission.CAMERA" />` is present in your `AndroidManifest.xml`. On Android 6.0+, runtime permission is requested automatically by the native SDK.

### Camera permission denied on iOS

Add `NSCameraUsageDescription` to your `Info.plist` with a non-empty description string. If the user previously denied permission, direct them to the system Settings app.

### iOS build fails with "Module 'UseSenseSDK' not found"

Run `cd ios && pod install` in your Flutter project. If the issue persists, try `pod repo update` and then `pod install` again.

### iOS face step fails with "No frames captured"

The face liveness step records frames only when on-device face mesh (MediaPipe) is linked. MediaPipe is bundled with `UseSenseSDK >= 4.4.0`, so this almost always means the native SDK is below 4.4.0. Fix: ensure the plugin (and therefore `UseSenseSDK >= 4.4.0`) is up to date: `flutter pub upgrade`, then `cd ios && pod install` (try `pod repo update` first if it can't resolve `UseSenseMediaPipe`).

### Events not received

Subscribe to `onEvent` **before** calling `startVerification()`. The stream is a broadcast stream -- late subscribers will miss events emitted before subscription.

### Session expired (code 3001)

Sessions expire after 15 minutes. If you receive this error, start a new verification session. Do not attempt to resume an expired session.

### Upload failures (code 3002)

Upload failures are retryable. Check network connectivity and retry the verification. Poor network conditions or very large payloads can cause transient upload failures.

### Play Integrity errors on Android

If you are using Android Play Integrity for device attestation, ensure `googleCloudProjectNumber` is set correctly in `UseSenseConfig` and that the Play Integrity API is enabled in your Google Cloud Console.

---

## Pigeon Code Generation

Platform channel communication uses [Pigeon](https://pub.dev/packages/pigeon) for type-safe, compile-time-checked interfaces. Generated files are checked into source control. If you modify the Pigeon schema, regenerate with:

```bash
cd usesense_flutter
dart run pigeon --input pigeons/usesense_api.dart
```

This generates:

- `lib/src/generated/usesense_api.g.dart` (Dart)
- `android/src/main/kotlin/com/usesense/flutter/UseSenseApi.g.kt` (Kotlin)
- `ios/Classes/UseSenseApi.g.swift` (Swift)

Do not edit generated files manually.

---

## Changelog

See [CHANGELOG.md](CHANGELOG.md).

---

## License

MIT License. See [LICENSE](LICENSE) for details.

---

## Support

- **Guides:** [docs.usesense.ai](https://docs.usesense.ai)
- **API reference:** [docs.usesense.ai/api](https://docs.usesense.ai/api)
- **Dashboard:** [watchtower.usesense.ai](https://watchtower.usesense.ai)
- **Email:** [support@usesense.ai](mailto:support@usesense.ai)
- **Repository:** [github.com/qudusadeyemi/flutter-usesense](https://github.com/qudusadeyemi/flutter-usesense)
