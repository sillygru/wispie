#!/bin/bash
# Build a Wispie AppImage from the GPUI executable.
set -euo pipefail

BINARY="${1:?usage: $0 <binary> <output_appimage> [appimagetool]}"
OUTPUT="${2:?usage: $0 <binary> <output_appimage> [appimagetool]}"
APPIMAGETOOL="${3:-appimagetool}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
APP_DIR="$WORK_DIR/AppDir"

mkdir -p "$APP_DIR"/usr/{bin,share/applications,share/metainfo,share/icons/hicolor}
install -m 755 "$BINARY" "$APP_DIR/usr/bin/wispie"
cp "$SCRIPT_DIR/com.sillygru.wispie.desktop" "$APP_DIR"/usr/share/applications/
cp "$SCRIPT_DIR/com.sillygru.wispie.metainfo.xml" "$APP_DIR"/usr/share/metainfo/
cp -r "$SCRIPT_DIR/icons/hicolor/." "$APP_DIR"/usr/share/icons/hicolor/
cp "$SCRIPT_DIR/AppRun" "$APP_DIR"/AppRun
# The desktop file must be at the AppDir root too for appimagetool validation.
cp "$SCRIPT_DIR/com.sillygru.wispie.desktop" "$APP_DIR"/
# appimagetool requires the Icon= target at the AppDir root plus .DirIcon;
# hicolor icons alone are not enough (fails with "defined in desktop file
# but not found" on recent continuous builds).
cp "$SCRIPT_DIR/icons/hicolor/256x256/apps/com.sillygru.wispie.png" "$APP_DIR"/com.sillygru.wispie.png
cp "$APP_DIR"/com.sillygru.wispie.png "$APP_DIR"/.DirIcon
chmod +x "$APP_DIR"/AppRun

ARCH=x86_64 "$APPIMAGETOOL" "$APP_DIR" "$OUTPUT"
