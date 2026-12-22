#!/bin/bash
# Builds build/EdgeTouch.app. Set SIGN_IDENTITY to a Developer ID or Apple Development
# certificate so macOS keeps your permission grants between rebuilds.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
APP=build/EdgeTouch.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/EdgeTouch" "$APP/Contents/MacOS/"
cp Sources/EdgeTouch/Resources/Info.plist "$APP/Contents/"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --options runtime --sign "${SIGN_IDENTITY:-D43A25B237125C15DCFD71DEF49A41EE61149F33}" "$APP"
echo "Built $APP"
