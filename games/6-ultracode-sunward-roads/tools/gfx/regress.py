"""Runs the regression suite of the graphics task and prints one summary block per test.

  python tools/gfx/regress.py [name ...]      (no names = all)

Every run is windowed, silent and wrapped in a timeout (tools/gfx/gd.py conventions). Logs go to
qa_output/gfx/regress/<name>.log. A test counts as suspicious when its log has FAIL / SCRIPT ERROR /
SHADER ERROR lines or it timed out; the summary shows those lines and the tail of the log.
"""
import os
import re
import subprocess
import sys
import time

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
GODOT = os.environ.get("GODOT", r"W:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe")
SET = ["--set=quality=2", "--set=fullscreen=false", "--set=vsync=false", "--set=render_scale=1.0"]
WIN = ["--resolution", "1280x720"]

TESTS = [
    ("check_scripts", 180, ["--headless", "res://tools/check_scripts.tscn"]),
    ("env_regression", 900, WIN + ["res://tools/tests/env_regression_test.tscn", "--", "--env-test=all"]),
    ("final_validation", 1500, WIN + ["res://tools/tests/final_validation.tscn"]),
    ("roadcheck", 900, WIN + ["--", "--qa=roadcheck"] + SET),
    ("teleports", 900, WIN + ["--", "--qa=teleports"] + SET),
    ("fix2_world_verify", 900, WIN + ["res://tools/tests/fix2_world_verify.tscn"]),
    ("fix4_settlements_verify", 900, WIN + ["res://tools/tests/fix4_settlements_verify.tscn"]),
    ("dressing_proplib", 600, WIN + ["res://tools/tests/dressing_proplib_test.tscn"]),
    ("dressing_rules", 600, WIN + ["res://tools/tests/dressing_rules_test.tscn"]),
    ("dressing_far_lod", 600, WIN + ["res://tools/tests/dressing_far_lod_test.tscn"]),
    ("dressing_rock_drive", 900, WIN + ["res://tools/tests/dressing_rock_drive_test.tscn"]),
    ("traffic_lodswap", 900, WIN + ["res://tools/tests/traffic_test.tscn", "--", "--scenario=lodswap"]),
    ("traffic_lights", 900, WIN + ["res://tools/tests/traffic_test.tscn", "--", "--scenario=lights"]),
    ("pedestrians", 1500, WIN + ["res://tools/tests/pedestrians_verify.tscn", "--", "--part=all"]),
]
BAD = re.compile(r"FAIL|SCRIPT ERROR|SHADER ERROR|Parse Error|Invalid call|Invalid access|Cannot call|Nonexistent")
NOISE = re.compile(r"leaked|ObjectDB|at: |^\s*$|RID allocations|Orphan StringName")


def run(name, timeout, args):
    out_dir = os.path.join(ROOT, "qa_output", "gfx", "regress")
    os.makedirs(out_dir, exist_ok=True)
    log = os.path.join(out_dir, name + ".log")
    cmd = [GODOT, "--path", ROOT, "--audio-driver", "Dummy"] + args
    t0 = time.time()
    timed_out = False
    with open(log, "w", encoding="utf-8", errors="replace") as f:
        p = subprocess.Popen(cmd, stdout=f, stderr=subprocess.STDOUT, cwd=ROOT)
        try:
            code = p.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            timed_out = True
            subprocess.run(["taskkill", "/F", "/T", "/PID", str(p.pid)], capture_output=True)
            code = -1
    with open(log, encoding="utf-8", errors="replace") as f:
        lines = [ln.rstrip() for ln in f]
    bad = [ln for ln in lines if BAD.search(ln)]
    tail = [ln for ln in lines if not NOISE.search(ln)][-4:]
    state = "TIMEOUT" if timed_out else ("SUSPECT" if bad or code != 0 else "ok")
    print("=== %-24s %-7s exit %d  %.0f s  bad lines %d" % (name, state, code, time.time() - t0, len(bad)))
    for ln in bad[:6]:
        print("   ! " + ln[:220])
    for ln in tail:
        print("   | " + ln[:220])
    sys.stdout.flush()
    return state == "ok"


def main():
    names = sys.argv[1:]
    ok = True
    for name, timeout, args in TESTS:
        if names and name not in names:
            continue
        ok = run(name, timeout, args) and ok
    print("REGRESS_OK" if ok else "REGRESS_SUSPECT")


if __name__ == "__main__":
    main()
