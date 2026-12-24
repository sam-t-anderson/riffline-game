"""Rapped and spoken vocals: the rhythm of the words, where there's no melody to sing.

A sung phrase is mostly steady notes; speech glides, so the pitch tracker finds little in it,
or only short scraps. Phrases like that become "spoken" syllables: a time and a length, no pitch.
Phrases the tracker follows well are left exactly as they were.

How fast the words come tells the two apart as well, over a whole song: rap has twice as many as
singing. In a song full of words a phrase needn't glide as much to be rap; in one with few, it
has to glide more.
"""

from __future__ import annotations

import numpy as np

from .notes import VOICE_HOP, VOICE_SR, Note, follow_voice

FPS = 100  # envelope frames a second
BAND = (400.0, 4000.0)  # where vowels are loudest, above most of what leaks in from the bass and kick
PHRASE_GAP = 0.35  # quieter than this long: a new phrase
LONGEST_PHRASE = 4.0  # longer ones are judged in pieces (a verse can turn into a hook without a breath)
STILL = (0.12, 0.6)  # a sung pitch stays within so many semitones for so many seconds
HELD, FASTER = 0.6, 0.12  # singing holds still this much of the time, at 5 syllables a second; more if it's faster
# With so many syllables of the words for each second there's a voice, HELD goes up (or down) by so much. Little by
# little: the words aren't heard quite the same every time.
WORDS, MORE = (2.0, 3.0, 4.0), (-0.2, 0.0, 0.1)
FEWEST = 0.8  # no real song has fewer words than that (1.0 to 5.7 in 29 of them): most of them weren't heard, or aren't known
HELD_SONG = 0.75  # ...but a song that holds its pitch this much of the time, all in all, is sung, however many words it has
RARELY = 0.08  # less than this share of a song spoken: it's a sung song, with a shout or two
KEEP_NOTE = 0.25  # a steady note this long inside a spoken phrase stays a sung note
SLIDING = 0.6  # ...unless its pitch moves this far (semitones)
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


def _still(pitch: np.ndarray) -> np.ndarray:
    """Where a followed voice (follow_voice) holds its pitch, as singers do and talkers don't."""
    size = int(round(STILL[0] * VOICE_SR / VOICE_HOP))
    out = np.zeros(len(pitch), dtype=bool)
    if len(pitch) < size:
        return out
    windows = np.lib.stride_tricks.sliding_window_view(pitch, size)
    for i in np.flatnonzero(np.isfinite(windows).all(axis=1) & (np.ptp(np.nan_to_num(windows), axis=1) < STILL[1])):
        out[i:i + size] = True
    return out


def _wordiness(said: int, seconds: float, held: float) -> float:
    """What to add to HELD in a song with `said` syllables in its words and so many seconds of voice (0, or too few to be
    all of them: its words aren't known)."""
    if seconds <= 0 or said < FEWEST * seconds:
        return 0.0
    more = float(np.interp(said / seconds, WORDS, MORE))
    return more if held < HELD_SONG else min(0.0, more)


def transcribe_speech(y: np.ndarray, sr: int, notes: list[Note],
                      pitch: np.ndarray | None = None, said: int = 0) -> tuple[list[Note], list[dict]]:
    """The sung notes that stay, and the spoken syllables [{"t", "d", "vel"}], of a vocals stem
    whose melody (`notes`) has been transcribed. `pitch`: the voice as follow_voice followed it.
    `said`: how many syllables its words have, when they're known."""
    if len(y) < sr // 2 or not np.any(y):
        return notes, []
    if pitch is None:
        pitch, _ = follow_voice(y, sr)
    still = _still(pitch)
    frames = VOICE_SR / VOICE_HOP
    e = _envelope(y, sr)
    active = e[e > 0.1 * e.max()]
    e = e / (np.percentile(active, 95) + 1e-9)
    found = syllables(e)
    talked = []
    phrases = [(a / FPS, b / FPS) for a, b in _phrases(e)]
    helds = []  # how much of each its pitch is held
    for t0, t1 in phrases:
        span = slice(int(t0 * frames), int(t1 * frames))
        voiced = np.isfinite(pitch[span]).sum()
        helds.append(still[span].sum() / voiced if voiced > 4 else 0.0)
    seconds = sum(t1 - t0 for t0, t1 in phrases)
    most = HELD + _wordiness(said, seconds, sum(h * (t1 - t0) for h, (t0, t1) in zip(helds, phrases)) / max(seconds, 1e-9))
    for held, (t0, t1) in zip(helds, phrases):
        inside = [s for s in found if t0 - 0.05 <= s[0] < t1]
        rate = len(inside) / (t1 - t0)
        if len(inside) < 3 or rate < 1.5:
            continue
        if held >= most + FASTER * (rate - 5.0):
            continue
        if np.median([_periodic(y, sr, s[3]) for s in inside]) < VOICED:
            continue  # claps, breath or drums leaking in, not a voice
        talked.append((t0, t1, inside))
    if sum(t1 - t0 for t0, t1, _ in talked) < RARELY * seconds:
        return notes, []
    spoken: list[dict] = []
    dropped: set[int] = set()
    for t0, t1, inside in talked:
        sung = [n for n in notes if n.t < t1 and n.t + n.d > t0]
        held_notes = [n for n in sung if n.d >= KEEP_NOTE and n.glide < SLIDING]
        dropped.update(id(n) for n in sung if n not in held_notes)
        for start, length, loudness, _ in inside:
            if not any(n.t - 0.08 < start < n.t + n.d for n in held_notes):
                spoken.append({"t": round(start, 3), "d": round(length, 3), "vel": round(max(0.2, loudness), 2)})
    for s, after in zip(spoken, spoken[1:]):  # a syllable ends before the next begins
        s["d"] = round(max(0.05, min(s["d"], after["t"] - s["t"] - 0.02)), 3)
    return [n for n in notes if id(n) not in dropped], spoken
