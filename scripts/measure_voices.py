"""Measure the analyser's voices on real singers whose notes are known (docs/EVALUATION.md).

    python scripts/measure_voices.py cantoria <Cantoria folder> [--out voices.json]

The Cantoría Dataset (zenodo.org/records/5878677, CC BY-NC 4.0: for measuring only, never shipped) has a vocal
quartet with each singer recorded on their own and a pitch line for each (CREPE). Each singer alone, every pair and
the trios and quartet are mixed at the same loudness and given to the analyser's voice finder (engine/voices.py,
which follows a tune and at most one more voice). Compared every 10 ms, with the reference rounded to the nearest
note after the recording's own tuning (as the game shows notes):

    found      of the voices singing, the share whose note is among the notes found (recall)
    right      of the notes found while anybody sings, the share that is being sung (notes found in silence don't count
               here, so it isn't quite the precision)
    both       where two sing, the share of the time both are found (pairs only)

    python scripts/measure_voices.py rap <JamendoLyrics folder> <analysed folder> [--out rap.json]

Rap by real people: hip-hop songs from JamendoLyrics MultiLang (huggingface.co/datasets/jamendolyrics, each song under
its own Creative Commons licence: for measuring only), every word's start and end known. <analysed folder> holds one
song folder per song (`riffline analyze <mp3> -o <analysed>/<name>`, then `riffline lyrics <that> <its .txt>`):

    as rap     of the words, the share with a spoken syllable of the analyser's starting within 0.15 s
    as sung    ... with a sung note there instead
    lyrics     of the words, matched in order, the share placed within 0.3 s (and 1 s) of where they're sung
"""
from __future__ import annotations

import argparse
import itertools
import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))

STEP = 0.01  # seconds between compared moments
SURE = 0.5  # CREPE's confidence for a voice to count as singing


def reference(csv: Path, times: np.ndarray) -> np.ndarray:
    """MIDI pitch (float) at each time, NaN where the singer is silent."""
    rows = np.loadtxt(csv, delimiter=",", ndmin=2)
    t, f0, conf = rows[:, 0], rows[:, 1], rows[:, 2]
    midi = np.where((f0 > 0) & (conf >= SURE), 69 + 12 * np.log2(np.maximum(f0, 1e-6) / 440.0), np.nan)
    at = np.clip(np.searchsorted(t, times), 0, len(t) - 1)
    return midi[at]


def sung_at(notes, times: np.ndarray) -> list[set[int]]:
    out = [set() for _ in times]
    for n in notes:
        a, b = np.searchsorted(times, [n.t, n.t + n.d])
        for i in range(a, b):
            out[i].add(int(n.midi))
    return out


def score(refs: list[np.ndarray], found: list[set[int]], offset: float) -> dict:
    singing = found_right = found_total = matched = 0
    both_time = both_hit = 0
    for i in range(len(found)):
        now = {int(round(r[i] - offset)) for r in refs if not np.isnan(r[i])}
        if not now:
            continue
        singing += len(now)
        hit = now & found[i]
        matched += len(hit)
        found_total += len(found[i])
        found_right += len(found[i] & now)
        if len(refs) == 2 and len(now) == 2:
            both_time += 1
            both_hit += len(hit) == 2
    return {"found": matched / max(1, singing), "right": found_right / max(1, found_total),
            "both": both_hit / both_time if both_time else None, "seconds": singing * STEP / max(1, len(refs))}


def cantoria(folder: Path, out: Path | None, seconds: float = 0.0) -> None:
    import librosa
    from riffline.engine.analysis import reference_pitch
    from riffline.engine.voices import SR, listen

    audio = folder / "Audio"
    songs = sorted({p.stem.rsplit("_", 1)[0] for p in audio.glob("Cantoria_*_S.wav")})
    results: dict[str, list] = {}
    for song in songs:
        voices = {v: librosa.load(audio / f"{song}_{v}.wav", sr=SR, mono=True)[0] for v in "SATB"}
        n = min(len(y) for y in voices.values())
        if seconds:
            n = min(n, int(seconds * SR))
        for v in voices:
            y = voices[v][:n]
            voices[v] = y / (np.sqrt(np.mean(y ** 2)) + 1e-9) * 0.05  # all as loud
        times = np.arange(0, n / SR, STEP)
        refs = {v: reference(folder / "F0_crepe" / f"{song}_{v}.csv", times) for v in "SATB"}
        for size in (1, 2, 3, 4):
            for group in itertools.combinations("SATB", size):
                mix = sum(voices[v] for v in group)
                offset = float(reference_pitch(mix, SR)["offsetCents"]) / 100.0
                lead, harmony, _ = listen(mix, SR, offset * 100.0)
                s = score([refs[v] for v in group], sung_at(lead + harmony, times), offset)
                results.setdefault(str(size), []).append({"song": song, "voices": "".join(group), **s})
                print(f"{song} {''.join(group):4s} found {s['found']*100:5.1f}  right {s['right']*100:5.1f}"
                      + (f"  both {s['both']*100:5.1f}" if s["both"] is not None else ""), flush=True)
    print("\nvoices  mixes  found  right  both")
    for size, rows in results.items():
        both = [r["both"] for r in rows if r["both"] is not None]
        print(f"  {size}     {len(rows):4d}  {np.mean([r['found'] for r in rows])*100:5.1f}  "
              f"{np.mean([r['right'] for r in rows])*100:5.1f}  " + (f"{np.mean(both)*100:5.1f}" if both else "  -"))
    if out:
        out.write_text(json.dumps(results, indent=1), encoding="utf-8")


def rap(jamendo: Path, analysed: Path, out: Path | None) -> None:
    import difflib
    import re

    rows = []
    for words_csv in sorted((jamendo / "annotations" / "words").glob("*.csv")):
        name = words_csv.stem
        chart_path = analysed / name / "chart.json"
        if not chart_path.exists():
            print("not analysed:", name)
            continue
        chart = json.loads(chart_path.read_text(encoding="utf-8"))
        starts = np.loadtxt(words_csv, delimiter=",", skiprows=1, usecols=0, ndmin=1)
        vocals = chart["tracks"].get("vocals", {})
        spoken = np.array(sorted(float(n["t"]) for n in vocals.get("spoken", [])))
        sung = np.array(sorted(float(n["t"]) for n in vocals.get("notes", [])))

        def near(times: np.ndarray, t: float) -> bool:
            if not len(times):
                return False
            i = np.searchsorted(times, t)
            return any(abs(times[j] - t) <= 0.15 for j in (i - 1, i) if 0 <= j < len(times))

        as_rap = sum(near(spoken, t) for t in starts)
        as_sung = sum(not near(spoken, t) and near(sung, t) for t in starts)
        said = [w.strip() for w in (jamendo / "lyrics" / f"{name}.words.txt").read_text(encoding="utf-8").splitlines() if w.strip()]
        placed = chart.get("tracks", {}).get("vocals", {}).get("lyrics", [])
        norm = lambda w: re.sub(r"[^\w]", "", w.lower())
        pairs = difflib.SequenceMatcher(None, [norm(w) for w in said], [norm(str(w["text"])) for w in placed], autojunk=False)
        errors = []
        for a, b, size in pairs.get_matching_blocks():
            for k in range(size):
                if a + k < len(starts):
                    errors.append(abs(float(placed[b + k]["t"]) - float(starts[a + k])))
        errors = np.array(errors)
        row = {"song": name, "words": len(starts), "as_rap": as_rap / len(starts), "as_sung": as_sung / len(starts),
               "lyrics_matched": len(errors) / max(1, len(said)),
               "within_0.3": float(np.mean(errors <= 0.3)) if len(errors) else 0.0,
               "within_1": float(np.mean(errors <= 1.0)) if len(errors) else 0.0}
        rows.append(row)
        print(f"{name[:40]:40s} words {len(starts):4d}  as rap {row['as_rap']*100:5.1f}  as sung {row['as_sung']*100:5.1f}  "
              f"lyrics: matched {row['lyrics_matched']*100:5.1f}, within 0.3 s {row['within_0.3']*100:5.1f}, 1 s {row['within_1']*100:5.1f}", flush=True)
    if rows:
        w = np.array([r["words"] for r in rows], dtype=float)
        mean = lambda k: float(np.sum([r[k] * r["words"] for r in rows]) / w.sum()) * 100
        print(f"\nall {int(w.sum())} words: as rap {mean('as_rap'):.1f}, as sung {mean('as_sung'):.1f}, lyrics within 0.3 s "
              f"{mean('within_0.3'):.1f}, within 1 s {mean('within_1'):.1f}")
    if out:
        out.write_text(json.dumps(rows, indent=1), encoding="utf-8")


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = p.add_subparsers(dest="what", required=True)
    c = sub.add_parser("cantoria")
    c.add_argument("folder")
    c.add_argument("--out")
    c.add_argument("--seconds", type=float, default=0.0, help="only the first so many seconds of each song")
    r = sub.add_parser("rap")
    r.add_argument("jamendo")
    r.add_argument("analysed")
    r.add_argument("--out")
    args = p.parse_args()
    if args.what == "rap":
        rap(Path(args.jamendo), Path(args.analysed), Path(args.out) if args.out else None)
        return 0
    cantoria(Path(args.folder), Path(args.out) if args.out else None, args.seconds)
    return 0


if __name__ == "__main__":
    sys.exit(main())
