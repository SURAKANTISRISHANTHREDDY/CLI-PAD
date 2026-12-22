#!/bin/bash
# Builds build/EdgeTouch.app. Set SIGN_IDENTITY to a Developer ID or Apple Development
# certificate so macOS keeps your permission grants between rebuilds.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
APP=build/EdgeTouch.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/EdgeTouch" "$APP/Contents/MacOS/"
cp Sources/EdgeTouch/Resources/Info.plist "$APP/Contents/"
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$APP"
echo "Built $APP"
