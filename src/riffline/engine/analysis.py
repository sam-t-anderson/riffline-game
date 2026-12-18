"""Song-level analysis: reference pitch, key, tempo, bars, sections, difficulty."""

from __future__ import annotations

import numpy as np

from .theory import KK_MAJOR, KK_MINOR, key_uses_flats, pc_name

HOP = 512


def reference_pitch(y: np.ndarray, sr: int) -> dict:
    """How far the recording sits from A = 440 Hz (e.g. a song recorded at A = 432)."""
    import librosa

    deviation = float(librosa.estimate_tuning(y=y, sr=sr, bins_per_octave=12))  # semitones
    return {"a4Hz": round(440.0 * 2 ** (deviation / 12), 2), "offsetCents": round(deviation * 100, 1)}


def detect_key(chroma: np.ndarray) -> dict:
    """Correlate the song's average chroma with Krumhansl-Kessler key profiles."""
    profile = chroma.mean(axis=1) if chroma.ndim == 2 else chroma
    if not np.any(profile):
        return {"tonic": "C", "mode": "major", "name": "C major", "confidence": 0.0, "alternatives": []}
    results = []
    for mode, template in (("major", KK_MAJOR), ("minor", KK_MINOR)):
        for tonic in range(12):
            r = float(np.corrcoef(profile, np.roll(template, tonic))[0, 1])
            results.append((r, tonic, mode))
    results.sort(reverse=True)
    scores = np.array([r for r, _, _ in results])
    probs = np.exp((scores - scores.max()) / 0.04)
    probs /= probs.sum()

    def label(tonic: int, mode: str) -> str:
        return f"{pc_name(tonic, key_uses_flats(tonic, mode))} {mode}"

    _, tonic, mode = results[0]
    return {
        "tonic": pc_name(tonic, key_uses_flats(tonic, mode)),
        "mode": mode,
        "name": label(tonic, mode),
        "confidence": round(float(probs[0]), 3),
        "alternatives": [{"name": label(t, m), "score": round(r, 3)} for r, t, m in results[1:4]],
    }


def refine_relative_key(key: dict, segments: list, downbeats: np.ndarray, bars_per_phrase: int = 4) -> dict:
    """A key and its relative (D major / B minor) share every note, so note
    statistics can't tell them apart; where the music's phrases start can.
    Switch to the relative key when clearly more 4-bar phrases start on its tonic
    chord. `segments` are ChordSegments in time order."""
    from .theory import name_to_pc

    if len(downbeats) < bars_per_phrase * 2 or not segments:
        return key
    tonic, mode = name_to_pc(key["tonic"]), key["mode"]
    rel_tonic, rel_mode = ((tonic + 9) % 12, "minor") if mode == "major" else ((tonic + 3) % 12, "major")
    starts = downbeats[::bars_per_phrase]

    def chord_at(t: float):
        return next((s.chord for s in segments if s.t <= t + 0.05 < s.t + s.d), None)

    def phrases_on(pc: int, m: str) -> int:
        suffix = "m" if m == "minor" else ""
        return sum(1 for t in starts if (c := chord_at(t)) is not None and c.root == pc and c.suffix == suffix)

    own, rel = phrases_on(tonic, mode), phrases_on(rel_tonic, rel_mode)
    if rel >= 2 and rel >= own + 2 and rel >= 0.25 * len(starts):
        flats = key_uses_flats(rel_tonic, rel_mode)
        return {
            "tonic": pc_name(rel_tonic, flats),
            "mode": rel_mode,
            "name": f"{pc_name(rel_tonic, flats)} {rel_mode}",
            "confidence": round(key["confidence"] * 0.8, 3),
            "alternatives": [{"name": key["name"], "score": None}] + key.get("alternatives", [])[:2],
            "basis": "phrase starts",
        }
    return key


def track_beats(y: np.ndarray, sr: int, drums: np.ndarray | None = None) -> tuple[float, np.ndarray]:
    """Beat times, each snapped to the attack it sits on.

    The beat tracker works on a coarse onset envelope and lands 20-50 ms late;
    snapping to fine-grained (≈6 ms) backtracked onsets fixes that. With `drums`
    (the drum stem or percussive part), stretches where the tracker slipped onto
    the off-beat are moved back onto the kick drum.
    """
    import librosa

    onset_env = librosa.onset.onset_strength(y=y, sr=sr, hop_length=HOP)
    tempo, beats = librosa.beat.beat_track(onset_envelope=onset_env, sr=sr, hop_length=HOP, units="time")
    bpm = float(np.atleast_1d(tempo)[0])
    varying = local_tempo(onset_env, sr, bpm)
    if varying is not None:
        _, beats = librosa.beat.beat_track(onset_envelope=onset_env, sr=sr, hop_length=HOP, units="time",
                                           bpm=varying)
    beats = np.asarray(beats, dtype=float)
    if varying is not None and len(beats) > 2:
        bpm = 60.0 / float(np.median(np.diff(beats)))
    if drums is not None:
        beats = fix_half_beat_slips(beats, drums, sr)
    onsets = librosa.onset.onset_detect(y=y, sr=sr, hop_length=128, units="time", backtrack=True)
    if len(onsets) > 1:
        nearest = onsets[np.clip(np.searchsorted(onsets, beats), 1, len(onsets) - 1)[:, None] + np.array([-1, 0])]
        nearest = nearest[np.arange(len(beats)), np.argmin(np.abs(nearest - beats[:, None]), axis=1)]
        beats = np.where(np.abs(nearest - beats) < 0.07, nearest, beats)
    return bpm, beats


def local_tempo(onset_env: np.ndarray, sr: int, bpm: float, min_seconds: float = 12.0,
                min_change: float = 0.06) -> np.ndarray | None:
    """The tempo at every frame, for songs that clearly change tempo; None for the rest.

    The beat tracker assumes one tempo for the whole song, so after a tempo change
    it drifts off the beat. The local tempo is folded onto the song's tempo octave
    (local estimates jump to half or double time), smoothed over 8 s, and only used
    when it stays at least `min_change` away from the song's tempo for
    `min_seconds` in a row: slow drift and brief fills keep the single tempo."""
    import librosa
    from scipy.ndimage import median_filter

    if bpm <= 0 or len(onset_env) * HOP / sr < 2 * min_seconds:
        return None
    local = np.asarray(librosa.feature.tempo(onset_envelope=onset_env, sr=sr, hop_length=HOP, aggregate=None),
                       dtype=float).reshape(-1)
    if len(local) != len(onset_env) or not np.all(np.isfinite(local)):
        return None
    local = np.where(local / bpm > 1.45, local / 2, np.where(local / bpm < 0.69, local * 2, local))
    smooth = median_filter(local, size=int(8.0 * sr / HOP) | 1, mode="nearest")
    away = np.abs(smooth / bpm - 1.0) > min_change
    longest = run = 0
    for flag in away:
        run = run + 1 if flag else 0
        longest = max(longest, run)
    if longest * HOP / sr < min_seconds:
        return None
    return smooth


def fix_half_beat_slips(beats: np.ndarray, drums: np.ndarray, sr: int, min_beats: int = 8,
                        min_ratio: float = 3.0, switch_cost: float = 4.0) -> np.ndarray:
    """Dance tracks with off-beat hi-hats and bass can pull the beat tracker onto
    the "and" for whole sections. Where the kick drum sits squarely between the
    tracked beats for at least `min_beats` beats (`min_ratio` times stronger there
    than on them), shift the grid by half a beat. A two-state Viterbi over the
    beats (on the grid / half a beat off) keeps brief syncopation from counting."""
    import librosa

    n = len(beats) - 1
    if n < min_beats * 2:
        return beats
    spec = np.abs(librosa.stft(drums, n_fft=2048, hop_length=HOP))
    freqs = librosa.fft_frequencies(sr=sr, n_fft=2048)
    low = spec[(freqs >= 40) & (freqs < 150)].sum(axis=0)
    flux = np.maximum(0.0, np.diff(low, prepend=low[:1]))

    def strength(times: np.ndarray) -> np.ndarray:
        frames = librosa.time_to_frames(times, sr=sr, hop_length=HOP)
        idx = np.clip(frames[:, None] + np.arange(-2, 3), 0, len(flux) - 1)
        return flux[idx].max(axis=1)

    on = strength(beats[:-1])
    off = strength((beats[:-1] + beats[1:]) / 2)
    scale = np.median(on + off) + 1e-9
    evidence = (off - on) / scale  # > 0: this beat's kick is between the grid lines

    # Viterbi over states 0 (grid right) and 1 (half a beat off).
    score = np.array([0.0, -switch_cost])
    back = np.zeros((n, 2), dtype=int)
    for i in range(n):
        gain = np.array([-evidence[i], evidence[i]])
        stay, switch = score, score[::-1] - switch_cost
        back[i] = np.where(stay >= switch, [0, 1], [1, 0])
        score = np.maximum(stay, switch) + gain
    state = np.zeros(n, dtype=int)
    state[-1] = int(np.argmax(score))
    for i in range(n - 1, 0, -1):
        state[i - 1] = back[i, state[i]]

    shifted = beats.copy()
    edges = []  # beats where the tracker drifted between the two phases: refilled evenly
    i = 0
    while i < n:
        if state[i] == 0:
            i += 1
            continue
        j = i
        while j < n and state[j] == 1:
            j += 1
        if j - i >= min_beats and off[i:j].sum() >= min_ratio * on[i:j].sum():
            half = np.median(np.diff(beats[i:j + 1])) / 2
            shifted[i:j] = beats[i:j] - half
            if i > 0:
                edges.append(i - 1)
            if j < n:
                edges.append(j)
            else:
                shifted[n] = beats[n] - half
        i = j
    if shifted is beats or np.array_equal(shifted, beats):
        return beats
    return _regularise(np.delete(shifted, [e for e in edges if 0 < e < n]))


def _regularise(beats: np.ndarray) -> np.ndarray:
    """Insert or drop beats where a shifted stretch meets the rest, so every gap
    is close to the local beat length."""
    gaps = np.diff(beats)
    out = [float(beats[0])]
    for k in range(1, len(beats)):
        local = float(np.median(gaps[max(0, k - 9):k + 8]))
        gap = beats[k] - out[-1]
        if gap < 0.5 * local:
            continue  # this beat doubles the previous one
        steps = max(1, int(round(gap / local)))
        start = out[-1]
        out.extend(start + gap * s / steps for s in range(1, steps))
        out.append(float(beats[k]))
    return np.asarray(out)


def _beat_strength(beats: np.ndarray, y: np.ndarray, sr: int, harmonic_change: np.ndarray | None) -> np.ndarray:
    """How strongly each beat sounds like the start of a bar: low-frequency
    (kick/bass) attacks and, weighted more, chord changes."""
    import librosa

    spec = np.abs(librosa.stft(y, n_fft=2048, hop_length=HOP))
    freqs = librosa.fft_frequencies(sr=sr, n_fft=2048)
    low = np.log1p(spec[freqs < 150].sum(axis=0))
    flux = np.maximum(0.0, np.diff(low, prepend=low[:1]))
    frames = np.clip(librosa.time_to_frames(beats, sr=sr, hop_length=HOP), 0, len(flux) - 1)
    strength = flux[frames] / (flux[frames].mean() + 1e-9)
    if harmonic_change is not None and len(harmonic_change) == len(beats):
        strength = strength + 2.0 * harmonic_change / (harmonic_change.mean() + 1e-9)
    return strength


def detect_meter(strength: np.ndarray, min_bars: int = 6) -> int:
    """3 or 4 beats to the bar. In 4/4 the bar-start accents repeat every four
    beats and smear out when counted in threes; in 3/4 the other way round.
    Three is only chosen when its accent pattern is clearly the stronger one."""
    if len(strength) < 4 * min_bars:
        return 4

    def contrast(m: int) -> float:
        means = np.array([strength[p::m].mean() for p in range(m)])
        top = int(np.argmax(means))
        return float(means[top] - np.delete(means, top).mean())

    three, four = contrast(3), contrast(4)
    return 3 if three > 0.5 and three > 1.5 * max(four, 0.0) else 4


def find_bars(beats: np.ndarray, y: np.ndarray, sr: int,
              harmonic_change: np.ndarray | None = None) -> tuple[np.ndarray, int]:
    """Downbeats and the number of beats to the bar (3 or 4)."""
    if len(beats) < 8:
        return beats[:1], 4
    strength = _beat_strength(beats, y, sr, harmonic_change)
    per_bar = detect_meter(strength)
    phase = int(np.argmax([strength[p::per_bar].mean() for p in range(per_bar)]))
    return beats[phase::per_bar], per_bar


def find_downbeats(beats: np.ndarray, y: np.ndarray, sr: int, beats_per_bar: int = 4,
                   harmonic_change: np.ndarray | None = None) -> np.ndarray:
    """Pick the bar phase whose beats carry the most low-frequency (kick/bass)
    attacks and, more importantly, the most chord changes."""
    if len(beats) < beats_per_bar * 2:
        return beats[:1]
    strength = _beat_strength(beats, y, sr, harmonic_change)
    phase = int(np.argmax([strength[p::beats_per_bar].mean() for p in range(beats_per_bar)]))
    return beats[phase::beats_per_bar]


def meter_from_downbeats(beats: np.ndarray, downbeats: np.ndarray) -> int:
    """The most common number of beats between downbeats (2-7), e.g. from a
    tracker that finds bars itself; 4 when there are too few bars to tell."""
    beats, downbeats = np.asarray(beats, dtype=float), np.asarray(downbeats, dtype=float)
    if len(downbeats) < 3 or len(beats) < 4:
        return 4
    index = np.searchsorted(beats, downbeats - 0.05)
    counts = np.diff(index)
    counts = counts[(counts >= 2) & (counts <= 7)]
    if not len(counts):
        return 4
    values, n = np.unique(counts, return_counts=True)
    return int(values[np.argmax(n)])


def make_sections(downbeats: np.ndarray, end: float, bars_per_section: int = 4) -> list[dict]:
    if len(downbeats) == 0:
        return [{"name": "Whole song", "start": 0.0, "end": round(end, 3)}]
    starts = list(downbeats[::bars_per_section])
    sections = []
    if starts[0] > 1.0:
        sections.append({"name": "Intro", "start": 0.0, "end": round(float(starts[0]), 3)})
    for i, start in enumerate(starts):
        stop = starts[i + 1] if i + 1 < len(starts) else end
        first_bar = i * bars_per_section + 1
        last_bar = min(first_bar + bars_per_section - 1, len(downbeats))
        sections.append({
            "name": f"Bars {first_bar}–{last_bar}",
            "start": round(float(start), 3),
            "end": round(float(stop), 3),
            "bars": [first_bar, last_bar],
        })
    return sections


def difficulty_levels(times: list[float], beats: np.ndarray) -> list[int]:
    """Lowest difficulty (1–4) that includes a note at each time.

    1: on the beat, at most one event per beat; 2: eighth notes; 3: sixteenths; 4: the rest.
    """
    if len(beats) < 2:
        return [1] * len(times)
    ibi = float(np.median(np.diff(beats)))
    grid = np.asarray(beats, dtype=float)
    levels = []
    last_level1_beat, last_level1_time = -1, -1.0
    for t in times:  # must be sorted
        i = int(np.searchsorted(grid, t, side="right")) - 1
        if i < 0:
            base, length = grid[0] - ibi * np.ceil((grid[0] - t) / ibi), ibi
        elif i >= len(grid) - 1:
            base, length = grid[-1] + ibi * np.floor((t - grid[-1]) / ibi), ibi
        else:
            base, length = grid[i], grid[i + 1] - grid[i]
        frac = (t - base) / length
        tol = min(0.1, 0.06 / length)  # within ~60 ms or a tenth of a beat
        beat_index = int(round((base - grid[0]) / ibi)) + (1 if frac > 0.5 else 0)
        if min(frac, 1 - frac) <= tol:
            same_chord = abs(t - last_level1_time) <= 0.035
            level = 1 if beat_index != last_level1_beat or same_chord else 2
            if level == 1:
                last_level1_beat, last_level1_time = beat_index, (last_level1_time if same_chord else t)
        elif abs(frac - 0.5) <= tol:
            level = 2
        elif min(abs(frac - 0.25), abs(frac - 0.75)) <= tol:
            level = 3
        else:
            level = 4
        levels.append(level)
    return levels
