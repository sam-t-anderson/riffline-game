"""How loud a song sounds (integrated loudness, ITU-R BS.1770-4, in LUFS) and its peak, so the
game can play every song at the same level without squashing any of them."""

from __future__ import annotations

import json
import math
import os
from pathlib import Path

import numpy as np

BLOCK = 0.4  # seconds; blocks overlap by three quarters
ABSOLUTE_GATE = -70.0  # LUFS: silence doesn't count
RELATIVE_GATE = -10.0  # LU under the average: nor do quiet passages


def _k_weighting(sr: int) -> np.ndarray:
    """The standard's two filters (a treble lift, then a low cut) as second-order sections."""
    def shelf():
        gain, q, f = 3.999843853973347, 0.7071752369554196, 1681.974450955533
        k = math.tan(math.pi * f / sr)
        vh = 10 ** (gain / 20)
        vb = vh ** 0.4996667741545416
        a0 = 1 + k / q + k * k
        return [(vh + vb * k / q + k * k) / a0, 2 * (k * k - vh) / a0, (vh - vb * k / q + k * k) / a0,
                1.0, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0]

    def low_cut():
        q, f = 0.5003270373238773, 38.13547087602444
        k = math.tan(math.pi * f / sr)
        a0 = 1 + k / q + k * k
        return [1.0, -2.0, 1.0, 1.0, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0]

    return np.array([shelf(), low_cut()])


def measure(audio: np.ndarray, sr: int) -> dict | None:
    """{"lufs", "peakDb"} of audio shaped (channels, samples), or None for silence."""
    from scipy.signal import sosfilt

    audio = np.atleast_2d(np.asarray(audio, dtype=np.float64))
    peak = float(np.max(np.abs(audio))) if audio.size else 0.0
    size, hop = int(BLOCK * sr), int(BLOCK * sr / 4)
    if peak <= 0.0 or audio.shape[1] < size:
        return None
    power = sosfilt(_k_weighting(sr), audio, axis=1) ** 2
    total = np.concatenate([[0.0], np.cumsum(power.sum(axis=0))])  # the channels count equally
    starts = np.arange(0, audio.shape[1] - size + 1, hop)
    blocks = (total[starts + size] - total[starts]) / size
    loud = blocks[blocks > 10 ** ((ABSOLUTE_GATE + 0.691) / 10)]
    if len(loud) == 0:
        return None
    gate = loud.mean() * 10 ** (RELATIVE_GATE / 10)
    lufs = -0.691 + 10 * math.log10(loud[loud > gate].mean())
    return {"lufs": round(lufs, 1), "peakDb": round(20 * math.log10(peak), 1)}


def add_to_song(folder: str | Path, again: bool = False) -> dict | None:
    """Measure an already analysed song and note it in its chart. None if there's nothing to do."""
    from .decode import load_audio

    chart_path = Path(folder) / "chart.json"
    chart = json.loads(chart_path.read_text(encoding="utf-8"))
    audio = chart.get("audio") or {}
    if chart.get("format") != "riffline-chart" or (audio.get("loudness") and not again):
        return None
    mix = chart_path.parent / str(audio.get("mix") or "")
    if not audio.get("mix") or not mix.is_file():
        return None
    found = measure(load_audio(mix, 44100, 2), 44100)
    if found is None:
        return None
    # Measuring takes a second or so: read the chart again, in case the game saved it meanwhile,
    # and swap the new one in at once, so it's never seen half-written.
    chart = json.loads(chart_path.read_text(encoding="utf-8"))
    chart.setdefault("audio", {})["loudness"] = found
    fresh = chart_path.with_suffix(".json.new")
    fresh.write_text(json.dumps(chart, ensure_ascii=False, indent=1), encoding="utf-8")
    os.replace(fresh, chart_path)
    return found
