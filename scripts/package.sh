#!/bin/bash
# Build build/Assetracker.app and zip it as build/Assetracker-<version>.zip, for a release.
# Takes VERSION like bundle.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/bundle.sh
APP=build/Assetracker.app
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")"
ZIP="build/Assetracker-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "Packaged $ZIP"
echo "sha256 $(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
