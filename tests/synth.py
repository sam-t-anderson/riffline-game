"""Small synthetic songs with known beats, bars, meter, tempo and structure.

Built from the demo song's instrument sounds (scripts/make_demo_song.py), so the
analyser can be tested on things the demo doesn't have: 3/4 time, a tempo change,
and verses and choruses.
"""

from __future__ import annotations

import importlib.util
from pathlib import Path

import numpy as np

SR = 22050

_spec = importlib.util.spec_from_file_location(
    "make_demo_song", Path(__file__).resolve().parents[1] / "scripts" / "make_demo_song.py")
demo = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(demo)
demo.SR = SR  # its sound makers read the module's sample rate when called

# (chord name, bass root MIDI, triad MIDI) for each bar, repeated through a section.
PROGRESSIONS = {
    "verse": [("Am", 33, (57, 60, 64)), ("F", 29, (57, 60, 65)), ("C", 36, (55, 60, 64)), ("G", 31, (55, 59, 62))],
    "chorus": [("F", 29, (60, 65, 69)), ("G", 31, (59, 62, 67)), ("C", 36, (60, 64, 67)), ("C", 36, (60, 64, 67))],
    "bridge": [("Dm", 26, (57, 62, 65)), ("E", 28, (56, 59, 64)), ("Dm", 26, (57, 62, 65)), ("E", 28, (56, 59, 64))],
    "intro": [("Am", 33, (57, 60, 64))],
}


def song(plan: list[tuple], beats_per_bar: int = 4, bpm: float = 100.0, seed: int = 3) -> tuple[np.ndarray, dict]:
    """`plan`: (section name, bars, progression, loudness 0-1[, bpm]) per section.

    Returns the mix and the truth: beats, downbeats, sections (name, start, end),
    and the chord name of each bar."""
    rng = np.random.default_rng(seed)
    total = sum((60.0 / (sec[4] if len(sec) > 4 else bpm)) * beats_per_bar * sec[1] for sec in plan)
    y = np.zeros(int((total + 2.5) * SR))
    truth = {"beats": [], "downbeats": [], "sections": [], "chords": [], "beatsPerBar": beats_per_bar}
    t = 0.5
    for sec in plan:
        name, bars, progression, loud = sec[:4]
        beat = 60.0 / (sec[4] if len(sec) > 4 else bpm)
        start = t
        chords = PROGRESSIONS[progression]
        for b in range(bars):
            chord, root, triad = chords[b % len(chords)]
            truth["downbeats"].append(round(t, 4))
            truth["chords"].append(chord)
            for k in range(beats_per_bar):
                at = t + k * beat
                truth["beats"].append(round(at, 4))
                if beats_per_bar == 3:
                    # Waltz: bass and kick on 1, chord stabs on 2 and 3.
                    if k == 0:
                        demo.add(y, demo.tone(root, beat * 0.95, 8, 1.2, 2.0), at, 0.5)
                        demo.add(y, demo.kick(), at, 0.8)
                    else:
                        for p in triad:
                            demo.add(y, demo.tone(p, beat * 0.6, 6, 1.4, 4.0), at, 0.09 + 0.05 * loud)
                        demo.add(y, demo.noise(0.04, 8000, None, 90, rng), at, 0.12)
                else:
                    if k % 2 == 0:
                        demo.add(y, demo.kick(), at, 0.8)
                        demo.add(y, demo.tone(root, beat * 1.9, 8, 1.2, 2.0), at, 0.45)
                    else:
                        demo.add(y, demo.noise(0.2, 1200, 6000, 18, rng), at, 0.3 + 0.3 * loud)
                    for e in range(2):
                        demo.add(y, demo.noise(0.04, 8000, None, 90, rng), at + e * beat / 2, 0.08 + 0.12 * loud)
            # A sustained chord through the bar, louder (and an octave doubled) in loud sections.
            for p in triad:
                demo.add(y, demo.tone(p, beat * beats_per_bar * 0.97, 6, 1.5, 1.0, attack=0.01), t, 0.06 + 0.1 * loud)
                if loud > 0.5:
                    demo.add(y, demo.tone(p + 12, beat * beats_per_bar * 0.97, 4, 1.5, 1.0, attack=0.01), t, 0.06)
            if loud > 0.5 and b == 0:
                demo.add(y, demo.noise(1.5, 5000, None, 2.2, rng), t, 0.25)
            t += beat * beats_per_bar
        truth["sections"].append({"name": name, "start": round(start, 4), "end": round(t, 4)})
    y = y / (np.max(np.abs(y)) + 1e-9) * 0.9
    return y.astype(np.float32), truth
