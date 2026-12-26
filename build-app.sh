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
cp "tools/personal_statistics.py" "$APP/Contents/Resources/personal_statistics.py"
cp "Sources/FirestoneUIPrototype/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
RB="$BIN/FirestoneUIPrototype_FirestoneUIPrototype.bundle"
if [ -d "$RB" ]; then
  cp -R "$RB" "$APP/Contents/Resources/"
  # The old snapshot is only a development fixture. Never ship it as live statistics.
  rm -f "$APP/Contents/Resources/$(basename "$RB")/Resources/MetaDecks/meta_decks_live.json"
fi
SIGN_IDENTITY="${FIRESTONE_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development/{print $2; exit}')}"
if [ -n "$SIGN_IDENTITY" ]; then
  codesign --force --deep --sign "$SIGN_IDENTITY" "$APP"
  echo "Signed with stable identity: $SIGN_IDENTITY"
else
  codesign --force --deep --sign - "$APP"
fi
echo "Built $APP"
