"""Which of a song's separated parts are really there, and when; and which of a part's notes were played in it (`Struck`).

Separating a song always gives every part. One that nobody plays comes out as what leaked from the others,
30 to 70 dB under the song, and transcribing that makes up notes: an instrumental got a singer, and
intros got drum hits. Real playing is seldom more than 25 dB under the song's loud passages, so there's a
clear gap between the two.
"""

from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor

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


RISE = 0.1  # a note's pitch is e^0.1 louder just after its start than just before...
OWN = 0.1  # ...and this part has a tenth of it: the rest is in the others
SURE_RISE = 1.6  # what a second listener alone hears has to come out of nowhere (e^1.6: five times as loud)...
SURE_OWN = 0.2
KEYS_LOUD = -3.0  # keys: within e^-3 of the part's loud moments
GUITAR_CLEAR = 0.4  # guitar: how sure basic-pitch is of it, over its length


class Struck:
    """Tells the notes played in a separated part from what else is heard there: a note that only rings on, and the
    leftovers of other instruments, which separating leaves at the right pitch and often at the right time. A note that's
    played makes its own pitch louder, in its own part. `parts`: name -> audio, all of the song's but the drums.
    Measured in docs/EVALUATION.md, "Guitar and keys in full mixes"."""

    HOP, LOWEST, PITCHES = 256, 21, 99  # (from A0 to the highest one an analysis at 22,050 Hz has room for)

    def __init__(self, parts: dict[str, np.ndarray], sr: int) -> None:
        import librosa

        def pitches(audio: np.ndarray) -> np.ndarray:
            """How loud each pitch is, pitch by moment."""
            return np.abs(librosa.cqt(np.asarray(audio, dtype=np.float32), sr=sr, hop_length=self.HOP, bins_per_octave=12,
                                      fmin=float(librosa.midi_to_hz(self.LOWEST)), n_bins=self.PITCHES)).astype(np.float32)
        self.rate = sr / self.HOP
        with ThreadPoolExecutor(len(parts) or 1, thread_name_prefix="pitches") as pool:
            self.pitches = dict(zip(parts, pool.map(pitches, parts.values())))
        self.loud = {name: float(np.percentile(p.max(axis=0), 95)) + 1e-6 for name, p in self.pitches.items()}

    def _measure(self, name: str, n) -> tuple[float, float, float]:
        """A note's rise and how loud it is next to the part's loud moments (as logs), and the part's share of its pitch."""
        k, at = n.midi - self.LOWEST, int(round(n.t * self.rate))
        own = self.pitches[name]
        if not 0 <= k < self.PITCHES or at >= own.shape[1]:
            return 0.0, 0.0, 0.0
        end = max(at + 4, min(at + 21, int(round((n.t + n.d) * self.rate))))  # (its first quarter of a second)
        line = own[k]
        before, after = line[max(0, at - 8): max(1, at - 2)].mean(), line[at: at + 7].max()
        heard = {part: float(p[k, at:end].mean()) + 1e-7 for part, p in self.pitches.items()}
        return (float(np.log((after + 1e-7) / (before + 1e-7))), float(np.log(heard[name] / self.loud[name])),
                heard[name] / sum(heard.values()))

    def guitar(self, notes: list) -> list:
        """The ones of `notes` (basic-pitch's) that were played on the guitar. The same string struck again and again
        hardly gets louder each time, so a note that follows one that was played counts without that."""
        return self._own("guitar", [n for n in notes if n.vel > GUITAR_CLEAR], lambda rise, loud, share: rise > RISE and share > OWN,
                         again=lambda share: share > OWN)

    def keys(self, notes: list, others: list) -> list:
        """The ones of `notes` (the piano model's) that were played on the keys, and what it missed of `others`
        (basic-pitch's, which hears electric pianos better but makes up far more), when that's plain to see."""
        def sure(rise, loud, share):
            return rise > SURE_RISE and loud > KEYS_LOUD and share > SURE_OWN
        times: dict[int, list[float]] = {}
        for n in notes:
            times.setdefault(n.midi, []).append(n.t)
        missed = [n for n in others if all(abs(n.t - t) > 0.05 for t in times.get(n.midi, ()))]
        return sorted(self._own("keys", notes, lambda rise, loud, share: rise > RISE and loud > KEYS_LOUD and share > OWN)
                      + self._own("keys", missed, sure), key=lambda n: (n.t, n.midi))

    def _own(self, name: str, notes: list, played, again=lambda share: False) -> list:
        """The notes that `played` says so of, and those right after one of them at the same pitch that `again` does.
        Any other that follows one like that is the same note ringing on, and makes it longer."""
        out, last = [], {}
        for n in sorted(notes, key=lambda n: (n.t, n.midi)):
            rise, loud, share = self._measure(name, n)
            before = last.get(n.midi)
            follows = before is not None and rise <= RISE and n.t - (before.t + before.d) < 0.1
            if played(rise, loud, share) or (follows and again(share)):
                out.append(n)
                last[n.midi] = n
            elif follows:
                before.d = max(before.d, n.t + n.d - before.t)
        return out
