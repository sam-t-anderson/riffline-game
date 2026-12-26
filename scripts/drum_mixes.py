"""Songs to train the drum detector on (scripts/train_drums.py), made from open recordings only.

The Groove MIDI drummers hardly ever hit a crash (1 of 500 hits), never keep time on one, and play alone, while the
detector listens to drums separated from full songs. So their performances are given what's missing and played by
StemGMD's acoustic kits (or left to the drummer's own electronic one, with crashes laid over it), other instruments are
put beside them (GuitarSet's guitars, clean and distorted, a synthetic bass and synthetic keys), and Demucs separates
the drums again, with everything it takes away and leaves behind.

Everything here is in stereo at 44.1 kHz; a hit is (seconds, piece, velocity).
"""

from __future__ import annotations

import random
from pathlib import Path

import numpy as np
from scipy.signal import butter, fftconvolve, sosfilt

SR = 44100
Hit = tuple[float, str, int]
HATS = ("hihat", "hihat-open")
STEMGMD_PIECES = {"kick": "kick", "snare": "snare", "hihat_closed": "hihat", "hihat_open": "hihat-open",
                  "hi_tom": "tom1", "mid_tom": "tom2", "low_tom": "tom3", "crash_left": "crash", "ride": "ride"}
LONGEST = {"crash": 6.0, "ride": 4.0, "hihat-open": 2.0}  # seconds of a hit that are kept; others 1.2


def read(path: Path) -> np.ndarray:
    """(2, samples) at `SR`."""
    import soundfile

    y, sr = soundfile.read(str(path), dtype="float32", always_2d=True)
    y = np.repeat(y, 2, axis=1).T if y.shape[1] == 1 else y[:, :2].T
    if sr != SR:
        import librosa

        y = librosa.resample(y, orig_sr=sr, target_sr=SR)
    return y


def load_kits(root: Path) -> dict[str, dict[str, list[tuple[int, np.ndarray]]]]:
    """kit -> piece -> [(velocity, sound)], quietest first, from <kit>/<piece>-<layer 0-9>.wav (velocities 30-127)."""
    kits: dict[str, dict[str, list]] = {}
    for wav in sorted(root.rglob("*.wav")):
        name, _, layer = wav.stem.rpartition("-")
        piece = STEMGMD_PIECES.get(name)
        if piece is None or not layer.isdigit():
            continue
        y = read(wav)[:, :int(LONGEST.get(piece, 1.2) * SR)]
        fade = min(y.shape[1], SR // 5)
        y[:, -fade:] *= np.linspace(1.0, 0.0, fade, dtype=np.float32)
        kits.setdefault(wav.parent.name, {}).setdefault(piece, []).append((int(round(30 + int(layer) * 97 / 9)), y))
    for kit in kits.values():
        for hits in kit.values():
            hits.sort(key=lambda x: x[0])
    return kits


# ---- what's played -------------------------------------------------------------------------------

def with_crashes(notes: list[Hit], bpm: float, seconds: float, rng: random.Random, only_add: bool = False) -> list[Hit]:
    """The same performance as a rock or pop drummer might play it. Crashes go where they usually do, on the one of a
    passage, with a kick; and time is kept on another cymbal for a while. With `only_add` nothing is taken away or
    moved: what the drummer really played can still be heard."""
    beat = 60.0 / bpm
    bar = 4 * beat
    often = rng.choice([0.0, 0.3, 0.8, 1.0])  # of the passages that start with a crash
    now_and_then = rng.choice([0.0, 0.1, 0.35])
    kicked, lonely = rng.choice([(0.9, 0.85), (0.9, 0.85), (0.3, 0.4)])  # how often with a kick, and without a hi-hat
    out: list[Hit] = []
    added: list[Hit] = []
    at = 0.0
    while at < seconds:
        long = rng.choice([2, 4, 4, 8]) * bar
        here = [n for n in notes if at - 0.03 <= n[0] < at + long - 0.03]
        style = "as played" if only_add else rng.choices(
            ["as played", "to the ride", "to the hi-hat", "open hats", "on the crash", "ride and hats"], [8, 3, 2, 2, 3, 2])[0]
        for t, piece, velocity in here:
            on_the_beat = abs((t - at + beat / 2) % beat - beat / 2) < 0.12 * beat
            if style == "to the ride" and piece in HATS:
                piece = "ride"
            elif style == "to the hi-hat" and piece == "ride":
                piece = "hihat"
            elif style == "open hats" and piece in ("hihat", "ride"):
                piece = "hihat-open"
            elif style == "on the crash" and piece in (*HATS, "ride"):
                if not on_the_beat:
                    continue
                piece, velocity = "crash", max(60, velocity)
            elif style == "ride and hats" and piece == "ride" and on_the_beat:
                out.append((t, "hihat", rng.randint(40, 100)))
            elif style == "ride and hats" and piece == "hihat":
                out.append((t, "ride", velocity))
            out.append((t, piece, velocity))
        for k in range(int(round(long / beat))):
            t = at + k * beat
            chance = often if k == 0 else now_and_then * (0.6 if k % 4 == 0 else 0.15)
            if t < seconds - 0.1 and rng.random() < chance:
                near = [n[0] for n in here if abs(n[0] - t) < 0.06 and n[1] in ("kick", "snare", *HATS, "ride")]
                added.append((min(near, key=lambda x: abs(x - t)) if near else t, "crash", rng.randint(70, 127)))
        at += long
    for t, _, _ in added:
        if not only_add:  # the hand that hits the crash doesn't hit the hi-hat
            if rng.random() < lonely:
                out = [n for n in out if not (abs(n[0] - t) < 0.04 and n[1] in (*HATS, "ride", "crash"))]
            if not any(abs(n[0] - t) < 0.04 and n[1] in ("kick", "snare") for n in out) and rng.random() < kicked:
                out.append((t, "kick", rng.randint(80, 127)))
            elif rng.random() < 0.25 * (1.0 - kicked):  # a crash alone: or "kick and hi-hat" is learnt to be one
                out = [n for n in out if not (abs(n[0] - t) < 0.04 and n[1] in ("kick", "snare"))]
    return sorted(out + added)


def play(notes: list[Hit], samples: int, kit: dict, rng: random.Random, pieces: tuple[str, ...] = ()) -> np.ndarray:
    """`notes` on an acoustic kit, each piece as loud and as high as somebody may have mixed and tuned it (`pieces`:
    only those). A closed hi-hat ends an open one's ringing."""
    out = np.zeros((2, samples + 7 * SR), dtype=np.float32)
    level = {p: 10 ** (rng.gauss(0.0, 3.5 if p in ("crash", "ride", *HATS) else 2.0) / 20) for p in kit}
    tuned = {p: rng.uniform(0.7, 1.4) if p == "crash" else rng.uniform(0.9, 1.12) for p in kit}
    sounds = {}
    hats = sorted(t for t, p, _ in notes if p in HATS)
    for t, piece, velocity in notes:
        layers = kit.get(piece)
        if not layers or (pieces and piece not in pieces):
            continue
        layer = min(range(len(layers)), key=lambda i: abs(layers[i][0] - velocity))
        if (piece, layer) not in sounds:
            y = layers[layer][1]
            where = np.arange(0, y.shape[1] - 1, tuned[piece])
            sounds[piece, layer] = np.stack([np.interp(where, np.arange(y.shape[1]), c) for c in y]).astype(np.float32)
        y = sounds[piece, layer]
        start = max(0, int(t * SR))
        if piece == "hihat-open":
            i = np.searchsorted(hats, t + 0.02)
            if i < len(hats) and (hats[i] - t) * SR < y.shape[1]:
                y = y[:, :int((hats[i] - t) * SR)].copy()
                fade = min(y.shape[1], int(0.02 * SR))
                y[:, -fade:] *= np.linspace(1.0, 0.0, fade, dtype=np.float32)
        end = min(out.shape[1], start + y.shape[1])
        if end > start:
            out[:, start:end] += y[:, : end - start] * level[piece] * (0.5 + 0.5 * velocity / 127)
    return out[:, :samples]


# ---- what's beside it ----------------------------------------------------------------------------

def _shelf(y: np.ndarray, hz: float, db: float, kind: str) -> np.ndarray:
    return y + (10 ** (db / 20) - 1) * sosfilt(butter(2, hz, btype=kind, fs=SR, output="sos"), y).astype(np.float32)


def recorded(y: np.ndarray, rng: random.Random) -> np.ndarray:
    """Another microphone, room and mixing desk."""
    y = _shelf(_shelf(y, rng.uniform(100, 400), rng.uniform(-6, 6), "low"), rng.uniform(3000, 9000), rng.uniform(-8, 6), "high")
    if rng.random() < 0.6:
        n = int(SR * rng.uniform(0.15, 1.2))
        t = np.arange(n) / SR
        noise = np.random.default_rng(rng.randrange(1 << 30)).standard_normal((2, n)) * np.exp(-t * rng.uniform(4, 14))
        wet = fftconvolve(y, noise.astype(np.float32), axes=1)[:, : y.shape[1]]
        y = y + wet * rng.uniform(0.05, 0.35) * np.abs(y).max() / (np.abs(wet).max() + 1e-9)
    return y.astype(np.float32)


def _pan(y: np.ndarray, rng: random.Random) -> np.ndarray:
    side = rng.uniform(-0.8, 0.8)
    return np.stack([y * np.cos((side + 1) * np.pi / 4), y * np.sin((side + 1) * np.pi / 4)]).astype(np.float32)


def band(samples: int, bpm: float, guitars: list[Path], rng: random.Random) -> np.ndarray:
    """Guitars, a bass and keys, each there or not, over chords of their own."""
    out = np.zeros((2, samples), dtype=np.float32)
    loud = lambda y: y / (np.sqrt(np.mean(y * y)) + 1e-9)
    for _ in range(rng.choice([1, 1, 2, 3]) if guitars else 0):
        g = read(rng.choice(guitars))[0]
        speed = rng.uniform(0.8, 1.2)
        g = np.interp(np.arange(0, len(g) - 1, speed), np.arange(len(g)), g).astype(np.float32)
        g = np.tile(g, samples // len(g) + 1)[:samples]
        if rng.random() < 0.55:  # an amplifier turned up
            g = np.tanh(loud(g) * rng.uniform(2, 25))
            g = sosfilt(butter(4, [90, rng.uniform(4500, 9000)], btype="bandpass", fs=SR, output="sos"), g).astype(np.float32)
        out += _pan(loud(g) * rng.uniform(0.4, 1.0), rng)
    beat = 60.0 / bpm
    steps = int(samples / SR / beat) + 2
    chords = np.repeat([rng.choice([0, 3, 5, 7, 8, 10]) for _ in range(steps // 4 + 1)], 4)[:steps]
    root = rng.uniform(36.0, 52.0)
    t = np.arange(samples) / SR
    step = np.minimum((t / beat).astype(int), steps - 1)

    def tone(notes: np.ndarray, bright: float, falls: float) -> np.ndarray:
        phase = np.cumsum(440.0 * 2 ** ((notes[step] - 69) / 12)) / SR
        y = sum(np.sin(2 * np.pi * phase * k) * bright ** k for k in range(1, 7))
        return (y * np.exp(-falls * (t - step * beat))).astype(np.float32)

    if rng.random() < 0.85:
        out += np.repeat(loud(np.tanh(tone(root - 12 + chords, rng.uniform(0.3, 0.8), rng.uniform(0.5, 4)) * rng.uniform(0.5, 3)))[None], 2, 0) * rng.uniform(0.4, 1.0)
    if rng.random() < 0.6:
        third = rng.choice([3, 4])
        out += _pan(loud(sum(tone(root + 12 + chords + k, rng.uniform(0.3, 0.9), rng.uniform(0.3, 5)) for k in (0, third, 7))) * rng.uniform(0.3, 0.8), rng)
    if rng.random() < 0.4:  # a noisy synthesizer, or an effect: a wash that isn't a cymbal
        noise = np.random.default_rng(rng.randrange(1 << 30)).standard_normal(samples).astype(np.float32)
        low = rng.uniform(800, 5000)
        noise = sosfilt(butter(2, [low, min(20000.0, low * rng.uniform(2, 6))], btype="bandpass", fs=SR, output="sos"), noise)
        every = rng.choice([1, 2, 4, 8]) * beat
        since = t % every
        shape = np.exp(-since * rng.uniform(1, 12)) if rng.random() < 0.6 else since / every
        out += _pan(loud((noise * shape).astype(np.float32)) * rng.uniform(0.1, 0.5), rng)
    return out


def mix(drums: np.ndarray, others: np.ndarray, rng: random.Random) -> np.ndarray:
    """A finished song: `others` between 8 dB quieter and 8 dB louder than the drums, pressed together as records are."""
    rms = lambda y: float(np.sqrt(np.mean(y * y))) + 1e-9
    y = drums / rms(drums) + others / rms(others) * 10 ** (rng.uniform(-8, 8) / 20)
    y = y / (np.percentile(np.abs(y), 99.9) + 1e-9)
    if rng.random() < 0.6:
        hard = rng.uniform(1.0, 2.5)
        y = np.tanh(y * hard) / np.tanh(hard)
    return (0.9 * y / (np.abs(y).max() + 1e-9)).astype(np.float32)
