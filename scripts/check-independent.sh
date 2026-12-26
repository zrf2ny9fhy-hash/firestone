#!/bin/bash
# Offline by default. --personal reads local records without sending them.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build >&2
bin=$(swift build --show-bin-path)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
ln -s "$bin/FirestoneUIPrototype_FirestoneUIPrototype.bundle" "$tmp/"
grep -v 'FirestoneUIPrototypeApp.swift.o' "$bin/FirestoneUIPrototype.product/Objects.LinkFileList" > "$tmp/objects"
swiftc -parse-as-library -target "$(uname -m)-apple-macosx13.0" -I "$bin/Modules" \
  scripts/check-independent.swift -Xlinker -filelist -Xlinker "$tmp/objects" -o "$tmp/check"
"$tmp/check" --ui-check --integration-check "$@"
