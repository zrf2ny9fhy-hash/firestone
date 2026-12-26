#!/bin/bash
# Replace only Firestone, after a tested build. Keep the old bundle for recovery.
set -euo pipefail
cd "$(dirname "$0")/.."
installed=/Applications/Firestone.app
app=dist/Firestone.app
codesign --verify --deep --strict "$app"
codesign -dv "$app" 2>&1 | grep 'Signature size' >/dev/null
[[ "$(codesign -dv "$app" 2>&1 | grep TeamIdentifier)" == "$(codesign -dv "$installed" 2>&1 | grep TeamIdentifier)" ]]
stage=$(mktemp -d /Applications/.firestone-update.XXXXXX)
ditto "$app" "$stage/Firestone.app"
codesign --verify --deep --strict "$stage/Firestone.app"
pid=$(pgrep -x Firestone || true)
if [[ -n "$pid" ]]; then
    [[ "$(ps -p "$pid" -o comm=)" == "$installed/Contents/MacOS/Firestone" ]]
    swift -e 'import AppKit; guard let app=NSRunningApplication(processIdentifier:Int32(CommandLine.arguments[1])!), app.bundleIdentifier == "com.firestone.ui-prototype", app.terminate() else {exit(1)}' "$pid"
    for ((i=0;i<40;i++)); do if ! kill -0 "$pid" 2>/dev/null; then break; fi; sleep .25; done
    if kill -0 "$pid" 2>/dev/null; then exit 1; fi
fi
mv "$installed" "$stage/previous.app"
if ! mv "$stage/Firestone.app" "$installed"; then
    mv "$stage/previous.app" "$installed"
    open -g "$installed"
    exit 1
fi
open -g "$installed"
sleep 5
scripts/verify-installed.sh
mv "$stage/previous.app" "$(mktemp -d)/previous.app"
rmdir "$stage"
