#!/bin/bash
set -e

APP_DIR="/Applications/Stem Studio.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp stem_exporter.applescript "$APP_DIR/Contents/Resources/stem_exporter.applescript"

if [ ! -f "AppIcon.icns" ] && [ -f "icon.png" ]; then
  rm -rf AppIcon.iconset
  mkdir AppIcon.iconset
  for size in 16 32 128 256 512; do
    double=$((size * 2))
    sips -s format png -z $size$size icon.png --out "AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
    sips -s format png -z $double$double icon.png --out "AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns AppIcon.iconset -o AppIcon.icns
  rm -rf AppIcon.iconset
fi

ICON_PLIST=""
if [ -f "AppIcon.icns" ]; then
  cp AppIcon.icns "$APP_DIR/Contents/Resources/AppIcon.icns"
  ICON_PLIST="    <key>CFBundleIconFile</key>
    <string>AppIcon</string>"
fi

cat << PLISTEOF > "$APP_DIR/Contents/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>StemStudio</string>
    <key>CFBundleIdentifier</key>
    <string>com.andreh55.stemstudio</string>
    <key>CFBundleName</key>
    <string>Stem Studio</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
${ICON_PLIST}
    <key>NSAppleEventsUsageDescription</key>
    <string>Stem Studio controls GarageBand and System Events to isolate tracks and export aligned WAV stems.</string>
</dict>
</plist>
PLISTEOF

swiftc -O -parse-as-library StemExporterApp.swift \
  -framework SwiftUI -framework AppKit -framework ApplicationServices -framework Carbon \
  -o "$APP_DIR/Contents/MacOS/StemStudio"

touch "$APP_DIR"
echo "Built $APP_DIR"
open "$APP_DIR"
