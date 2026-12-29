#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
root="$HOME/Library/Application Support/FirestoneUIPrototype"
folder="$root/AITrainer/recruit-$(date +%Y%m%d-%H%M%S)"
if pgrep -x Hearthstone >/dev/null; then
    log=$(ls -t /Applications/Hearthstone/Logs/Hearthstone_*/LoadingScreen.log 2>/dev/null | head -1 || true)
    mode=$(sed -nE 's/.*(currMode|nextMode)=([A-Z_]*).*/\2/p' "$log" 2>/dev/null | tail -1 || true)
    case "$mode" in
        GAMEPLAY*|LOADING|""|FATAL_ERROR) echo "请在炉石大厅或退出后训练"; exit 2 ;;
    esac
fi
mkdir -p "$root/AITrainer"
mkdir "$folder"
echo "$folder"
nice -n 15 swift build -j 3
bin=$(swift build --show-bin-path)
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
grep -v 'FirestoneUIPrototypeApp.swift.o' "$bin/FirestoneUIPrototype.product/Objects.LinkFileList" | sed "s/^'//;s/'\$//" > "$temp/objects"
cp AITrainer/recruit.swift "$temp/main.swift"
nice -n 15 swiftc -target "$(uname -m)-apple-macosx13.0" -I "$bin/Modules" "$temp/main.swift" AITrainer/actions.swift AITrainer/phase_trace.swift \
  -Xlinker -filelist -Xlinker "$temp/objects" -o "$temp/export"
if [[ "${2:-}" == "--archives" ]]; then
    nice -n 15 python3 AITrainer/archive_power.py "$1" | nice -n 15 "$temp/export" "$folder" "$@"
else
    nice -n 15 "$temp/export" "$folder" "$@"
fi
nice -n 15 python3 AITrainer/recruit_catalog.py "$folder" "$root/AITrainer/catalogs"
nice -n 15 python3 AITrainer/phase_one.py "$folder"
nice -n 15 python3 AITrainer/recruit.py "$folder"
nice -n 15 python3 AITrainer/recruit_report.py "$folder"
nice -n 15 python3 AITrainer/actions.py "$folder"
nice -n 15 python3 AITrainer/action_review.py "$folder"
nice -n 15 python3 AITrainer/operations.py "$folder"
nice -n 15 python3 AITrainer/operations_review.py "$folder"
nice -n 15 python3 AITrainer/budget.py "$folder"
nice -n 15 python3 AITrainer/phase_one.py "$folder" --render
