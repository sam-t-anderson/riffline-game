"""Scoring: match what the player plays against the targets."""

from __future__ import annotations

import bisect
from dataclasses import dataclass, field
from typing import Callable

from .pitch import CHORD_FIT, chord_fit
from .targets import Target

WINDOWS = {"perfect": 0.045, "great": 0.09, "good": 0.14}  # seconds either side
POINTS = {"perfect": 100, "great": 70, "good": 40}


@dataclass
class Stats:
    perfect: int = 0
    great: int = 0
    good: int = 0
    miss: int = 0
    score: int = 0
    streak: int = 0
    best_streak: int = 0


@dataclass
class AudioObservation:
    time: float  # song time of the frame
    last_onset: float  # song time of the latest attack (-inf if none)
    midi: float  # fractional MIDI pitch, nan if unclear
    clarity: float
    chroma: list[float] = field(default_factory=list)


class Judge:
    def __init__(self, targets: list[Target]):
        self.targets = targets
        self.times = [t.t for t in targets]
        self.stats = Stats()
        self.wait_mode = False  # nothing is missed; the song waits for the note
        self.octave_lenient = False  # the right note in any octave counts
        self.reference_cents = 0.0  # how far the recording sits from A = 440
        # Extra time before an unplayed note counts as missed. Played through an audio input, a low
        # note's pitch is known only ~0.1 s after its attack (the attack still decides the timing).
        self.miss_delay = 0.0
        self.on_event: Callable[[Target, str, float], None] = lambda target, judgement, time: None
        self.cursor = 0
        self._used_onset = float("-inf")  # the attack that last completed a note: one attack, one note

    @property
    def multiplier(self) -> int:
        return min(4, 1 + self.stats.streak // 10)

    @property
    def accuracy(self) -> float:
        s = self.stats
        total = s.perfect + s.great + s.good + s.miss
        return (s.perfect + 0.8 * s.great + 0.5 * s.good) / total if total else 0.0

    def reset(self, time: float) -> None:
        """Targets from `time` on can be played again (rewind, loop)."""
        start = time - WINDOWS["good"]
        for t in self.targets[bisect.bisect_left(self.times, start):]:
            t.state, t.judgement, t.hit_time = "pending", None, None
            t.pressed.clear()
            t.first_press = float("inf")
        self.cursor = bisect.bisect_left(self.times, start)
        self._used_onset = float("-inf")

    def reset_stats(self) -> None:
        self.stats = Stats()

    def next_pending(self) -> list[Target]:
        """The earliest pending targets sharing one moment (what wait mode waits for)."""
        i = self.cursor
        while i < len(self.targets) and self.targets[i].state != "pending":
            i += 1
        if i >= len(self.targets):
            return []
        first = self.targets[i]
        return [t for t in self.targets[i:i + 12] if t.state == "pending" and t.t - first.t < 0.03]

    def update(self, now: float) -> None:
        """Targets that slipped past the timing window are missed."""
        while self.cursor < len(self.targets):
            t = self.targets[self.cursor]
            if t.state != "pending":
                self.cursor += 1
                continue
            if self.wait_mode or now - t.t <= WINDOWS["good"] + self.miss_delay:
                break
            t.state = "missed"
            self.stats.miss += 1
            self.stats.streak = 0
            self.on_event(t, "miss", now)
            self.cursor += 1

    def _candidates(self, time: float) -> list[Target]:
        if self.wait_mode:
            return self.next_pending()
        lo = bisect.bisect_left(self.times, time - WINDOWS["good"])
        hi = bisect.bisect_right(self.times, time + WINDOWS["good"])
        found = [t for t in self.targets[lo:hi] if t.state == "pending"]
        return sorted(found, key=lambda t: abs(t.t - time))

    def _same(self, expected: int, played: int) -> bool:
        return expected == played or (self.octave_lenient and (expected - played) % 12 == 0)

    def _complete(self, target: Target, time: float) -> None:
        offset = abs(time - target.t)
        judgement = "perfect" if offset <= WINDOWS["perfect"] else "great" if offset <= WINDOWS["great"] else "good"
        target.state, target.judgement, target.hit_time = "hit", judgement, time
        s = self.stats
        setattr(s, judgement, getattr(s, judgement) + 1)
        s.streak += 1
        s.best_streak = max(s.best_streak, s.streak)
        s.score += POINTS[judgement] * self.multiplier
        self.on_event(target, judgement, time)

    def note(self, midi: int, time: float) -> Target | None:
        """A MIDI note-on (keys, MIDI guitar). Chords complete when every note is down."""
        for t in self._candidates(time):
            if not any(self._same(p.midi, midi) for p in t.parts):
                continue
            t.pressed.add(midi)
            t.first_press = min(t.first_press, time)
            if all(any(self._same(p.midi, m) for m in t.pressed) for p in t.parts):
                # Timed by the chord's first note: players spread a chord over a few ms.
                self._complete(t, t.first_press)
            return t
        return None

    def drum(self, lane: str, time: float) -> Target | None:
        for t in self._candidates(time):
            if t.parts[0].lane == lane:
                self._complete(t, time)
                return t
        return None

    def audio(self, frame: AudioObservation) -> Target | None:
        """Live guitar/bass: single notes must match pitch; chords must show most of
        their pitch classes. The attack decides the timing."""
        # Each attack plays one note: a note still ringing mustn't tick off the next one.
        if frame.time - frame.last_onset > 0.25 or frame.last_onset == self._used_onset:
            return None
        attack = frame.last_onset
        for t in self._candidates(attack):
            if len(t.parts) == 1:
                if frame.clarity < 0.8 or frame.midi != frame.midi:  # nan check
                    continue
                diff = frame.midi - (t.parts[0].midi + self.reference_cents / 100.0)
                folded = (diff + 6.0) % 12.0 - 6.0
                ok = abs(diff) <= 0.5 or (self.octave_lenient and abs(folded) <= 0.5)
            else:
                ok = chord_fit(frame.chroma, [p.midi for p in t.parts]) >= CHORD_FIT
            if ok:
                self._used_onset = attack
                self._complete(t, attack)
                return t
        return None

    def autoplay(self, now: float) -> None:
        """Play every target perfectly as it reaches the line (demo mode)."""
        i = self.cursor
        while i < len(self.targets) and self.targets[i].t <= now:
            if self.targets[i].state == "pending":
                self._complete(self.targets[i], self.targets[i].t)
            i += 1

    def accuracy_in(self, start: float, end: float) -> float:
        inside = self.targets[bisect.bisect_left(self.times, start):bisect.bisect_left(self.times, end)]
        if not inside:
            return 1.0
        return sum(1 for t in inside if t.state == "hit") / len(inside)
