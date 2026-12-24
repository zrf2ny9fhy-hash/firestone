#!/bin/bash
# Verify the executable actually mapped by the running app after replacing a bundle.
# ps and NSRunningApplication may report the original path for a renamed backup.
set -euo pipefail
cd "$(dirname "$0")/.."
app=/Applications/Firestone.app
bin="$app/Contents/MacOS/Firestone"
codesign --verify --deep --strict "$app"
for key in CFBundleShortVersionString CFBundleVersion; do
  want=$(plutil -extract "$key" raw Info.plist)
  actual=$(plutil -extract "$key" raw "$app/Contents/Info.plist")
  [[ "$actual" == "$want" ]] || { echo "$key mismatch" >&2; exit 1; }
done
cmp dist/Firestone.app/Contents/MacOS/Firestone "$bin"
pid=$(pgrep -x Firestone || true)
[[ "$pid" =~ ^[0-9]+$ ]] || { echo "Expected one running Firestone process" >&2; exit 1; }
inode=$(stat -f %i "$bin")
if ! lsof -a -p "$pid" -d txt -Fin | awk -v path="n$bin" -v expected="i$inode" '
  /^i/ { inode=$0 }
  $0==path && inode==expected { found=1 }
  END { exit !found }
'; then
  echo "Firestone PID $pid is not running the installed executable. Relaunch Firestone and check again." >&2
  exit 1
fi
echo "PASS Firestone build $actual PID $pid matches the signed app and installed executable (inode $inode)"
