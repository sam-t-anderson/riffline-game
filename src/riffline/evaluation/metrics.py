"""Scores for a chart against ground truth, per task.

Standard metrics come from mir_eval (the library MIR research reports with), so
numbers compare with published results:

  beats       F-measure (±70 ms), downbeat F-measure
  tempo       Acc1 (within 4 %), Acc2 (also allowing ×2, ×3, ½, ⅓)
  key         MIREX weighted score (fifths, relative and parallel keys get part marks) and exact
  chords      weighted chord symbol recall: root, majmin, sevenths
  notes       onset F1 per instrument (±50 ms, pitch within ±50 cents), plus octave-free F1
  drums       onset F1 per piece and per group (kick, snare, hi-hat, toms, cymbals)

plus a game metric: the share of notes a player would hit by playing the chart
exactly, i.e. right pitch (or drum) within the game's "good" window (±140 ms).
"""

from __future__ import annotations

import numpy as np

from ..engine.theory import name_to_pc

GAME_WINDOW = 0.14  # the judge's "good" window
DRUM_GROUPS = {"kick": "kick", "snare": "snare", "hihat": "hihat", "hihat-open": "hihat", "hihat-pedal": "hihat",
               "tom1": "toms", "tom2": "toms", "tom3": "toms", "crash": "cymbals", "ride": "cymbals"}
MIREX_QUALITY = {"maj": "maj", "min": "min", "5": "5", "7": "7", "maj7": "maj7", "m7": "min7", "sus4": "sus4",
                 "sus2": "sus2", "dim": "dim", "aug": "aug", "6": "maj6", "m6": "min6", "add9": "maj(9)", "9": "9",
                 "m7b5": "hdim7", "dim7": "dim7", "7sus4": "sus4(b7)", "mmaj7": "minmaj7"}


def _mir_eval():
    try:
        import mir_eval
    except ImportError as e:  # pragma: no cover
        raise RuntimeError('Scoring needs mir_eval: pip install -e ".[eval]"') from e
    return mir_eval


# ---- chart -> estimates ----------------------------------------------------------------------

def chord_label(chord: dict) -> str:
    """A chart chord ({"root": "Bb", "quality": "min"}) as a mir_eval label ("Bb:min")."""
    quality = MIREX_QUALITY.get(chord.get("quality", "maj"), "maj")
    return f"{chord['root']}:{quality}"


def chart_chords(chart: dict) -> tuple[np.ndarray, list[str]]:
    """Chord intervals and labels from a chart, with "N" (no chord) filling the gaps."""
    track = chart["tracks"].get("keys") or chart["tracks"].get("guitar") or {}
    chords = sorted(track.get("chords", []), key=lambda c: c["t"])
    end = float(chart["song"]["durationSec"])
    intervals, labels, at = [], [], 0.0
    for c in chords:
        start, stop = float(c["t"]), min(end, float(c["t"]) + float(c["d"]))
        if start > at + 1e-3:
            intervals.append([at, start])
            labels.append("N")
        if stop > start:
            intervals.append([start, stop])
            labels.append(chord_label(c))
            at = stop
    if at < end - 1e-3:
        intervals.append([at, end])
        labels.append("N")
    return np.array(intervals).reshape(-1, 2), labels


def chart_notes(chart: dict, instrument: str) -> tuple[np.ndarray, np.ndarray]:
    """Intervals and MIDI pitches of a track's notes (chord-only tracks: the chord tones)."""
    track = chart["tracks"].get(instrument) or {}
    items = [(n["t"], n["t"] + max(0.05, n.get("d", 0.1)), n["midi"]) for n in track.get("notes", [])]
    if not items:
        for c in track.get("chords", []):
            items += [(c["t"], c["t"] + c["d"], m) for m in c.get("midi", [])]
    if not items:
        return np.zeros((0, 2)), np.zeros(0)
    arr = np.array(items, dtype=float)
    return arr[:, :2], arr[:, 2]


def chart_drums(chart: dict) -> dict[str, np.ndarray]:
    hits: dict[str, list[float]] = {}
    for n in (chart["tracks"].get("drums") or {}).get("notes", []):
        hits.setdefault(n["piece"], []).append(float(n["t"]))
    return {k: np.sort(np.array(v)) for k, v in hits.items()}


# ---- scores -----------------------------------------------------------------------------------

def beat_scores(ref_beats, est_beats, ref_downbeats=None, est_downbeats=None) -> dict:
    mir_eval = _mir_eval()
    out = {}
    if ref_beats is not None and len(ref_beats):
        ref, est = mir_eval.beat.trim_beats(np.asarray(ref_beats)), mir_eval.beat.trim_beats(np.asarray(est_beats))
        out["beat_f"] = float(mir_eval.beat.f_measure(ref, est))
    if ref_downbeats is not None and len(ref_downbeats) and est_downbeats is not None:
        ref, est = (mir_eval.beat.trim_beats(np.asarray(ref_downbeats)),
                    mir_eval.beat.trim_beats(np.asarray(est_downbeats)))
        out["downbeat_f"] = float(mir_eval.beat.f_measure(ref, est))
    return out


def tempo_scores(ref_bpm: float | None, est_bpm: float) -> dict:
    if not ref_bpm:
        return {}
    ok1 = abs(est_bpm - ref_bpm) <= 0.04 * ref_bpm
    ok2 = any(abs(est_bpm - ref_bpm * f) <= 0.04 * ref_bpm * f for f in (1, 2, 3, 0.5, 1 / 3))
    return {"tempo_acc1": float(ok1), "tempo_acc2": float(ok2)}


def key_scores(ref_key: str | None, est_key: str) -> dict:
    """Keys as "E minor" / "Bb major"."""
    if not ref_key:
        return {}
    mir_eval = _mir_eval()
    norm = lambda k: f"{_pc_label(k.split()[0])} {k.split()[1].lower()}"
    ref, est = norm(ref_key), norm(est_key)
    return {"key_weighted": float(mir_eval.key.weighted_score(ref, est)), "key_exact": float(ref == est)}


def _pc_label(name: str) -> str:
    return ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"][name_to_pc(name)]


def chord_scores(ref_intervals, ref_labels, est_intervals, est_labels) -> dict:
    if ref_intervals is None or not len(ref_intervals):
        return {}
    mir_eval = _mir_eval()
    ref_intervals, ref_labels = np.asarray(ref_intervals, dtype=float), list(ref_labels)
    est_intervals, est_labels = mir_eval.util.adjust_intervals(
        np.asarray(est_intervals, dtype=float), list(est_labels), ref_intervals.min(), ref_intervals.max(),
        mir_eval.chord.NO_CHORD, mir_eval.chord.NO_CHORD)
    intervals, ref, est = mir_eval.util.merge_labeled_intervals(ref_intervals, ref_labels, est_intervals, est_labels)
    durations = mir_eval.util.intervals_to_durations(intervals)
    out = {}
    for name, fn in (("chord_root", mir_eval.chord.root), ("chord_majmin", mir_eval.chord.majmin),
                     ("chord_sevenths", mir_eval.chord.sevenths)):
        comparisons = fn(ref, est)
        if np.any(comparisons >= 0):
            out[name] = float(mir_eval.chord.weighted_accuracy(comparisons, durations))
    return out


def note_scores(ref_intervals, ref_pitches, est_intervals, est_pitches, prefix: str) -> dict:
    """Onset F1 for one instrument; pitches are MIDI numbers."""
    if ref_intervals is None or not len(ref_intervals):
        return {}
    mir_eval = _mir_eval()
    hz = lambda m: 440.0 * 2.0 ** ((np.asarray(m, dtype=float) - 69) / 12)
    ref_i, est_i = np.asarray(ref_intervals, dtype=float), np.asarray(est_intervals, dtype=float).reshape(-1, 2)
    ref_p, est_p = np.asarray(ref_pitches, dtype=float), np.asarray(est_pitches, dtype=float)
    if not len(est_i):
        return {f"{prefix}_f": 0.0, f"{prefix}_octave_free_f": 0.0, f"{prefix}_game": 0.0}
    _, _, f, _ = mir_eval.transcription.precision_recall_f1_overlap(ref_i, hz(ref_p), est_i, hz(est_p),
                                                                    offset_ratio=None)
    fold = lambda p: 60 + np.mod(np.round(p), 12)
    _, _, f_oct, _ = mir_eval.transcription.precision_recall_f1_overlap(ref_i, hz(fold(ref_p)), est_i,
                                                                        hz(fold(est_p)), offset_ratio=None)
    _, _, f_game, _ = mir_eval.transcription.precision_recall_f1_overlap(
        ref_i, hz(ref_p), est_i, hz(est_p), onset_tolerance=GAME_WINDOW, offset_ratio=None)
    return {f"{prefix}_f": float(f), f"{prefix}_octave_free_f": float(f_oct), f"{prefix}_game": float(f_game)}


def drum_scores(ref: dict[str, np.ndarray], est: dict[str, np.ndarray]) -> dict:
    """Per drum group onset F1 (±50 ms) and the game version (±140 ms)."""
    if not ref:
        return {}
    mir_eval = _mir_eval()

    def grouped(hits: dict[str, np.ndarray]) -> dict[str, np.ndarray]:
        out: dict[str, list] = {}
        for piece, times in hits.items():
            out.setdefault(DRUM_GROUPS.get(piece, piece), []).extend(list(times))
        return {k: np.unique(np.round(np.sort(v), 3)) for k, v in out.items()}

    ref_g, est_g = grouped(ref), grouped(est)
    scores, total_ref, total_hit_game = {}, 0, 0.0
    for group in ("kick", "snare", "hihat", "toms", "cymbals"):
        r, e = ref_g.get(group, np.zeros(0)), est_g.get(group, np.zeros(0))
        if not len(r):
            continue
        scores[f"drums_{group}_f"] = float(mir_eval.onset.f_measure(r, e, window=0.05)[0]) if len(e) else 0.0
        scores[f"drums_{group}_game"] = float(mir_eval.onset.f_measure(r, e, window=GAME_WINDOW)[0]) if len(e) else 0.0
    return scores
