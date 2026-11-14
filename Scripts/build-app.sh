#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="$PWD/.build/cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/cache"
CONFIGURATION="${CONFIGURATION:-release}"
SIGNING_IDENTITY="${SIGNING_IDENTITY:--}"
./Scripts/swift.sh build -c "$CONFIGURATION" -Xswiftc -warnings-as-errors
BINARY_PATH="$(./Scripts/swift.sh build -c "$CONFIGURATION" --show-bin-path)"
mkdir -p dist
STAGING="$(mktemp -d /private/tmp/latchphrase-package.XXXXXX)"
trap 'rm -rf "$STAGING"' EXIT
APP="$STAGING/Latchphrase.app"
BROKER="$APP/Contents/XPCServices/NetworkBroker.xpc"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$BROKER/Contents/MacOS"
cp "$BINARY_PATH/Latchphrase" "$APP/Contents/MacOS/Latchphrase"
cp "$BINARY_PATH/NetworkBroker" "$BROKER/Contents/MacOS/NetworkBroker"
cp Config/Info.plist "$APP/Contents/Info.plist"
if [[ -f Config/AppIcon.icns ]]; then cp Config/AppIcon.icns "$APP/Contents/Resources/"; fi
if [[ -f Config/PrivacyInfo.xcprivacy ]]; then cp Config/PrivacyInfo.xcprivacy "$APP/Contents/Resources/"; fi
cp Config/NetworkBroker-Info.plist "$BROKER/Contents/Info.plist"
shopt -s nullglob
for resource in "$BINARY_PATH"/*.bundle; do
  cp -R "$resource" "$APP/Contents/Resources/"
done
for localization in Sources/Sandbox/Resources/*.lproj; do
  cp -R "$localization" "$APP/Contents/Resources/"
done
xattr -cr "$APP"
# Ad-hoc signing is for this Mac. Release distribution requires Developer ID and notarization.
codesign --force --sign "$SIGNING_IDENTITY" --options runtime --entitlements Config/NetworkBroker.entitlements "$BROKER"
# Enforce the stable signing team for distribution; local ad-hoc builds have no certificate.
python3 Scripts/configure-peer.py "$BROKER"
codesign --force --sign "$SIGNING_IDENTITY" --options runtime --entitlements Config/NetworkBroker.entitlements "$BROKER"
codesign --force --sign "$SIGNING_IDENTITY" --options runtime --entitlements Config/Sandbox.entitlements "$APP"
python3 Scripts/check-bundle.py "$APP"
DESTINATION="${APP_DESTINATION:-$PWD/dist/Latchphrase.app}"
if [[ "$DESTINATION" != /*.app ]]; then
  echo 'APP_DESTINATION must be an absolute .app path.' >&2
  exit 1
fi
mkdir -p "$(dirname "$DESTINATION")"
if [[ -e "$DESTINATION" ]]; then mv "$DESTINATION" "$STAGING/previous.app"; fi
if ! mv "$APP" "$DESTINATION"; then
  if [[ -e "$STAGING/previous.app" ]]; then mv "$STAGING/previous.app" "$DESTINATION"; fi
  exit 1
fi
xattr -cr "$DESTINATION"
if ! python3 Scripts/check-bundle.py "$DESTINATION"; then
  mv "$DESTINATION" "$STAGING/rejected.app"
  if [[ -e "$STAGING/previous.app" ]]; then mv "$STAGING/previous.app" "$DESTINATION"; fi
  echo 'Destination metadata invalidated the bundle. Set APP_DESTINATION to a location outside managed cloud folders.' >&2
  exit 1
fi
printf 'Built %s\n' "$DESTINATION"
