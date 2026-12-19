"""Plays a score: a small band of made-up instruments, for songs that come as a MIDI file or sheet music
with no recording.

Every note is cut from one sound per pitch, made once: plucked strings for guitar and bass, struck ones
for piano, a soft reed for the voice, and a kit. Nothing is sampled, so there's nothing to download and no
licence to keep. It is something to play along with, not a record.
"""

from __future__ import annotations

from functools import lru_cache

import numpy as np

from .score import GM_DRUMS, Part

SR = 44100
LONGEST = 6.0  # seconds a string rings
PAN = {"guitar": -0.35, "keys": 0.3, "other": 0.15, "bass": 0.0, "drums": 0.0, "vocals": 0.0}
LEVEL = {"guitar": -23.0, "keys": -22.5, "other": -27.0, "bass": -21.5, "drums": -21.0, "vocals": -22.0}  # dB while playing
ROOM = {"guitar": 0.16, "keys": 0.2, "other": 0.3, "bass": 0.04, "drums": 0.12, "vocals": 0.22}


def _hz(midi: float) -> float:
    return 440.0 * 2.0 ** ((midi - 69) / 12.0)


def _times(seconds: float) -> np.ndarray:
    return np.arange(int(seconds * SR)) / SR


def _lowpass(y: np.ndarray, hz: float, order: int = 2) -> np.ndarray:
    from scipy.signal import butter, sosfilt

    return sosfilt(butter(order, min(hz, SR * 0.45), fs=SR, output="sos"), y)


def _band(y: np.ndarray, low: float, high: float | None) -> np.ndarray:
    from scipy.signal import butter, sosfilt

    edge = low if high is None else [low, high]
    return sosfilt(butter(2, edge, btype="highpass" if high is None else "bandpass", fs=SR, output="sos"), y)


def _noise(n: int, seed: int) -> np.ndarray:
    return np.random.default_rng(seed).standard_normal(n)


# ---- one sound per pitch ----------------------------------------------------------------------------

@lru_cache(maxsize=256)
def plucked(midi: int, bass: bool) -> np.ndarray:
    """A string: partials a little sharp of the harmonic series, the high ones dying first, weaker where the
    pick (an eighth of the way along) can't move them."""
    f = _hz(midi)
    seconds = float(np.clip(5.5 - (midi - 30) * 0.045, 1.6, LONGEST))
    t = _times(seconds)
    out = np.zeros_like(t)
    stiff = 0.00006 if bass else 0.00012
    spot = 0.17 if bass else 0.13
    bright = 1500.0 if bass else 3600.0
    phases = np.random.default_rng(midi).uniform(0, 2 * np.pi, 60)
    for k in range(1, 46):
        fk = f * k * np.sqrt(1.0 + stiff * k * k)
        if fk > min(SR * 0.42, bright * 4):
            break
        size = abs(np.sin(np.pi * k * spot)) / k * np.exp(-fk / bright)
        fall = (0.7 if bass else 1.1) + 0.0011 * fk + (midi - 40) * 0.018
        out += size * np.sin(2 * np.pi * fk * t + phases[k]) * np.exp(-t * max(0.35, fall))
    pick = _band(_noise(int(0.012 * SR), midi), 1200, 6000) * np.linspace(1, 0, int(0.012 * SR)) ** 2
    out[:len(pick)] += pick * 0.05 * np.abs(out).max()
    return _finish(out, 0.0025)


@lru_cache(maxsize=256)
def struck(midi: int) -> np.ndarray:
    """A piano string pair: two slightly apart, a fast fall and then a slow one."""
    f = _hz(midi)
    seconds = float(np.clip(6.0 - (midi - 30) * 0.05, 1.0, LONGEST))
    t = _times(seconds)
    out = np.zeros_like(t)
    stiff = 0.0003 * 2 ** ((midi - 60) / 14.0)
    for k in range(1, 26):
        fk = f * k * np.sqrt(1.0 + stiff * k * k)
        if fk > 9000:
            break
        size = np.exp(-0.32 * (k - 1)) * (1.0 if k > 1 else 0.85) * abs(np.sin(np.pi * k / 8.3) + 0.15)
        fall = 0.9 + 0.00085 * fk + max(0.0, (midi - 60) * 0.03)
        shape = 0.7 * np.exp(-t * fall * 1.5) + 0.35 * np.exp(-t * fall * 0.4)
        out += size * shape * (np.sin(2 * np.pi * fk * t) + np.sin(2 * np.pi * fk * 1.0006 * t + 0.6))
    knock = _band(_noise(int(0.02 * SR), midi), 150, 1800) * np.exp(-_times(0.02) * 220)
    out[:len(knock)] += knock[:len(out)] * 0.05 * np.abs(out).max()
    return _finish(out, 0.0018)


@lru_cache(maxsize=256)
def blown(midi: int) -> np.ndarray:
    """A soft reed with a little vibrato once it's settled, for a tune to be sung."""
    f = _hz(midi)
    t = _times(LONGEST)
    wobble = 0.0035 * np.clip((t - 0.25) / 0.4, 0, 1) * np.sin(2 * np.pi * 5.1 * t)
    phase = 2 * np.pi * np.cumsum(f * (1.0 + wobble)) / SR
    out = sum(size * np.sin(k * phase) for k, size in ((1, 1.0), (2, 0.28), (3, 0.34), (4, 0.08), (5, 0.1)) if k * f < 9000)
    return _finish(out, 0.03)


@lru_cache(maxsize=256)
def bowed(midi: int) -> np.ndarray:
    """Strings, organs and pads: several slightly different voices that swell in."""
    f = _hz(midi)
    t = _times(LONGEST)
    out = np.zeros_like(t)
    for voice, detune in enumerate((-0.0022, 0.0, 0.0019)):
        for k in range(1, 12):
            if f * k > 5200:
                break
            out += np.sin(2 * np.pi * f * k * (1 + detune) * t + voice * k) / k ** 1.35
    return _finish(out, 0.07)


def _finish(y: np.ndarray, attack: float) -> np.ndarray:
    n = max(2, int(attack * SR))
    y = y.astype(np.float32)
    y[:n] *= np.linspace(0.0, 1.0, n, dtype=np.float32)
    fade = min(len(y), int(0.1 * SR))
    y[-fade:] *= np.linspace(1.0, 0.0, fade, dtype=np.float32)
    return y / (float(np.abs(y).max()) + 1e-9)


@lru_cache(maxsize=32)
def drum(piece: str) -> np.ndarray:
    if piece == "kick":
        t = _times(0.4)
        tone = np.sin(2 * np.pi * np.cumsum(46 + 95 * np.exp(-t * 32) + 260 * np.exp(-t * 190)) / SR) * np.exp(-t * 8.5)
        click = _band(_noise(len(t), 1), 1500, 6000) * np.exp(-t * 350) * 0.25
        out = np.tanh(1.6 * tone) + click
    elif piece == "snare":
        t = _times(0.32)
        body = (np.sin(2 * np.pi * 188 * t) + 0.6 * np.sin(2 * np.pi * 331 * t)) * np.exp(-t * 26)
        wires = _band(_noise(len(t), 2), 900, 9500) * np.exp(-t * 15)
        out = 0.7 * body + 0.55 * wires
    elif piece in ("hihat", "hihat-pedal", "hihat-open"):
        t = _times(0.5 if piece == "hihat-open" else 0.12)
        out = _metal(t, 7200, 3) * np.exp(-t * {"hihat": 55, "hihat-pedal": 75, "hihat-open": 7.5}[piece]) * 0.55
    elif piece.startswith("tom"):
        base = {"tom1": 168, "tom2": 122, "tom3": 86}[piece]
        t = _times(0.55)
        out = np.sin(2 * np.pi * np.cumsum(base * (1 + 0.45 * np.exp(-t * 22))) / SR) * np.exp(-t * 7.5)
        out += _band(_noise(len(t), 4), 400, 3000) * np.exp(-t * 60) * 0.18
    elif piece == "ride":
        t = _times(1.4)
        out = _metal(t, 4300, 5) * (0.75 * np.exp(-t * 3.2) + np.exp(-t * 40)) * 0.45
    else:
        t = _times(2.4)
        out = _metal(t, 3200, 6) * (np.exp(-t * 2.1) + 0.8 * np.exp(-t * 14)) * 0.6
    out = out.astype(np.float32)
    fade = min(len(out), int(0.03 * SR))
    out[-fade:] *= np.linspace(1.0, 0.0, fade, dtype=np.float32)
    return out / (float(np.abs(out).max()) + 1e-9) * {"kick": 1.0, "snare": 0.85, "hihat": 0.3, "hihat-pedal": 0.22, "hihat-open": 0.34,
                                                       "ride": 0.34, "crash": 0.5}.get(piece, 0.8)


def _metal(t: np.ndarray, low: float, seed: int) -> np.ndarray:
    """Cymbals: partials in no order, and noise."""
    rng = np.random.default_rng(seed)
    out = _band(_noise(len(t), seed + 20), low, None)
    for f in rng.uniform(low * 0.8, 11500, 14):
        out += 0.35 * np.sin(2 * np.pi * f * t + rng.uniform(0, 6.28))
    return out


# ---- the band ---------------------------------------------------------------------------------------

def sound_of(part: Part, role: str):
    """(how to make a pitch, how long it rings on after it's let go)."""
    program = part.program if part.program is not None else -1
    if role == "guitar":
        return lambda m: plucked(m, False), 0.12
    if role == "bass":
        return lambda m: plucked(m, True), 0.09
    if role == "vocals" or 56 <= program <= 79:
        return blown, 0.12
    if 16 <= program <= 23 or 40 <= program <= 54 or 88 <= program <= 95:
        return bowed, 0.25
    return struck, 0.22


def play(tracks: dict[str, list[tuple[Part, list]]], seconds: float) -> dict[str, np.ndarray]:
    """Sounds for each track: {"guitar": [(part, [(time, length, ScoreNote)])]} -> stereo audio at 44.1 kHz."""
    out = {}
    size = int(seconds * SR)
    for name, players in tracks.items():
        y = np.zeros(size + int(LONGEST * SR), dtype=np.float32)
        for part, played in players:
            if not played:
                continue
            make, ring = sound_of(part, name)
            crowd = max(1.0, np.sqrt(np.mean([sum(abs(a - b) < 0.02 for b in near) for a, near in _close(played)])))
            for t, d, n in played:
                if part.drums:
                    piece = GM_DRUMS.get(n.midi)
                    if piece is None:
                        continue
                    sound = drum(piece)
                else:
                    sound = make(int(np.clip(n.midi, 12, 112)))
                    length = min(len(sound), int((d + ring) * SR))
                    let_go = min(length, int(ring * SR))
                    sound = sound[:length].copy()
                    sound[length - let_go:] *= np.linspace(1.0, 0.0, let_go, dtype=np.float32) ** 2
                at = int(t * SR)
                if at < 0 or at >= size:
                    continue
                y[at:at + len(sound)] += sound * ((0.35 + 0.65 * n.vel) / crowd)
        y = y[:size]
        peak = float(np.percentile(np.abs(y), 99.95)) if y.any() else 0.0
        if peak <= 0.0:
            continue
        if name == "guitar":  # a small speaker
            y = _lowpass(np.tanh(1.4 * y / peak), 4800)
        y = _held_down(y * (10 ** (LEVEL[name] / 20) / _strength(y)))
        out[name] = _in_a_room(y.astype(np.float32), PAN[name], ROOM[name])
    total = sum(out.values()) if out else np.zeros((2, size))
    gain = min(1.6, 0.89 / (float(np.abs(total).max()) + 1e-9))
    return {name: (y * gain).astype(np.float32) for name, y in out.items()}


def _strength(y: np.ndarray) -> float:
    """How loud a part is while it plays: the pauses don't count."""
    block = SR // 10
    n = len(y) // block
    power = np.mean(np.square(y[:n * block].reshape(n, block)), axis=1) if n else np.array([np.mean(np.square(y))])
    playing = power[power > 0.01 * float(power.max())]
    return float(np.sqrt(playing.mean())) + 1e-9 if len(playing) else 1.0


def _held_down(y: np.ndarray, most: float = 0.45) -> np.ndarray:
    """The hardest attacks rounded off, so one of them doesn't make everything else quiet."""
    over = np.abs(y) > most * 0.6
    soft = np.sign(y) * most * (0.6 + 0.4 * np.tanh((np.abs(y) / most - 0.6) / 0.4))
    return np.where(over, soft, y)


def _close(played: list) -> list[tuple[float, list[float]]]:
    """(time, the times near it) of up to 200 notes, to see how many sound at once."""
    times = [t for t, _, _ in played]
    pick = range(0, len(times), max(1, len(times) // 200))
    return [(times[i], times[max(0, i - 12):i + 13]) for i in pick]


@lru_cache(maxsize=1)
def _room() -> np.ndarray:
    rng = np.random.default_rng(11)
    t = _times(1.1)
    tail = rng.standard_normal((2, len(t))) * np.exp(-t * 6.0) * np.clip(t / 0.012, 0, 1)
    tail = np.stack([_lowpass(_band(x, 220, None), 5200) for x in tail])
    return (tail / np.sqrt(np.sum(tail ** 2, axis=1, keepdims=True))).astype(np.float32)


def _in_a_room(y: np.ndarray, pan: float, wet: float) -> np.ndarray:
    from scipy.signal import fftconvolve

    angle = (pan + 1.0) * np.pi / 4.0
    dry = np.stack([y * np.cos(angle), y * np.sin(angle)]) * np.sqrt(2.0)
    if wet <= 0.0:
        return dry
    tail = np.stack([fftconvolve(y, side)[:len(y)] for side in _room()])
    return (dry + wet * tail).astype(np.float32)
