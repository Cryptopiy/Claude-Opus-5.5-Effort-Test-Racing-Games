#!/usr/bin/env python3
"""Run the Godot console binary with a hard timeout and a log file (graphics task helper).

  python tools/gfx/gd.py <timeout_s> <log path> <godot args...>

Kills the whole process tree on timeout (the console wrapper starts the real engine as a child).
Prints the exit status and the lines of the log that matter (errors, [qa] lines) to stdout.
"""
import os
import subprocess
import sys
import time

GODOT = r"W:\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def main():
    timeout = float(sys.argv[1])
    log = os.path.join(ROOT, sys.argv[2])
    args = sys.argv[3:]
    os.makedirs(os.path.dirname(log), exist_ok=True)
    t0 = time.time()
    with open(log, "wb") as f:
        p = subprocess.Popen([GODOT, "--path", ROOT, "--audio-driver", "Dummy"] + args, stdout=f, stderr=subprocess.STDOUT, cwd=ROOT)
        try:
            code = p.wait(timeout=timeout)
            status = "exit %d" % code
        except subprocess.TimeoutExpired:
            subprocess.run(["taskkill", "/T", "/F", "/PID", str(p.pid)], capture_output=True)
            status = "TIMEOUT (killed)"
    print("[gd] %s after %.1f s -> %s" % (status, time.time() - t0, sys.argv[2]))
    quiet = os.environ.get("GD_QUIET", "") != ""
    with open(log, encoding="utf-8", errors="replace") as f:
        lines = f.read().splitlines()
    keys = ("ERROR", "WARNING", "error:", "FAIL", "CHECK_OK", "_OK", "PASS", "[qa] avg", "[qa] done", "[bench]", "fps at", "teleports bad", "roadcheck total")
    shown = 0
    for ln in lines:
        if any(k in ln for k in keys):
            if not quiet or "ERROR" in ln or "FAIL" in ln:
                print(ln[:300])
                shown += 1
                if shown > 60:
                    print("... (more in the log)")
                    break


if __name__ == "__main__":
    main()
