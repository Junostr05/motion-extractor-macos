#!/usr/bin/env bash
#
# build.sh — builds build/MotionExtractor.app (Apple Silicon, macOS 27).
# FFmpeg is not bundled: the app downloads it on first start and keeps it up to date.
#
# Usage: ./build.sh
#
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

# Xcode is required: actool (the Liquid Glass icon) and the SwiftUI macros ship only with it.
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

VERSION="$(<VERSION)"
APP="build/MotionExtractor.app"

echo "==> Compiling"
xcrun swift build -c release
BIN="$(xcrun swift build -c release --show-bin-path)/MotionExtractor"

echo "==> Assembling $APP ($VERSION)"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MotionExtractor"
strip -x "$APP/Contents/MacOS/MotionExtractor"
sed "s/@VERSION@/$VERSION/g" Info.plist.in > "$APP/Contents/Info.plist"
cp -R Resources/en.lproj Resources/de.lproj "$APP/Contents/Resources/"
cp Resources/Tour/*.png Resources/Tour/sample.mp4 "$APP/Contents/Resources/"

echo "==> Compiling the icon"
ICON_OUT="$(mktemp -d)"
xcrun actool Resources/AppIcon.icon --compile "$APP/Contents/Resources" --app-icon AppIcon \
    --platform macosx --minimum-deployment-target 27.0 \
    --output-partial-info-plist "$ICON_OUT/partial.plist" --errors --warnings >/dev/null
rm -rf "$ICON_OUT"
[ -f "$APP/Contents/Resources/Assets.car" ] || { echo "[x] icon was not compiled" >&2; exit 1; }

echo "==> Signing (ad hoc)"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"

echo "==> Done: $PWD/$APP"
