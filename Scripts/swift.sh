#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
ACTION="${1:?Usage: swift.sh build|test [arguments]}"
shift
BUILD_CACHE="$(python3 Scripts/build-path.py)"
export CLANG_MODULE_CACHE_PATH="$BUILD_CACHE/cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$BUILD_CACHE/cache"
exec swift "$ACTION" --scratch-path "$BUILD_CACHE" --disable-sandbox "$@"
