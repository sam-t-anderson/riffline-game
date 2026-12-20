"""Finding a score in a recording: when is each written note played?

Both are cut into cells a quarter of a beat long, and each cell gets three things to compare: which
notes sound (chroma), which notes start, and how strong the attack is. Then:

1. A path through the two, cell by cell (Viterbi). Along the recording's own beats the path is
   nearly straight, however the tempo moves. It may pause or skip a cell at a small cost, and at a
   larger one jump, because scores and recordings often disagree about repeats, intros and fades.
   Parts of the recording the score doesn't have stay empty.
2. The key: every transposition is tried, since bands tune down and scores come in easier keys.
3. The fine timing: at every beat, the shift of up to a tenth of a second at which the written
   attacks fall on heard ones, changing smoothly from beat to beat.

`Found.match` says how much better the score fits where it was put than elsewhere (0-1).
"""

from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np

from .score import GM_DRUMS, Score

SR = 22050
HOP = 512  # chroma
FINE = 64  # attacks: 2.9 ms
PER_BEAT = 4  # cells in a beat
CHROMA, STARTS, ATTACK, PLAYING = 1.0, 0.7, 0.4, 0.5  # how much each comparison counts
WEIGHT = {"harmony": 1.0, "bass": 0.8, "vocals": 0.7, "drums": 0.9}  # and each kind of part
STEP_ON_BEATS, STEP_FREE = 7.0, 1.5  # what a paused or skipped cell costs, in standard deviations of the fit
JUMP = 40.0  # what going somewhere else in the score costs...
NEAR, NEARBY = 0.75, 16 * PER_BEAT  # ...and this much of it close by: after a pause, music goes on where it was
FREE_IS_WORSE = 1.15  # cells of even length must fit this much better than cells along the beats
SHORTEST = 8 * PER_BEAT  # cells: less than two bars of the score in one piece is chance
WINDOW = 8 * PER_BEAT  # cells: how much is judged at once when looking for where a fit ends
DETOUR = 40 * PER_BEAT  # cells: a longer stretch of something else isn't a mistake
MOST, MOST_TRYING = 24_000_000, 1_600_000  # cells compared at once, and for each key and ruler: more are
# made with bigger cells, or a quarter of an hour of music would take minutes
REACH_ON_BEATS, REACH_FREE = 0.07, 0.1  # seconds the fine timing may move a beat
GOOD = 0.45  # a right score stands this far above chance (three songs: 0.42 to 0.53; other songs' scores: 0.02 to 0.10)
MATCHES = 0.5  # a match below this is for something else


@dataclass
class Piece:
    """A stretch of the score played without a break: `q` quarters are at `t` seconds."""
    q: np.ndarray
    t: np.ndarray

    def time(self, q):
        out = np.interp(q, self.q, self.t)
        # A little past either end at the speed it has there.
        head, tail = _speed(self.q, self.t, 0), _speed(self.q, self.t, -1)
        out = np.where(np.asarray(q) < self.q[0], self.t[0] + (np.asarray(q) - self.q[0]) * head, out)
        return np.where(np.asarray(q) > self.q[-1], self.t[-1] + (np.asarray(q) - self.q[-1]) * tail, out)


def _speed(q: np.ndarray, t: np.ndarray, end: int) -> float:
    k = min(len(q) - 1, 4)
    a, b = (0, k) if end == 0 else (len(q) - 1 - k, len(q) - 1)
    return float((t[b] - t[a]) / max(q[b] - q[a], 1e-6))


@dataclass
class Found:
    pieces: list[Piece] = field(default_factory=list)
    shift: int = 0  # semitones the recording is above the score (-6 to 5)
    match: float = 0.0
    covered: float = 0.0  # how much of the score was found (0-1)
    beats_fit: bool = True  # the recording's own beats were a good ruler
    ruler: str = ""
    sure: bool = True  # False when only drums were there to go by: one steady beat fits another


class Recording:
    """What the recording sounds like, from its mix and separated parts (mono, 22050 Hz): for each kind of
    part, which notes sound, which start, and when things are struck."""

    def __init__(self, mix: np.ndarray, stems: dict[str, np.ndarray], offset_cents: float = 0.0):
        self.duration = len(mix) / SR
        stems = {k: v for k, v in stems.items() if len(v) >= SR and float(np.max(np.abs(v))) > 1e-3}
        separated = len(stems) >= 3
        if separated:
            pitched = [stems[k] for k in ("guitar", "keys", "other") if k in stems]
            sounds = {"harmony": np.sum(pitched, axis=0) if pitched else None, "bass": stems.get("bass"),
                      "vocals": stems.get("vocals")}
            self.kit = kit_curves(stems["drums"]) if "drums" in stems else None
        else:
            import librosa

            sounds = {"harmony": librosa.effects.harmonic(mix)}
            self.kit = kit_curves(mix)
        self.separated = separated
        self.tuned = {k: _listen(v, offset_cents, 24 if k == "bass" else 36) for k, v in sounds.items() if v is not None}
        self.frame_times = np.arange(max(c.shape[1] for c, _, _ in self.tuned.values())) * HOP / SR if self.tuned else np.zeros(1)
        self.attacks = {"mix": attack_curve(mix), **{k: attack_curve(v) for k, v in stems.items() if k != "other"}}

    def cells(self, edges: np.ndarray) -> dict[str, tuple]:
        """What's heard between `edges` (seconds), by kind of part: (chroma, starts, attack, loudness)."""
        out = {}
        frames = np.searchsorted(self.frame_times, edges)
        fine = (edges * SR / FINE).astype(int)

        def strongest(curve: np.ndarray) -> np.ndarray:
            at = np.clip(fine, 0, len(curve) - 1)
            return np.maximum.reduceat(np.append(curve, 0.0), at)[:-1] if len(at) > 1 else np.zeros(0)

        for kind, (chroma, starts, loud) in self.tuned.items():
            a = np.clip(frames[:-1], 0, chroma.shape[1] - 1)
            b = np.clip(np.maximum(frames[1:], a + 1), 1, chroma.shape[1])
            curve = self.attacks["mix"] if kind == "harmony" else self.attacks.get(kind, self.attacks["mix"])
            out[kind] = tuple(x.astype(np.float32) for x in (_between(chroma, a, b) / (b - a), _between(starts, a, b),
                                                             strongest(curve), _between(loud[None, :], a, b)[0] / (b - a)))
        if self.kit is not None:
            out["drums"] = (np.array([strongest(c) for c in self.kit]),)
        return out


def _between(m: np.ndarray, a: np.ndarray, b: np.ndarray) -> np.ndarray:
    total = np.concatenate([np.zeros((m.shape[0], 1)), np.cumsum(m, axis=1)], axis=1)
    return total[:, b] - total[:, a]


def _listen(y: np.ndarray, offset_cents: float, lowest: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """(chroma, what's new in it, loudness 0-1) every 23 ms."""
    import librosa

    cqt = np.abs(librosa.cqt(y, sr=SR, hop_length=HOP, fmin=float(librosa.midi_to_hz(lowest)), n_bins=72,
                             tuning=offset_cents / 100.0))
    loud = np.log1p(cqt / (np.percentile(cqt, 99) + 1e-9) * 30.0)
    rise = np.maximum(0.0, loud - np.concatenate([loud[:, :2], loud[:, :-2]], axis=1))
    fold = lambda m: m.reshape(6, 12, -1).sum(axis=0)
    level = loud.sum(axis=0)
    return fold(loud), fold(rise), np.minimum(1.0, level / (np.percentile(level, 90) + 1e-9))


def kit_curves(y: np.ndarray) -> list[np.ndarray]:
    """Attacks low down (kick, toms), in the middle (snare) and at the top (cymbals)."""
    return [attack_curve(y, band) for band in ((30, 130), (250, 2500), (6000, 11000))]


def attack_curve(y: np.ndarray, band: tuple[int, int] = (0, SR // 2)) -> np.ndarray:
    """How suddenly the sound gets louder, every 2.9 ms: peaks where notes are struck, 0-1 compared with
    the loudest attacks nearby."""
    import librosa
    from scipy.ndimage import maximum_filter1d

    n_fft = 512 if band[1] > 1000 else 1024
    if len(y) < n_fft:
        return np.zeros(1, dtype=np.float32)
    if band[1] > 1000:
        mel = librosa.feature.melspectrogram(y=y, sr=SR, n_fft=n_fft, hop_length=FINE, power=1.0, fmin=band[0], fmax=band[1],
                                             n_mels=24 if band[0] == 0 else 8)
    else:  # too few low bins for mel bands
        mel = np.abs(librosa.stft(y, n_fft=n_fft, hop_length=FINE))[max(1, band[0] * n_fft // SR):band[1] * n_fft // SR + 2]
    log = np.log1p(mel / (np.percentile(mel, 99.5) + 1e-9) * 50.0)
    lag = 3  # frames: an attack takes about 9 ms to get going
    flux = np.maximum(0.0, log[:, lag:] - log[:, :-lag]).sum(axis=0)
    flux = np.concatenate([np.zeros(lag // 2 + 1), flux, np.zeros(lag - lag // 2 - 1)])
    near = maximum_filter1d(flux, size=int(1.5 * SR / FINE))
    return (flux / np.maximum(near, 0.15 * float(flux.max()) + 1e-9)).astype(np.float32)


# ---- the score as cells ----------------------------------------------------------------------------

OVERTONES = ((0, 1.0), (7, 0.35), (4, 0.12))  # a note's third and fifth harmonics sound too


KIND = {"bass": "bass", "vocals": "vocals", "drums": "drums"}  # what a part is compared with; the rest is harmony
BAND = {"kick": 0, "tom1": 0, "tom2": 0, "tom3": 0, "snare": 1}  # the rest are cymbals


def score_cells(score: Score, n: int, kinds) -> dict[str, tuple]:
    """What's written in each of `n` cells, by kind of part, in the shape of Recording.cells."""
    out = {k: tuple(np.zeros(shape, dtype=np.float32) for shape in (((3, n),) if k == "drums" else ((12, n), (12, n), n, n)))
           for k in kinds}
    for part in score.parts:
        kind = "drums" if part.drums else KIND.get(part.role, "harmony")
        if kind not in out:
            kind = "harmony"
        if part.drums and kind != "drums" or kind not in out:
            continue
        for note in part.notes:
            at = int(round(note.q * PER_BEAT))
            if at >= n:
                continue
            if part.drums:
                piece = GM_DRUMS.get(note.midi)
                if piece:
                    out[kind][0][BAND.get(piece, 2), at] = 1.0
                continue
            chroma, starts, attack, playing = out[kind]
            attack[at] += 0.5 + 0.5 * note.vel
            last = min(n, max(at + 1, int(round((note.q + note.d) * PER_BEAT))))
            playing[at:last] = 1.0
            fade = np.exp(-np.arange(last - at) / (PER_BEAT * 4.0))  # strings and pianos die away
            for up, weight in OVERTONES:
                pc = (note.midi + up) % 12
                chroma[pc, at:last] += weight * note.vel * fade
                starts[pc, at] += weight * note.vel
    for kind, found in out.items():
        if kind != "drums":
            np.sqrt(found[2], out=found[2])
    return {k: v for k, v in out.items() if any(x.any() for x in v)}


def _unit(m: np.ndarray) -> np.ndarray:
    size = np.linalg.norm(m, axis=0)
    return m / np.maximum(size, 0.05 * float(size.max()) + 1e-9)


def _even(v: np.ndarray) -> np.ndarray:
    return np.clip((v - v.mean()) / (v.std() + 1e-9), -1.5, 2.0)


def fit(written: dict, heard: dict, shift: int, drums: np.ndarray | None = None) -> np.ndarray:
    """How well every cell of the score (rows) fits every cell of the recording (columns), so that chance
    is 0, in standard deviations. `drums`: their share, if it's been worked out (it has no key)."""
    total = 0.0
    for kind in written:
        if kind not in heard:
            continue
        if kind == "drums":
            total = total + WEIGHT[kind] * (drums if drums is not None else fit_drums(written, heard))
            continue
        a, b = written[kind], heard[kind]
        chroma = _unit(np.roll(a[0], shift, axis=0)).T @ _unit(b[0])
        starts = _unit(np.roll(a[1], shift, axis=0)).T @ _unit(b[1])
        one = CHROMA * _centred(chroma) + STARTS * _centred(starts) + ATTACK * np.outer(_even(a[2]), _even(b[2])) \
            + PLAYING * np.outer(_even(a[3]), _even(b[3]))
        total = total + WEIGHT[kind] * one / (one.std() + 1e-9)
    return total / (np.std(total) + 1e-9)


def fit_drums(written: dict, heard: dict) -> np.ndarray | None:
    if "drums" not in written or "drums" not in heard:
        return None
    one = sum(np.outer(_even(a), _even(b)) for a, b in zip(written["drums"][0], heard["drums"][0]) if a.any())
    return (one / (np.std(one) + 1e-9)).astype(np.float32)


def _centred(m: np.ndarray) -> np.ndarray:
    """Without what a cell has in common with all the others: a loud or empty one fits nothing special."""
    m = m - m.mean(axis=0, keepdims=True)
    m = m - m.mean(axis=1, keepdims=True)
    return m / (m.std() + 1e-9)


def path(s: np.ndarray, step: float, leap: float = JUMP) -> tuple[np.ndarray, float]:
    """The best way through: for each cell of the recording, the score's cell, or -1. And what it's worth."""
    n, m = s.shape
    best = np.full(n, -1e9, dtype=np.float32)  # ends in each score cell
    outside = 0.0
    back = np.zeros((m, n), dtype=np.int32)  # where it came from; -1: outside, else a score cell
    outside_back = np.zeros(m, dtype=np.int32)
    index = np.arange(n, dtype=np.int32)
    share = np.minimum(1.0, NEAR + (1.0 - NEAR) * np.abs(np.arange(-n, n)) / NEARBY).astype(np.float32)
    left_at = 0  # where the score was before the recording went outside it
    for j in range(m):
        # One on; one on having missed one; still there; from anywhere; from outside.
        on = np.full(n, -1e9, dtype=np.float32)
        on[1:] = best[:-1]
        skip = np.full(n, -1e9, dtype=np.float32)
        skip[2:] = best[:-2] - step
        stay = best - step
        far = int(np.argmax(best))
        jump = float(best[far]) - leap * share[n - far:2 * n - far]
        enter = outside - leap / 2 * share[n - left_at:2 * n - left_at]
        choice = index - 1
        value = on
        for other, source in ((skip, index - 2), (stay, index)):
            better = other > value
            value = np.where(better, other, value)
            choice = np.where(better, source, choice)
        for other, source in ((jump, far), (enter, -1)):
            better = other > value
            value = np.where(better, other, value)
            choice = np.where(better, source, choice)
        back[j] = choice
        leave = float(best[far]) - leap / 2
        outside_back[j] = -1 if outside >= leave else far
        if leave > outside:
            outside, left_at = leave, far
        best = value + s[:, j]
    end = int(np.argmax(best))
    total = float(best[end])
    at = end
    if outside >= total:
        at, total = -1, outside
    out = np.zeros(m, dtype=np.int32)
    for j in range(m - 1, -1, -1):
        out[j] = at
        at = int(outside_back[j]) if at < 0 else int(back[j, at])
    return out, total


def _without_scraps(found: np.ndarray) -> np.ndarray:
    """Pieces too short to be anything but chance become empty; those out of order must be twice as long."""
    out = found.copy()
    runs = _runs(found)
    main = _main_line(found, runs)
    for k, (a, b) in enumerate(runs):
        if b - a < SHORTEST * (1 if k in main else 2):
            out[a:b] = -1
    return out


def _without_lookalikes(found: np.ndarray, s: np.ndarray) -> np.ndarray:
    """Music the score doesn't have gets the stretch of it that's least unlike. Those fit half as well as the
    rest, and go: whole pieces that are out of order, and the ends of any."""
    from scipy.ndimage import uniform_filter1d

    out = found.copy()
    runs = _runs(found)
    if not runs:
        return out
    main = _main_line(found, runs)
    fits = [uniform_filter1d(s[found[a:b], np.arange(a, b)].astype(np.float64), min(WINDOW, b - a), mode="nearest") for a, b in runs]
    usual = float(np.median(np.concatenate([fits[k] for k in main])))
    for k, (a, b) in enumerate(runs):
        enough = usual * (0.2 if k in main else 0.65)
        good = fits[k] >= enough
        if not good.any() or float(fits[k].mean()) < enough:
            out[a:b] = -1
            continue
        first, last = int(np.argmax(good)), len(good) - 1 - int(np.argmax(good[::-1]))
        out[a:a + first] = -1
        out[a + last + 1:b] = -1
    return out


def _main_line(found: np.ndarray, runs: list[tuple[int, int]]) -> set[int]:
    """The pieces that follow one another through the score, covering as much of the recording as can be."""
    size: list[int] = []
    came: list[int] = []
    for k, (a, b) in enumerate(runs):
        before = [(size[i], i) for i, (_, d) in enumerate(runs[:k]) if found[d - 1] <= found[a] + SHORTEST]
        most, i = max(before, default=(0, -1))
        size.append(most + b - a)
        came.append(i)
    out: set[int] = set()
    k = int(np.argmax(size)) if size else -1
    while k >= 0:
        out.add(k)
        k = came[k]
    return out


def _without_detours(found: np.ndarray) -> np.ndarray:
    """Where the recording leaves the score for a moment and comes back just where it would have been, it
    never left: a chorus sounds much like the next one."""
    out = found.copy()
    changed = True
    while changed:
        changed = False
        runs = _runs(out)
        for k in range(len(runs)):
            for after in runs[k + 1:k + 4]:
                a, b = runs[k][1] - 1, after[0]
                away = b - a
                if away <= 1 or away > DETOUR or away >= min(runs[k][1] - runs[k][0], after[1] - after[0]):
                    continue
                if abs((out[b] - out[a]) - away) <= 2:
                    out[a:b + 1] = np.round(np.linspace(out[a], out[b], away + 1)).astype(out.dtype)
                    changed = True
                    break
            if changed:
                break
    return out


def _runs(found: np.ndarray) -> list[tuple[int, int]]:
    """[start, stop) of stretches of the recording where the score carries on without a jump."""
    out = []
    j = 0
    while j < len(found):
        if found[j] < 0:
            j += 1
            continue
        k = j + 1
        while k < len(found) and 0 <= found[k] - found[k - 1] <= 2:
            k += 1
        out.append((j, k))
        j = k
    return out


# ---- rulers: how the recording is cut into cells ------------------------------------------------------

def beat_edges(beats: np.ndarray, duration: float, quarters: float) -> np.ndarray:
    """Cells along the recording's beats, when each beat is `quarters` of the score's quarter notes."""
    beats = _without_strays(np.asarray(beats, dtype=float))
    first, last = np.median(np.diff(beats[:9])), np.median(np.diff(beats[-9:]))
    before = int(np.floor(beats[0] / first + 1e-6))
    after = int(np.floor((duration - beats[-1]) / last + 1e-6))
    beats = np.concatenate([beats[0] - first * np.arange(before, 0, -1), beats, beats[-1] + last * np.arange(1, after + 1)])
    cells = np.arange(0, int((len(beats) - 1) * quarters * PER_BEAT) + 1) / (quarters * PER_BEAT)
    return _edges(np.interp(cells, np.arange(len(beats)), beats))


def _without_strays(beats: np.ndarray) -> np.ndarray:
    """Beats heard in the silence before the music or while the last chord dies away are no measure of anything."""
    while len(beats) > 16 and beats[-1] - beats[-2] > 1.4 * np.median(np.diff(beats[-10:-1])):
        beats = beats[:-1]
    while len(beats) > 16 and beats[1] - beats[0] > 1.4 * np.median(np.diff(beats[1:10])):
        beats = beats[1:]
    return beats


def even_edges(duration: float, quarter: float) -> np.ndarray:
    return _edges(np.arange(0.0, duration, quarter / PER_BEAT))


def _edges(middles: np.ndarray) -> np.ndarray:
    """Cells have the beat (or its half, or quarter) in their middle, so an attack a little early or late
    is still in its own."""
    between = (middles[:-1] + middles[1:]) / 2
    return np.concatenate([[2 * middles[0] - between[0]], between, [2 * middles[-1] - between[-1]]])


def _rulers(score: Score, beats: np.ndarray, duration: float) -> list[tuple[str, np.ndarray]]:
    """Ways to cut up the recording: its beats as quarters, eighths, halves, or dotted quarters; and, for
    playing too free to have a beat, evenly at the score's own tempo or so that both last the same."""
    out = []
    if len(beats) >= 16:
        for quarters in (1.0, 2.0, 0.5, 1.5, 3.0):
            out.append((f"beats x{quarters:g}", beat_edges(beats, duration, quarters)))
    whole = duration / max(score.end, 1.0)
    own = score.seconds(score.end) / max(score.end, 1.0)
    for name, quarter in (("length", whole), ("tempo", own)):
        if 0.2 <= quarter <= 2.5 and not (name == "tempo" and abs(own / whole - 1.0) < 0.04):
            out.append((name, even_edges(duration, quarter)))
    return out


# ---- all of it ------------------------------------------------------------------------------------

def find(score: Score, recording: Recording, beats, progress=None) -> Found:
    report = progress or (lambda fraction: None)
    n = int(np.ceil(score.end * PER_BEAT)) + 1
    written = score_cells(score, n, list(recording.tuned) + (["drums"] if recording.kit is not None else []))
    if not written:
        return Found()
    coarse = _by_the_beat(written)

    # Every ruler in every key, a beat at a time: quick, and enough to see which are worth a closer look.
    tries = []
    rulers = [r for r in _rulers(score, np.asarray(beats, dtype=float), recording.duration) if len(r[1]) > 2 * SHORTEST]
    in_tune = any(k != "drums" for k in written)
    for r, (name, edges) in enumerate(rulers):
        heard = recording.cells(edges)
        ours, rough, size = coarse, _by_the_beat(heard), PER_BEAT
        while n // size * (len(edges) // size) > MOST_TRYING:
            ours, rough, size = _by_two(ours), _by_two(rough), size * 2
        drums = fit_drums(ours, rough)
        worth = [path(fit(ours, rough, shift, drums), _step(name), JUMP / 2)[1] for shift in range(12 if in_tune else 1)]
        shift = int(np.argmax(worth))
        tries.append((worth[shift] / len(edges) * (1.0 if name.startswith("beats") else 1.0 / FREE_IS_WORSE), shift, name, edges, heard))
        report((r + 1) / len(rulers) * 0.5)
    if not tries:
        return Found()
    tries.sort(key=lambda x: -x[0])
    best = None
    for k, (_, shift, name, edges, heard) in enumerate(tries[:3]):
        size, ours = 1, written  # cells taken together
        while n // size * (len(edges) // size) > MOST:
            size, ours, heard = size * 2, _by_two(ours), _by_two(heard)
        s = fit(ours, heard, shift)
        way, total = path(s, _step(name))
        worth = total / len(way) * (1.0 if name.startswith("beats") else 1.0 / FREE_IS_WORSE)
        if best is None or worth > best[0]:
            best = (worth, shift, name, edges, _without_scraps(_without_lookalikes(_without_detours(way), s)), s, total, size)
        report(0.5 + 0.1 * (k + 1))
    _, shift, name, edges, way, s, total, size = best
    on = np.flatnonzero(way >= 0)
    if not len(on):
        return Found(shift=shift)
    middle = (edges[:-1] + edges[1:]) / 2
    middle = middle[::size]  # (a bigger cell is where its first one is, in the score as in the recording)
    pieces = [_smooth(way[a:b], middle[a:b], PER_BEAT / size, name.startswith("beats")) for a, b in _runs(way)]
    pieces = [p for p in pieces if len(p.q) >= 2]
    reach = REACH_ON_BEATS if name.startswith("beats") else REACH_FREE
    for spread in (reach, reach / 2):
        for p in pieces:
            _settle(p, score, recording, spread)
    report(1.0)
    played = np.zeros(n, dtype=bool)
    for k in range(size):
        played[np.minimum(way[on] * size + k, n - 1)] = True
    sounding = sum(x.sum(axis=0) if x.ndim == 2 else x for v in written.values() for x in v) > 0
    covered = float(played[sounding].mean())
    match = _match(s, name, total) * _in_order(way) * min(1.0, covered / 0.4)
    if not in_tune and covered >= 0.6 and _in_order(way) >= 1.0:
        match = max(match, MATCHES)
    return Found(pieces, (shift + 5) % 12 - 5 if in_tune else 0, match, covered, name.startswith("beats"), name, in_tune)


def _by_two(cells: dict) -> dict:
    return {k: tuple(_halved(x) for x in v) for k, v in cells.items()}


def _by_the_beat(cells: dict) -> dict:
    return _by_two(_by_two(cells))


def _step(ruler: str) -> float:
    return STEP_ON_BEATS if ruler.startswith("beats") else STEP_FREE


def _halved(x: np.ndarray) -> np.ndarray:
    size = x.shape[-1] // 2 * 2
    if size < x.shape[-1]:
        x = np.concatenate([x, np.zeros((*x.shape[:-1], 1))], axis=-1)
        size += 2
    return x[..., 0:size:2] + x[..., 1:size:2]


def _match(s: np.ndarray, ruler: str, total: float) -> float:
    """0-1: how much better the score fits than the same score backwards, which has the same notes, the same
    rhythms and as many chances to fit by luck."""
    _, luck = path(s[::-1], _step(ruler))
    return float(np.clip((1.0 - luck / max(total, 1e-6)) / GOOD, 0.0, 1.0))


def _in_order(way: np.ndarray) -> float:
    """1 when the recording mostly goes through the score from start to end, as a right score does even with
    a section more or less; near 0 when it hops about in it."""
    runs = _runs(way)
    main = _main_line(way, runs)
    return float(min(1.0, sum(runs[k][1] - runs[k][0] for k in main) / max(sum(b - a for a, b in runs), 1) / 0.6))


def _smooth(cells: np.ndarray, t: np.ndarray, per_quarter: float, beats_fit: bool) -> Piece:
    """Cells of the score, and when each comes -> a line through them with a knot every quarter. Pauses and
    skips (a cell too many or too few) become gentle changes of speed."""
    from scipy.ndimage import gaussian_filter1d

    # Where the recording rings on after the score has ended, the path waits at its last cell; that isn't slow
    # playing. The same before its first.
    first, last = int(np.flatnonzero(cells == cells[0])[-1]), int(np.flatnonzero(cells == cells[-1])[0])
    if last > first:
        cells, t = cells[first:last + 1], t[first:last + 1]
    straight = np.arange(len(cells))
    lean = cells - straight.astype(float)
    if not beats_fit:
        lean = gaussian_filter1d(lean, per_quarter, mode="nearest")
    elif np.any(np.diff(lean) != 0):
        lean = gaussian_filter1d(lean, per_quarter / 2.0, mode="nearest")
    q = np.maximum.accumulate((lean + straight) / per_quarter + straight * 1e-6)
    knots = np.arange(np.ceil(q[0]), q[-1] + 1e-6)
    knots = np.unique(np.concatenate([[q[0]], knots, [q[-1]]]))
    return Piece(knots, np.interp(knots, q, t))


def _settle(piece: Piece, score: Score, recording: Recording, spread: float) -> None:
    """Moves each knot of `piece` so the written attacks fall on heard ones."""
    step = FINE / SR
    moves = np.arange(-int(round(spread / step)), int(round(spread / step)) + 1)
    knots = len(piece.q)
    evidence = np.zeros((knots, len(moves)), dtype=np.float64)
    for part in score.parts:
        curves = [recording.attacks["mix"]]
        own = recording.attacks.get("drums" if part.drums else part.role)
        if own is not None and float(own.max()) > 0.0:
            curves.append(own)
        weight = {"drums": 1.5, "vocals": 0.3, "bass": 0.8}.get(part.role, 1.0)
        starts = np.unique(np.round([n.q for n in part.notes], 4))
        starts = starts[(starts >= piece.q[0] - 0.01) & (starts <= piece.q[-1] + 0.01)]
        if not len(starts):
            continue
        frames = np.round(piece.time(starts) / step).astype(int)
        at = frames[:, None] + moves[None, :]
        seen = np.mean([c[np.clip(at, 0, len(c) - 1)] for c in curves], axis=0)
        # Each attack speaks for the knots within a beat and a half of it, the nearest most.
        near = np.searchsorted(piece.q, starts)
        for offset in (-2, -1, 0, 1):
            k = near + offset
            ok = (k >= 0) & (k < knots)
            say = np.maximum(0.0, 1.0 - np.abs(piece.q[np.clip(k, 0, knots - 1)] - starts) / 1.5) * weight
            np.add.at(evidence, k[ok], seen[ok] * say[ok, None])
    # A path over the knots that likes strong attacks and small changes of mind.
    apart = (moves[:, None] - moves[None, :]) * step * 1000.0
    change = (apart / 12.0) ** 2 * 0.5
    stay = (moves / moves[-1]) ** 2 * 0.4
    total = np.zeros(len(moves))
    back = np.zeros((knots, len(moves)), dtype=int)
    for k in range(knots):
        if k:
            options = total[None, :] - change
            back[k] = np.argmax(options, axis=1)
            total = options[np.arange(len(moves)), back[k]]
        total = total + evidence[k] - stay
    at = int(np.argmax(total))
    chosen = np.zeros(knots, dtype=int)
    for k in range(knots - 1, -1, -1):
        chosen[k] = at
        at = back[k][at]
    t = piece.t + moves[chosen] * step
    piece.t = np.maximum.accumulate(t + np.arange(knots) * 1e-6)
