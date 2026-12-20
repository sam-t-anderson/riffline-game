"""How well the game hears real playing, and where note_check_weights.gd comes from.

Everything goes through the game's own code (godot/tests/measure_ears.gd). The recordings are three open datasets, all
CC BY 4.0; they aren't in this repository. Unpack them side by side in one folder:

  guitarset/  annotation.zip and audio_mono-mic.zip from https://zenodo.org/records/3371780
  techs/      P3_music.zip from https://zenodo.org/records/14963133
  vocadito/   vocadito.zip from https://zenodo.org/records/5578807

  python scripts/measure_ears.py prepare DATASETS WORK        convert a selection (about 1 GB in WORK)
  python scripts/measure_ears.py measure WORK --godot GODOT   play them to the game and print the results
  python scripts/measure_ears.py train WORK --godot GODOT     learn the weights again, from the "learn" half only

Half of the recordings are for learning and trying things, the others are only for the final results. There's no open
collection of bass guitar with its notes, so basses are guitars at half speed: an octave lower.
Needs soundfile and (for training) scikit-learn.
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
QUALITY = {"maj": "maj", "min": "min", "7": "7", "maj7": "maj7", "min7": "m7", "hdim7": "dim", "dim": "dim", "aug": "aug",
           "sus4": "sus4", "sus2": "sus2", "maj6": "6", "min6": "m6", "9": "9"}


# ---- the recordings ------------------------------------------------------------------------------------------

def put(work: Path, name: str, audio: Path, part: str, notes: list, chords=(), beats=(), **more) -> None:
    import soundfile as sf

    x, rate = sf.read(audio, always_2d=True, dtype="float32")
    x = x.mean(1)
    x.tofile(work / f"{name}.f32")
    about = {"part": part, "rate": rate, "seconds": len(x) / rate, "notes": notes, "chords": list(chords), "beats": list(beats), **more}
    (work / f"{name}.json").write_text(json.dumps(about))
    if part == "guitar" and not name.endswith("_comp"):  # at half speed it's a bass
        x.tofile(work / f"bass-{name}.f32")
        about.update(part="bass", rate=rate / 2, seconds=about["seconds"] * 2, chords=[], beats=[b * 2 for b in beats],
                     notes=[[t * 2, d * 2, midi - 12] for t, d, midi, *_ in notes])
        (work / f"bass-{name}.json").write_text(json.dumps(about))


def prepare(datasets: Path, work: Path) -> None:
    work.mkdir(parents=True, exist_ok=True)
    audio = {p.name.replace("_mic.wav", ""): p for p in (datasets / "guitarset").rglob("*_mic.wav")}
    for style in ("BN", "Funk", "Jazz", "Rock", "SS"):
        for kind in ("comp", "solo"):
            found = sorted(n for n in audio if re.match(rf"\d+_{style}\d", n) and n.endswith(kind))
            for k, i in enumerate(sorted(np.random.default_rng(len(found)).choice(len(found), 6, replace=False))):
                _guitarset(datasets, work, found[i], audio[found[i]], "learn" if k % 2 == 0 else "test")
    for f in sorted((datasets / "techs").rglob("midi_*.mid")):
        number = f.stem.split("_")[1]
        for how in ("directinput", "micamp"):
            put(work, f"{'learn' if int(number) <= 6 else 'test'}-electric-{number}_{how}", next(f.parents[1].rglob(f"{how}_{number}.wav")), "guitar", _midi(f))
    for i in range(1, 41):
        sheets = [[[float(t), float(d), float(69 + 12 * np.log2(float(hz) / 440))] for t, hz, d in
                   (line.split(",") for line in (datasets / f"vocadito/Annotations/Notes/vocadito_{i}_notes{who}.csv").read_text().splitlines() if line.strip())]
                  for who in ("A1", "A2")]
        put(work, f"{'learn' if i <= 20 else 'test'}-voice-{i:02d}", datasets / f"vocadito/Audio/vocadito_{i}.wav", "vocals", sheets[0], other=sheets[1])


def _guitarset(datasets: Path, work: Path, base: str, audio: Path, half: str) -> None:
    notes, chords, beats = [], None, []
    for a in json.loads(next((datasets / "guitarset").rglob(f"{base}.jams")).read_text(encoding="utf-8"))["annotations"]:
        if a["namespace"] == "note_midi":
            notes += [[n["time"], n["duration"], n["value"]] for n in a["data"]]
        elif a["namespace"] == "beat_position":
            beats = [b["time"] for b in a["data"]]
        elif a["namespace"] == "chord" and chords is None:  # the sheet the player had
            chords = [[c["time"], c["duration"], c["value"].split(":")[0], QUALITY.get(c["value"].split(":")[-1].split("/")[0], "maj")]
                      for c in a["data"] if c["value"] != "N"]
    put(work, f"{half}-acoustic-{base.replace('#', 's')}", audio, "guitar", sorted(notes), chords or [], beats)


def _midi(path: Path) -> list:
    sys.path.insert(0, str(ROOT / "src"))
    from riffline.engine.score import read_midi

    score = read_midi(path.read_bytes())
    tempos = sorted(score.tempos) or [(0.0, 120.0)]

    def seconds(q: float) -> float:
        out, at, bpm = 0.0, 0.0, tempos[0][1]
        for start, faster in tempos:
            if start >= q:
                break
            out, at, bpm = out + (start - at) * 60 / bpm, start, faster
        return out + (q - at) * 60 / bpm

    return sorted([round(seconds(n.q), 4), round(seconds(n.q + n.d) - seconds(n.q), 4), n.midi] for p in score.parts for n in p.notes)


# ---- through the game -----------------------------------------------------------------------------------------

def play(godot: str, work: Path, mode: str, names: list[str], at_once: int) -> None:
    def some(part: list[str]) -> None:
        said = subprocess.run([godot, "--headless", "--path", str(ROOT / "godot"), "--script", "res://tests/measure_ears.gd", "--", mode, str(work), *part],
                              capture_output=True, text=True, encoding="utf-8", errors="replace")
        if said.stdout.count("done ") != len(part):
            raise SystemExit(said.stdout[-2000:] + said.stderr[-2000:])

    with ThreadPoolExecutor(at_once) as pool:
        list(pool.map(some, [names[i::at_once] for i in range(at_once) if names[i::at_once]]))


def named(work: Path, *starts: str) -> list[str]:
    return sorted(p.stem for p in work.glob("*.json") if p.stem.startswith(starts))


def match(a: list[float], b: list[float], within: float) -> list[tuple[int, int]]:
    """One to one, the nearest first."""
    out, used_a, used_b = [], set(), set()
    for _, i, j in sorted((abs(x - y), i, j) for i, x in enumerate(a) for j, y in enumerate(b) if abs(x - y) <= within):
        if i not in used_a and j not in used_b:
            used_a.add(i)
            used_b.add(j)
            out.append((i, j))
    return out


def strokes(notes: list) -> list[list]:
    out: list[list] = []
    for n in sorted(notes):
        if out and n[0] - out[-1][0][0] < 0.06:
            out[-1].append(n)
        else:
            out.append([n])
    return out


def measure(work: Path, godot: str, half: str, at_once: int) -> None:
    groups = {"Acoustic guitar, solos": (f"{half}-acoustic", "_solo"), "Acoustic guitar, backing": (f"{half}-acoustic", "_comp"),
              "Electric guitar": (f"{half}-electric", ""), "Bass (guitars at half speed)": (f"bass-{half}", ""), "Singing": (f"{half}-voice", "")}
    names = {g: [n for n in named(work, start) if n.endswith(end)] for g, (start, end) in groups.items()}
    everything = [n for group in names.values() for n in group]
    play(godot, work, "judge", everything, at_once)
    play(godot, work, "write", everything, at_once)
    for group, some in names.items():
        c: Counter = Counter()
        for name in some:
            about, judged, wrote = (json.loads((work / f"{name}{end}").read_text()) for end in (".json", ".judge", ".write"))
            (_score_voice if about["part"] == "vocals" else _score_strings)(c, about, judged, wrote)
        print(f"\n{group} ({len(some)} recordings)")
        for what in dict.fromkeys(k[0] for k in c):
            print(f"  {what:58s} {100 * c[what, 'yes'] / max(1, c[what, 'all']):4.0f}%  of {c[what, 'all']}")


def _score_strings(c: Counter, about: dict, judged: dict, wrote: dict) -> None:
    for chart in ("right", "wrong"):
        for t, _d, pitches, hit, _when in judged[chart]:
            if chart == "wrong":  # only where nobody really played that
                near = {round(n[2]) for n in about["notes"] if abs(n[0] - t) < 0.3}
                missing = {p % 12 for p in pitches} - {p % 12 for p in near}
                if (pitches[0] in near) if len(pitches) == 1 else len(missing) < max(1, 0.34 * len({p % 12 for p in pitches})):
                    continue
            what = f"{'chords' if len(pitches) > 1 else 'single notes'} counted{'' if chart == 'right' else ', a semitone off'}"
            c[what, "all"] += 1
            c[what, "yes"] += hit
    played = strokes(about["notes"])
    found = match([s[0][0] for s in played], [n[0] for n in wrote["notes"]], 0.07)
    c["played in: strokes found", "all"] += len(played)
    c["played in: strokes found", "yes"] += len(found)
    for i, j in found:
        if len(played[i]) == 1:
            c["played in as single notes: the right one", "all"] += 1
            c["played in as single notes: the right one", "yes"] += wrote["notes"][j][2] == round(played[i][0][2])
    for i, j in match([s[0][0] for s in played], [n[0] for n in wrote.get("strums", [])], 0.07):
        at = wrote["strums"][j][0] + 0.05
        sheet = [x[2] for x in about["chords"] if x[0] <= at < x[0] + x[1]]
        if len(played[i]) >= 3 and sheet:
            c["played in as strums: the root on the sheet", "all"] += 1
            c["played in as strums: the root on the sheet", "yes"] += wrote["strums"][j][2] == sheet[0]


def _score_voice(c: Counter, about: dict, judged: dict, wrote: dict) -> None:
    for level, word in (("1", "Easy"), ("4", "Expert")):
        for chart, tail in (("right", ""), ("wrong", ", three semitones off")):
            c[f"notes counted on {word}{tail}", "all"] += len(judged[chart + level])
            c[f"notes counted on {word}{tail}", "yes"] += sum(t[3] for t in judged[chart + level])
    for what, a, b in (("sung in: the note one person wrote down", about["notes"], wrote["notes"]), ("sung in: the note another wrote down", about["other"], wrote["notes"]),
                       ("the two people with each other", about["notes"], about["other"])):
        c[what, "all"] += len(a)
        c[what, "yes"] += sum(abs(a[i][2] - b[j][2]) <= 0.75 for i, j in match([n[0] for n in a], [n[0] for n in b], 0.1))


# ---- learning -------------------------------------------------------------------------------------------------

def train(work: Path, godot: str, at_once: int) -> None:
    from sklearn.ensemble import HistGradientBoostingClassifier

    parts = {"": [n for n in named(work, "learn-acoustic", "learn-electric")], "bass ": [n for n in named(work, "bass-learn") if not n.endswith("directinput")]}
    play(godot, work, "signs", [n for names in parts.values() for n in names], at_once)
    lines = ["## How the signs of note_check.gd weigh up: small decision trees, made by scripts/measure_ears.py from recordings of",
             "## real guitars (GuitarSet and Guitar-TECHS, both CC BY 4.0; see credits.gd). Don't edit by hand.", "extends RefCounted", "", "const TREES := {"]
    for part, names in parts.items():
        rows = np.concatenate([np.fromfile(work / f"{n}.signs", np.float32).reshape(-1, 15) for n in names])
        for seconds, when in ((0.06, "early "), (0.128, "")) if part == "" else ((0.128, ""),):  # (a bass gets no early look)
            for kind in ("note", "chord") if part == "" else ("note",):
                r = rows[(abs(rows[:, 5] - seconds) < 1e-3) & ((rows[:, 2] == 1) == (kind == "note"))]
                good = (r[:, 1] == 0) & (abs(r[:, 3] + 0.01) < 0.05)
                use = good | (r[:, 1] != 0)  # (the right note at an attack that isn't its own teaches nothing)
                model = HistGradientBoostingClassifier(max_iter=40, max_leaf_nodes=8, learning_rate=0.2, min_samples_leaf=60,
                                                       class_weight="balanced", random_state=0).fit(r[use, 6:].astype(float), good[use])
                lines.append(f'\t"{when}{part}{kind}": [')
                for k, (tree,) in enumerate(model._predictors):
                    start = float(model._baseline_prediction[0, 0]) if k == 0 else 0.0
                    # Limits a hair higher: many signs sit exactly on one.
                    nodes = [[round(float(n["value"]) + start, 5)] if n["is_leaf"] else
                             [int(n["feature_idx"]), round(float(n["num_threshold"]) + 2e-6, 6), int(n["left"]), int(n["right"])] for n in tree.nodes]
                    lines.append(f"\t\t{nodes},")
                lines.append("\t],")
                print(f"{when}{part}{kind}: learned from {use.sum()} examples")
    (ROOT / "godot/scripts/note_check_weights.gd").write_text("\n".join([*lines, "}", ""]), encoding="utf-8", newline="\n")


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("what", choices=["prepare", "measure", "train"])
    p.add_argument("folders", nargs="+", type=Path)
    p.add_argument("--godot", default="godot")
    p.add_argument("--half", default="test", choices=["learn", "test"], help="measure: which half of the recordings")
    p.add_argument("--at-once", type=int, default=4)
    args = p.parse_args()
    if args.what == "prepare":
        prepare(args.folders[0], args.folders[1])
    elif args.what == "train":
        train(args.folders[0].resolve(), args.godot, args.at_once)
    else:
        measure(args.folders[0].resolve(), args.godot, args.half, args.at_once)


if __name__ == "__main__":
    main()
