"""Two voices at once: the tune where a harmony hides it, and the harmony itself.

pYIN follows one voice well and loses it as soon as a second one sings along: two voices a third
apart repeat together at a pitch neither is singing. So its answer is checked against the spectrum:
a pitch that somebody sings has harmonics that explain most of the sound, and the common beat of two
voices doesn't. Where pYIN fails that, the pitch that explains most is taken instead, and the rest is
searched for a second voice (after Klapuri, "Multiple fundamental frequency estimation by summing
harmonic amplitudes", 2006).

On real singing pYIN's pitch explains 0.77 or more of what the best pitch does nine times in ten; between
two voices, at most 0.64. (Measured on three songs against a third, independent method: docs/EVALUATION.md.)
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from .files import write_json
from .notes import VOICE_HOP, VOICE_SR, Note, follow_voice, sung_notes

SR = VOICE_SR
SIZE = 4096
HOP = 512
LOW, HIGH = 43.0, 84.0  # MIDI: the pitches a second voice is looked for in
STEP = 0.2  # semitones between the pitches tried
HARMONICS = 16
SECOND = 0.34  # a second voice explains at least this much of what the first does (whitened)...
SURE = 0.42  # ...and this much over a whole stretch of singing together
QUIET = 0.08  # of the loud parts: below this nobody is singing
NEAREST, FURTHEST = 2.4, 9.6  # semitones between the two voices (an octave apart, a voice sounds like its own echo)
LISTENER = 3  # goes up when the tune or the rap comes out better than before, so the game can offer to listen again
SUNG = 0.72  # a pitch that explains this much of what the best one does is being sung
SHORTEST = 0.16  # seconds, of a harmony note
TOGETHER = 0.6  # seconds the voices sing together at least, for it to be a harmony
PAUSE = 0.5  # a longer gap starts a new stretch
HOLDS = 0.2  # seconds a pitch holds still, to be singing


@dataclass
class Frames:
    """Per frame: the voice (MIDI) and the next one under or over it, how strong each is, how loud it all
    is, and whether pYIN followed that voice (otherwise it's only the strongest pitch there is)."""
    first: np.ndarray
    second: np.ndarray
    first_power: np.ndarray
    second_power: np.ndarray
    loud: np.ndarray
    followed: np.ndarray


def _spectrum(y: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """(magnitudes, whitened magnitudes), one row a frame."""
    import librosa
    from scipy.ndimage import uniform_filter1d

    mag = np.abs(librosa.stft(y, n_fft=SIZE, hop_length=HOP, window="hann")).T.astype(np.float32)
    # Whitening: vowels boost some harmonics by 20 dB or more; even them out, band by band.
    level = np.sqrt(np.maximum(uniform_filter1d(mag ** 2, 93, axis=1, mode="nearest"), 0.0)) + 1e-6  # about 500 Hz wide
    floor = np.percentile(level, 95) * 0.01
    return mag, mag * np.maximum(level, floor) ** (0.33 - 1.0)


def _grid() -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """The pitches tried, the bin of each one's harmonics, and the harmonics' weights."""
    pitches = np.arange(LOW, HIGH + 1e-6, STEP)
    hz = 440.0 * 2 ** ((pitches - 69) / 12)
    h = np.arange(1, HARMONICS + 1)
    bins = np.round(hz[:, None] * h[None, :] * SIZE / SR).astype(int)
    weights = (hz[:, None] + 52.0) / (hz[:, None] * h[None, :] + 320.0)
    weights[bins >= SIZE // 2] = 0.0
    return pitches, np.minimum(bins, SIZE // 2), weights.astype(np.float32)


def _salience(spectrum: np.ndarray, bins: np.ndarray, weights: np.ndarray) -> np.ndarray:
    from scipy.ndimage import maximum_filter1d

    near = maximum_filter1d(spectrum, 3, axis=1, mode="nearest")
    out = np.empty((len(spectrum), len(bins)), dtype=np.float32)
    for a in range(0, len(spectrum), 512):  # a block at a time keeps the memory small
        out[a:a + 512] = np.einsum("fph,ph->fp", near[a:a + 512][:, bins], weights, optimize=True)
    return out


def _without(spectrum: np.ndarray, pitch: np.ndarray) -> np.ndarray:
    """The spectrum with the harmonics of `pitch` (MIDI per frame, NaN: leave it) taken out."""
    out = spectrum.copy()
    k = np.arange(spectrum.shape[1])
    for i in np.flatnonzero(np.isfinite(pitch)):
        f = 440.0 * 2 ** ((pitch[i] - 69) / 12) * SIZE / SR  # in bins
        h = np.maximum(1, np.round(k / f))
        width = 2.2 + 0.006 * k  # wider higher up: vibrato smears the upper harmonics
        out[i] *= np.clip((np.abs(k - h * f) - width) / 1.0, 0.0, 1.0)
    return out


def frames(y: np.ndarray, followed: np.ndarray) -> Frames:
    """`followed`: what pYIN makes of the same sound, VOICE_HOP apart (NaN: nothing)."""
    mag, white = _spectrum(y)
    pitches, bins, weights = _grid()
    loud = np.sqrt(np.sum(mag ** 2, axis=1))
    loud = loud / (np.percentile(loud, 95) + 1e-9)
    one = _salience(white, bins, weights)
    rows = np.arange(len(one))

    def power(table: np.ndarray, at: np.ndarray, reach: int) -> np.ndarray:
        return np.max([table[rows, np.clip(at + d, 0, len(pitches) - 1)] for d in range(-reach, reach + 1)], axis=0)

    best = np.argmax(one, axis=1)
    step = HOP // VOICE_HOP
    pairs = np.full((len(one), step), np.nan)
    inside = followed[: len(one) * step]
    pairs[: len(inside) // step] = inside[: len(inside) // step * step].reshape(-1, step)
    steady = np.isfinite(pairs).all(axis=1)
    steady[steady] = np.ptp(pairs[steady], axis=1) < 1.0
    pitch = np.where(steady, np.mean(np.where(steady[:, None], pairs, 0.0), axis=1), 0.0)
    at = np.round((pitch - LOW) / STEP).astype(int)
    explained = power(one, at, 2) / (one[rows, best] + 1e-9)
    trusted = steady & (pitch >= LOW) & (pitch <= HIGH) & (explained >= SUNG)
    first = np.where(trusted, pitch, pitches[best]).astype(float)
    first_power = np.where(trusted, power(one, at, 2), power(one, best, 1))
    two = _salience(_without(white, first), bins, weights)
    apart = np.abs(pitches[None, :] - first[:, None])
    two[(apart < NEAREST) | (apart > FURTHEST)] = 0.0
    other = np.argmax(two, axis=1)
    return Frames(first, pitches[other].astype(float), first_power, two[rows, other], loud, trusted)


def _stretches(on: np.ndarray, gap: int) -> list[tuple[int, int]]:
    """Runs of `on` frames, joined across gaps of up to `gap`."""
    out: list[list[int]] = []
    for i in np.flatnonzero(on):
        if out and i - out[-1][1] <= gap:
            out[-1][1] = i + 1
        else:
            out.append([i, i + 1])
    return [(a, b) for a, b in out]


def _echo(f: Frames, at: np.ndarray) -> np.ndarray:
    """Frames of `at` whose second pitch is only the first one's last note still ringing in the room."""
    fps = SR / HOP
    out = np.zeros(len(f.first), dtype=bool)
    back = int(0.9 * fps)
    for a, b in _stretches(at, 1):
        pitch = np.median(f.second[a:b])
        before = f.first[max(0, a - back):a + 3]
        if not (np.abs(before - pitch) < 0.7).any():
            continue
        power = f.second_power[a:b]
        third = max(1, len(power) // 3)
        if b - a < 0.3 * fps or power[-third:].mean() < 0.6 * power[:third].mean():
            out[a:b] = True
    return out


def _lead(followed: np.ndarray, f: Frames) -> np.ndarray:
    """The tune, VOICE_HOP apart: pYIN's where its pitch is really sung; where it isn't, the strongest
    one, if it holds still like a sung note (speech doesn't)."""
    step = HOP // VOICE_HOP
    out = followed.copy()
    lost = ~f.followed & (f.loud > 2 * QUIET)
    for a, b in _stretches(lost, 1):
        moves = np.abs(np.diff(f.first[a:b]))
        holds = b - a >= HOLDS * SR / HOP and np.mean(moves < 0.5) > 0.85
        for i in range(a, b):
            if not lost[i]:
                continue
            span = slice(i * step, (i + 1) * step)
            if holds:
                out[span] = f.first[i]
            elif not np.isfinite(followed[span]).any() or abs(f.first[i] - np.nanmean(followed[span])) > 2.0:
                out[span] = np.nan  # between two voices, or no voice at all
    return out


def lead_and_harmony(y: np.ndarray, sr: int, offset_cents: float = 0.0) -> tuple[list[Note], list[Note]]:
    """The tune of a vocals stem, and the second voice wherever somebody sings along."""
    return listen(y, sr, offset_cents)[:2]


def listen(y: np.ndarray, sr: int, offset_cents: float = 0.0) -> tuple[list[Note], list[Note], np.ndarray]:
    """The same, and the voice as pYIN followed it (for telling singing from speech)."""
    import librosa
    from scipy.ndimage import median_filter

    if sr != SR:
        y = librosa.resample(y, orig_sr=sr, target_sr=SR)
    followed, rms = follow_voice(y, SR)
    if len(y) < SIZE or not np.any(y):
        return sung_notes(followed - offset_cents / 100.0, rms), [], followed
    f = frames(y, followed)
    fps = SR / HOP
    ratio = f.second_power / (f.first_power + 1e-9)
    two = (f.loud > QUIET) & (ratio > SECOND)
    two = median_filter(two.astype(int), size=7, mode="nearest") > 0
    two &= ~_echo(f, two)
    upper = np.maximum(f.first, f.second)
    lower = np.minimum(f.first, f.second)
    first_is_upper = f.first >= f.second
    upper_power = np.where(first_is_upper, f.first_power, f.second_power)
    lower_power = np.where(first_is_upper, f.second_power, f.first_power)
    stretches = []
    for a, b in _stretches(two, int(PAUSE * fps)):
        on = two[a:b]
        if on.sum() >= TOGETHER * fps and on.mean() > 0.4 and np.median(ratio[a:b][on]) > SURE:
            stretches.append((a, b, float(np.log(upper_power[a:b][on].sum() / lower_power[a:b][on].sum()))))
    # The louder voice has the tune. Where they're about even, whichever it usually is in this song.
    usual = np.sign(sum(p * (b - a) for a, b, p in stretches if abs(p) > 0.1)) or -1.0
    lead = _lead(followed, f)
    harmony = np.full(len(followed), np.nan)
    step = HOP // VOICE_HOP
    for a, b, power in stretches:
        tune_above = (np.sign(power) if abs(power) > 0.1 else usual) > 0
        for i in range(a, b):
            span = slice(i * step, min((i + 1) * step, len(lead)))
            if two[i]:
                lead[span] = upper[i] if tune_above else lower[i]
                harmony[span] = lower[i] if tune_above else upper[i]
            elif f.loud[i] > QUIET:
                lead[span] = f.first[i]
    shift = offset_cents / 100.0
    return sung_notes(lead - shift, rms), sung_notes(harmony - shift, rms, SHORTEST), followed


def with_harmony(lead: list[Note], harmony: list[Note]) -> list[Note]:
    """The harmony notes that really go with sung ones (not with rap, or with nothing)."""
    out = []
    for n in harmony:
        shared = sum(max(0.0, min(n.t + n.d, m.t + m.d) - max(n.t, m.t)) for m in lead)
        if shared >= 0.5 * n.d:
            out.append(n)
    return out


def note_dict(n: Note) -> dict:
    """A sung note for the chart; how it's sung only where there's something to say."""
    out = {"t": n.t, "d": n.d, "midi": n.midi, "vel": n.vel, "diff": 1}
    for key, value in (("vib", n.vib), ("from", n.slide_in), ("to", n.slide_out)):
        if value:
            out[key] = value
    return out


def add_to_song(folder, again: bool = False) -> dict | None:
    """Listen to an analysed song's vocals stem again, for songs analysed by an older LISTENER. The tune
    is written anew unless it was edited by hand. Returns {"notes", "harmony"}, or None for a song
    without separated vocals or (without `again`) one this LISTENER has done."""
    import json
    from pathlib import Path

    from .decode import load_audio
    from .lyrics import syllables_said
    from .notes import join_slides
    from .presence import Presence
    from .speech import transcribe_speech

    folder = Path(folder)
    path = folder / "chart.json"
    chart = json.loads(path.read_text(encoding="utf-8"))
    audio = chart.get("audio", {})
    stem = audio.get("stems", {}).get("vocals")
    track = chart.get("tracks", {}).get("vocals")
    if not stem or not track or not (folder / stem).is_file() or (track.get("listener", 0) >= LISTENER and not again):
        return None
    y = load_audio(folder / stem, SR, 1)[0]
    lead, harmony, followed = listen(y, SR, float(chart.get("reference", {}).get("offsetCents", 0.0)))
    lines: dict = {}
    for w in track.get("lyrics", []):
        lines.setdefault(w.get("line", 0), (w["t"], []))[1].append(str(w.get("text", "")))
    said = syllables_said(track.get("heard", []), list(lines.values()))
    lead, spoken = transcribe_speech(y, SR, lead, followed, said)
    lead, harmony = join_slides(lead), join_slides(harmony)
    mix = folder / str(audio.get("mix") or "mix.ogg")
    if mix.is_file():
        playing = Presence({"vocals": y}, load_audio(mix, SR, 1)[0], SR)
        lead, harmony = playing.heard("vocals", lead), playing.heard("vocals", harmony)
        spoken = playing.heard("vocals", spoken, lambda s: s["t"], lambda s: s["d"])
    chart = json.loads(path.read_text(encoding="utf-8"))  # (that took a while: the game can have changed it meanwhile)
    track = chart.get("tracks", {}).get("vocals")
    if not track:
        return None
    if not chart.get("analysis", {}).get("edited"):
        track["notes"] = [note_dict(n) for n in lead]
        if spoken:
            track["spoken"] = spoken
        else:
            track.pop("spoken", None)
    track["harmony"] = [note_dict(n) for n in with_harmony(lead, harmony)]
    track["voices"] = 2 if track["harmony"] else 1
    track["listener"] = LISTENER
    write_json(path, chart)
    return {"notes": len(track["notes"]), "harmony": len(track["harmony"])}
