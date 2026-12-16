"""Synthesize a short original demo song with known ground truth.

D minor, 100 BPM, Drop D. One count-in bar, then Dm – B♭ – F – A four times.
Writes stems (bass, guitar, keys, drums), the mix, and truth.json, so the engine
can be tested against answers we know and the game has a song to play.

    python scripts/make_demo_song.py OUT_DIR
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.signal import butter, sosfilt

SR = 44100
BPM = 100.0
BEAT = 60.0 / BPM
BAR = 4 * BEAT
PROGRESSION = [  # (name, bass root MIDI, guitar power chord, keys triad)
    ("Dm", 26, (38, 45, 50), (62, 65, 69)),
    ("Bb", 34, (46, 53, 58), (58, 62, 65)),
    ("F", 29, (41, 48, 53), (60, 65, 69)),
    ("A", 33, (45, 52, 57), (61, 64, 69)),
]
REPEATS = 4
COUNT_IN_BARS = 1


def hz(midi: float) -> float:
    return 440.0 * 2 ** ((midi - 69) / 12)


def tone(midi: int, dur: float, harmonics: int, rolloff: float, decay: float, attack: float = 0.004) -> np.ndarray:
    t = np.arange(int(dur * SR)) / SR
    f = hz(midi)
    out = np.zeros_like(t)
    for k in range(1, harmonics + 1):
        if k * f > SR / 2:
            break
        out += np.sin(2 * np.pi * k * f * t) / k ** rolloff * np.exp(-t * decay * k ** 0.5)
    env = np.minimum(1.0, t / attack)
    release = np.minimum(1.0, (dur - t) / 0.02)
    return out * env * np.clip(release, 0, 1)


def noise(dur: float, lo: float | None, hi: float | None, decay: float, rng) -> np.ndarray:
    n = int(dur * SR)
    x = rng.standard_normal(n)
    if lo and hi:
        x = sosfilt(butter(4, [lo, hi], btype="bandpass", fs=SR, output="sos"), x)
    elif lo:
        x = sosfilt(butter(4, lo, btype="highpass", fs=SR, output="sos"), x)
    return x * np.exp(-np.arange(n) / SR * decay)


def kick(dur: float = 0.35) -> np.ndarray:
    t = np.arange(int(dur * SR)) / SR
    freq = 45 + 110 * np.exp(-t * 30)
    return np.sin(2 * np.pi * np.cumsum(freq) / SR) * np.exp(-t * 9)


def add(track: np.ndarray, sound: np.ndarray, at: float, gain: float) -> None:
    i = int(at * SR)
    j = min(len(track), i + len(sound))
    track[i:j] += gain * sound[: j - i]


def build() -> tuple[dict[str, np.ndarray], dict]:
    rng = np.random.default_rng(7)
    bars = COUNT_IN_BARS + len(PROGRESSION) * REPEATS
    length = int((bars * BAR + 2.0) * SR)
    stems = {name: np.zeros(length) for name in ("bass", "guitar", "keys", "drums")}
    truth = {"bpm": BPM, "key": "D minor", "bassTuning": "drop-d", "bass": [], "chords": [], "drums": []}

    # Count-in: four hi-hat clicks.
    for beat in range(4):
        add(stems["drums"], noise(0.06, 8000, None, 70, rng), beat * BEAT, 0.5)
        truth["drums"].append({"t": round(beat * BEAT, 4), "piece": "hihat"})

    for r in range(REPEATS):
        for c, (name, root, power, triad) in enumerate(PROGRESSION):
            bar_index = COUNT_IN_BARS + r * len(PROGRESSION) + c
            start = bar_index * BAR
            truth["chords"].append({"t": round(start, 4), "d": round(BAR, 4), "name": name})
            # Bass: root on every eighth note.
            for e in range(8):
                t = start + e * BEAT / 2
                add(stems["bass"], tone(root, BEAT / 2 * 0.92, 8, 1.2, 3.0), t, 0.55)
                truth["bass"].append({"t": round(t, 4), "midi": root})
            # Guitar: power chord on 1, the "and" of 2, and 4.
            for beat_pos in (0.0, 1.5, 3.0):
                for i, p in enumerate(power):
                    add(stems["guitar"], tone(p, BEAT * 0.9, 12, 1.0, 2.5), start + beat_pos * BEAT + i * 0.008, 0.18)
            # Keys: sustained triad for the whole bar.
            for p in triad:
                add(stems["keys"], tone(p, BAR * 0.97, 6, 1.5, 1.2, attack=0.01), start, 0.14)
            # Drums: kick 1 & 3, snare 2 & 4, hi-hat eighths, crash every 4 bars.
            for beat in range(4):
                t = start + beat * BEAT
                if beat in (0, 2):
                    add(stems["drums"], kick(), t, 0.9)
                    truth["drums"].append({"t": round(t, 4), "piece": "kick"})
                else:
                    add(stems["drums"], noise(0.2, 1200, 6000, 18, rng), t, 0.5)
                    add(stems["drums"], tone(55, 0.12, 2, 1.0, 25.0), t, 0.4)
                    truth["drums"].append({"t": round(t, 4), "piece": "snare"})
            for e in range(8):
                t = start + e * BEAT / 2
                if e == 0 and c == 0:
                    add(stems["drums"], noise(1.6, 5000, None, 2.2, rng), t, 0.35)
                    truth["drums"].append({"t": round(t, 4), "piece": "crash"})
                else:
                    add(stems["drums"], noise(0.05, 8000, None, 80, rng), t, 0.3)
                    truth["drums"].append({"t": round(t, 4), "piece": "hihat"})
    return stems, truth


def main(out_dir: str) -> None:
    out = Path(out_dir)
    (out / "stems").mkdir(parents=True, exist_ok=True)
    stems, truth = build()
    mix = sum(stems.values())
    peak = np.max(np.abs(mix)) + 1e-9
    for name, data in stems.items():
        sf.write(str(out / "stems" / f"{name}.wav"), (data / peak * 0.9).astype(np.float32), SR)
    sf.write(str(out / "mix.wav"), (mix / peak * 0.9).astype(np.float32), SR)
    (out / "truth.json").write_text(json.dumps(truth, indent=1))
    print(f"wrote {out}")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "demo-song")
