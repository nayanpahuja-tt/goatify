#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
swift build -c release
app="build/Goatify.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/Goatify" "$app/Contents/MacOS/Goatify"
cp Resources/Info.plist "$app/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$app"
echo "Built $app"
