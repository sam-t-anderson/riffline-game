"""Export the Godot game for this computer's OS and put the song analyser in it.

    python scripts/build_engine.py                  # first: dist/riffline-engine/
    python scripts/package_game.py --godot /path/to/godot

Needs Godot 4.8 with its export templates installed (Editor > Manage Export
Templates). The result, in build/<os>/, runs on a machine with no Python:

    Windows   build/windows/Riffline.exe + riffline-engine/
    Linux     build/linux/Riffline.x86_64 + riffline-engine/
    macOS     build/macos/Riffline.zip, with Riffline.app/Contents/Resources/riffline-engine/

The game looks for the analyser in exactly these places (godot/scripts/importer.gd).
macOS builds must then be signed and notarized, the analyser included; see
docs/PACKAGING.md.
"""

from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PRESETS = {"win32": ("Windows Desktop", "windows", "Riffline.exe"),
           "linux": ("Linux", "linux", "Riffline.x86_64"),
           "darwin": ("macOS", "macos", "Riffline.zip")}


def export(godot: str, preset: str, target: Path) -> None:
    target.parent.mkdir(parents=True, exist_ok=True)
    cmd = [godot, "--headless", "--path", str(ROOT / "godot"), "--export-release", preset, str(target)]
    print("$", " ".join(cmd))
    subprocess.run(cmd, check=True)
    if not target.exists():
        sys.exit(f"Godot didn't write {target}. Are the 4.8 export templates installed?")


def add_engine_beside(target: Path, engine: Path) -> Path:
    dest = target.parent / "riffline-engine"
    shutil.rmtree(dest, ignore_errors=True)
    shutil.copytree(engine, dest, symlinks=True)
    return dest


def add_engine_to_mac_zip(target: Path, engine: Path) -> Path:
    """Unpack Riffline.zip, copy the analyser into the app's Resources, pack it again.
    ditto keeps the app's symlinks and permissions, which zipfile would lose."""
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(["ditto", "-x", "-k", str(target), tmp], check=True)
        app = next(Path(tmp).glob("*.app"))
        dest = app / "Contents" / "Resources" / "riffline-engine"
        shutil.copytree(engine, dest, symlinks=True)
        target.unlink()
        subprocess.run(["ditto", "-c", "-k", "--keepParent", str(app), str(target)], check=True)
    return target


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--godot", default="godot", help="the Godot 4.8 editor executable")
    parser.add_argument("--engine", default=str(ROOT / "dist" / "riffline-engine"),
                        help="the analyser folder from build_engine.py")
    parser.add_argument("--out", default=str(ROOT / "build"), help="output folder (default: build/)")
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
    placed = add_engine_to_mac_zip(target, engine) if platform == "darwin" else add_engine_beside(target, engine)
    print(f"done: {target}  (analyser in {placed})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
