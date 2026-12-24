#!/usr/bin/env python3
"""Build the Riffline web page into web/dist from the files in this repository.

Needs ffmpeg on PATH. Run from anywhere: python web/build.py
"""
import json
import re
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "web" / "dist"
HOME = "https://github.com/sam-t-anderson/riffline-game"
SHOTS = ("menu", "play-drums", "play-guitar", "play-keys", "practice", "results", "songs")
FONTS = ("BarlowCondensed-ExtraBoldItalic.ttf", "BarlowCondensed-Bold.ttf",
         "Barlow-Regular.ttf", "Barlow-SemiBold.ttf", "OFL.txt")
LANES = {"hihat": 0, "snare": 1, "kick": 2, "crash": 3}


def ffmpeg(src, dst, *options):
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(src), *options, str(dst)], check=True)


def main():
    shutil.rmtree(OUT, ignore_errors=True)
    (OUT / "img").mkdir(parents=True)
    (OUT / "fonts").mkdir()
    version = re.search(r'__version__ = "([^"]+)"', (ROOT / "src" / "riffline" / "__init__.py").read_text(encoding="utf-8"))[1]
    page = (ROOT / "web" / "index.html").read_text(encoding="utf-8")
    for name, value in {"version": version, "files": f"{HOME}/releases/download/v{version}", "home": HOME}.items():
        page = page.replace("{{%s}}" % name, value)
    (OUT / "index.html").write_text(page, encoding="utf-8", newline="\n")
    for name in SHOTS:
        ffmpeg(ROOT / "docs" / "screenshots" / f"{name}.png", OUT / "img" / f"{name}.jpg", "-q:v", "3")
    for name in FONTS:
        shutil.copy(ROOT / "godot" / "assets" / "fonts" / name, OUT / "fonts")
    demo = ROOT / "godot" / "songs" / "demo"
    ffmpeg(demo / "mix.ogg", OUT / "demo.mp3", "-b:a", "128k")
    song = json.loads((demo / "chart.json").read_text(encoding="utf-8"))
    tracks = song["tracks"]
    chart = {
        "drums": [[n["t"], LANES[n["piece"]], n["diff"]]
                  for n in tracks["drums"]["notes"] if n["piece"] in LANES],
        "bass": [[n["t"], n["string"], n["diff"]] for n in tracks["bass"]["notes"]],
        "beats": song["tempo"]["beats"],
        "downbeats": song["tempo"]["downbeats"],
        "chords": [[c["t"], c["name"]] for c in tracks["guitar"]["chords"]],
        "dur": song["song"]["durationSec"],
    }
    (OUT / "chart.json").write_text(json.dumps(chart, separators=(",", ":")), encoding="utf-8")
    print(f"Built {OUT}")


if __name__ == "__main__":
    main()
