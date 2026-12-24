"""Export the Godot game for this computer's OS and put the song analyser in it.

    python scripts/build_engine.py                  # first: dist/riffline-engine/
    python scripts/package_game.py --godot /path/to/godot --zip

Needs Godot 4.8 with its export templates installed (Editor > Manage Export
Templates). Afterwards the finished game tries itself out (godot/scripts/self_check.gd) without this
computer's Python, ffmpeg or settings: its sounds, fonts and licences, and one song imported, played
and saved. --zip then packs it into Riffline-<version>-<os>.zip (.tar.gz on Linux). The result, in build/<os>/, runs on a machine with no Python:

    Windows   build/windows/Riffline.exe + riffline-engine/
    Linux     build/linux/Riffline.x86_64 + riffline-engine/
    macOS     build/macos/Riffline.app, with riffline-engine/ in its Contents/Resources/

The game looks for the analyser in exactly these places (godot/scripts/importer.gd).
On macOS the app is only signed for itself ("ad hoc"), which Apple's processors ask for; to open without a
warning it has to be signed and notarized with an Apple account, the analyser included: see docs/PACKAGING.md.
"""

from __future__ import annotations

import argparse
import json
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_engine import clean_env, make_m4a, shipped_ffmpeg  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
PRESETS = {"win32": ("Windows Desktop", "windows", "Riffline.exe"),
           "linux": ("Linux", "linux", "Riffline.x86_64"),
           "darwin": ("macOS", "macos", "Riffline.zip")}  # (Godot exports a Mac app zipped: see mac_app)


EXPORT_SECONDS = 240  # it takes about 30


def run_for(cmd: list[str], seconds: float) -> bool:
    """Run to the end (True), or stop it and everything it started after `seconds` (False)."""
    started = subprocess.Popen(cmd)
    try:
        code = started.wait(seconds)
    except subprocess.TimeoutExpired:
        if sys.platform == "win32":  # Godot's console program starts the real one
            subprocess.run(["taskkill", "/F", "/T", "/PID", str(started.pid)], capture_output=True)
        else:
            started.kill()
        started.wait()
        return False
    if code != 0:
        sys.exit(f"Godot stopped with exit code {code}.")
    return True


def export(godot: str, preset: str, target: Path) -> None:
    target.parent.mkdir(parents=True, exist_ok=True)
    cmd = [godot, "--headless", "--path", str(ROOT / "godot"), "--export-release", preset, str(target)]
    print("$", " ".join(cmd), flush=True)
    for attempt in (1, 2):  # it can get stuck starting up, waiting for Windows; that passes
        if run_for(cmd, EXPORT_SECONDS):
            break
        print(f"Godot was still going after {EXPORT_SECONDS} s" + (": trying once more" if attempt == 1 else ""), flush=True)
    else:
        sys.exit("The export never finished.")
    if not target.exists():
        sys.exit(f"Godot didn't write {target}. Are the 4.8 export templates installed?")


def add_engine_beside(target: Path, engine: Path) -> Path:
    dest = target.parent / "riffline-engine"
    shutil.rmtree(dest, ignore_errors=True)
    shutil.copytree(engine, dest, symlinks=True)
    return dest


def mac_app(exported: Path, engine: Path) -> tuple[Path, Path]:
    """Unpack the Riffline.zip that Godot wrote and put the analyser in the app's Resources: (the program in it, the
    analyser). ditto keeps the app's links and what may be run, which zipfile would lose. What's added breaks the seal
    Godot put on the app, and an Apple processor runs nothing without one, so it gets a new one. It names nobody ("-")."""
    folder = exported.parent
    app = folder / "Riffline.app"
    shutil.rmtree(app, ignore_errors=True)
    subprocess.run(["ditto", "-x", "-k", str(exported), str(folder)], check=True)
    exported.unlink()
    dest = app / "Contents" / "Resources" / "riffline-engine"
    shutil.copytree(engine, dest, symlinks=True)
    subprocess.run(["codesign", "--force", "--sign", "-", str(app)], check=True)
    subprocess.run(["codesign", "--verify", "--strict", str(app)], check=True)
    return next((app / "Contents" / "MacOS").iterdir()), dest


READ_ME = """Riffline {version}
A rhythm game for real instruments.

To play, open {program}. {together}
{first_time}
Your songs, scores and settings are kept in {kept},
not in this folder. To remove the game, delete this folder, and that one too if you don't want to
keep them.

What Riffline is made of, and the licences of every part, are under Credits in the game.
"""
FIRST_TIME = """
The first time, Windows may say it protected your PC, because this copy isn't signed by a publisher
it knows. If you trust where you got it, choose More info and then Run anyway.
"""
FIRST_TIME_LINUX = """
It needs a Linux from 2022 or later (Ubuntu 22.04, Debian 12, Fedora 35, or newer ones).

If nothing happens when you open it, allow it to run: right-click it, Properties, Permissions,
"Is executable" (or, in a terminal in this folder: chmod +x {program}).

On a Steam Deck: in Desktop Mode, right-click {program} and choose Add to Steam. It's then in
your library in Gaming Mode too.
"""


FIRST_TIME_MAC = """
It needs a Mac with an Apple processor (M1 or later) and macOS {macos} or later.

The first time, macOS will say it can't check this copy, because it isn't signed with an Apple account.
If you trust where you got it: close that message, open System Settings > Privacy & Security, scroll
down to where it names Riffline, choose Open Anyway, and open it again.

It asks for the microphone when you first play guitar, bass or sing: that's how it hears you.
"""
TOGETHER = """Keep everything in this folder together: riffline-engine is the part
that turns your songs into notes."""
TOGETHER_MAC = "You can move it to Applications first."


def oldest_mac() -> str:
    found = re.search(r'min_macos_version_arm64="(\d+)', (ROOT / "godot" / "export_presets.cfg").read_text(encoding="utf-8"))
    return found.group(1) if found else "14"


def version() -> str:
    found = re.search(r'^config/version="(.+)"', (ROOT / "godot" / "project.godot").read_text(encoding="utf-8"), re.M)
    return found.group(1) if found else "0"


def add_read_me(target: Path, platform: str) -> None:
    first_time = {"win32": FIRST_TIME, "darwin": FIRST_TIME_MAC.format(macos=oldest_mac())}.get(platform, FIRST_TIME_LINUX.format(program=target.name))
    text = READ_ME.format(version=version(), program=target.name, first_time=first_time,
                          together=TOGETHER_MAC if platform == "darwin" else TOGETHER,
                          kept={"win32": r"%APPDATA%\Riffline", "darwin": "~/Library/Application Support/Riffline"}.get(platform, "~/.local/share/Riffline"))
    (target.parent / "READ ME.txt").write_text(text, encoding="utf-8", newline="\r\n" if platform == "win32" else "\n")
    shutil.copy2(ROOT / "LICENSE", target.parent / "LICENSE.txt")


def self_check(target: Path, engine: Path) -> bool:
    """Run the finished game once, as somebody who has never had Python, ffmpeg or Riffline."""
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
        env = clean_env()
        for place in ("APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_CONFIG_HOME"):
            env[place] = str(Path(tmp) / place)
            Path(env[place]).mkdir()
        if sys.platform == "darwin":  # everything of a user's is in one place there
            env["HOME"] = tmp
        report = Path(tmp) / "report.json"
        ffmpeg = shipped_ffmpeg(engine)
        song = make_m4a(ffmpeg, Path(tmp) / "track 01.m4a") if ffmpeg else ROOT / "godot" / "songs" / "demo" / "mix.ogg"
        run = subprocess.run([str(target), "--headless", "--audio-driver", "Dummy", "--", f"--self-check={report}",
                              f"--self-check-song={song}"], cwd=tmp, env=env, capture_output=True, text=True,
                             encoding="utf-8", errors="replace", timeout=1800)
        if not report.exists():
            print(f"The game wrote no report (exit code {run.returncode}):\n{run.stdout[-2000:]}\n{run.stderr[-2000:]}")
            return False
        result = json.loads(report.read_text(encoding="utf-8"))
    for c in result["checks"]:
        print(f"  {'ok  ' if c['ok'] else 'FAIL'} {c['name']}" + (f": {c['detail']}" if c["detail"] else ""))
    return result["ok"] and result["version"] == version()


def pack(target: Path, folder: str) -> Path:
    """Everything in one zip, inside a folder called Riffline. On Linux a .tar.gz: a zip would lose what may be run
    (some programs that unpack them don't say), and hold every library that's there under two names twice."""
    name = f"Riffline-{version()}-{folder}-{'arm64' if folder == 'macos' else 'x64'}"
    if folder == "linux":
        out = target.parent.parent / f"{name}.tar.gz"
        with tarfile.open(out, "w:gz", compresslevel=6) as t:
            t.add(target.parent, "Riffline", filter=nobodys)
        return out
    out = target.parent.parent / f"{name}.zip"
    if folder == "macos":  # (links and what may be run again; and without this computer's own notes on the files)
        out.unlink(missing_ok=True)
        with tempfile.TemporaryDirectory(dir=target.parent.parent) as tmp:
            inside = Path(tmp) / "Riffline"
            target.parent.rename(inside)
            try:
                subprocess.run(["ditto", "-c", "-k", "--norsrc", "--noextattr", "--noqtn", "--keepParent", str(inside), str(out)], check=True)
            finally:
                inside.rename(target.parent)
        return out
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
        for path in sorted(p for p in target.parent.rglob("*") if p.is_file()):
            z.write(path, Path("Riffline") / path.relative_to(target.parent))
    return out


def nobodys(entry: tarfile.TarInfo) -> tarfile.TarInfo:
    """Without the name and number of who built it."""
    entry.uid = entry.gid = 0
    entry.uname = entry.gname = ""
    return entry


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--godot", default="godot", help="the Godot 4.8 editor executable")
    parser.add_argument("--engine", default=str(ROOT / "dist" / "riffline-engine"),
                        help="the analyser folder from build_engine.py")
    parser.add_argument("--out", default=str(ROOT / "build"), help="output folder (default: build/)")
    parser.add_argument("--zip", action="store_true", help="also pack it into one file to share")
    parser.add_argument("--no-test", action="store_true", help="skip the finished game's self-check")
    args = parser.parse_args()

    platform = "linux" if sys.platform.startswith("linux") else sys.platform
    if platform not in PRESETS:
        sys.exit(f"Unsupported OS for a desktop export: {sys.platform}")
    preset, folder, name = PRESETS[platform]
    engine = Path(args.engine)
    exe = engine / ("riffline-engine.exe" if platform == "win32" else "riffline-engine")
    if not exe.exists():
        sys.exit(f"No analyser at {exe}. Run scripts/build_engine.py first.")

    target = Path(args.out) / folder / name
    export(args.godot, preset, target)
    program = target
    if platform == "darwin":
        program, placed = mac_app(target, engine)
        target = target.with_name("Riffline.app")
    else:
        placed = add_engine_beside(target, engine)
    add_read_me(target, platform)
    if not args.no_test and not self_check(program, placed):
        sys.exit("The finished game failed its self-check.")
    if args.zip:
        packed = pack(target, folder)
        print(f"packed: {packed}  ({packed.stat().st_size / 1e6:.0f} MB)")
    print(f"done: {target}  (analyser in {placed})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
