#!/usr/bin/env bash
#
# build.sh — Compile MotionExtractor and assemble a standalone, Apple-Silicon
#            MotionExtractor.app with a self-contained ffmpeg/ffprobe.
#
# Usage:
#   ./build.sh                      # auto: use vendor/ if present, else relocate Homebrew ffmpeg
#   FFMPEG_SOURCE=relocate ./build.sh
#   FFMPEG_SOURCE=vendor   ./build.sh    # use binaries you placed in ./vendor
#   FFMPEG_SOURCE=download ./build.sh    # download static arm64 (set FFMPEG_URL / FFPROBE_URL)
#   FFMPEG_SOURCE=system   ./build.sh    # copy Homebrew binary AS-IS (NOT portable; warns)
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

APP_NAME="MotionExtractor"
BUILD_DIR="$SCRIPT_DIR/build"
APP="$BUILD_DIR/$APP_NAME.app"
CONTENTS="$APP/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES="$CONTENTS/Resources"
LIBDIR="$RES/lib"
VENDOR="$SCRIPT_DIR/vendor"
FFMPEG_SOURCE="${FFMPEG_SOURCE:-auto}"

note()  { printf "\033[1;34m==>\033[0m %s\n" "$*"; }
warn()  { printf "\033[1;33m[!] %s\033[0m\n" "$*"; }
die()   { printf "\033[1;31m[x] %s\033[0m\n" "$*" >&2; exit 1; }

# ----------------------------------------------------------------------------
# 0. Ensure a toolchain that ships the SwiftUI macro plugin.
#    macOS 26+/Swift 6.4 Command Line Tools omit libSwiftUIMacros.dylib (which the SDK's
#    @State etc. now require); it ships only inside full Xcode. Prefer an Xcode if present.
# ----------------------------------------------------------------------------
plugin_in() {
    local d="$1"
    [ -f "$d/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib" ] || \
    [ -f "$d/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib" ] || \
    [ -f "$d/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib" ]
}
ensure_toolchain() {
    local current; current="$(xcode-select -p 2>/dev/null || true)"
    if [ -n "$current" ] && plugin_in "$current"; then return; fi
    for xc in /Applications/Xcode.app /Applications/Xcode-beta.app; do
        if [ -f "$xc/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib" ]; then
            export DEVELOPER_DIR="$xc/Contents/Developer"
            note "Using $(basename "$xc") toolchain (Command Line Tools lack the SwiftUI macro plugin)."
            return
        fi
    done
    warn "SwiftUI macro plugin not found in any toolchain — the build may fail."
    warn "Install Xcode, or: sudo xcode-select -s /Applications/Xcode.app"
}
ensure_toolchain

# ----------------------------------------------------------------------------
# 1. Compile the Swift package (native arch of this machine = arm64 on Apple Silicon)
# ----------------------------------------------------------------------------
note "Building Swift package (release)…"
swift build -c release
BIN_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"
[ -x "$BIN_PATH" ] || die "Compiled binary not found at $BIN_PATH"

# ----------------------------------------------------------------------------
# 2. Assemble the .app bundle skeleton
# ----------------------------------------------------------------------------
note "Assembling $APP_NAME.app…"
rm -rf "$APP"
mkdir -p "$MACOS_DIR" "$RES" "$LIBDIR"
cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
cp "$SCRIPT_DIR/Info.plist.in" "$CONTENTS/Info.plist"

# App icon — (re)generate when missing, or when the generator or version has changed
# (the icon carries a version badge, so a version bump must redraw it).
ICON="$SCRIPT_DIR/Resources/AppIcon.icns"
if [ ! -f "$ICON" ] \
   || [ "$SCRIPT_DIR/Tools/make-icon.swift" -nt "$ICON" ] \
   || [ "$SCRIPT_DIR/Info.plist.in" -nt "$ICON" ]; then
    note "Generating app icon…"
    mkdir -p "$SCRIPT_DIR/Resources"
    ( cd "$SCRIPT_DIR" && swift Tools/make-icon.swift "$ICON" ) || warn "icon generation failed"
fi
[ -f "$SCRIPT_DIR/Resources/AppIcon.icns" ] && cp "$SCRIPT_DIR/Resources/AppIcon.icns" "$RES/AppIcon.icns"

# ----------------------------------------------------------------------------
# 3. Provide a self-contained ffmpeg + ffprobe in Resources/
# ----------------------------------------------------------------------------

# Recursively rewrite every /opt/homebrew (or /usr/local) dylib reference in a
# Mach-O file to @executable_path/lib/<name>, copying each dependency in.
PROCESSED_DIR="$(mktemp -d)"
trap 'rm -rf "$PROCESSED_DIR"' EXIT

relocate_macho() {
    local f="$1"
    chmod u+w "$f"
    # Each dep line from otool; skip the first line (the file's own path).
    otool -L "$f" | tail -n +2 | awk '{print $1}' | while read -r dep; do
        case "$dep" in
            /opt/homebrew/*|/usr/local/Cellar/*|/usr/local/opt/*)
                local base newref
                base="$(basename "$dep")"
                newref="@executable_path/lib/$base"
                install_name_tool -change "$dep" "$newref" "$f" 2>/dev/null || true
                if [ ! -e "$PROCESSED_DIR/$base" ]; then
                    touch "$PROCESSED_DIR/$base"
                    if [ -e "$dep" ]; then
                        cp -L "$dep" "$LIBDIR/$base"
                        chmod u+w "$LIBDIR/$base"
                        install_name_tool -id "$newref" "$LIBDIR/$base" 2>/dev/null || true
                        relocate_macho "$LIBDIR/$base"
                    fi
                fi
                ;;
        esac
    done
}

bundle_relocate() {
    local src_ffmpeg src_ffprobe
    src_ffmpeg="$(command -v ffmpeg || true)"
    src_ffprobe="$(command -v ffprobe || true)"
    [ -n "$src_ffmpeg" ]  || die "ffmpeg not found on PATH (install via: brew install ffmpeg)"
    [ -n "$src_ffprobe" ] || die "ffprobe not found on PATH (install via: brew install ffmpeg)"

    note "Bundling + relocating dylibs from: $src_ffmpeg"
    cp -L "$src_ffmpeg"  "$RES/ffmpeg"
    cp -L "$src_ffprobe" "$RES/ffprobe"
    relocate_macho "$RES/ffmpeg"
    relocate_macho "$RES/ffprobe"
}

bundle_vendor() {
    [ -x "$VENDOR/ffmpeg" ] && [ -x "$VENDOR/ffprobe" ] \
        || die "FFMPEG_SOURCE=vendor but vendor/ffmpeg or vendor/ffprobe is missing."
    note "Using vendored binaries from $VENDOR"
    cp "$VENDOR/ffmpeg"  "$RES/ffmpeg"
    cp "$VENDOR/ffprobe" "$RES/ffprobe"
    chmod +x "$RES/ffmpeg" "$RES/ffprobe"
}

bundle_download() {
    local url_ff="${FFMPEG_URL:-}" url_fp="${FFPROBE_URL:-}"
    [ -n "$url_ff" ] && [ -n "$url_fp" ] \
        || die "FFMPEG_SOURCE=download requires FFMPEG_URL and FFPROBE_URL (static arm64 zips, e.g. from osxexperts.net)."
    local tmp; tmp="$(mktemp -d)"
    note "Downloading static ffmpeg…"
    curl -fL "$url_ff" -o "$tmp/ffmpeg.zip"
    curl -fL "$url_fp" -o "$tmp/ffprobe.zip"
    (cd "$tmp" && unzip -o ffmpeg.zip >/dev/null && unzip -o ffprobe.zip >/dev/null)
    cp "$(find "$tmp" -name ffmpeg -type f | head -1)"  "$RES/ffmpeg"
    cp "$(find "$tmp" -name ffprobe -type f | head -1)" "$RES/ffprobe"
    chmod +x "$RES/ffmpeg" "$RES/ffprobe"
    rm -rf "$tmp"
}

bundle_system() {
    local src_ffmpeg src_ffprobe
    src_ffmpeg="$(command -v ffmpeg || true)"
    src_ffprobe="$(command -v ffprobe || true)"
    [ -n "$src_ffmpeg" ] || die "ffmpeg not found on PATH."
    warn "Copying Homebrew ffmpeg AS-IS. The .app will run on THIS machine but is NOT"
    warn "portable — it still references /opt/homebrew dylibs. Use 'relocate' for distribution."
    cp -L "$src_ffmpeg"  "$RES/ffmpeg"
    cp -L "$src_ffprobe" "$RES/ffprobe"
    chmod +x "$RES/ffmpeg" "$RES/ffprobe"
}

# Resolve "auto": vendor if present, else relocate from Homebrew.
if [ "$FFMPEG_SOURCE" = "auto" ]; then
    if [ -x "$VENDOR/ffmpeg" ] && [ -x "$VENDOR/ffprobe" ]; then
        FFMPEG_SOURCE="vendor"
    else
        FFMPEG_SOURCE="relocate"
    fi
fi

case "$FFMPEG_SOURCE" in
    relocate) bundle_relocate ;;
    vendor)   bundle_vendor ;;
    download) bundle_download ;;
    system)   bundle_system ;;
    *) die "Unknown FFMPEG_SOURCE='$FFMPEG_SOURCE' (use auto|relocate|vendor|download|system)";;
esac

# Drop the empty lib/ dir if no dylibs were needed (static binary).
rmdir "$LIBDIR" 2>/dev/null || true

# ----------------------------------------------------------------------------
# 4. Portability check + ad-hoc code signing
# ----------------------------------------------------------------------------
if otool -L "$RES/ffmpeg" | grep -q "/opt/homebrew\|/usr/local/Cellar\|/usr/local/opt"; then
    warn "Bundled ffmpeg still references Homebrew dylibs — bundle is NOT fully portable."
else
    note "Bundled ffmpeg is self-contained (no Homebrew dylib references)."
fi

note "Ad-hoc code signing (inside-out)…"
# install_name_tool invalidates signatures, so every Mach-O must be re-signed.
# On Apple Silicon an arm64 binary with a stale/invalid signature is SIGKILLed by
# the kernel, so we sign dependencies first, then the executables, then the app.
if ls "$LIBDIR"/*.dylib >/dev/null 2>&1; then
    codesign --force --sign - "$LIBDIR"/*.dylib >/dev/null 2>&1 || warn "dylib signing failed."
fi
codesign --force --sign - "$RES/ffmpeg" "$RES/ffprobe" >/dev/null 2>&1 || warn "ffmpeg signing failed."
codesign --force --sign - "$MACOS_DIR/$APP_NAME" >/dev/null 2>&1 || true
codesign --force --sign - "$APP" >/dev/null 2>&1 || warn "app signing failed (app may still run locally)."

note "Done. Bundle created at:"
echo "    $APP"
echo
echo "Run it with:"
echo "    open \"$APP\""
