"""The song's own pad kit, for finger drumming on a pad controller (e.g. Launchpad).

Every pad plays a sound cut from the song's separated stems: each drum piece from
the drum stem, each bass note the song uses from the bass stem, and a stab of each
chord from the harmony (guitar, keys, other). The chart's "pads" track then lists
which pads to press when; presses that fall together become combinations, and the
difficulty decides which parts you play:

  1 Easy    kick and snare           3 Hard    + bass notes
  2 Medium  + hi-hats, toms, cymbals 4 Expert  + chord stabs

The 8x8 grid (row 0 at the bottom): drums in rows 0-1, bass in rows 2-3, chords in
rows 4-7, each group in its own colour.
"""

from __future__ import annotations

from pathlib import Path

import numpy as np

from .theory import pc_name

DRUM_ORDER = ("kick", "snare", "hihat", "hihat-open", "tom1", "tom2", "tom3", "crash", "ride", "hihat-pedal")
DRUM_LENGTH = {"kick": 0.45, "snare": 0.45, "hihat": 0.25, "hihat-open": 0.6, "hihat-pedal": 0.2,
               "tom1": 0.6, "tom2": 0.6, "tom3": 0.7, "crash": 1.6, "ride": 1.0}
DRUM_LEVEL = {"kick": 1, "snare": 1, "hihat": 2, "hihat-open": 2, "hihat-pedal": 2, "tom1": 2, "tom2": 2, "tom3": 2,
              "crash": 2, "ride": 2}
GROUP_ROWS = {"drums": (0, 2), "bass": (2, 4), "chords": (4, 8)}
GROUP_COLOR = {"drums": "#ff8a3d", "bass": "#3fc1ff", "chords": "#b47cff"}
FADE = 0.02


def _cut(audio: np.ndarray, sr: int, start: float, length: float) -> np.ndarray:
    """A slice of (channels, samples) audio with a 2 ms lead-in and a short fade-out."""
    a = max(0, int((start - 0.002) * sr))
    b = min(audio.shape[1], a + int(length * sr))
    clip = audio[:, a:b].astype(np.float32).copy()
    n = clip.shape[1]
    fade = min(n, int(FADE * sr))
    if fade:
        clip[:, n - fade:] *= np.linspace(1.0, 0.0, fade, dtype=np.float32)
    peak = float(np.max(np.abs(clip))) if n else 0.0
    return clip / peak * 0.9 if peak > 1e-4 else clip


def _isolated(times: list[float], all_times: np.ndarray, t: float) -> float:
    """How clear of other onsets a moment is: seconds to the nearest other onset."""
    others = all_times[np.abs(all_times - t) > 0.005]
    return float(np.min(np.abs(others - t))) if len(others) else 10.0


def build(stems: dict[str, np.ndarray], sr: int, tracks: dict, chords: list, flats: bool,
          out_dir: Path | None, write) -> dict | None:
    """Cut the sounds, lay out the grid and write the pads track. `write(path, audio, sr)`
    stores a sound (None: lay out only). Returns the chart's "pads" entry, or None
    when the song has no drum stem to play."""
    drums = stems.get("drums")
    if drums is None:
        return None
    sounds: list[dict] = []
    events: list[dict] = []

    def add_sound(group: str, key: str, label: str, clip: np.ndarray | None) -> str | None:
        rows = GROUP_ROWS[group]
        used = sum(1 for s in sounds if s["group"] == group)
        if used >= (rows[1] - rows[0]) * 8:
            return None
        sid = f"{group}-{len(sounds):02d}"
        row, col = rows[0] + used // 8, used % 8
        entry = {"id": sid, "group": group, "key": key, "label": label, "pad": [row, col],
                 "color": GROUP_COLOR[group], "file": f"pads/{sid}.ogg"}
        if out_dir is not None and clip is not None:
            write(out_dir / entry["file"], clip, sr)
        sounds.append(entry)
        return sid

    # Drums: the clearest hit of each piece.
    hits = tracks.get("drums", {}).get("notes", [])
    hit_times = np.array([h["t"] for h in hits]) if hits else np.zeros(0)
    pad_of: dict[str, str] = {}
    for piece in DRUM_ORDER:
        mine = [h for h in hits if h["piece"] == piece]
        if not mine:
            continue
        best = max(mine, key=lambda h: (min(_isolated([], hit_times, h["t"]), 0.5), h.get("vel", 0.5)))
        sid = add_sound("drums", piece, piece.replace("hihat", "hi-hat").replace("-", " ").title(),
                        _cut(drums, sr, best["t"], DRUM_LENGTH.get(piece, 0.5)))
        if sid:
            pad_of[f"drum:{piece}"] = sid
    for h in hits:
        sid = pad_of.get(f"drum:{h['piece']}")
        if sid:
            events.append({"t": h["t"], "pad": sid, "diff": max(DRUM_LEVEL.get(h["piece"], 2), int(h.get("diff", 1)))})

    # Bass: one sound per pitch the line uses (the most used first), cut from a clean note.
    bass = stems.get("bass")
    bass_notes = tracks.get("bass", {}).get("notes", [])
    if bass is not None and bass_notes:
        onsets = np.array([n["t"] for n in bass_notes])
        counts: dict[int, int] = {}
        for n in bass_notes:
            counts[n["midi"]] = counts.get(n["midi"], 0) + 1
        for midi in sorted(counts, key=lambda m: -counts[m])[:16]:
            mine = [n for n in bass_notes if n["midi"] == midi]
            best = max(mine, key=lambda n: (min(n["d"], 1.0), min(_isolated([], onsets, n["t"]), 0.5)))
            name = pc_name(midi, flats) + str(midi // 12 - 1)
            sid = add_sound("bass", f"bass:{midi}", name, _cut(bass, sr, best["t"], min(max(best["d"], 0.25), 1.2)))
            if sid:
                pad_of[f"bass:{midi}"] = sid
        for n in bass_notes:
            sid = pad_of.get(f"bass:{n['midi']}")
            if sid:
                events.append({"t": n["t"], "pad": sid, "diff": 3})

    # Chords: a stab of each chord from the harmony, struck where the chord starts.
    harmony = [stems[k] for k in ("guitar", "keys", "other") if k in stems]
    if harmony and chords:
        mix = np.sum(harmony, axis=0)
        total: dict[str, float] = {}
        first: dict[str, object] = {}
        for seg in chords:
            name = seg.chord.name(flats)
            total[name] = total.get(name, 0.0) + seg.d
            if name not in first or seg.d > first[name].d:
                first[name] = seg
        for name in sorted(total, key=lambda k: -total[k])[:32]:
            seg = first[name]
            sid = add_sound("chords", f"chord:{name}", name, _cut(mix, sr, seg.t, min(max(seg.d, 0.4), 1.5)))
            if sid:
                pad_of[f"chord:{name}"] = sid
        for seg in chords:
            sid = pad_of.get(f"chord:{seg.chord.name(flats)}")
            if sid:
                events.append({"t": round(seg.t, 4), "pad": sid, "diff": 4})

    events.sort(key=lambda e: (e["t"], e["pad"]))
    return {"grid": [8, 8], "sounds": sounds, "notes": events,
            "levels": {"1": ["drums:kick", "drums:snare"], "2": ["drums"], "3": ["drums", "bass"],
                       "4": ["drums", "bass", "chords"]}}
