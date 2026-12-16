"""Chord recognition from audio, and chord voicings for guitar, bass and keys."""

from __future__ import annotations

import itertools
from dataclasses import dataclass
from functools import lru_cache

import numpy as np

from .theory import CHORD_QUALITIES, ChordName, name_chord

# Qualities the recogniser chooses between. More templates means more confusions,
# so recognition sticks to major and minor; transcribed notes get richer names.
RECOGNISED = ("", "m")
HAND = 3  # frets one hand position covers


@dataclass
class ChordSegment:
    t: float
    d: float
    chord: ChordName


def _note_profile() -> np.ndarray:
    """Chroma of one note including its overtones: harmonics 1-6 land on the
    root, octave, fifth, octave, major third and fifth, each 0.6x the last."""
    profile = np.zeros(12)
    for h, interval in enumerate((0, 0, 7, 0, 4, 7)):
        profile[interval] += 0.6 ** h
    return profile


def _templates() -> tuple[np.ndarray, list[ChordName]]:
    """Chord templates that expect overtones, so a D's natural F# overtone
    doesn't turn D minor into D major."""
    note = _note_profile()
    labels: list[ChordName] = []
    rows = []
    for suffix in RECOGNISED:
        for root in range(12):
            vec = sum(np.roll(note, (root + interval) % 12) for interval in CHORD_QUALITIES[suffix])
            rows.append(vec / np.linalg.norm(vec))
            labels.append(ChordName(root, suffix))
    return np.array(rows), labels


BASS_WEIGHT = 0.2  # evidence from the bass note under a beat (tuned on a real recording, see docs)
KEY_WEIGHT = 0.08  # preference for chords that belong to the song's key


def bass_per_beat(notes: list, bounds: np.ndarray) -> np.ndarray:
    """Pitch class the bass holds longest in each segment [bounds[i], bounds[i+1]),
    or -1 if it is silent for most of it. `notes` have .t, .d and .midi."""
    out = np.full(len(bounds) - 1, -1, dtype=int)
    if not notes:
        return out
    starts = np.array([n.t for n in notes])
    ends = starts + np.array([n.d for n in notes])
    pcs = np.array([n.midi % 12 for n in notes])
    for i in range(len(bounds) - 1):
        a, b = bounds[i], bounds[i + 1]
        overlap = np.clip(np.minimum(ends, b) - np.maximum(starts, a), 0, None)
        if overlap.sum() < 0.3 * (b - a):
            continue
        totals = np.bincount(pcs, weights=overlap, minlength=12)
        out[i] = int(np.argmax(totals))
    return out


def recognise_chords(chroma: np.ndarray, beat_times: np.ndarray, energy: np.ndarray,
                     end_time: float, stay: float = 0.6, sharpness: float = 20.0,
                     bass: np.ndarray | None = None, key: tuple[int, str] | None = None,
                     bass_weight: float = BASS_WEIGHT, key_weight: float = KEY_WEIGHT) -> list[ChordSegment]:
    """Label each beat with a chord, smooth with an HMM, merge repeats.

    chroma: (12, n_beats) beat-synchronous chroma; energy: (n_beats,) loudness used
    to mark silent beats as "no chord". bass: (n_beats,) pitch class the bass plays
    (-1 for none): a chord whose root is the bass note is favoured, one that
    doesn't contain it at all is disfavoured; this separates relatives that share
    two notes (B / G#m, Gb / Bbm). key: (tonic, mode) gives a light preference to
    chords of the key.
    """
    import librosa

    if chroma.shape[1] == 0:
        return []
    templates, labels = _templates()
    norm = chroma / (np.linalg.norm(chroma, axis=0, keepdims=True) + 1e-9)
    sim = templates @ norm  # (n_chords, n_beats)
    if bass is not None and len(bass) == sim.shape[1]:
        has = bass >= 0
        roots = np.array([c.root for c in labels])[:, None]
        members = np.array([[pc in c.pitch_classes for pc in range(12)] for c in labels])
        root_match = (roots == bass[None, :]) & has[None, :]
        tone = members[:, np.clip(bass, 0, 11)] & has[None, :]
        sim = sim + bass_weight * (root_match + 0.3 * (tone & ~root_match) - 0.5 * (has[None, :] & ~tone))
    if key is not None:
        from .theory import diatonic_chords

        diatonic = diatonic_chords(*key)
        sim = sim + key_weight * np.array([[(c.root, c.suffix) in diatonic] for c in labels])
    quiet = energy < 0.08 * (np.percentile(energy, 95) + 1e-9)
    # State n_chords is "no chord".
    no_chord = np.where(quiet, 1.0, 0.55)[None, :]
    sim = np.vstack([sim, no_chord])
    prob = np.exp(sim * sharpness)
    prob /= prob.sum(axis=0, keepdims=True)
    transition = librosa.sequence.transition_loop(sim.shape[0], stay)
    path = librosa.sequence.viterbi(prob, transition)

    segments: list[ChordSegment] = []
    bounds = list(beat_times) + [end_time]
    for i, state in enumerate(path):
        if state == len(labels):
            continue
        chord = labels[state]
        start, stop = bounds[i], bounds[i + 1]
        if segments and segments[-1].chord == chord and abs(segments[-1].t + segments[-1].d - start) < 1e-3:
            segments[-1].d = stop - segments[-1].t
        else:
            segments.append(ChordSegment(start, stop - start, chord))
    return segments


def chords_from_notes(times: list[float], durations: list[float], pitches: list[int],
                      window: float = 0.05) -> list[ChordSegment]:
    """Name chords formed by simultaneous transcribed notes."""
    from .fretting import group_events

    segments = []
    for group in group_events(times, window):
        if len(group) < 2:
            continue
        chord = name_chord([pitches[i] for i in group])
        if chord:
            t = min(times[i] for i in group)
            d = max(times[i] + durations[i] for i in group) - t
            segments.append(ChordSegment(t, d, chord))
    return segments


def voice_guitar(chord: ChordName, strings: tuple[int, ...], max_fret: int = 12
                 ) -> tuple[tuple[int | None, ...], tuple[int, ...]] | None:
    """Find a playable shape for a chord in any tuning.

    Returns (frets per string with None = muted, sounding MIDI pitches), or None.
    The root is the lowest note; played strings are adjacent; every chord tone
    sounds (the fifth may be omitted from four-note chords).
    """
    shape = guitar_shape(chord, strings, max_fret)
    return None if shape is None else (shape[1], shape[2])


@lru_cache(maxsize=1024)
def guitar_shape(chord: ChordName, strings: tuple[int, ...], max_fret: int = 12
                 ) -> tuple[float, tuple[int | None, ...], tuple[int, ...]] | None:
    """(difficulty, frets, MIDI pitches) of the easiest shape; lower is easier.
    Open shapes low on the neck score lowest, barre chords higher up more."""
    pcs = chord.pitch_classes
    required = set(pcs)
    if len(chord.intervals) >= 4:
        required.discard((chord.root + 7) % 12)
    power_chord = chord.suffix == "5"
    n = len(strings)
    best: tuple[float, tuple, tuple] | None = None

    for s0 in range(n - 1):
        for rf in range(0, max_fret + 1):
            if (strings[s0] + rf) % 12 != chord.root:
                continue
            for w in range(max(1, rf - HAND), max(1, rf) + 1):
                window = [0] + list(range(w, w + HAND + 1))
                options = []
                for s in range(s0 + 1, n):
                    opts = [f for f in window if f <= max_fret and (strings[s] + f) % 12 in pcs]
                    options.append(opts)
                max_extra = 2 if power_chord else n - s0 - 1
                for extra in range(1, max_extra + 1):
                    for choice in itertools.product(*options[:extra]):
                        frets = (rf,) + choice
                        played_pcs = {(strings[s0 + i] + f) % 12 for i, f in enumerate(frets)}
                        if not required <= played_pcs:
                            continue
                        fretted = [f for f in frets if f > 0]
                        span = (max(fretted) - min(fretted)) if fretted else 0
                        if span > HAND:
                            continue
                        position = min(fretted) if fretted else 0
                        n_open = sum(1 for f in frets if f == 0)
                        fingers = len(set((i, f) for i, f in enumerate(frets) if f > 0))
                        cost = 0.25 * position + 0.4 * span - 0.15 * n_open
                        cost -= 0.35 * len(frets) if not power_chord else 0.0
                        cost += 0.6 * max(0, fingers - 4)  # barre needed beyond 4 fingers
                        if power_chord and len(frets) == 3:
                            cost -= 0.3
                        if best is None or cost < best[0]:
                            full = [None] * n
                            for i, f in enumerate(frets):
                                full[s0 + i] = f
                            midi = tuple(strings[s0 + i] + f for i, f in enumerate(frets))
                            best = (cost, tuple(full), midi)
    return best


def choose_guitar_tuning(segments: list[ChordSegment], band_tuning: str | None = None):
    """For a chord-only guitar part: the tuning in which the song's chords are
    easiest to play (time-weighted), plus each tuning's rarity prior. A small
    bonus goes to the bass's tuning, since bands often tune together, but it
    can't outweigh much easier shapes (a song in Eb minor is all open chords in
    Eb standard). Returns [(tuning, score, confidence)] best first."""
    from .instruments import TUNINGS

    if not segments:
        tuning = TUNINGS["guitar"][0]
        return [(tuning, 0.0, 1.0)]
    weights = np.array([s.d for s in segments])
    weights = weights / weights.sum()
    scored = []
    for tuning in TUNINGS["guitar"]:
        costs = []
        for seg in segments:
            shape = guitar_shape(seg.chord, tuning.strings)
            costs.append(shape[0] if shape else 3.0)
        score = float(np.dot(weights, costs)) + tuning.prior - (0.15 if tuning.id == band_tuning else 0.0)
        scored.append((score, tuning))
    scored.sort(key=lambda s: s[0])
    values = np.array([s for s, _ in scored])
    probs = np.exp(-(values - values.min()) / 0.15)
    probs /= probs.sum()
    return [(tuning, score, float(p)) for (score, tuning), p in zip(scored, probs)]


def voice_bass(chord: ChordName, strings: tuple[int, ...], max_fret: int = 12
               ) -> tuple[tuple[int | None, ...], tuple[int, ...]] | None:
    """Bass plays the root (or slash bass) on the lowest comfortable string."""
    target = chord.bass if chord.bass is not None else chord.root
    for fret in range(0, max_fret + 1):
        for s, open_pitch in enumerate(strings):
            if (open_pitch + fret) % 12 == target:
                frets: list[int | None] = [None] * len(strings)
                frets[s] = fret
                return tuple(frets), (open_pitch + fret,)
    return None


def voice_keys(chord: ChordName, low: int = 36, high: int = 96) -> tuple[int, ...]:
    """Left hand: bass note in octave 3. Right hand: close voicing from middle C up."""
    bass_pc = chord.bass if chord.bass is not None else chord.root
    left = 48 + bass_pc
    right = sorted(60 + pc for pc in chord.pitch_classes)
    notes = [left] + right
    return tuple(min(max(p, low), high) for p in notes)
