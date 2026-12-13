#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
bin=$(swift build -c release --show-bin-path)
mkdir -p dist
stage=$(mktemp -d "dist/.build-XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/SideAgents.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/SideAgents" "$app/Contents/MacOS/"
cp Sources/SideAgents/Translations.json "$app/Contents/Resources/"
cp Resources/Info.plist "$app/Contents/"
if [[ -n "${BUNDLE_ID:-}" ]]; then
    plutil -replace CFBundleIdentifier -string "$BUNDLE_ID" "$app/Contents/Info.plist"
fi
plutil -lint "$app/Contents/Info.plist"
swift Tools/Icon.swift "$stage/SideAgents.iconset"
iconutil -c icns "$stage/SideAgents.iconset" -o "$app/Contents/Resources/SideAgents.icns"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
if [[ -e dist/SideAgents.app ]]; then
    mv dist/SideAgents.app "$stage/previous.app"
fi
mv "$app" dist/SideAgents.app
echo "Built $PWD/dist/SideAgents.app"
