"""Keep this check free of PyTorch and database imports."""
from pathlib import Path
import re
import subprocess
import sys


def busy(log):
    matches = re.findall(rb"\b(currMode|nextMode)=([A-Z0-9_]+)", log)
    if not matches:
        return True
    # A transition out of combat is not complete until currMode changes.
    for key, scene in reversed(matches):
        if scene.startswith((b"GAMEPLAY", b"LOADING", b"FATAL_ERROR", b"UNKNOWN")):
            return True
        if key == b"currMode":
            return False
    return True


def check_scene():
    if sys.platform != "darwin":
        return
    result = subprocess.run(["pgrep", "-x", "Hearthstone"], stdout=subprocess.DEVNULL)
    if result.returncode == 1:
        return
    if result.returncode != 0:
        raise SystemExit("无法确认炉石进程")
    try:
        path = max(Path("/Applications/Hearthstone/Logs").glob("Hearthstone_*/LoadingScreen.log"),
                   key=lambda x:x.stat().st_mtime_ns)
        with path.open("rb") as f:
            f.seek(max(0, path.stat().st_size - 65536))
            if not busy(f.read()):
                return
    except (OSError,ValueError):
        pass
    raise SystemExit("进入对局或场景不明，已停止。")
