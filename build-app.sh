#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
BIN=$(swift build -c release --show-bin-path)
APP="dist/Firestone.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/FirestoneUIPrototype" "$APP/Contents/MacOS/Firestone"
cp "Info.plist" "$APP/Contents/Info.plist"
cp "Sources/FirestoneUIPrototype/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
RB="$BIN/FirestoneUIPrototype_FirestoneUIPrototype.bundle"
if [ -d "$RB" ]; then
  cp -R "$RB" "$APP/Contents/Resources/"
fi
codesign --force --deep --sign - "$APP"
echo "Built $APP"
