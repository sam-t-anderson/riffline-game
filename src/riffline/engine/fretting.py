"""Choose a string and fret for every note, and infer the tuning a part was played in.

Simultaneous notes form an *event*. For each event we list the ways to finger it
(each note on its own string, higher notes on higher strings) and give each a
cost; a Viterbi pass then picks the cheapest path through the song, charging
for hand movement between events. Trying every candidate tuning and comparing
total cost tells us which tuning makes the part most natural to play.
"""

from __future__ import annotations

import itertools
import math
from dataclasses import dataclass

import numpy as np

from .instruments import MAX_FRET, TUNINGS, Tuning

HAND_SPAN = 3  # frets a hand covers without moving (index to pinky = 4 frets)


@dataclass
class Candidate:
    positions: tuple[tuple[int, int] | None, ...]  # (string, fret) per pitch, None = dropped
    lo: float  # lowest fretted fret, nan if every string is open
    hi: float
    cost: float


def group_events(times: list[float], window: float = 0.035) -> list[list[int]]:
    """Group note indices whose onsets fall within `window` seconds of the first."""
    order = sorted(range(len(times)), key=lambda i: times[i])
    groups: list[list[int]] = []
    for i in order:
        if groups and times[i] - times[groups[-1][0]] <= window:
            groups[-1].append(i)
        else:
            groups.append([i])
    return groups


def _static_cost(frets: list[int], strings_used: list[int]) -> tuple[float, float, float]:
    fretted = [f for f in frets if f > 0]
    n_open = len(frets) - len(fretted)
    if fretted:
        lo, hi = float(min(fretted)), float(max(fretted))
        span = hi - lo
    else:
        lo = hi = math.nan
        span = 0.0
    cost = 0.3 * span + 1.5 * max(0.0, span - HAND_SPAN) ** 2
    cost += 0.02 * (0.0 if math.isnan(lo) else lo)  # mild preference for low positions
    cost -= 0.25 * n_open
    if len(strings_used) > 1:
        gaps = (max(strings_used) - min(strings_used) + 1) - len(strings_used)
        cost += 0.4 * gaps  # skipped strings are hard to strum
    return cost, lo, hi


def event_candidates(pitches: list[int], strings: tuple[int, ...], max_fret: int,
                     limit: int = 24) -> list[Candidate]:
    """All fingerings of one event, cheapest first.

    `pitches` may contain duplicates; each distinct pitch is placed once. If the
    event can't be played whole, the fewest possible notes are dropped.
    """
    unique = sorted(set(pitches))
    n_strings = len(strings)
    for n_keep in range(min(len(unique), n_strings), 0, -1):
        found: list[Candidate] = []
        for keep in itertools.combinations(range(len(unique)), n_keep):
            kept = [unique[i] for i in keep]
            for combo in itertools.combinations(range(n_strings), n_keep):
                frets = [p - strings[s] for p, s in zip(kept, combo)]
                if any(f < 0 or f > max_fret for f in frets):
                    continue
                cost, lo, hi = _static_cost(frets, list(combo))
                cost += 3.0 * (len(unique) - n_keep)  # dropping notes is a last resort
                by_pitch = {p: (s, f) for p, s, f in zip(kept, combo, frets)}
                found.append(Candidate(tuple(by_pitch.get(p) for p in pitches), lo, hi, cost))
        if found:
            found.sort(key=lambda c: c.cost)
            return found[:limit]
    return []


def fit_to_range(pitch: int, strings: tuple[int, ...], max_fret: int) -> int:
    """Move a pitch by octaves until the instrument can play it."""
    low, high = min(strings), max(strings) + max_fret
    while pitch < low:
        pitch += 12
    while pitch > high:
        pitch -= 12
    return pitch


@dataclass
class FretResult:
    positions: list[tuple[int, int] | None]  # per input note
    pitches: list[int]  # per input note, octave-shifted into range where needed
    mean_cost: float
    unplayable: int  # notes outside the instrument's range before shifting


def assign_frets(times: list[float], pitches: list[int], strings: tuple[int, ...],
                 max_fret: int = 22, legato: list[bool] | None = None) -> FretResult:
    """`legato[i]`: note i is played with the fretting hand (hammer-on, pull-off, slide)
    from the note before it, so it should stay on that note's string."""
    n = len(pitches)
    if n == 0:
        return FretResult([], [], 0.0, 0)
    low, high = min(strings), max(strings) + max_fret
    unplayable = sum(1 for p in pitches if p < low or p > high)
    fitted = [fit_to_range(p, strings, max_fret) for p in pitches]

    groups = group_events(times)
    cands: list[list[Candidate]] = []
    for g in groups:
        c = event_candidates([fitted[i] for i in g], strings, max_fret)
        cands.append(c or [Candidate(tuple(None for _ in g), math.nan, math.nan, 5.0)])

    # Viterbi over events.
    group_time = [times[g[0]] for g in groups]
    cost = np.array([c.cost for c in cands[0]])
    back: list[np.ndarray] = []
    for e in range(1, len(groups)):
        prev, cur = cands[e - 1], cands[e]
        lo_p = np.array([c.lo for c in prev])[:, None]
        hi_p = np.array([c.hi for c in prev])[:, None]
        lo_c = np.array([c.lo for c in cur])[None, :]
        hi_c = np.array([c.hi for c in cur])[None, :]
        free = np.isnan(lo_p) | np.isnan(lo_c)  # open strings leave the hand free
        with np.errstate(invalid="ignore"):
            spread = np.maximum(0.0, np.fmax(hi_p, hi_c) - np.fmin(lo_p, lo_c) - HAND_SPAN)
            shift = np.abs(lo_p - lo_c)
        spread[free] = 0.0
        shift[free] = 0.0
        gap = max(0.0, group_time[e] - group_time[e - 1])
        trans = (0.6 * spread + 0.08 * shift) / (1.0 + gap / 0.4)
        if legato and len(groups[e]) == 1 and len(groups[e - 1]) == 1 and legato[groups[e][0]]:
            # A hammer-on, pull-off or slide happens on one string.
            s_prev = np.array([c.positions[0][0] if c.positions[0] else -1 for c in prev])[:, None]
            s_cur = np.array([c.positions[0][0] if c.positions[0] else -2 for c in cur])[None, :]
            trans = trans + 3.0 * (s_prev != s_cur)
        total = cost[:, None] + trans
        idx = np.argmin(total, axis=0)
        cost = total[idx, np.arange(len(cur))] + np.array([c.cost for c in cur])
        back.append(idx)

    best = int(np.argmin(cost))
    total_cost = float(cost[best])
    path = [best]
    for idx in reversed(back):
        path.append(int(idx[path[-1]]))
    path.reverse()

    positions: list[tuple[int, int] | None] = [None] * n
    for group, options, k in zip(groups, cands, path):
        for note_index, pos in zip(group, options[k].positions):
            positions[note_index] = pos
    return FretResult(positions, fitted, total_cost / len(groups), unplayable)


@dataclass
class TuningGuess:
    tuning: Tuning
    score: float
    confidence: float
    unplayable: int


def infer_tuning(instrument: str, times: list[float], pitches: list[int]) -> list[TuningGuess]:
    """Rank candidate tunings for a part, most likely first."""
    max_fret = MAX_FRET[instrument]
    scored = []
    for tuning in TUNINGS[instrument]:
        result = assign_frets(times, pitches, tuning.strings, max_fret)
        unplayable_fraction = result.unplayable / max(1, len(pitches))
        score = result.mean_cost + tuning.prior + 8.0 * unplayable_fraction
        scored.append((score, tuning, result.unplayable))
    scored.sort(key=lambda s: s[0])
    scores = np.array([s[0] for s in scored])
    weights = np.exp(-(scores - scores.min()) / 0.15)
    probs = weights / weights.sum()
    return [TuningGuess(t, float(s), float(p), u) for (s, t, u), p in zip(scored, probs)]
