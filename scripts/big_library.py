"""A library for measuring how fast the game is with many songs and long ones (godot/tests/measure_speed.gd).

    python scripts/big_library.py FOLDER [--songs 600] [--ffmpeg PATH]

Every song is the demo under another name. With ffmpeg there are also two long ones, "long-14" and "long-28": the demo
14 and 28 times over (10 and 20 minutes). Keep FOLDER away from your own songs.
"""

from __future__ import annotations

import argparse
import json
import random
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEMO = ROOT / "godot/songs/demo"
WORDS = ["Night", "River", "Fire", "Glass", "Paper", "Summer", "Ghost", "Echo", "Silver", "Rain", "Heart", "Road", "Light",
         "Stone", "Wild", "Blue", "Golden", "Broken", "Electric", "Midnight", "Ocean", "City", "Dream", "Shadow"]
ARTISTS = ["The Owls", "Kat Neon", "Bright Static", "Los Pequeños", "Marta Ruiz", "Ten Feet", "Søren & Co", "Yuki", "Dead Calm"]


def put(folder: Path, chart: dict, times: int = 1, ffmpeg: str = "") -> None:
    (folder / "stems").mkdir(parents=True, exist_ok=True)
    for name in ["mix.ogg"] + [f"stems/{p.name}" for p in (DEMO / "stems").glob("*.ogg")]:
        if times == 1:
            shutil.copy(DEMO / name, folder / name)
            continue
        with tempfile.NamedTemporaryFile("w", suffix=".txt", delete=False) as listing:
            listing.write(f"file '{(DEMO / name).resolve().as_posix()}'\n" * times)
        subprocess.run([ffmpeg, "-v", "error", "-y", "-f", "concat", "-safe", "0", "-i", listing.name, "-c", "copy", str(folder / name)], check=True)
        Path(listing.name).unlink()
    (folder / "chart.json").write_text(json.dumps(chart, ensure_ascii=False, indent=1), encoding="utf-8")


def longer(chart: dict, times: int) -> dict:
    out = json.loads(json.dumps(chart))
    length = chart["song"]["durationSec"]
    out["song"]["title"] = f"Long, {round(length * times / 60)} minutes"
    out["song"]["durationSec"] = length * times
    for key in ("beats", "downbeats"):
        out["tempo"][key] = [b + k * length for k in range(times) for b in chart["tempo"][key]]
    out["sections"] = [{**s, "name": f"{s['name']} {k + 1}", "start": s["start"] + k * length, "end": s["end"] + k * length}
                       for k in range(times) for s in chart["sections"]]
    for name, track in out["tracks"].items():
        for kind in ("notes", "chords", "harmony", "spoken", "lyrics"):
            if kind in track:
                track[kind] = [{**n, "t": n["t"] + k * length} for k in range(times) for n in chart["tracks"][name][kind]]
    if "pads" in out:
        out["pads"]["notes"] = [{**n, "t": n["t"] + k * length} for k in range(times) for n in chart["pads"]["notes"]]
    return out


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("folder", type=Path)
    p.add_argument("--songs", type=int, default=600)
    p.add_argument("--ffmpeg", default=shutil.which("ffmpeg") or "")
    args = p.parse_args()
    chart = json.loads((DEMO / "chart.json").read_text(encoding="utf-8"))
    rng = random.Random(4)
    for i in range(args.songs):
        c = json.loads(json.dumps(chart))
        c["song"]["title"] = f"{rng.choice(WORDS)} {rng.choice(WORDS)}" + ("" if i % 7 else " (live)")
        c["song"]["artist"] = rng.choice(ARTISTS)
        put(args.folder / f"song-{i:04d}", c)
    if args.ffmpeg:
        for times in (14, 28):
            put(args.folder / f"long-{times}", longer(chart, times), times, args.ffmpeg)
    print(f"{args.songs} songs{' and two long ones' if args.ffmpeg else ''} in {args.folder}")


if __name__ == "__main__":
    main()
