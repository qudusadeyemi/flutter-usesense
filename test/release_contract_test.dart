import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final packageRoot = Directory.current;

  String readPackageFile(String path) =>
      File('${packageRoot.path}/$path').readAsStringSync();

  test('published package version declarations stay aligned', () {
    final pubspec = readPackageFile('pubspec.yaml');
    final podspec = readPackageFile('ios/usesense_flutter.podspec');
    final gradle = readPackageFile('android/build.gradle.kts');
    final packageVersion = RegExp(
      r'^version:\s*(\S+)$',
      multiLine: true,
    ).firstMatch(pubspec)!.group(1);

    expect(packageVersion, isNotNull);
    expect(podspec, contains("s.version          = '$packageVersion'"));
    expect(gradle, contains('version = "$packageVersion"'));
  });

  // Which native versions are pinned is checked against Maven Central and the
  // iOS GitHub releases by scripts/native_pins.py (CI: native-pins.yml), so no
  // version number is repeated here to drift. This only checks the pins' shape.
  test('native SDK pins have the shape the release relies on', () {
    final podspec = readPackageFile('ios/usesense_flutter.podspec');
    final gradle = readPackageFile('android/build.gradle.kts');

    // iOS: no CocoaPods Trunk (read-only from 2026-12-02). The plugin vendors
    // the XCFrameworks pinned, with their sha256, in ios/native-ios.json.
    expect(podspec, contains('fetch-ios-frameworks.sh'));
    expect(podspec, contains('Frameworks/UseSenseSDK.xcframework'));
    expect(
      RegExp(r"s\.dependency\s+'UseSenseSDK'").hasMatch(podspec),
      isFalse,
      reason: 'iOS: the native SDK is vendored, not a pod dependency.',
    );
    expect(
      readPackageFile('ios/fetch-ios-frameworks.sh'),
      contains('sha256'),
      reason: 'iOS: every downloaded zip is checked against the pin.',
    );
    expect(
      RegExp(r'implementation\("ai\.usesense:sdk:\d+\.\d+\.\d+"\)')
          .hasMatch(gradle),
      isTrue,
      reason: 'Android: pin an exact version.',
    );
  });

  // Human at Address is optional: the plugin adds the native address module
  // only when the app's Dart code uses UseSenseAddress (or the override says
  // so), so apps without it carry no location code into store review.
  test('the address module is added only when the app uses it', () {
    final podspec = readPackageFile('ios/usesense_flutter.podspec');
    final gradle = readPackageFile('android/build.gradle.kts');

    expect(podspec, contains('USESENSE_ADDRESS_MODULE'));
    expect(podspec, contains('Frameworks/UseSenseAddress.xcframework'));
    expect(gradle, contains('appUsesAddress'));
    expect(gradle, contains('ai.usesense:sdk-address:'));
    expect(
      RegExp(r'val addressModuleMinAndroid = "\d+\.\d+\.\d+"').hasMatch(gradle),
      isTrue,
      reason: 'Android: addressModuleMinAndroid selects src/addressOn.',
    );
    expect(
      Directory('${packageRoot.path}/android/src/addressOn').existsSync() &&
          Directory('${packageRoot.path}/android/src/addressOff').existsSync(),
      isTrue,
      reason: 'Android: both address source sets ship in the package.',
    );
  });
}
