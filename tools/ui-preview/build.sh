#!/bin/bash
# Builds "JoyCon2Mac+ Preview": the app with fake controllers, no daemon and no driver.
# Its own bundle id keeps its settings apart from the installed app's.
# Usage: tools/ui-preview/build.sh && open -n "build/ui-preview/JoyCon2Mac+ Preview.app" --args -preview pair
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
APP_DIR="$ROOT_DIR/build/ui-preview/JoyCon2Mac+ Preview.app"
PLIST="$APP_DIR/Contents/Info.plist"

mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp -X "$ROOT_DIR"/JoyCon2MacApp/*.png "$APP_DIR/Contents/Resources/"
cp "$ROOT_DIR/JoyCon2MacApp/Info.plist" "$PLIST"
plutil -replace CFBundleIdentifier -string local.joycon2mac.uipreview "$PLIST"
plutil -replace CFBundleName -string "JoyCon2Mac+ Preview" "$PLIST"
plutil -replace CFBundleDisplayName -string "JoyCon2Mac+ Preview" "$PLIST"
plutil -replace CFBundleExecutable -string JoyCon2MacPreview "$PLIST"

swiftc -target arm64-apple-macosx13.0 -DUI_PREVIEW \
    -framework SwiftUI -framework AppKit -framework Combine \
    -framework SystemExtensions -framework UniformTypeIdentifiers \
    "$ROOT_DIR"/JoyCon2MacApp/*.swift "$ROOT_DIR/tools/ui-preview/PreviewData.swift" \
    -o "$APP_DIR/Contents/MacOS/JoyCon2MacPreview"

codesign -s - -f "$APP_DIR" >/dev/null
echo "Built: $APP_DIR"
