#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dir="$HOME/Library/Application Support/FirestoneUIPrototype/bg-engine"
mkdir -p "$dir"
npm ci --ignore-scripts --no-fund --no-audit
node_modules/@esbuild/darwin-arm64/bin/esbuild entry.js --bundle --platform=browser --format=iife --outfile="$dir/engine.js.tmp"
curl -fsSL --compressed https://static.zerotoheroes.com/data/cards/cards_enUS.gz.json -o "$dir/cards.json.tmp"
node -e 'const c=JSON.parse(require("fs").readFileSync(process.argv[1])); if(!Array.isArray(c)||!c.some(i=>i.id==="CS2_122"))process.exit(1)' "$dir/cards.json.tmp"
mv "$dir/cards.json.tmp" "$dir/cards.json"
mv "$dir/engine.js.tmp" "$dir/engine.js"
