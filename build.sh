#!/bin/sh
# Builds build/LampBar.app with the lamp command line tool inside.
set -eu
cd "$(dirname "$0")"

swift build -c release
bin=$(swift build -c release --show-bin-path)
app=build/LampBar.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
cp AppIcon.icns "$app/Contents/Resources/"
cp "$bin/LampBar" "$app/Contents/MacOS/"
cp "$bin/lamp" "$app/Contents/Helpers/"
cp Info.plist "$app/Contents/"

# A real identity keeps the Bluetooth permission between builds; "-" makes macOS ask again.
identity=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ { print $2; exit }')}
codesign --force --sign "${identity:--}" "$app/Contents/Helpers/lamp"
codesign --force --sign "${identity:--}" "$app"
echo "Built $app"
