#!/usr/bin/env bash
#
# notarize.sh — Sign with a Developer ID, notarize, and staple MotionExtractor.app so it opens
#               cleanly on other Macs (no Gatekeeper warning).
#
# REQUIRES your Apple Developer account. Set these environment variables before running:
#   DEV_ID_APP   e.g. "Developer ID Application: Your Name (TEAMID1234)"
#   APPLE_ID     your Apple ID email
#   TEAM_ID      your 10-character Team ID
#   APP_PASSWORD an app-specific password (https://appleid.apple.com → App-Specific Passwords)
#
# Usage: ./build.sh && ./notarize.sh && ./make-dmg.sh
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="$SCRIPT_DIR/build/MotionExtractor.app"

: "${DEV_ID_APP:?Set DEV_ID_APP to your 'Developer ID Application: …' identity}"
: "${APPLE_ID:?Set APPLE_ID to your Apple ID email}"
: "${TEAM_ID:?Set TEAM_ID to your 10-char Team ID}"
: "${APP_PASSWORD:?Set APP_PASSWORD to an app-specific password}"
[ -d "$APP" ] || { echo "[x] $APP not found — run ./build.sh first" >&2; exit 1; }

echo "==> Signing with hardened runtime (inside-out)…"
# Sign nested binaries (ffmpeg/ffprobe + any relocated dylibs) first, then the app.
find "$APP/Contents/Resources" -type f \( -name "ffmpeg" -o -name "ffprobe" -o -name "*.dylib" \) -print0 \
    | xargs -0 -I{} codesign --force --options runtime --timestamp --sign "$DEV_ID_APP" {}
codesign --force --options runtime --timestamp --sign "$DEV_ID_APP" "$APP/Contents/MacOS/MotionExtractor"
codesign --force --options runtime --timestamp --sign "$DEV_ID_APP" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

echo "==> Zipping for notarization…"
ZIP="$SCRIPT_DIR/build/MotionExtractor-notarize.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

echo "==> Submitting to Apple notary service (this can take a few minutes)…"
xcrun notarytool submit "$ZIP" \
    --apple-id "$APPLE_ID" --team-id "$TEAM_ID" --password "$APP_PASSWORD" --wait

echo "==> Stapling the ticket…"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
rm -f "$ZIP"
echo "==> Notarized + stapled. Now run ./make-dmg.sh to package it."
