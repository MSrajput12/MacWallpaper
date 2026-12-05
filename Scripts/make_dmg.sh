#!/usr/bin/env bash
# Builds a release app and packages it as build/MacWallpaper-<version>.dmg (macOS only).
# Usage: Scripts/make_dmg.sh [version]
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:-$(grep -m1 'MARKETING_VERSION' MacWallpaper.xcodeproj/project.pbxproj | sed 's/[^0-9.]//g')}"
Scripts/build.sh release
APP="build/Products/MacWallpaper.app"
STAGE="build/dmg-stage"; DMG="build/MacWallpaper-${VERSION}.dmg"
rm -rf "$STAGE" "$DMG"; mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cat > "$STAGE/READ ME FIRST.txt" <<'TXT'
1. Drag MacWallpaper into Applications.
2. First launch: right-click MacWallpaper -> Open -> Open (the app is not notarised).
   If macOS says it is damaged, run in Terminal:  xattr -dr com.apple.quarantine /Applications/MacWallpaper.app
TXT
hdiutil create -volname "MacWallpaper" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
echo "Created $DMG"
shasum -a 256 "$DMG"
