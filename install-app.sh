#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
# Only the release maintainer's local clone opts in. Ordinary installs stay local.
if [[ "$(git config --local --get --bool firestone.publishAfterInstall 2>/dev/null || true)" == true ]]; then
    scripts/publish-installed.sh --preflight
    revision=$(git rev-parse HEAD)
    ./build-app.sh
    app=dist/Firestone.app
    for flag in --live-check --settings-check --arena-check --bg-check --overlay-check; do
        if [[ "$flag" == --live-check ]]; then
            "$app/Contents/MacOS/Firestone" --ui-check "$flag"
        else
            "$app/Contents/MacOS/Firestone" --ui-check --integration-check "$flag"
        fi
    done
    [[ "$revision" == "$(git rev-parse HEAD)" && -z "$(git status --porcelain)" ]]
    scripts/install-release.sh
    exec scripts/publish-installed.sh
fi
./build-app.sh
DEST="/Applications/Firestone.app"
pkill -f "$DEST/Contents/MacOS/Firestone" >/dev/null 2>&1 || true
sleep 1
rm -rf "$DEST"
ditto dist/Firestone.app "$DEST"
codesign --verify --deep --strict "$DEST"
echo "Installed $DEST"
