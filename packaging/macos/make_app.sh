#!/bin/bash
set -euo pipefail

BINARY="${1:?usage: $0 <binary> <output.app>}"
APP="${2:?usage: $0 <binary> <output.app>}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
VERSION="$(sed -nE 's/^version:[[:space:]]*([0-9]+\.[0-9]+\.[0-9]+).*$/\1/p' "$ROOT/pubspec.yaml")"
BUILD="$(sed -nE 's/^version:.*\+([0-9]+)$/\1/p' "$ROOT/pubspec.yaml")"
test -n "$VERSION"
test -n "$BUILD"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
install -m 755 "$BINARY" "$APP/Contents/MacOS/wispie"
# Built from the same appiconset as the Flutter app so both ship the current icon.
ICONSET="$(mktemp -d)/AppIcon.iconset"
SOURCE="$ROOT/macos/Runner/Assets.xcassets/AppIcon.appiconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  cp "$SOURCE/app_icon_$size.png" "$ICONSET/icon_${size}x${size}.png"
  cp "$SOURCE/app_icon_$((size * 2)).png" "$ICONSET/icon_${size}x${size}@2x.png"
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleDisplayName</key><string>Wispie</string>
  <key>CFBundleExecutable</key><string>wispie</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>com.sillygru.wispie</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>Wispie</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.music</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

plutil -lint "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
