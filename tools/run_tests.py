"""Run the headless rules tests and fail on any test failure OR script error.
(GDScript has no try/except: a crashing test prints SCRIPT ERROR and the runner carries on.)
usage: python tools/run_tests.py"""
import re, subprocess, sys
from pathlib import Path

GODOT = r"D:\AI\tools\godot\Godot_v4.7.2-stable_win64_console.exe"
root = Path(__file__).resolve().parent.parent
out = subprocess.run([GODOT, "--headless", "--path", str(root), "--script", "res://tests/run_tests.gd"],
                     capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=600)
text = out.stdout + out.stderr
errors = [l for l in text.splitlines() if "SCRIPT ERROR" in l or l.startswith("FAIL")]
for l in text.splitlines():
    if l.startswith("FAIL") or "SCRIPT ERROR" in l or "   at: " in l:
        print(l)
m = re.search(r"(\d+) passed, (\d+) failed", text)
print(m.group(0) if m else "no summary (runner crashed)")
sys.exit(1 if errors or not m or int(m.group(2)) else 0)
