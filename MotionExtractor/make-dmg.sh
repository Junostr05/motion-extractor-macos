#!/usr/bin/env bash
#
# make-dmg.sh — Package build/MotionExtractor.app into a distributable disk image
#               with a drag-to-Applications shortcut.
#
# Usage: ./make-dmg.sh   (run ./build.sh first)
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="$SCRIPT_DIR/build/MotionExtractor.app"
DMG="$SCRIPT_DIR/build/MotionExtractor.dmg"
STAGE="$(mktemp -d)"

[ -d "$APP" ] || { echo "[x] $APP not found — run ./build.sh first" >&2; exit 1; }

echo "==> Staging disk image contents…"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

echo "==> Building DMG…"
rm -f "$DMG"
hdiutil create -volname "Motion Extractor" \
    -srcfolder "$STAGE" \
    -ov -format UDZO \
    "$DMG" >/dev/null

rm -rf "$STAGE"
echo "==> Done: $DMG"
echo "    Note: for distribution to other Macs without Gatekeeper warnings, sign + notarize"
echo "    the .app first (see notarize.sh), then re-run this script."
