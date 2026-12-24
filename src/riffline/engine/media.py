"""Song media the game can't do itself: video backgrounds and audio for shared songs.

* `convert_video`: any video ffmpeg reads -> Ogg Theora (.ogv), the format Godot plays,
  silent and at most 720p, so it loops quietly behind the highway.
* `attach_audio`: a shared song pack without audio gets the player's own copy of the
  song: decoded, separated into stems when possible, written next to the chart, and the
  pad sounds cut again from it.
* `write_mp3`: a performance the game saved as a WAV, as a small file to send to somebody.
"""

from __future__ import annotations

import json
import subprocess
from pathlib import Path

import numpy as np

from .decode import Writer, find_ffmpeg, load_audio, write_ogg
from .files import write_json


def convert_video(source: str | Path, out: str | Path, height: int = 720) -> Path:
    ffmpeg = find_ffmpeg()
    if not ffmpeg:
        raise RuntimeError("Converting videos needs ffmpeg")
    out = Path(out)
    cmd = [ffmpeg, "-y", "-loglevel", "error", "-i", str(source), "-an", "-vf", f"scale=-2:'min({height},ih)'",
           "-c:v", "libtheora", "-q:v", "6", str(out)]
    subprocess.run(cmd, check=True)
    return out


MP3_RATES = (32000, 44100, 48000)


def write_mp3(source: str | Path, out: str | Path, title: str = "") -> Path:
    """A WAV as an MP3 at 224 kbit/s: about a sixth of the size, and no difference most ears notice."""
    import soundfile as sf

    out = Path(out)
    with sf.SoundFile(str(source)) as wav:
        rate = wav.samplerate if wav.samplerate in MP3_RATES else 48000
        with sf.SoundFile(str(out), "w", samplerate=rate, channels=wav.channels, format="MP3",
                          subtype="MPEG_LAYER_III", compression_level=0.3, bitrate_mode="CONSTANT") as mp3:
            if title:
                mp3.title = title
            if rate == wav.samplerate:
                for block in wav.blocks(blocksize=rate * 10, dtype="float32", always_2d=True):
                    mp3.write(block)
            else:  # a sound card running at a rate MP3s don't have
                import librosa

                samples = wav.read(dtype="float32", always_2d=True)
                mp3.write(np.clip(librosa.resample(samples, orig_sr=wav.samplerate, target_sr=rate, axis=0), -1.0, 1.0))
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
    stems: dict[str, np.ndarray] = {}
    with Writer() as files:
        files.write(folder / "mix.ogg", stereo, OUTPUT_SR)
        if demucs_available():
            report("Separating instruments", 0.2)
            stems = _separate_cached(stereo, None)
            for name, data in stems.items():
                files.write(folder / "stems" / f"{name}.ogg", data, OUTPUT_SR)
        files.finish()
    chart = json.loads(chart_path.read_text(encoding="utf-8"))  # (separating takes minutes: the game can have changed it)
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
    write_json(chart_path, chart)
    report("Done", 1.0)
    return chart
