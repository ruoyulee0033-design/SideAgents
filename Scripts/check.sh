#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift test
./Scripts/build-app.sh
codesign --verify --strict --verbose dist/SideAgents.app
test -s dist/SideAgents.app/Contents/Resources/SideAgents.icns
cmp Sources/SideAgents/Translations.json dist/SideAgents.app/Contents/Resources/Translations.json
