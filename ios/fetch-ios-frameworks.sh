#!/usr/bin/env bash
#
# ios/fetch-ios-frameworks.sh <pin.json> <dest-dir>
#
# Puts the native UseSense iOS SDK frameworks this wrapper is pinned to into
# <dest-dir> (UseSenseSDK.xcframework, UseSenseAddress.xcframework), checked
# against the sha256 in the pin file. CocoaPods Trunk is read-only from
# 2026-12-02, so the wrapper ships the native SDK itself instead of naming a
# pod: the podspec vendors these frameworks.
#
# The pin file (ios/native-ios.json) is the ONE place the native iOS version
# is written. scripts/native_pins.py checks it against the latest native
# release; bump it with `python3 scripts/native_pins.py bump`.
#
# Sources, in order:
#   1. USESENSE_IOS_FRAMEWORKS=<dir>: zips already on disk (a release
#      candidate downloaded from the draft release, for the device test).
#   2. The GitHub release named in the pin file.
# Either way every zip must match the pin's sha256, so a test of a candidate
# is a test of exactly what the release publishes.
#
# Published packages already carry the frameworks (the release workflow runs
# this before publishing), so an integrator's `pod install` downloads nothing.
set -euo pipefail
PIN=$1; DEST=$2

# macOS (pod install) and Linux (the package release job) both run this.
json() {
  if command -v plutil >/dev/null 2>&1; then plutil -extract "$1" raw -o - "$PIN"
  else python3 -c 'import json,sys;d=json.load(open(sys.argv[1]))
for k in sys.argv[2].split("."): d=d[k]
print(d)' "$PIN" "$1"; fi
}
sha256() { if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1"; else sha256sum "$1"; fi | cut -d' ' -f1; }
VERSION="$(json version)"
BASE="$(json release_url)"
# The pin's contents, recorded next to the frameworks once they are in place.
WANT="$VERSION $(json sha256.UseSenseSDK) $(json sha256.UseSenseAddress)"

# Already in place for this pin (a published package carries them): done.
if [ "$(cat "$DEST/PINNED" 2>/dev/null)" = "$WANT" ]; then exit 0; fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
rm -rf "$DEST"
mkdir -p "$DEST"

for name in UseSenseSDK UseSenseAddress; do
  zip="$name.xcframework.zip"
  want="$(json "sha256.$name")"
  if [ -n "${USESENSE_IOS_FRAMEWORKS:-}" ]; then
    cp "$USESENSE_IOS_FRAMEWORKS/$zip" "$TMP/$zip"
  else
    echo "usesense: downloading $zip ($VERSION)" >&2
    curl -fsSL --retry 3 "$BASE/$zip" -o "$TMP/$zip"
  fi
  got="$(sha256 "$TMP/$zip")"
  if [ "$got" != "$want" ]; then
    echo "ERROR: $zip sha256 is $got, the pin says $want ($PIN)" >&2
    exit 1
  fi
  unzip -q "$TMP/$zip" -d "$DEST"
done
echo "$WANT" > "$DEST/PINNED"

echo "usesense: iOS SDK $VERSION frameworks in $DEST" >&2
