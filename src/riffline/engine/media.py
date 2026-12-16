"""Song media the game can't do itself: video backgrounds and audio for shared songs.

* `convert_video`: any video ffmpeg reads -> Ogg Theora (.ogv), the format Godot plays,
  silent and at most 720p, so it loops quietly behind the highway.
* `attach_audio`: a shared song pack without audio gets the player's own copy of the
  song: decoded, separated into stems when possible, written next to the chart, and the
  pad sounds cut again from it.
"""

from __future__ import annotations

import json
import subprocess
from pathlib import Path

import numpy as np

from .decode import find_ffmpeg, load_audio, write_ogg


def convert_video(source: str | Path, out: str | Path, height: int = 720) -> Path:
    ffmpeg = find_ffmpeg()
    if not ffmpeg:
        raise RuntimeError("Converting videos needs ffmpeg")
    out = Path(out)
    cmd = [ffmpeg, "-y", "-loglevel", "error", "-i", str(source), "-an", "-vf", f"scale=-2:'min({height},ih)'",
           "-c:v", "libtheora", "-q:v", "6", str(out)]
    subprocess.run(cmd, check=True)
    return out


def attach_audio(folder: str | Path, audio: str | Path, progress=None) -> dict:
    """Write mix.ogg (+ stems) into a song folder from the player's copy of the song."""
    from . import padkit
    from .chords import ChordSegment
    from .pipeline import OUTPUT_SR, _separate_cached
    from .separate import demucs_available
    from .theory import ChordName, name_to_pc

    report = progress or (lambda stage, fraction: None)
    folder = Path(folder)
    chart_path = folder / "chart.json"
    chart = json.loads(chart_path.read_text(encoding="utf-8"))
    report("Decoding audio", 0.05)
    stereo = load_audio(audio, OUTPUT_SR, 2)
    duration = stereo.shape[1] / OUTPUT_SR
    expected = float(chart["song"]["durationSec"])
    if abs(duration - expected) > max(2.0, expected * 0.02):
        raise RuntimeError(f"This recording is {duration:.0f} s long but the chart is for {expected:.0f} s: "
                           "is it the same version of the song?")
    write_ogg(folder / "mix.ogg", stereo, OUTPUT_SR)
    stems: dict[str, np.ndarray] = {}
    if demucs_available():
        report("Separating instruments", 0.2)
        stems = _separate_cached(stereo, None)
        for name, data in stems.items():
            write_ogg(folder / "stems" / f"{name}.ogg", data, OUTPUT_SR)
    chart["audio"] = {"mix": "mix.ogg", "stems": {name: f"stems/{name}.ogg" for name in stems}}
    if stems:
        report("Cutting pad sounds", 0.9)
        segments = []
        for c in (chart["tracks"].get("keys") or chart["tracks"].get("guitar") or {}).get("chords", []):
            suffix = {"maj": "", "min": "m"}.get(c.get("quality", "maj"), c.get("quality", ""))
            segments.append(ChordSegment(float(c["t"]), float(c["d"]), ChordName(name_to_pc(c["root"]), suffix)))
        flats = any("b" in c.get("root", "") for c in (chart["tracks"].get("keys") or {}).get("chords", []))
        pads = padkit.build(stems, OUTPUT_SR, chart["tracks"], segments, flats, folder, write_ogg)
        if pads:
            chart["pads"] = pads
    chart_path.write_text(json.dumps(chart, ensure_ascii=False, indent=1), encoding="utf-8")
    report("Done", 1.0)
    return chart
