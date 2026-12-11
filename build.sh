#!/bin/bash
# Builds build/Repaper.app from source.
#
#   ./build.sh              build only
#   ./build.sh --install    build, then replace /Applications/Repaper.app
#
# Set VERSION to stamp a version number into the app:
#
#   VERSION=1.2.0 ./build.sh
#
# The release workflow does that with the version from the git tag.
#
# The app is signed ad-hoc ("sign to run locally"), which is all a local build
# needs. No Apple Developer account is required.

set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Repaper"
BUNDLE_ID="io.github.akshat9910.Repaper"
BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"
PRODUCT="$BUILD_DIR/Build/Products/Release/$APP_NAME.app"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"

# "generic/platform=macOS" makes a universal app: one that runs on both Apple
# Silicon and Intel Macs.
BUILD_ARGS=(
    -project "$APP_NAME.xcodeproj"
    -scheme "$APP_NAME"
    -configuration Release
    -derivedDataPath "$BUILD_DIR"
    -destination "generic/platform=macOS"
)
if [ -n "${VERSION:-}" ]; then
    BUILD_ARGS+=("MARKETING_VERSION=$VERSION" "CURRENT_PROJECT_VERSION=$VERSION")
fi

echo "==> Compiling (release)"
xcodebuild "${BUILD_ARGS[@]}" build -quiet

if [ ! -x "$PRODUCT/Contents/MacOS/$APP_NAME" ]; then
    echo "error: $PRODUCT was not produced" >&2
    exit 1
fi

echo "==> Assembling $APP"
rm -rf "$APP"
# ditto keeps the code signature intact; a plain `cp -R` can break it.
ditto "$PRODUCT" "$APP"

echo "==> Checking the bundle"
codesign --verify --deep --strict "$APP" && echo "    signature ok"
echo "    version: $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
echo "    runs on: $(lipo -archs "$APP/Contents/MacOS/$APP_NAME")"

if [ "${1:-}" = "--install" ]; then
    echo "==> Installing to $INSTALL_DIR"
    # Ask a running copy to quit first, so it can be replaced.
    if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
        echo "    asking the running copy to quit"
        osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
        for _ in $(seq 1 20); do
            pgrep -x "$APP_NAME" >/dev/null 2>&1 || break
            sleep 0.5
        done
    fi
    if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
        echo "    it did not quit; stopping it"
        pkill -x "$APP_NAME" 2>/dev/null || true
        sleep 1
    fi
    mkdir -p "$INSTALL_DIR"
    rm -rf "$INSTALL_DIR/$APP_NAME.app"
    ditto "$APP" "$INSTALL_DIR/$APP_NAME.app"
    echo "    installed: $INSTALL_DIR/$APP_NAME.app"
    echo ""
    echo "Launch with:  open -a $APP_NAME"
    echo "Then look for the picture icon in your menu bar."
else
    echo ""
    echo "Built: $APP"
    echo "Run with:      open $APP"
    echo "Install with:  ./build.sh --install"
fi
