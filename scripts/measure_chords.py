"""How well the analyser hears a guitar playing alone: its chords and its bars, measured on GuitarSet.

GuitarSet (CC BY 4.0, https://zenodo.org/records/3371780: annotation.zip and audio_mono-mic.zip) isn't in this
repository. Its 180 accompaniments ("comp", strummed or picked chords) and 180 solos (a single melody line) come with
the chords the guitarist was given (the lead sheet) and, checked by hand, the chords they played; the second is the
truth here, the first is reported too. Every beat is marked, with the bar starts.

  python scripts/measure_chords.py prepare GUITARSET WORK [--kind solo]   beats, the chord model, notes and chroma for
                                                              each (slow, once; needs the full analyser's packages)
  python scripts/measure_chords.py score WORK                 every way of naming chords tried, on both halves
  python scripts/measure_chords.py search WORK                the model, the sound and the notes weighed together
  python scripts/measure_chords.py bars GUITARSET WORK        beats and bar starts, by style

Players 00, 02 and 04 are for trying things (the "learn" half); 01, 03 and 05 only for the results. What came out is
in docs/EVALUATION.md.
"""

from __future__ import annotations

import argparse
import json
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "src"))

SR = 22050
HOP = 512


def _references(jams: Path) -> dict:
    d = json.loads(jams.read_text(encoding="utf-8"))
    chords = [a for a in d["annotations"] if a["namespace"] == "chord"]
    out = {}
    for name, a in zip(("given", "played"), chords):
        out[name] = [[c["time"], c["time"] + c["duration"], c["value"]] for c in a["data"]]
    return out


def _prepare_one(job: tuple[str, str, str]) -> str:
    audio, jams, out = job
    import librosa

    from riffline.engine.models import beat_this_available, chordia_available, recognise_chords_neural, track_beats_neural
    from riffline.engine.notes import transcribe_basic_pitch
    from riffline.engine.pipeline import BASIC_PITCH_SETTINGS
    from riffline.engine.instruments import TRANSCRIBE_RANGE

    target = Path(out)
    if target.exists():
        return target.name
    if not (beat_this_available() and chordia_available()):  # (these also set up what the models need, as imports do)
        raise RuntimeError("needs the full analyser's packages")
    y, _ = librosa.load(audio, sr=SR, mono=True)
    beats, downbeats = track_beats_neural(y, SR)
    model = recognise_chords_neural(y, SR)
    notes = transcribe_basic_pitch(y, SR, TRANSCRIBE_RANGE["guitar"], **BASIC_PITCH_SETTINGS["guitar"]) or []
    harmonic = librosa.effects.harmonic(y)
    chroma = librosa.feature.chroma_cqt(y=harmonic, sr=SR, hop_length=HOP, fmin=librosa.note_to_hz("C2"), n_octaves=6)
    rms = librosa.feature.rms(y=harmonic, hop_length=HOP)[0][: chroma.shape[1]]
    np.savez_compressed(target.with_suffix(".tmp.npz"), chroma=chroma, rms=rms)
    Path(str(target.with_suffix(".tmp.npz"))).replace(target.with_suffix(".npz"))
    record = {"duration": len(y) / SR, "beats": beats.tolist(), "downbeats": downbeats.tolist(),
              "model": [[float(s), float(e), str(lab)] for s, e, lab in model],
              "notes": [[n.t, n.d, n.midi, n.vel] for n in notes], "ref": _references(Path(jams))}
    tmp = target.with_suffix(".tmp")
    tmp.write_text(json.dumps(record), encoding="utf-8")
    tmp.replace(target)
    return target.name


def prepare(root: Path, work: Path, jobs: int, limit: int = 0, kind: str = "comp") -> None:
    work.mkdir(parents=True, exist_ok=True)
    audio = {p.name.replace("_mic.wav", ""): p for p in root.rglob(f"*_{kind}_mic.wav")}
    todo = []
    for jams in sorted(root.rglob(f"*_{kind}.jams")):
        if jams.stem in audio:
            todo.append((str(audio[jams.stem]), str(jams), str(work / f"{jams.stem}.json")))
    todo = todo[:limit] if limit else todo
    print(f"{len(todo)} recordings", flush=True)
    with ProcessPoolExecutor(jobs) as pool:
        for k, name in enumerate(pool.map(_prepare_one, todo), 1):
            if k % 20 == 0 or k == len(todo):
                print(f"  {k} of {len(todo)} ({name})", flush=True)


# ---- naming chords, in every way tried -----------------------------------------------------------

def _segments_to_labels(segments) -> tuple[np.ndarray, list[str]]:
    from riffline.evaluation.metrics import chord_label
    from riffline.engine.theory import QUALITY_LABEL, pc_name

    intervals = np.array([[s.t, s.t + s.d] for s in segments]) if segments else np.zeros((0, 2))
    labels = [chord_label({"root": pc_name(s.chord.root), "quality": QUALITY_LABEL.get(s.chord.suffix, s.chord.suffix)})
              for s in segments]
    return intervals, labels


def _beat_starts(rec: dict) -> np.ndarray:
    beats = np.array(rec["beats"], dtype=float)
    return np.concatenate([[0.0], beats]) if len(beats) and beats[0] > 0.05 else beats


def _note_chroma(rec: dict, starts: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Per beat: how long each pitch class sounds in the transcribed notes (weighted by loudness), the lowest note's
    pitch class, and how much sounds at all."""
    bounds = np.append(starts, rec["duration"])
    n = len(starts)
    chroma = np.zeros((12, n))
    lowest = np.full(n, 999)
    for t, d, midi, vel in rec["notes"]:
        a, b = t, t + max(d, 0.05)
        first = max(0, int(np.searchsorted(bounds, a, side="right")) - 1)
        for i in range(first, n):
            lo, hi = bounds[i], bounds[i + 1]
            if lo >= b:
                break
            overlap = min(b, hi) - max(a, lo)
            if overlap > 0:
                chroma[int(midi) % 12, i] += overlap * vel
                lowest[i] = min(lowest[i], int(midi))
    bass = np.where(lowest < 999, lowest % 12, -1)
    return chroma, bass, chroma.sum(axis=0)


def _cqt(rec: dict, work: Path, base: str, starts: np.ndarray):
    import librosa

    data = np.load(work / f"{base}.npz")
    chroma, rms = data["chroma"], data["rms"]
    frames = librosa.time_to_frames(starts, sr=SR, hop_length=HOP)
    frames = frames[(frames > 0) & (frames < chroma.shape[1])]
    sync = librosa.util.sync(chroma, frames, aggregate=np.median)
    rms_sync = librosa.util.sync(rms[None, :], frames, aggregate=np.mean)[0]
    return sync, rms_sync, np.concatenate([[0.0], librosa.frames_to_time(frames, sr=SR, hop_length=HOP)])[: sync.shape[1]]


def name_chords(rec: dict, work: Path, base: str, how: str, **kw):
    """ChordSegments by one of the ways: model (lv-chordia, as imports do now), cqt (templates on the sound's chroma),
    notes (templates on the transcribed notes), or both (templates on the two chromas together)."""
    from riffline.engine.chords import ChordSegment, recognise_chords
    from riffline.engine.theory import parse_chord_label

    if how == "model":
        out = []
        for s, e, lab in rec["model"]:
            c = parse_chord_label(lab)
            if c is not None and e - s >= 0.05:
                out.append(ChordSegment(s, e - s, c))
        return out
    starts = _beat_starts(rec)
    if how == "cqt":
        sync, rms, at = _cqt(rec, work, base, starts)
        _, bass, _ = _note_chroma(rec, at)
        return recognise_chords(sync, at, rms, rec["duration"], bass=bass if kw.get("bass", True) else None, **kw.get("hmm", {}))
    chroma, bass, energy = _note_chroma(rec, starts)
    if how == "both":
        sync, rms, at = _cqt(rec, work, base, starts)
        k = min(sync.shape[1], chroma.shape[1])
        unit = lambda m: m / (np.linalg.norm(m, axis=0, keepdims=True) + 1e-9)
        chroma = kw.get("mix", 0.5) * unit(chroma[:, :k]) + (1 - kw.get("mix", 0.5)) * unit(sync[:, :k])
        bass, energy, starts = bass[:k], energy[:k], starts[:k]
    return recognise_chords(chroma, starts, energy, rec["duration"], bass=bass if kw.get("bass", True) else None,
                            **kw.get("hmm", {}))


def score(work: Path, ways: dict) -> None:
    from riffline.evaluation.metrics import chord_scores

    recs = sorted(work.glob("*_*.json"))
    print(f"{len(recs)} recordings")
    halves = {"learn": [r for r in recs if r.stem[:2] in ("00", "02", "04")], "test": [r for r in recs if r.stem[:2] in ("01", "03", "05")]}
    print(f"{'':34s}" + "".join(f"{h + ' ' + truth:>24s}" for h in halves for truth in ("played", "given")))
    for name, (how, kw) in ways.items():
        cells = []
        for half, files in halves.items():
            for truth in ("played", "given"):
                got = {"chord_root": [], "chord_majmin": []}
                for path in files:
                    rec = json.loads(path.read_text(encoding="utf-8"))
                    if truth not in rec["ref"]:
                        continue
                    ref = rec["ref"][truth]
                    est_i, est_l = _segments_to_labels(name_chords(rec, work, path.stem, how, **kw))
                    s = chord_scores(np.array([r[:2] for r in ref]), [r[2] for r in ref], est_i, est_l)
                    for k in got:
                        if k in s:
                            got[k].append(s[k])
                cells.append("%5.1f root %5.1f mm" % (100 * np.mean(got["chord_root"]), 100 * np.mean(got["chord_majmin"])))
        print(f"{name:34s}" + "".join(f"{c:>24s}" for c in cells), flush=True)


# ---- the model, the sound and the notes together ------------------------------------------------

def _parts(rec: dict, work: Path, base: str) -> dict:
    """Per beat: the model's chords (how much of each beat each triad covers), the sound's chroma, the notes' chroma
    and lowest note, and loudness. Worked out once per recording for every weighting tried."""
    from riffline.engine.chords import _templates
    from riffline.engine.theory import CHORD_QUALITIES, parse_chord_label

    starts = _beat_starts(rec)
    sound, rms, at = _cqt(rec, work, base, starts)
    k = sound.shape[1]
    starts, bounds = at[:k], np.append(at[:k], rec["duration"])
    notes, bass, energy = _note_chroma(rec, starts)
    templates, labels = _templates()
    index = {(c.root, c.suffix): i for i, c in enumerate(labels)}
    model = np.zeros((len(labels), k))
    for s, e, lab in rec["model"]:
        c = parse_chord_label(lab)
        if c is None:
            continue
        steps = CHORD_QUALITIES[c.suffix]
        share = {"m": 1.0} if 3 in steps else ({"": 1.0} if 4 in steps else {"": 0.5, "m": 0.5})
        first = max(0, int(np.searchsorted(bounds, s, side="right")) - 1)
        for i in range(first, k):
            if bounds[i] >= e:
                break
            part = (min(e, bounds[i + 1]) - max(s, bounds[i])) / max(1e-6, bounds[i + 1] - bounds[i])
            for suffix, w in share.items():
                model[index[(c.root, suffix)], i] += w * max(0.0, part)
    unit = lambda m: m / (np.linalg.norm(m, axis=0, keepdims=True) + 1e-9)
    return {"starts": starts, "model": model, "sound": templates @ unit(sound), "notes": templates @ unit(notes),
            "bass": bass, "rms": rms[:k], "labels": labels}


def _fuse(p: dict, w_model: float, w_sound: float, w_notes: float, stay: float, sharpness: float, bass_w: float,
          duration: float):
    import librosa

    from riffline.engine.chords import ChordSegment

    labels = p["labels"]
    sim = w_model * p["model"] + w_sound * p["sound"] + w_notes * p["notes"]
    bass = p["bass"]
    has = bass >= 0
    roots = np.array([c.root for c in labels])[:, None]
    members = np.array([[pc in c.pitch_classes for pc in range(12)] for c in labels])
    root_match = (roots == bass[None, :]) & has[None, :]
    tone = members[:, np.clip(bass, 0, 11)] & has[None, :]
    sim = sim + bass_w * (root_match + 0.3 * (tone & ~root_match) - 0.5 * (has[None, :] & ~tone))
    quiet = p["rms"] < 0.08 * (np.percentile(p["rms"], 95) + 1e-9)
    top = (w_model + w_sound + w_notes) or 1.0
    sim = np.vstack([sim, np.where(quiet, top, 0.55 * top)[None, :]])
    prob = np.exp(sim * sharpness / top)
    prob /= prob.sum(axis=0, keepdims=True)
    path = librosa.sequence.viterbi(prob, librosa.sequence.transition_loop(sim.shape[0], stay))
    out, bounds = [], list(p["starts"]) + [duration]
    for i, state in enumerate(path):
        if state == len(labels):
            continue
        a, b = bounds[i], bounds[i + 1]
        if out and out[-1].chord == labels[state] and abs(out[-1].t + out[-1].d - a) < 1e-3:
            out[-1].d = b - out[-1].t
        else:
            out.append(ChordSegment(a, b - a, labels[state]))
    return out


_LOADED: dict = {}


def _load_half(work: Path, half: str) -> list:
    recs = sorted(work.glob("*_comp.json"))
    files = [r for r in recs if r.stem[:2] in (("00", "02", "04") if half == "learn" else ("01", "03", "05"))]
    out = []
    for path in files:
        rec = json.loads(path.read_text(encoding="utf-8"))
        out.append((rec, _parts(rec, work, path.stem)))
    return out


def _run(job) -> tuple:
    """(root, majmin) of one weighting on one half, the parts loaded once per process."""
    from riffline.evaluation.metrics import chord_scores

    work, half, args = job
    if (work, half) not in _LOADED:
        _LOADED[(work, half)] = _load_half(Path(work), half)
    got = []
    for rec, p in _LOADED[(work, half)]:
        ref = rec["ref"]["played"]
        est_i, est_l = _segments_to_labels(_fuse(p, *args, rec["duration"]))
        sc = chord_scores(np.array([r[:2] for r in ref]), [r[2] for r in ref], est_i, est_l)
        got.append((sc.get("chord_root", 0.0), sc.get("chord_majmin", 0.0)))
    return tuple(100 * np.mean(got, axis=0)) + (args,)


def search(work: Path, jobs: int = 4) -> None:
    """Weightings of the three, on the learn half; the best few then on the test half."""
    import itertools

    grid = list(itertools.product((0.5, 1.0, 2.0), (0.0, 0.5), (0.0, 0.5, 1.0), (0.6, 0.85), (20.0,), (0.0, 0.2)))
    with ProcessPoolExecutor(jobs) as pool:
        results = sorted(((mm, root, args) for root, mm, args in pool.map(_run, [(str(work), "learn", g) for g in grid])),
                         reverse=True)
        print("best on the learn half (model, sound, notes, stay, sharpness, bass):")
        best = results[:6] + [(0, 0, (1.0, 0.0, 0.0, 0.6, 20.0, 0.0))]
        tests = list(pool.map(_run, [(str(work), "test", args) for _, _, args in best]))
    for (mm, root, args), (t_root, t_mm, _) in zip(best, tests):
        print(f"  {args}: learn {root:.1f} root {mm:.1f} mm   test {t_root:.1f} root {t_mm:.1f} mm", flush=True)


WAYS = {
    "model (now)": ("model", {}),
    "templates, sound": ("cqt", {}),
    "templates, notes": ("notes", {}),
    "templates, both": ("both", {}),
}


def bars(root: Path, work: Path) -> None:
    """Beat This!'s beats and bar starts against the marked ones (F-measure, 70 ms either way), by style."""
    import collections
    import re

    import mir_eval

    jams = {p.stem: p for p in root.rglob("*.jams")}
    by = collections.defaultdict(list)
    for path in sorted(work.glob("*_*.json")):
        rec = json.loads(path.read_text(encoding="utf-8"))
        marks = next(a for a in json.loads(jams[path.stem].read_text(encoding="utf-8"))["annotations"]
                     if a["namespace"] == "beat_position")["data"]
        beats = np.array([m["time"] for m in marks])
        starts = np.array([m["time"] for m in marks if m["value"]["position"] == 1])
        got = (mir_eval.beat.f_measure(beats, np.array(rec["beats"])),
               mir_eval.beat.f_measure(starts, np.array(rec["downbeats"])) if rec["downbeats"] else 0.0)
        by["all"].append(got)
        by[re.match(r"\d+_([A-Za-z]+)\d", path.stem).group(1)].append(got)
    for name, rows in sorted(by.items()):
        print(f"{name:6s} beats {100 * np.mean([r[0] for r in rows]):5.1f}   bar starts {100 * np.mean([r[1] for r in rows]):5.1f}   ({len(rows)})")


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="what", required=True)
    a = sub.add_parser("prepare")
    a.add_argument("guitarset", type=Path)
    a.add_argument("work", type=Path)
    a.add_argument("--jobs", type=int, default=4)
    a.add_argument("--limit", type=int, default=0, help="only the first few, to try it out")
    a.add_argument("--kind", choices=["comp", "solo"], default="comp", help="accompaniments (chords) or solos (single lines)")
    b = sub.add_parser("score")
    b.add_argument("work", type=Path)
    c = sub.add_parser("search")
    c.add_argument("work", type=Path)
    d = sub.add_parser("bars")
    d.add_argument("guitarset", type=Path)
    d.add_argument("work", type=Path)
    args = p.parse_args()
    if args.what == "prepare":
        prepare(args.guitarset, args.work, args.jobs, args.limit, args.kind)
    elif args.what == "search":
        search(args.work)
    elif args.what == "bars":
        bars(args.guitarset, args.work)
    else:
        score(args.work, WAYS)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
