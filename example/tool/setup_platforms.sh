#!/usr/bin/env bash
# Generates the example's android/ and ios/ folders (they are gitignored) and
# applies every change an integrator's own app needs, so CI and anyone running
# the example get the same app. Usage, from example/:
#
#   tool/setup_platforms.sh            # both platforms
#   tool/setup_platforms.sh android    # or ios
#
# Each edit mirrors a step in the plugin README. If you add a requirement
# there, add it here too.
set -euo pipefail
cd "$(dirname "$0")/.."

platforms="${1:-android,ios}"
# In-place sed that works with both BSD (macOS) and GNU sed.
sedi() { if sed --version >/dev/null 2>&1; then sed -i "$@"; else sed -i '' "$@"; fi; }

flutter create --org ai.usesense --platforms="$platforms" .
flutter pub get

if [[ "$platforms" == *android* ]]; then
  # The native ai.usesense:sdk requires minSdk 28; flutter's default fails the
  # release manifest merge.
  sedi -E 's/minSdk(Version)? *=? *[a-zA-Z0-9_.().]+/minSdk = 28/' android/app/build.gradle.kts
  # UseSenseView hosts the native UseSenseFragment, which needs a FragmentActivity.
  find android/app/src/main -name MainActivity.kt -exec sed -i.bak \
    -e 's/embedding.android.FlutterActivity/embedding.android.FlutterFragmentActivity/' \
    -e 's/: FlutterActivity()/: FlutterFragmentActivity()/' {} \;
  find android/app/src/main -name 'MainActivity.kt.bak' -delete
  # Human at Address (SDK-41): the address module's launch call runs in
  # Application.onCreate, in native code (README, "Address checks").
  main_activity=$(find android/app/src/main -name MainActivity.kt | head -1)
  app_pkg=$(sed -n 's/^package //p' "$main_activity")
  cat > "$(dirname "$main_activity")/MainApplication.kt" <<KOTLIN
package $app_pkg

import android.app.Application
import com.usesense.flutter.UseSenseFlutterAddress

class MainApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        UseSenseFlutterAddress.configure(this)
    }
}
KOTLIN
  # The template's <application> already names "${applicationName}" (Flutter's
  # Gradle plugin fills in android.app.Application). A second android:name
  # fails AAPT ("Attribute android:name redefined"), so replace that value in
  # place; add the attribute only when the manifest has none.
  manifest=android/app/src/main/AndroidManifest.xml
  if ! grep -q 'android:name=".MainApplication"' "$manifest"; then
    if grep -q 'android:name="\${applicationName}"' "$manifest"; then
      sedi 's/android:name="\${applicationName}"/android:name=".MainApplication"/' "$manifest"
    else
      sedi 's/<application/<application android:name=".MainApplication"/' "$manifest"
    fi
  fi
fi

if [[ "$platforms" == *ios* ]]; then
  plist=ios/Runner/Info.plist
  # iOS kills the app (TCC privacy violation) the moment the capture opens the
  # camera without these. Found on an iPhone 2026-11-21: the generated example
  # had neither key and crashed on every start.
  for entry in \
    "NSCameraUsageDescription|Sense requires camera access for identity verification." \
    "NSMicrophoneUsageDescription|Sense requires microphone access for audio-based liveness challenges."; do
    key="${entry%%|*}"; value="${entry#*|}"
    /usr/libexec/PlistBuddy -c "Print :$key" "$plist" >/dev/null 2>&1 \
      || /usr/libexec/PlistBuddy -c "Add :$key string $value" "$plist"
  done
  # --config-only writes the Podfile, then its pod install fails on the default
  # low platform: tolerate that, then set the platform the plugin needs.
  flutter build ios --no-codesign --config-only || true
  sedi "s/# *platform :ios.*/platform :ios, '16.0'/" ios/Podfile
  # UseSenseSDK vendors static MediaPipe frameworks.
  sedi "s/use_frameworks!.*/use_frameworks! :linkage => :static/" ios/Podfile
  sedi "s/IPHONEOS_DEPLOYMENT_TARGET = [0-9.]*;/IPHONEOS_DEPLOYMENT_TARGET = 16.0;/g" ios/Runner.xcodeproj/project.pbxproj
  # Human at Address (SDK-41): the address module's launch call, in
  # didFinishLaunching before returning (README, "Address checks").
  delegate=ios/Runner/AppDelegate.swift
  if ! grep -q 'UseSenseFlutterAddress.configure' "$delegate"; then
    sedi 's/^import UIKit$/import UIKit\
import usesense_flutter/' "$delegate"
    sedi 's/^\( *\)return super.application(application, didFinishLaunchingWithOptions: launchOptions)$/\1UseSenseFlutterAddress.configure(launchOptions: launchOptions)\
\1UNUserNotificationCenter.current().delegate = self\
&/' "$delegate"
  fi
fi
