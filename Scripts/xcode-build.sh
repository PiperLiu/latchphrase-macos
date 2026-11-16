#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Xcode uses capitalized configuration names; SwiftPM accepts lowercase names.
case "${CONFIGURATION:-Debug}" in
  Debug) export CONFIGURATION=debug ;;
  Release) export CONFIGURATION=release ;;
  *) echo "Unsupported Xcode configuration: $CONFIGURATION" >&2; exit 1 ;;
esac
# Keep the launch path independent of per-user DerivedData settings.
export APP_DESTINATION="$PWD/dist/Latchphrase.app"
exec ./Scripts/build-app.sh
