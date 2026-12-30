#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
out="${1:?pass an unused absolute output path outside the repository}"
case "${2:-shop}" in
  shop) source=formation_probe.swift ;;
  position) source=position_trials.swift ;;
  *) echo "Expected shop or position" >&2; exit 1 ;;
esac
[[ "$out" = /* && ! -e "$out" && ! -L "$out" ]]
if pgrep -x Hearthstone >/dev/null; then
    python3 -c "import sys; sys.path.insert(0, 'AITrainer'); from recruit import check_scene; check_scene()"
fi
nice -n 15 swift build -j 2
bin=$(swift build --show-bin-path)
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
grep -v 'FirestoneUIPrototypeApp.swift.o' "$bin/FirestoneUIPrototype.product/Objects.LinkFileList" | sed "s/^'//;s/'\$//" > "$temp/objects"
cp "AITrainer/$source" "$temp/main.swift"
nice -n 15 swiftc -target "$(uname -m)-apple-macosx13.0" -I "$bin/Modules" "$temp/main.swift" AITrainer/actions.swift AITrainer/phase_trace.swift \
  -Xlinker -filelist -Xlinker "$temp/objects" -o "$out"
