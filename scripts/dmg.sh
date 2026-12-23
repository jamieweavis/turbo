#!/usr/bin/env bash
# Package a signed app as build/Turbo-<version>-macos-arm64.dmg and print its path.
# Usage: scripts/dmg.sh build/Turbo.app
set -euo pipefail

app="$1"
version="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$app/Contents/Info.plist")"
dmg="build/Turbo-$version-macos-arm64.dmg"

rm -rf build/dmg
mkdir -p build/dmg
ditto "$app" build/dmg/Turbo.app
ln -s /Applications build/dmg/Applications
hdiutil create -volname Turbo -srcfolder build/dmg -format UDZO -ov "$dmg" >&2
echo "$dmg"
