#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
nice -n 15 swift build -j 3
bin=$(swift build --show-bin-path)
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
app="$temp/Firestone AI 实验.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" dist
grep -v 'FirestoneUIPrototypeApp.swift.o' "$bin/FirestoneUIPrototype.product/Objects.LinkFileList" | sed "s/^'//;s/'\$//" > "$temp/objects"
swiftc -parse-as-library -target "$(uname -m)-apple-macosx13.0" -I "$bin/Modules" AITrainer/lab.swift \
  -Xlinker -filelist -Xlinker "$temp/objects" -o "$app/Contents/MacOS/FirestoneAILab"
plist="$app/Contents/Info.plist"
cp Info.plist "$plist"
plutil -remove CFBundleURLTypes "$plist"
plutil -replace CFBundleExecutable -string FirestoneAILab "$plist"
plutil -replace CFBundleIdentifier -string com.firestone.ui-prototype.ailab "$plist"
for name in CFBundleDisplayName CFBundleName; do
    plutil -replace "$name" -string "Firestone AI 实验" "$plist"
done
cp Sources/FirestoneUIPrototype/Resources/AppIcon.icns "$app/Contents/Resources/"
cp -R "$bin/FirestoneUIPrototype_FirestoneUIPrototype.bundle" "$app/Contents/Resources/"
identity="${FIRESTONE_LAB_SIGN_IDENTITY:--}"
codesign --force --deep --sign "$identity" "$app"
codesign --verify --deep --strict "$app"
"$app/Contents/MacOS/FirestoneAILab" --check
ditto "$app" "dist/Firestone AI 实验.app"
codesign --verify --deep --strict "dist/Firestone AI 实验.app"
