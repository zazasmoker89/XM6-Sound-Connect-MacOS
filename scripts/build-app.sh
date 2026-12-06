#!/usr/bin/env bash
# Builds "XM6 Connect.app" into ./build. Run on a Mac with Xcode (or the
# Command Line Tools) installed:  ./scripts/build-app.sh
set -euo pipefail

cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
APP="build/XM6 Connect.app"

# Universal binary (Apple silicon + Intel).
swift build -c "$CONFIG" --arch arm64 --arch x86_64
BIN_DIR="$(swift build -c "$CONFIG" --arch arm64 --arch x86_64 --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/XM6Connect" "$APP/Contents/MacOS/XM6Connect"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Ad-hoc signature so macOS will let the app ask for Bluetooth access.
codesign --force --deep --sign - "$APP"

echo "Built $APP"
echo "Run it with:  open \"$APP\""
