#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
bin=$(swift build -c release --show-bin-path)
mkdir -p dist
stage=$(mktemp -d "dist/.build-XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/AgentBar.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/AgentBar" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
if [[ -n "${BUNDLE_ID:-}" ]]; then
    plutil -replace CFBundleIdentifier -string "$BUNDLE_ID" "$app/Contents/Info.plist"
fi
plutil -lint "$app/Contents/Info.plist"
swift Tools/Icon.swift "$stage/AgentBar.iconset"
iconutil -c icns "$stage/AgentBar.iconset" -o "$app/Contents/Resources/AgentBar.icns"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
if [[ -e dist/AgentBar.app ]]; then
    mv dist/AgentBar.app "$stage/previous.app"
fi
mv "$app" dist/AgentBar.app
echo "Built $PWD/dist/AgentBar.app"
