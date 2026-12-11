#!/usr/bin/env python3
"""Load time from launch to the first driven frame, for this project and a baseline checkout, alternating runs.

  python tools/gfx/load_time.py <baseline project dir> [runs=3]

Each run starts the game windowed (1600x900, quality 2) with `--qa=drive` on the Ring and measures the wall time
from the process start until the QA director prints its first status line (5 s into the drive), minus those 5 s.
Prints every run and the medians; writes qa_output/rally/load_time.txt.
"""
import os
import statistics
import subprocess
import sys
import time

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
GODOT = os.environ.get("GODOT", r"W:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe")
ARGS = ["--audio-driver", "Dummy", "--resolution", "1600x900", "--", "--qa=drive", "--road=ring", "--speed=80",
        "--minutes=0.3", "--set=quality=2", "--set=fullscreen=false", "--set=vsync=false"]


def one(root, log):
    t0 = time.time()
    with open(log, "w", encoding="utf-8", errors="replace") as f:
        p = subprocess.Popen([GODOT, "--path", root] + ARGS, stdout=f, stderr=subprocess.STDOUT, cwd=root)
        found = None
        while p.poll() is None and time.time() - t0 < 240:
            time.sleep(0.05)
            if found is None:
                with open(log, encoding="utf-8", errors="replace") as g:
                    if '[qa] {"' in g.read():
                        found = time.time() - t0 - 5.0
        if p.poll() is None:
            subprocess.run(["taskkill", "/F", "/T", "/PID", str(p.pid)], capture_output=True)
    return found


def main():
    base = os.path.abspath(sys.argv[1])
    runs = int(sys.argv[2]) if len(sys.argv) > 2 else 3
    out = os.path.join(ROOT, "qa_output", "rally")
    os.makedirs(out, exist_ok=True)
    res = {"base": [], "new": []}
    lines = []
    for i in range(runs):
        for tag, root in (("base", base), ("new", ROOT)):
            t = one(root, os.path.join(out, "load_%s_%d.log" % (tag, i)))
            res[tag].append(t)
            lines.append("%s run %d: %s" % (tag, i, "no drive" if t is None else "%.1f s" % t))
            print(lines[-1], flush=True)
    for tag in res:
        ok = [t for t in res[tag] if t is not None]
        lines.append("%s median %.1f s" % (tag, statistics.median(ok) if ok else -1))
    with open(os.path.join(out, "load_time.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    print("\n".join(lines[-2:]))


if __name__ == "__main__":
    main()
