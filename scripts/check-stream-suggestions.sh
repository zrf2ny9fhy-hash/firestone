#!/bin/bash
# Standalone offline test using only generated CoreGraphics fixtures and macOS Vision.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
src=Sources/FirestoneUIPrototype
swiftc -target "$(uname -m)-apple-macosx13.0" "$src/StreamSamples.swift" "$src/StreamSuggestion.swift" \
    scripts/check-stream-suggestions.swift -o "$tmp/check"
"$tmp/check"
