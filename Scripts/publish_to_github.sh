#!/usr/bin/env bash
# One-time publish of this folder to https://github.com/MSrajput12/MacWallpaper and tag a release.
# Run from the project root on your Mac:  Scripts/publish_to_github.sh v1.0.2
set -euo pipefail
cd "$(dirname "$0")/.."
TAG="${1:-v1.0.2}"
REMOTE="https://github.com/MSrajput12/MacWallpaper.git"
[ -d .git ] || git init -b main
git add -A
git commit -m "MacWallpaper ${TAG}" || true
git remote get-url origin >/dev/null 2>&1 || git remote add origin "$REMOTE"
git branch -M main
git push -u origin main
git tag -f "$TAG" && git push -f origin "$TAG"
echo "Tag pushed. GitHub Actions will build the DMG and attach it to the release: ${REMOTE%.git}/releases"
