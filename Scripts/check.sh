#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift test
./Scripts/build-app.sh
codesign --verify --strict --verbose dist/AgentBar.app
test -s dist/AgentBar.app/Contents/Resources/AgentBar.icns
