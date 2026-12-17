#!/bin/zsh
# Builds a signed Release version of Printer Simulator and packs it into a DMG.
#
# Usage:
#   scripts/make-dmg.sh                       # build + sign (Developer ID) + DMG
#   NOTARY_PROFILE=<name> scripts/make-dmg.sh # additionally notarize and staple
#
# The notary profile is created once with:
#   xcrun notarytool store-credentials <name> --apple-id <apple-id> --team-id <team-id>
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"
APP_NAME="Printer Simulator"
# Build outside iCloud-synced folders: file-provider attributes break code signature checks.
BUILD="${BUILD_DIR:-$HOME/Library/Caches/PrinterSimulator-build}"
OUT="$ROOT/build"
mkdir -p "$OUT"
APP="$BUILD/Release/$APP_NAME.app"

command -v xcodegen >/dev/null && xcodegen generate -q

echo "› Building Release …"
rm -rf "$BUILD/Release"
xcodebuild -project PrinterSimulator.xcodeproj -scheme PrinterSimulator -configuration Release -destination "generic/platform=macOS" \
  -derivedDataPath "$BUILD/DerivedData-Release" CONFIGURATION_BUILD_DIR="$BUILD/Release" \
  build -quiet

VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
DMG="$OUT/PrinterSimulator-$VERSION.dmg"

echo "› Verifying signature …"
codesign --verify --deep --strict "$APP"
codesign -dv --verbose=2 "$APP" 2>&1 | grep -E "^Authority=Developer ID Application|flags="
lipo -archs "$APP/Contents/MacOS/$APP_NAME"
if codesign -d --entitlements - "$APP" 2>/dev/null | grep -q get-task-allow; then
  echo "✗ get-task-allow entitlement found – notarization would fail." >&2
  exit 1
fi

echo "› Creating $DMG …"
STAGING="$BUILD/dmg-staging"
rm -rf "$STAGING" "$DMG"
mkdir -p "$STAGING"
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGING" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
rm -rf "$STAGING"

IDENTITY=$(security find-identity -v -p codesigning | awk '/Developer ID Application/ {print $2; exit}')
codesign --sign "$IDENTITY" --timestamp "$DMG"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  echo "› Notarizing (this can take a few minutes) …"
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
  spctl -a -t open --context context:primary-signature -vv "$DMG"
else
  echo "› Skipping notarization (set NOTARY_PROFILE to enable)."
fi

shasum -a 256 "$DMG"
echo "✓ $DMG"
