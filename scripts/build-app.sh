#!/bin/bash
# Builds dist/Breve.app and dist/Breve.dmg. Usage: scripts/build-app.sh [version]
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:-0.1.0}"
app=dist/Breve.app

swift build -c release --product Breve
bin="$(swift build -c release --show-bin-path)"

rm -rf dist
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Breve" "$app/Contents/MacOS/"
strip -x "$app/Contents/MacOS/Breve"
cp Resources/Info.plist "$app/Contents/"
cp -R LICENSE THIRD_PARTY.md Resources/licenses "$app/Contents/Resources/"
plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$version" "$app/Contents/Info.plist"

swift scripts/make-icon.swift .build/AppIcon.iconset
iconutil -c icns .build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"

# "-" signs without a paid Apple certificate. Set SIGN_IDENTITY to use one.
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  codesign --force --options runtime --timestamp --entitlements Resources/Breve.entitlements --sign "$SIGN_IDENTITY" "$app"
else
  codesign --force --sign - "$app"
fi
codesign --verify --strict "$app"

stage="$(mktemp -d)"
cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname Breve -srcfolder "$stage" -format UDZO -ov dist/Breve.dmg
rm -rf "$stage"
echo "Built $app ($version) and dist/Breve.dmg"
