#!/bin/bash
# Build Assetracker in release mode and wrap it into build/Assetracker.app
#
#   VERSION  CFBundleShortVersionString (default below; bump it here for a release)
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${VERSION:-0.2.0}"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/Assetracker"
APP=build/Assetracker.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Assetracker"
# Render the app icon from its SVG source (only when the SVG changed).
if [[ ! build/AppIcon.icns -nt assets/AppIcon.svg ]]; then
  swift scripts/make-icon.swift assets/AppIcon.svg build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Assetracker</string>
  <key>CFBundleDisplayName</key><string>Assetracker</string>
  <key>CFBundleIdentifier</key><string>io.zunish.assetracker</string>
  <key>CFBundleExecutable</key><string>Assetracker</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>LSMinimumSystemVersion</key><string>27.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "Built $APP ($VERSION ($BUILD_NUMBER))"
