"""Stream old local Power events to the offline Swift parser. Never export raw logs."""
from datetime import datetime, timedelta
import json
from pathlib import Path
import re
import sys

from recruit import check_scene

CREATE = "GameState.DebugPrintPower() - CREATE_GAME"
MODE = "GameState.DebugPrintGame() - GameType="
VERSION = "GameState.DebugPrintGame() - BuildNumber="


def candidates(records):
    segment = []
    stamp = 0
    for record in records:
        if record.get("source") != "power":
            continue
        for line in record.get("lines") or ():
            if not line[18:].startswith(" GameState.DebugPrint") or "\n" in line or "\r" in line:
                continue
            if line[19:].strip() == CREATE:
                if segment:
                    yield stamp, segment
                segment = [line]
            elif segment:
                segment.append(line)
            if segment:
                stamp = max(stamp, record["recorded"])
    if segment:
        yield stamp, segment


def keep(found, stamp, segment, build):
    modes = {line.split(MODE)[1].split()[0] for line in segment if MODE in line}
    builds = {line.split(VERSION)[1].split()[0] for line in segment if VERSION in line}
    if modes != {"GT_BATTLEGROUNDS"} or builds != {build}:
        return
    key = segment[0][2:18]
    if not re.fullmatch(r"\d\d:\d\d:\d\d\.\d{7}", key):
        return
    # Repeated diagnostic snapshots can contain the same start. Never join fragments.
    if key not in found or len(found[key][1]) < len(segment):
        found[key] = stamp, segment


def stream(folder, build):
    found = {}
    for path in sorted(folder.glob("*.jsonl")):
        check_scene()
        if path.is_symlink() or not path.is_file():
            continue
        with path.open() as f:
            for stamp, segment in candidates(map(json.loads, f)):
                keep(found, stamp, segment, build)
    if not found:
        raise ValueError("no matching archive segments")
    print(json.dumps(dict(through=max(x[0] for x in found.values()), count=len(found))))
    for stamp, segment in sorted(found.values(), key=lambda pair: pair[0]):
        check_scene()
        date = datetime(2001, 1, 1)+timedelta(seconds=stamp)
        print(date.strftime("Hearthstone_%Y_%m_%d_00_00_00"))
        for line in segment:
            print(line.rstrip())


if __name__ == "__main__":
    if sys.stdout.isatty():
        raise SystemExit("Use recruit.sh BUILD --archives")
    try:
        stream(Path.home()/"Library/Application Support/Emberstone/Diagnostics-v1",
               sys.argv[1].split(".")[-1])
    except (OSError, ValueError, TypeError, KeyError, IndexError):
        raise SystemExit("Cannot read local archived events safely")
