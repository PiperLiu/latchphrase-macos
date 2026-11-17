#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="$PWD/.build/cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/cache"
CONFIGURATION="${CONFIGURATION:-release}"
# Checkout-local choices stay in .git/config, never in the shared Xcode project.
SIGNING_IDENTITY="${SIGNING_IDENTITY:-$(git config --local --get latchphrase.signingIdentity || true)}"
SIGNING_IDENTITY="${SIGNING_IDENTITY:--}"
export PROVISIONING_PROFILE_PATH="${PROVISIONING_PROFILE_PATH:-$(git config --local --get latchphrase.provisioningProfile || true)}"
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
./Scripts/build-icons.sh
cp build/icons/compiled/AppIcon.icns build/icons/compiled/Assets.car "$APP/Contents/Resources/"
python3 - "$APP/Contents/Info.plist" <<'PYTHON'
import plistlib
import sys
from pathlib import Path
info_path = Path(sys.argv[1])
info = plistlib.loads(info_path.read_bytes())
info.update(plistlib.loads(Path("build/icons/partial-info.plist").read_bytes()))
info_path.write_bytes(plistlib.dumps(info))
PYTHON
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
# Local builds retain a sandbox-only helper and reject every caller.
# Only a verified Developer ID enables the network entitlement and authenticated caller requirement.
python3 Scripts/configure-peer.py "$BROKER" "$APP" "$STAGING/NetworkBroker.entitlements"
codesign --force --sign "$SIGNING_IDENTITY" --options runtime --entitlements "$STAGING/NetworkBroker.entitlements" "$BROKER"
python3 Scripts/configure-keychain.py "$BROKER" "$APP" "$STAGING/Sandbox.entitlements"
codesign --force --sign "$SIGNING_IDENTITY" --options runtime --entitlements "$STAGING/Sandbox.entitlements" "$APP"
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
