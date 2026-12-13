#!/usr/bin/env bash
#
# make-dmg.sh — packs build/MotionExtractor.app into build/MotionExtractor.dmg
# with a shortcut ("Programme") to drag it into the Applications folder. Run ./build.sh first.
#
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

APP="build/MotionExtractor.app"
DMG="build/MotionExtractor.dmg"
[ -d "$APP" ] || { echo "[x] $APP not found — run ./build.sh first" >&2; exit 1; }

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Programme"

rm -f "$DMG"
hdiutil create -volname "Motion Extractor" -srcfolder "$STAGE" -format UDZO "$DMG" >/dev/null
echo "==> Done: $PWD/$DMG"
