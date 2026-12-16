"""Give the demo song a singer: an original melody and lyrics over its chords (Dm Bb F A),
rendered as a voice-like vocals stem, with the notes and words in its chart.

    python scripts/make_demo_vocals.py [song folder]   (default: godot/songs/demo)

The other parts and the mix are left as they are; the game plays the stems together.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))
from riffline.engine.decode import write_ogg  # noqa: E402

SR = 44100
# Per bar: (beat, beats long, MIDI note, syllable). A syllable ending in "-" runs into the next.
PHRASE_A = [
    [(0, 1, 69, "First"), (1, 1, 69, "light"), (2, 1, 65, "on"), (3, 1, 64, "the")],
    [(0, 2, 62, "wa-"), (2, 2, 65, "ter,")],
    [(0, 1, 65, "mor-"), (1, 1, 67, "ning"), (2, 2, 69, "comes")],
    [(0, 3, 64, "in")],
]
PHRASE_B = [
    [(0, 1, 69, "Fol-"), (1, 1, 70, "low"), (2, 2, 69, "me")],
    [(0, 1, 65, "down"), (1, 1, 67, "to"), (2, 2, 70, "where")],
    [(0, 1, 69, "the"), (1, 1, 67, "ri-"), (2, 2, 65, "ver")],
    [(0, 3, 64, "bends")],
]
VERSE_2_A = ["Lift", "your", "voice", "to", "the", "sky,", "all", "the", "way", "home"]
VERSE_2_B = ["This", "is", "where", "we", "be-", "gin,", "first", "light", "a-", "gain"]
LINE_BREAKS = {2, 4, 6, 8, 10, 12, 14}  # a new lyric line starts at these bars (0-based)


def melody() -> list[tuple[int, float, float, int, str]]:
    """(bar, beat, beats, midi, syllable) for 16 bars: A, B, A with new words, B with new words."""
    out = []
    for bar, notes in enumerate(PHRASE_A + PHRASE_B):
        out += [(bar, b, n, m, s) for b, n, m, s in notes]
    words = iter(VERSE_2_A + VERSE_2_B)
    for bar, notes in enumerate(PHRASE_A + PHRASE_B):
        out += [(bar + 8, b, n, m, next(words)) for b, n, m, _ in notes]
    return out


def voice(midi: int, seconds: float) -> np.ndarray:
    """An "ah": harmonics shaped by two formants, gentle vibrato after the onset."""
    n = int(seconds * SR)
    t = np.arange(n) / SR
    depth = 0.22 * np.clip((t - 0.15) / 0.2, 0, 1)
    f0 = 440.0 * 2 ** ((midi - 69 + depth * np.sin(2 * np.pi * 5.4 * t)) / 12)
    phase = 2 * np.pi * np.cumsum(f0) / SR
    out = np.zeros(n)
    base = 440.0 * 2 ** ((midi - 69) / 12)
    for h in range(1, 16):
        f = base * h
        if f > 5000:
            break
        formant = np.exp(-((f - 700) / 260) ** 2) + 0.7 * np.exp(-((f - 1150) / 300) ** 2) + 0.15
        out += formant / h * np.sin(h * phase)
    env = np.minimum(1, t / 0.04) * np.minimum(1, (seconds - t) / 0.08)
    return out * env


def main() -> int:
    folder = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "godot" / "songs" / "demo"
    chart_path = folder / "chart.json"
    chart = json.loads(chart_path.read_text(encoding="utf-8"))
    beats = chart["tempo"]["beats"]
    beat = float(np.median(np.diff(beats)))
    duration = float(chart["song"]["durationSec"])
    audio = np.zeros(int((duration + 0.5) * SR))
    notes, syllables = [], []
    for bar, b, length, midi, syl in melody():
        i = bar * 4 + int(b)
        t = beats[i] if i < len(beats) else beats[-1] + (i - len(beats) + 1) * beat
        d = length * beat * 0.92
        start = int(t * SR)
        tone = voice(midi, d)
        audio[start:start + len(tone)] += tone[: len(audio) - start]
        notes.append({"t": round(t, 4), "d": round(d, 4), "midi": midi, "vel": 0.8, "diff": 1})
        syllables.append((bar, round(t, 4), round(d, 4), syl))
    # Syllables into words: "wa-" + "ter," is one word over two notes.
    words, current = [], None
    for bar, t, d, syl in syllables:
        if current is None:
            line = sum(1 for b in LINE_BREAKS if b <= bar)  # a word's line is its first syllable's bar
            current = {"t": t, "d": d, "text": syl.rstrip("-"), "line": line}
        else:
            current["text"] += syl.rstrip("-")
            current["d"] = round(t + d - current["t"], 4)
        if not syl.endswith("-"):
            words.append(current)
            current = None
    peak = np.abs(audio).max() or 1.0
    stereo = np.stack([audio, audio]) / peak * 0.5
    (folder / "stems").mkdir(exist_ok=True)
    write_ogg(folder / "stems" / "vocals.ogg", stereo.astype(np.float32), SR)
    chart["audio"]["stems"]["vocals"] = "stems/vocals.ogg"
    chart["tracks"]["vocals"] = {"instrument": "vocals", "source": "demo", "notes": notes, "lyrics": words,
                                 "lyricsSource": "written for the demo"}
    chart_path.write_text(json.dumps(chart, indent=1, ensure_ascii=False), encoding="utf-8")
    print(f"{len(notes)} sung notes, {len(words)} words on {words[-1]['line'] + 1} lines -> {folder}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
