#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
OUTPUT="$PWD/build/icons"
mkdir -p "$OUTPUT/compiled"
xcrun swift Scripts/build-icon.swift "$OUTPUT"
xcrun actool "$OUTPUT/Assets.xcassets" --compile "$OUTPUT/compiled" \
  --platform macosx --minimum-deployment-target 26.0 --app-icon AppIcon \
  --output-partial-info-plist "$OUTPUT/partial-info.plist" \
  --output-format human-readable-text --warnings --errors
# actool emits a reduced compatibility ICNS on newer Xcode versions.
# Build a complete fallback from the same catalog, preserving every optical size.
mkdir -p "$OUTPUT/AppIcon.iconset"
for points in 16 32 128 256 512; do
  cp "$OUTPUT/Assets.xcassets/AppIcon.appiconset/icon_${points}x${points}@1x.png" "$OUTPUT/AppIcon.iconset/icon_${points}x${points}.png"
  cp "$OUTPUT/Assets.xcassets/AppIcon.appiconset/icon_${points}x${points}@2x.png" "$OUTPUT/AppIcon.iconset/icon_${points}x${points}@2x.png"
done
iconutil -c icns "$OUTPUT/AppIcon.iconset" -o "$OUTPUT/compiled/AppIcon.icns"
python3 Scripts/check-icons.py "$OUTPUT"
