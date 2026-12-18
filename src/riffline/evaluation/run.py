"""riffline evaluate: run the engine on annotated recordings and score it.

    riffline evaluate guitarset /data/guitarset --limit 20
    riffline evaluate all /data --out report.json --compare previous.json

Each dataset loader (loaders.py) yields References; every reference is analysed
with the real pipeline (chart only, stems cached between runs) and scored with
metrics.py. The report averages every metric per dataset and per genre, and can
show the change against an earlier report.
"""

from __future__ import annotations

import json
import sys
import tempfile
import time
from collections import defaultdict
from pathlib import Path

from . import metrics
from .loaders import LOADERS, Reference


def score_chart(chart: dict, ref: Reference) -> dict:
    tempo = chart["tempo"]
    out: dict[str, float] = {}
    out.update(metrics.beat_scores(ref.beats, tempo["beats"], ref.downbeats, tempo.get("downbeats")))
    out.update(metrics.tempo_scores(ref.bpm, float(tempo["bpm"])))
    out.update(metrics.key_scores(ref.key, chart["key"]["name"]))
    if ref.chords is not None:
        est_i, est_l = metrics.chart_chords(chart)
        out.update(metrics.chord_scores(ref.chords[0], ref.chords[1], est_i, est_l))
    for instrument, (intervals, pitches) in ref.notes.items():
        est_i, est_p = metrics.chart_notes(chart, instrument)
        out.update(metrics.note_scores(intervals, pitches, est_i, est_p, instrument))
    if ref.drums:
        out.update(metrics.drum_scores(ref.drums, metrics.chart_drums(chart)))
    return out


def analyse(ref: Reference, cache_dir: str, separation: str = "auto", transcription: str = "auto",
            beats: str = "auto", chords: str = "auto", drums: str = "auto") -> dict:
    from ..engine.pipeline import Options, analyze

    with tempfile.TemporaryDirectory() as tmp:
        options = Options(write_audio=False, cache_dir=cache_dir, separation=separation,
                          transcription=transcription, beats=beats, chords=chords, drums=drums,
                          title=ref.name)
        return analyze(ref.audio, Path(tmp) / "song", options)


def summarise(rows: list[dict]) -> dict:
    """Mean of every metric per dataset, per genre and overall."""
    groups: dict[str, dict[str, list[float]]] = defaultdict(lambda: defaultdict(list))
    for row in rows:
        for key in ("all", f"dataset:{row['dataset']}", f"genre:{row['genre']}"):
            for metric, value in row["scores"].items():
                groups[key][metric].append(value)
    return {key: {m: {"mean": sum(v) / len(v), "n": len(v)} for m, v in metrics_.items()}
            for key, metrics_ in groups.items()}


def print_summary(summary: dict, previous: dict | None = None) -> None:
    """One table: a row per metric, a column for everything, each dataset and each genre.
    With an earlier report, each cell also shows the change."""
    columns = ["all"] + sorted(k for k in summary if k.startswith("dataset:")) + \
        sorted(k for k in summary if k.startswith("genre:"))
    if len([c for c in columns if c.startswith("dataset:")]) <= 1:
        columns = [c for c in columns if not c.startswith("dataset:")]
    if len([c for c in columns if c.startswith("genre:")]) <= 1:
        columns = [c for c in columns if not c.startswith("genre:")]
    width = 13 if previous else 8
    rows = sorted({m for c in columns for m in summary[c]})
    print("\n" + " " * 26 + "".join(f"{c.split(':')[-1][:width - 1]:>{width}}" for c in columns))
    for metric in rows:
        cells = []
        for c in columns:
            stat = summary[c].get(metric)
            if not stat:
                cells.append(" " * width)
                continue
            cell = f"{stat['mean'] * 100:.1f}"
            old = (previous or {}).get(c, {}).get(metric)
            if old:
                cell += f" {(stat['mean'] - old['mean']) * 100:+.1f}"
            cells.append(f"{cell:>{width}}")
        print(f"  {metric:24s}" + "".join(cells))
    counts = {c: max(v["n"] for v in summary[c].values()) for c in columns}
    print("  " + "recordings".ljust(24) + "".join(f"{counts[c]:>{width}}" for c in columns))


def spread(refs: list, per_genre: int) -> list:
    """Every k-th recording of each genre, so a small run still covers every player and style."""
    by_genre: dict[str, list] = defaultdict(list)
    for r in refs:
        by_genre[r.genre].append(r)
    out = []
    for items in by_genre.values():
        step = max(1, len(items) // per_genre)
        out += items[::step][:per_genre]
    return out


def main(argv: list[str]) -> int:
    import argparse

    p = argparse.ArgumentParser(prog="riffline evaluate", description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("dataset", help="one of: " + ", ".join(LOADERS) + ", or 'all' (root holds one folder each)")
    p.add_argument("root", help="the dataset's folder (or the folder of all datasets)")
    p.add_argument("--limit", type=int, default=0, help="at most this many recordings per dataset")
    p.add_argument("--per-genre", type=int, default=0,
                   help="an even spread of this many recordings per genre (repeatable between runs)")
    p.add_argument("--only", default="", help="only recordings whose name contains this")
    p.add_argument("--cache", default=str(Path(tempfile.gettempdir()) / "riffline-eval-cache"),
                   help="where separated stems are kept between runs")
    p.add_argument("--separation", choices=["auto", "demucs", "none"], default="auto")
    p.add_argument("--transcription", choices=["auto", "basic-pitch", "builtin"], default="auto")
    p.add_argument("--beats", choices=["auto", "neural", "builtin"], default="auto")
    p.add_argument("--chords", choices=["auto", "neural", "builtin"], default="auto")
    p.add_argument("--drums", choices=["auto", "neural", "builtin", "hybrid"], default="auto")
    p.add_argument("--out", help="write the full report (every recording) as JSON")
    p.add_argument("--compare", help="an earlier report to show the change against")
    args = p.parse_args(argv)

    names = list(LOADERS) if args.dataset == "all" else [args.dataset]
    rows = []
    started = time.time()
    for name in names:
        root = Path(args.root) / name if args.dataset == "all" else Path(args.root)
        if not root.exists():
            print(f"skipping {name}: {root} not found", file=sys.stderr)
            continue
        refs = [r for r in LOADERS[name](root) if args.only in r.name]
        if args.per_genre:
            refs = spread(refs, args.per_genre)
        if args.limit:
            refs = refs[: args.limit]
        for i, ref in enumerate(refs, 1):
            t0 = time.time()
            try:
                chart = analyse(ref, args.cache, args.separation, args.transcription, args.beats, args.chords,
                                args.drums)
                scores = score_chart(chart, ref)
            except Exception as e:  # one bad file shouldn't stop the run
                print(f"  [{name} {i}/{len(refs)}] {ref.name}: FAILED {type(e).__name__}: {e}", file=sys.stderr)
                continue
            rows.append({"dataset": name, "genre": ref.genre, "name": ref.name, "scores": scores})
            brief = "  ".join(f"{k}={v * 100:.0f}" for k, v in sorted(scores.items()) if not k.endswith("_game"))
            print(f"  [{name} {i}/{len(refs)}] {ref.name} ({time.time() - t0:.0f}s): {brief}", flush=True)
    if not rows:
        print("no recordings were scored (see the errors above)")
        return 1
    summary = summarise(rows)
    previous = None
    if args.compare and Path(args.compare).exists():
        previous = json.loads(Path(args.compare).read_text(encoding="utf-8")).get("summary")
    print_summary(summary, previous)
    print(f"\n{len(rows)} recordings in {time.time() - started:.0f}s")
    if args.out:
        Path(args.out).write_text(json.dumps({"summary": summary, "rows": rows}, indent=1), encoding="utf-8")
    return 0
