"""Rapped and spoken vocals: the rhythm of the words, where there's no melody to sing.

A sung phrase is mostly steady notes; speech glides, so the pitch tracker finds little in it,
or only short scraps. Phrases like that become "spoken" syllables: a time and a length, no pitch.
Phrases the tracker follows well are left exactly as they were.
"""

from __future__ import annotations

import numpy as np

from .notes import Note

FPS = 100  # envelope frames a second
BAND = (400.0, 4000.0)  # where vowels are loudest, above most of what leaks in from the bass and kick
PHRASE_GAP = 0.35  # quieter than this long: a new phrase
LONGEST_PHRASE = 4.0  # longer ones are judged in pieces (a verse can turn into a hook without a breath)
SUNG_COVERAGE = 0.6  # this much of a phrase on steady notes: it's sung
SUNG_NOTE = 0.2  # typical (median) note this long: it's sung
KEEP_NOTE = 0.25  # a steady note this long inside a spoken phrase stays a sung note
GLIDING = 0.2  # notes whose pitch moves this far (semitones, on average) are speech sliding past, not singing
VOICED = 0.45  # how periodic the loudest part of a syllable is (a drum hit isn't)


def _envelope(y: np.ndarray, sr: int) -> np.ndarray:
    """Loudness (the square root of the level) of the vowel band, smoothed to syllable speed."""
    from scipy.signal import butter, sosfiltfilt

    hop = sr // FPS
    band = sosfiltfilt(butter(4, [BAND[0], min(BAND[1], sr * 0.45)], btype="band", fs=sr, output="sos"), y)
    n = len(band) // hop
    level = np.sqrt(np.mean(band[: n * hop].reshape(n, hop) ** 2, axis=1))
    return np.maximum(0.0, sosfiltfilt(butter(2, 15.0, fs=FPS, output="sos"), np.sqrt(level)))


def _periodic(y: np.ndarray, sr: int, t: float) -> float:
    """How periodic the sound around `t` is at a voice's pitch: near 1 for a vowel, near 0 for noise."""
    size = int(0.05 * sr)
    a = max(0, int(t * sr) - size // 2)
    x = y[a:a + size]
    if len(x) < size or not np.any(x):
        return 0.0
    x = (x - x.mean()) * np.hanning(size)
    spectrum = np.abs(np.fft.rfft(x, 2 * size)) ** 2
    r = np.fft.irfft(spectrum)[: size]
    window = np.hanning(size)
    w = np.fft.irfft(np.abs(np.fft.rfft(window, 2 * size)) ** 2)[: size]
    lo, hi = int(sr / 420.0), int(sr / 75.0)
    return float(np.max((r[lo:hi] / r[0]) / np.maximum(w[lo:hi] / w[0], 0.05)))


def syllables(e: np.ndarray) -> list[tuple[float, float, float, float]]:
    """(start, length, loudness, peak time) of each bump in the envelope `e`. A syllable starts
    where it gets louder fastest, which is where its vowel (and so its beat) is heard."""
    from scipy.signal import find_peaks

    peaks, _ = find_peaks(e, height=0.25, prominence=0.08, distance=8)
    out = []
    for i, p in enumerate(peaks):
        before = peaks[i - 1] if i else max(0, p - 40)
        valley = before + int(np.argmin(e[before:p + 1]))
        rise = np.diff(e[valley:p + 1])
        start = valley + int(np.argmax(rise)) if len(rise) else p
        after = peaks[i + 1] if i + 1 < len(peaks) else min(len(e) - 1, p + 60)
        low = p + int(np.argmin(e[p:after + 1]))
        faded = np.flatnonzero(e[p:low + 1] < e[low] + 0.4 * (e[p] - e[low]))
        end = p + int(faded[0]) if len(faded) else low
        out.append((start / FPS, max(0.06, (end - start) / FPS), float(min(1.0, e[p])), p / FPS))
    return out


def _phrases(e: np.ndarray) -> list[tuple[int, int]]:
    """Runs of singing or talking (frames), cut at their quietest points when they're long."""
    loud = np.flatnonzero(e > 0.2)
    if len(loud) == 0:
        return []
    cuts = np.flatnonzero(np.diff(loud) > PHRASE_GAP * FPS)
    runs = list(zip(loud[np.r_[0, cuts + 1]], loud[np.r_[cuts, len(loud) - 1]] + 1))
    out = []
    while runs:
        a, b = runs.pop(0)
        if b - a <= LONGEST_PHRASE * FPS:
            out.append((int(a), int(b)))
            continue
        lo, hi = a + FPS, min(b - FPS // 2, a + int(LONGEST_PHRASE * FPS))
        cut = lo + int(np.argmin(e[lo:hi]))
        out.append((int(a), int(cut)))
        runs.insert(0, (cut, b))
    return out


def transcribe_speech(y: np.ndarray, sr: int, notes: list[Note]) -> tuple[list[Note], list[dict]]:
    """The sung notes that stay, and the spoken syllables [{"t", "d", "vel"}], of a vocals stem
    whose melody (`notes`) has been transcribed."""
    if len(y) < sr // 2 or not np.any(y):
        return notes, []
    e = _envelope(y, sr)
    active = e[e > 0.1 * e.max()]
    e = e / (np.percentile(active, 95) + 1e-9)
    found = syllables(e)
    spoken: list[dict] = []
    dropped: set[int] = set()
    for a, b in _phrases(e):
        t0, t1 = a / FPS, b / FPS
        inside = [s for s in found if t0 - 0.05 <= s[0] < t1]
        if len(inside) < 3 or len(inside) / (t1 - t0) < 1.5:
            continue
        sung = [n for n in notes if n.t < t1 and n.t + n.d > t0]
        covered = sum(min(n.t + n.d, t1) - max(n.t, t0) for n in sung)
        if sung:
            length = np.median([n.d for n in sung])
            glide = np.average([n.glide for n in sung], weights=[n.d for n in sung])
            if length >= SUNG_NOTE or (glide < GLIDING and covered >= SUNG_COVERAGE * np.sum(e[a:b] > 0.2) / FPS):
                continue
        if np.median([_periodic(y, sr, s[3]) for s in inside]) < VOICED:
            continue  # claps, breath or drums leaking in, not a voice
        held = [n for n in sung if n.d >= KEEP_NOTE]
        dropped.update(id(n) for n in sung if n.d < KEEP_NOTE)
        for start, length, loudness, _ in inside:
            if not any(n.t - 0.08 < start < n.t + n.d for n in held):
                spoken.append({"t": round(start, 3), "d": round(length, 3), "vel": round(max(0.2, loudness), 2)})
    for s, after in zip(spoken, spoken[1:]):  # a syllable ends before the next begins
        s["d"] = round(max(0.05, min(s["d"], after["t"] - s["t"] - 0.02)), 3)
    return [n for n in notes if id(n) not in dropped], spoken
