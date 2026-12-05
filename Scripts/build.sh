#!/usr/bin/env bash
# Builds MacWallpaper (universal) from the command line. Requires Xcode 15+ on macOS 14+.
# Usage: Scripts/build.sh [debug|release] [--test] [--open]
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="Release"; RUN_TESTS=0; OPEN=0
for a in "$@"; do case "$a" in
  debug) CONFIG="Debug";; release) CONFIG="Release";; --test) RUN_TESTS=1;; --open) OPEN=1;;
  *) echo "Unknown option $a"; exit 2;; esac; done
command -v xcodebuild >/dev/null || { echo "xcodebuild not found. Install Xcode from the App Store and run: sudo xcode-select -s /Applications/Xcode.app"; exit 1; }
BUILD_DIR="$PWD/build"
if [ "$RUN_TESTS" = 1 ]; then
  xcodebuild test -project MacWallpaper.xcodeproj -scheme MacWallpaper -destination 'platform=macOS' \
    -derivedDataPath "$BUILD_DIR/DerivedData" CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES
fi
xcodebuild build -project MacWallpaper.xcodeproj -scheme MacWallpaper -configuration "$CONFIG" \
  -destination 'generic/platform=macOS' -derivedDataPath "$BUILD_DIR/DerivedData" \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES
APP="$BUILD_DIR/DerivedData/Build/Products/$CONFIG/MacWallpaper.app"
mkdir -p "$BUILD_DIR/Products" && rm -rf "$BUILD_DIR/Products/MacWallpaper.app" && cp -R "$APP" "$BUILD_DIR/Products/"
echo "Built: $BUILD_DIR/Products/MacWallpaper.app"
echo "Architectures: $(lipo -archs "$BUILD_DIR/Products/MacWallpaper.app/Contents/MacOS/MacWallpaper" 2>/dev/null || echo unknown)"
[ "$OPEN" = 1 ] && open "$BUILD_DIR/Products/MacWallpaper.app" || true
