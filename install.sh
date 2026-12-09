#!/bin/bash
# Builds the release version of Repaper and puts it in /Applications.
# Run it from anywhere:  ./install.sh
set -euo pipefail

cd "$(dirname "$0")"

app="build/Build/Products/Release/Repaper.app"
target="/Applications/Repaper.app"

echo "Building Repaper..."
# "generic/platform=macOS" makes a universal app: it runs on Apple Silicon and Intel Macs.
xcodebuild -project Repaper.xcodeproj -scheme Repaper -configuration Release \
    -derivedDataPath build -destination 'generic/platform=macOS' build -quiet

# Quit the running copy, if there is one, so it can be replaced.
osascript -e 'quit app id "io.github.akshat9910.Repaper"' >/dev/null 2>&1 || true
sleep 1

rm -rf "$target"
ditto "$app" "$target"
open "$target"

echo "Installed at $target. Look for the picture icon in your menu bar."
