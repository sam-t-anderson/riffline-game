"""Run everything CI runs, on this computer, several at a time (about three minutes on 16+ threads).

    python scripts/check_all.py --godot path/to/godot        # or set GODOT, or have godot on the PATH
    python scripts/check_all.py --only drums,vocals          # just these test plays
    python scripts/check_all.py --skip-plays                 # only the Python, Godot, layout and walk-through tests

The test plays and their skills are read from .github/workflows/ci.yml, so this runs what CI does
(and some more, HERE_ONLY).
Exits with 1 if anything failed, and prints what. The iOS plugin's parser test needs a C++ compiler
(g++ or clang++) and is reported as skipped without one.
"""
from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from concurrent.futures import FIRST_COMPLETED, ThreadPoolExecutor, wait
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HERE_ONLY = [("guitar-capo", "perfect"), ("vocals-harmony", "perfect"),  # left out of CI to save its minutes
             ("guitar-room", "good"), ("vocals-room", "good"), ("guitar-room", "silent"), ("vocals-room", "silent"),
             ("guitar-late", "good"), ("vocals-late", "good"), ("tune-vocals-alone", "good")]
PLAY_SECONDS = 150  # a test play takes about 45 s; a stuck one is stopped


def ci_plays(workflow: str) -> tuple[list[str], list[str]]:
    """(instruments, skills) of the test-play job in ci.yml."""
    matrix = re.search(r"instrument:\s*\[(.*?)\]", workflow, re.S)
    skills = re.search(r"--playtest-skill=([\w,]+)", workflow)
    if not matrix or not skills:
        raise SystemExit("Couldn't find the test plays in .github/workflows/ci.yml")
    return [name.strip().strip("\"'") for name in matrix.group(1).split(",")], skills.group(1).split(",")


def run(command: list[str], seconds: float, env: dict | None = None) -> tuple[int, str]:
    try:
        done = subprocess.run(command, cwd=ROOT, env=env, timeout=seconds, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL)
        return done.returncode, done.stdout.decode("utf-8", "replace")
    except subprocess.TimeoutExpired as late:
        return 124, (late.stdout or b"").decode("utf-8", "replace") + f"\nstopped after {seconds:.0f} s"


def python_tests() -> tuple[bool, str]:
    env = dict(os.environ, PYTHONPATH=str(ROOT / "src"))
    code, out = run([sys.executable, "-m", "pytest", "-q"], 600, env)
    return code == 0, out.strip().splitlines()[-1] if code == 0 else out[-3000:]


def godot_tests(godot: str) -> tuple[bool, str]:
    code, out = run([godot, "--headless", "--path", "godot", "--script", "res://tests/run_tests.gd"], 300)
    bad = [line for line in out.splitlines() if line.startswith("FAIL") or "SCRIPT ERROR" in line]
    last = next((line for line in reversed(out.splitlines()) if "passed" in line), "no result")
    return code == 0 and not bad and "passed" in last, "\n".join([last] + bad[:20])


def screen_sizes() -> list[str]:
    """The sizes check_layout.gd knows, each checked by a Godot of its own."""
    sizes = re.search(r"const SIZES := \[(.*)\]", (ROOT / "godot/tests/check_layout.gd").read_text(encoding="utf-8"))
    return [f"{w}x{h}" for w, h in re.findall(r"Vector2i\((\d+), (\d+)\)", sizes.group(1) if sizes else "")]


def layouts(godot: str, size: str, language: str = "en") -> tuple[bool, str]:
    code, out = run([godot, "--headless", "--audio-driver", "Dummy", "--path", "godot", "--script",
                     "res://tests/check_layout.gd", "--", f"--size={size}", f"--language={language}"], 300)
    lines = out.splitlines()
    found = [line for i, line in enumerate(lines)
             if line.startswith(("LAYOUT", "layout")) or "SCRIPT ERROR" in line or (i and lines[i - 1].startswith("LAYOUT"))]
    return code == 0 and "SCRIPT ERROR" not in out and ", 0 problems" in out and "layout: 0 " not in out, "\n".join(found[-40:]) or out[-1500:]


def flows(godot: str) -> tuple[bool, str]:
    code, out = run([godot, "--headless", "--audio-driver", "Dummy", "--path", "godot", "--script",
                     "res://tests/check_flows.gd"], 120)
    found = [line for line in out.splitlines() if line.startswith(("FAIL", "flows")) or "SCRIPT ERROR" in line]
    return code == 0 and "SCRIPT ERROR" not in out and " 0 failed" in out, "\n".join(found[-20:]) or out[-1500:]


def damage(godot: str, seed: int) -> tuple[bool, str]:
    """Damaged charts, settings and scores. It damages its own, in a folder that's thrown away."""
    with tempfile.TemporaryDirectory() as home:
        env = dict(os.environ, APPDATA=home, XDG_DATA_HOME=home)
        code, out = run([godot, "--headless", "--audio-driver", "Dummy", "--path", "godot", "--script",
                         "res://tests/check_damage.gd", "--", "--charts=80", "--starts=10", f"--seed={seed}"], 200, env)
    case, found = "", []
    for line in out.splitlines():
        if line.startswith("CASE"):
            case = line
        elif "SCRIPT ERROR" in line:
            found.append(f"{case}: {line.strip()}")
    last = next((line for line in reversed(out.splitlines()) if line.startswith("damage")), "it didn't get to the end")
    return code == 0 and not found and last.startswith("damage"), "\n".join([last, *found[:10]])


def parser_test() -> tuple[bool | None, str]:
    compiler = shutil.which("g++") or shutil.which("clang++")
    if compiler is None:
        return None, "no C++ compiler here"
    with tempfile.TemporaryDirectory() as tmp:
        program = str(Path(tmp) / "test_ump.exe")
        code, out = run([compiler, "-std=c++17", "-Wall", "-Wextra", "-Werror", "-Iplugins/apple/src",
                         "plugins/apple/tests/test_ump.cpp", "-o", program], 120)
        if code == 0:
            code, out = run([program], 30)
        return code == 0, out.strip()[-1500:]


def play(godot: str, instrument: str, skill: str, folder: Path) -> tuple[bool, str]:
    report = folder / (re.sub(r"\W", "_", f"{instrument}_{skill}") + ".json")
    _, out = run([godot, "--headless", "--audio-driver", "Dummy", "--path", "godot", "--", f"--playtest={instrument}",
                  f"--playtest-skill={skill}", f"--playtest-fail={'off' if skill == 'silent' else 'normal'}", f"--playtest-out={report}"], PLAY_SECONDS)
    errors = [line for line in out.splitlines() if "SCRIPT ERROR" in line][:3]
    if not report.exists():
        return False, "\n".join(["no report"] + errors + out.splitlines()[-5:])
    code, checked = run([sys.executable, "scripts/check_playtest.py", str(report), instrument, skill], 30)
    return code == 0 and not errors, "\n".join(checked.strip().splitlines() + errors)


def main() -> int:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # (results hold ★ and accents; a Windows console wouldn't take them)
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--godot", default=os.environ.get("GODOT") or shutil.which("godot") or "")
    parser.add_argument("--only", default="", help="test plays to run, comma-separated")
    parser.add_argument("--skip-plays", action="store_true")
    parser.add_argument("--jobs", type=int, default=max(2, min(10, (os.cpu_count() or 4) // 3)),
                        help="test plays at once (too many, and the sound falls behind)")
    options = parser.parse_args()
    if not options.godot:
        raise SystemExit("Where is Godot 4.8? Pass --godot, or set GODOT.")
    instruments, skills = ci_plays((ROOT / ".github/workflows/ci.yml").read_text(encoding="utf-8"))
    if options.only:
        wanted = options.only.split(",")
        instruments = [i for i in instruments if i in wanted]
    plays = [] if options.skip_plays else [
        (i, s) for i in instruments for s in (skills[:1] if i.startswith("band:") else skills)]
    if plays and not options.only:
        plays += HERE_ONLY

    started = time.time()
    failed: list[str] = []
    skipped: list[str] = []
    with tempfile.TemporaryDirectory() as tmp, ThreadPoolExecutor(8) as tests, ThreadPoolExecutor(options.jobs) as pool:
        jobs = {tests.submit(python_tests): "Python tests", tests.submit(godot_tests, options.godot): "Godot tests",
                tests.submit(flows, options.godot): "Walk-throughs",
                **{tests.submit(damage, options.godot, seed): f"Damaged files, seed {seed}" for seed in (1, 2)}, tests.submit(parser_test): "iOS MIDI parser"}
        # Every screen at every size, in the tryout (every text a third longer: godot/scripts/words.gd) and in each
        # language. They keep many processors busy, and the test plays hear in real time: so they start once the
        # plays are over, or a busy computer would make a play miss notes that it hears perfectly well otherwise.
        later = [(size, language) for language in ["en", "xx"] + [p.stem for p in sorted((ROOT / "godot/i18n").glob("*.po"))]
                 for size in screen_sizes()]
        playing = {pool.submit(play, options.godot, i, s, Path(tmp)): f"play {i} ({s})" for i, s in plays}
        jobs.update(playing)
        pending = set(jobs)
        while pending:
            done, pending = wait(pending, return_when=FIRST_COMPLETED)
            for job in done:
                name = jobs[job]
                ok, detail = job.result()
                mark = "skip" if ok is None else ("ok" if ok else "FAIL")
                (skipped if ok is None else failed if not ok else []).append(name)
                print(f"{mark:5s}{name}: {detail if not ok or len(detail) < 160 else detail.splitlines()[0]}", flush=True)
            if later and all(job.done() for job in playing):
                for size, language in later:
                    job = tests.submit(layouts, options.godot, size, language)
                    jobs[job] = f"Screen layouts at {size}" + ("" if language == "en" else f" in {language}")
                    pending.add(job)
                later = []
    total = len(jobs)
    print(f"\n{total - len(failed) - len(skipped)} of {total} passed in {time.time() - started:.0f} s"
          + (f"; skipped: {', '.join(skipped)}" if skipped else ""))
    if failed:
        print("FAILED: " + ", ".join(failed))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
