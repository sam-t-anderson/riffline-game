"""Which of a song's separated parts are really there, and when.

Separating a song always gives every part. One that nobody plays comes out as what leaked from the others,
30 to 70 dB under the song, and transcribing that makes up notes: an instrumental got a singer, and
intros got drum hits. Real playing is seldom more than 25 dB under the song's loud passages, so there's a
clear gap between the two.
"""

from __future__ import annotations

import numpy as np

ABSENT = -30.0  # dB under the song's loud passages: a part that never gets louder isn't in the song
UNHEARD = -36.0  # a note quieter than this is only a trace of another instrument
FRAME = 0.05  # seconds


def _level(audio: np.ndarray, sr: int) -> np.ndarray:
    """dB in each FRAME of (channels, samples) or (samples,)."""
    mono = np.atleast_2d(np.asarray(audio, dtype=np.float32)).mean(axis=0)
    size = max(1, int(FRAME * sr))
    count = len(mono) // size
    if count == 0:
        return np.full(1, -120.0)
    blocks = mono[: count * size].reshape(count, size)
    return 10.0 * np.log10(np.var(blocks, axis=1) + 1e-12)


class Presence:
    """`stems`: name -> audio, from one `song` (nothing is ruled out without them)."""

    def __init__(self, stems: dict[str, np.ndarray], song: np.ndarray, sr: int) -> None:
        loud = float(np.percentile(_level(song, sr), 90))
        self.levels = {name: _level(audio, sr) - loud for name, audio in stems.items()}

    def absent(self, name: str) -> bool:
        """Nobody plays it (False when there's no such stem to tell by)."""
        return name in self.levels and float(np.percentile(self.levels[name], 97)) < ABSENT

    def heard(self, name: str, events: list, start=lambda e: e.t, length=lambda e: getattr(e, "d", 0.0),
              around: float = 0.0) -> list:
        """The notes or hits that are loud enough to be this part's own. `around`: judge them by the loudest
        moment this many seconds either side (a soft hi-hat between two kicks is real)."""
        if self.absent(name):
            return []
        if name not in self.levels:
            return events
        level = self.levels[name]
        out = []
        for e in events:
            a = int(max(0.0, start(e) - around) / FRAME)
            b = max(a + 2, int(np.ceil((start(e) + min(length(e), 1.0) + around) / FRAME)))
            if a >= len(level) or level[a:b].max() >= UNHEARD:
                out.append(e)
        return out
