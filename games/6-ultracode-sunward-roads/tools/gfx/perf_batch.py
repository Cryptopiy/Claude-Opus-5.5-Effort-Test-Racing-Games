#!/usr/bin/env python3
"""Runs the fixed benchmark set of the police task one after another and prints a table.

  python tools/gfx/perf_batch.py <tag> [name ...]      (no names = all)

Each run is `--qa=drive` in a window with vsync off; reports land in qa_output/police/perf/<tag>/<name>.json and
the summary in qa_output/police/perf/<tag>/summary.txt (written after every run, so a detached batch can be polled).
Extra user arguments for every run can be passed through the PERF_EXTRA environment variable (space separated).
"""
import json
import os
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SET = ["--set=fullscreen=false", "--set=vsync=false", "--set=render_scale=1.0"]
RUNS = [
    ("ring_1080_high", "1920x1080", ["--qa=drive", "--road=ring", "--speed=110", "--minutes=3.2", "--set=quality=2"]),
    ("ring_900_q2", "1600x900", ["--qa=drive", "--road=ring", "--speed=110", "--minutes=3.2", "--set=quality=2"]),
    ("city_900_q2", "1600x900", ["--qa=drive", "--road=rt_night_run", "--speed=60", "--minutes=3", "--set=quality=2"]),
    ("city_1080_high", "1920x1080", ["--qa=drive", "--road=rt_night_run", "--speed=60", "--minutes=3", "--set=quality=2"]),
]


def main():
    tag = sys.argv[1]
    names = sys.argv[2:]
    extra = os.environ.get("PERF_EXTRA", "").split()
    out = os.path.join(ROOT, "qa_output", "police", "perf", tag)
    os.makedirs(out, exist_ok=True)
    rows = []
    for name, res, args in RUNS:
        if names and name not in names:
            continue
        rep = "res://qa_output/police/perf/%s/%s.json" % (tag, name)
        log = "qa_output/police/perf/%s/%s.log" % (tag, name)
        cmd = [sys.executable, os.path.join(ROOT, "tools", "gfx", "gd.py"), "420", log, "--resolution", res, "--",
               "--report=" + rep] + args + SET + extra
        env = dict(os.environ, GD_QUIET="1")
        subprocess.run(cmd, cwd=ROOT, env=env, capture_output=True)
        path = os.path.join(out, name + ".json")
        if os.path.exists(path):
            with open(path, encoding="utf-8") as f:
                r = json.load(f)
            rows.append("%-16s avg %6.1f  median %6.1f  p5 %6.1f  p1 %6.1f  worst %5.1f ms  over33 %d  mem %.0f MB  %.2f km" % (
                name, r.get("avg_fps", 0), r.get("median_fps", 0), r.get("p5_fps", 0), r.get("p1_fps", 0),
                r.get("worst_frame_ms", 0), r.get("frames_over_33ms", 0), r.get("mem_end_mb", 0), r.get("distance_km", 0)))
        else:
            rows.append("%-16s NO REPORT (see %s)" % (name, log))
        with open(os.path.join(out, "summary.txt"), "w", encoding="utf-8") as f:
            f.write("\n".join(rows) + "\n")
    with open(os.path.join(out, "summary.txt"), "a", encoding="utf-8") as f:
        f.write("DONE\n")
    print("\n".join(rows))


if __name__ == "__main__":
    main()
