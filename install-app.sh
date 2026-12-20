#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./build-app.sh
DEST="/Applications/Firestone.app"
pkill -f "$DEST/Contents/MacOS/Firestone" >/dev/null 2>&1 || true
sleep 1
rm -rf "$DEST"
ditto dist/Firestone.app "$DEST"
codesign --verify --deep --strict "$DEST"
echo "Installed $DEST"
