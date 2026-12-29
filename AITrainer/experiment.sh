#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
root="$HOME/Library/Application Support/FirestoneUIPrototype"
dir="${1:-$root/AITrainer/$(date +%Y%m%d-%H%M%S)}"
if pgrep -x Hearthstone >/dev/null; then
    log=$(ls -t /Applications/Hearthstone/Logs/Hearthstone_*/LoadingScreen.log 2>/dev/null | head -1 || true)
    mode=$(sed -n 's/.*currMode=\([A-Z_]*\).*/\1/p' "$log" 2>/dev/null | tail -1 || true)
    case "$mode" in
        GAMEPLAY*|LOADING|""|FATAL_ERROR) echo "请在炉石大厅或退出游戏后运行实验"; exit 1 ;;
    esac
fi
mkdir -p "$dir"
[[ ! -e "$dir/train.jsonl" ]] || { echo "请使用新的实验目录"; exit 1; }
bin=$(swift build --show-bin-path)
nice -n 15 swift build -j 3
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
grep -v 'FirestoneUIPrototypeApp.swift.o' "$bin/FirestoneUIPrototype.product/Objects.LinkFileList" | sed "s/^'//;s/'\$//" > "$temp/objects"
cp AITrainer/export.swift "$temp/main.swift"
swiftc -target "$(uname -m)-apple-macosx13.0" -I "$bin/Modules" "$temp/main.swift" AITrainer/position.swift \
  -Xlinker -filelist -Xlinker "$temp/objects" -o "$temp/export"
nice -n 15 "$temp/export" "$root" "$dir" "${2:-}"
nice -n 15 python3 AITrainer/benchmark.py "$dir"
if [[ -f "$dir/positions.jsonl" ]]; then
    python3 AITrainer/report.py "$dir" "$root/cards-zhCN-v1.json"
fi
echo "$dir"
