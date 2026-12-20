"""How well the game hears real playing, and where note_check_weights.gd comes from.

Everything goes through the game's own code (godot/tests/measure_ears.gd). The recordings are three open datasets, all
CC BY 4.0; they aren't in this repository. Unpack them side by side in one folder:

  guitarset/  annotation.zip and audio_mono-mic.zip from https://zenodo.org/records/3371780
  techs/      P3_music.zip from https://zenodo.org/records/14963133
  vocadito/   vocadito.zip from https://zenodo.org/records/5578807

  python scripts/measure_ears.py prepare DATASETS WORK        convert a selection (about 1 GB in WORK)
  python scripts/measure_ears.py measure WORK --godot GODOT   play them to the game and print the results
  python scripts/measure_ears.py home WORK heavy hum speaker  the same as they'd sound at home, in WORK/heavy and so on
                                                              (measure those like WORK itself)
  python scripts/measure_ears.py train WORK --godot GODOT     learn the weights again, from the "learn" half only: of
                                                              WORK, WORK/heavy, WORK/hum and WORK/speaker

At home: crunch and heavy (distorted), hum (mains hum and hiss), phone (a cheap microphone), quiet (a twentieth as
loud), speaker (a song from loudspeakers in the room, --under dB quieter than the player and without their part) and
nobody (only the loudspeakers, the part at a quarter: nothing should count). --song is the folder of an analysed song
with its stems; the demo song if it isn't given.

Half of the recordings are for learning and trying things, the others are only for the final results. There's no open
collection of bass guitar with its notes, so basses are guitars at half speed: an octave lower.
Needs soundfile, scipy and (for training) scikit-learn.
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import zlib
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
QUALITY = {"maj": "maj", "min": "min", "7": "7", "maj7": "maj7", "min7": "m7", "hdim7": "dim", "dim": "dim", "aug": "aug",
           "sus4": "sus4", "sus2": "sus2", "maj6": "6", "min6": "m6", "9": "9"}

HOMES = ("crunch", "heavy", "hum", "phone", "quiet", "speaker", "nobody")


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


# ---- at home --------------------------------------------------------------------------------------------------

def _filter(x: np.ndarray, rate: float, kind: str, hz: float, order: int = 1) -> np.ndarray:
    from scipy.signal import butter, sosfilt

    return sosfilt(butter(order, min(hz, rate * 0.45), kind, fs=rate, output="sos"), x)


def _loudness(x: np.ndarray) -> float:
    return float(np.sqrt(np.mean(x[abs(x) > 0.02 * abs(x).max()] ** 2)))


def _in_a_room(song: np.ndarray, rate: float, rng: np.random.Generator) -> np.ndarray:
    """What a microphone in the same room as small loudspeakers hears of a song, 30 ms late."""
    from scipy.signal import fftconvolve

    t = np.arange(int(0.35 * rate)) / rate
    first = int(rng.uniform(0.004, 0.012) * rate)
    echo = rng.normal(0, 0.02, len(t)) * np.exp(-t / 0.07) * (t > 0.01)
    echo[first] += 1
    for _ in range(12):
        echo[first + int(rng.uniform(0.002, 0.04) * rate)] += rng.uniform(-0.45, 0.45)
    echo = _filter(_filter(echo, rate, "high", 120), rate, "low", 9000)
    late = int(0.03 * rate)
    return np.r_[np.zeros(late), fftconvolve(song, echo)[: len(song) - late]]


def _song(folder: Path, rate: float, seconds: float, start: float, part: str, share: float) -> np.ndarray:
    """A song with one of its parts quieter, as loud as 1 on average; from the top again if it's too short."""
    import soundfile as sf
    from scipy.signal import resample_poly

    out, theirs = np.zeros(0), 44100
    for stem in sorted((folder / "stems").glob("*.ogg")):
        x, theirs = sf.read(stem, always_2d=True, dtype="float32")
        out = np.pad(out, (0, max(0, len(x) - len(out))))
        out[: len(x)] += x.mean(1) * (share if stem.stem == part else 1.0)
    out = np.roll(out, -int(start * theirs))
    out = resample_poly(out, int(rate), theirs) if rate != theirs else out
    n = int(seconds * rate)
    out = np.tile(out, n // len(out) + 1)[:n].astype(float)
    return out / _loudness(out)


def at_home(x: np.ndarray, rate: float, how: str, rng: np.random.Generator) -> np.ndarray:
    x = x / abs(x).max() * 0.5
    t = np.arange(len(x)) / rate
    if how in ("crunch", "heavy"):  # an amplifier and its cabinet
        x = np.tanh(_filter(x, rate, "high", 90) / _loudness(x) * (0.8 if how == "crunch" else 5.0) + 0.15)
        x = _filter(_filter(x, rate, "low", 4500, 2), rate, "high", 75, 2)
        return x / abs(x).max() * 0.5
    if how == "hum":
        hz = rng.choice([50, 60])
        buzz = sum(a * np.sin(2 * np.pi * k * hz * t + k) for k, a in ((1, 1.0), (3, 0.5), (5, 0.3)))
        return x + _loudness(x) * (0.06 * buzz + rng.normal(0, 0.03, len(x)))
    if how == "phone":
        x = _filter(_filter(x, rate, "high", 220, 2), rate, "low", 6500, 2)
        return np.tanh(x / _loudness(x) * 0.5) * 0.3 + rng.normal(0, 0.0015, len(x))
    return x * 0.05  # quiet


def home(work: Path, how: str, song: Path, under: float) -> None:
    out = work / how
    out.mkdir(exist_ok=True)
    if how == "nobody":
        return _nobody(out, song)
    for name in named(work, ""):
        if name.endswith("_micamp" if how in ("crunch", "heavy") else "_directinput"):
            continue
        about = json.loads((work / f"{name}.json").read_text())
        if how in ("crunch", "heavy") and about["part"] == "vocals":
            continue
        rng = np.random.default_rng(zlib.crc32(name.encode()))
        x, rate = np.fromfile(work / f"{name}.f32", np.float32).astype(float), about["rate"]
        if how == "speaker":
            played = _song(song, rate, len(x) / rate, rng.uniform(0, 60), about["part"], 0.0)[: len(x)]
            heard = _in_a_room(played, rate, rng)
            x = x[: len(played)] / _loudness(x) + heard / _loudness(heard) * 10 ** (-under / 20)
            x *= 0.5 / abs(x).max()
            (played * 0.2).astype(np.float32).tofile(out / f"{name}.song")
        else:
            x = at_home(x, rate, how, rng)
        x.astype(np.float32).tofile(out / f"{name}.f32")
        (out / f"{name}.json").write_text(json.dumps(about))


def _nobody(out: Path, song: Path) -> None:
    rate, seconds, start = 44100, 40.0, 10.0
    chart = json.loads((song / "chart.json").read_text(encoding="utf-8"))
    for part, name in (("guitar", "acoustic-song_comp"), ("bass", ""), ("vocals", "voice-song")):
        rng = np.random.default_rng(1)
        played = _song(song, rate, seconds, start, part, 0.25)
        heard = _in_a_room(played, rate, rng)
        track = chart["tracks"][part]
        here = [x for x in track["notes"] if start <= x["t"] < start + seconds - 1]
        chords = [c for c in track.get("chords") or [] if start <= c["t"] < start + seconds - 1]
        for half in ("learn", "test"):
            file = f"bass-{half}-song" if part == "bass" else f"{half}-{name}"
            (heard / _loudness(heard) * 0.05 + rng.normal(0, 0.0003, len(heard))).astype(np.float32).tofile(out / f"{file}.f32")
            (played * 0.2).astype(np.float32).tofile(out / f"{file}.song")
            notes = [[x["t"] - start, x["d"], x["midi"]] for x in here]
            (out / f"{file}.json").write_text(json.dumps({"part": part, "rate": rate, "seconds": seconds, "notes": notes, "beats": [], "other": notes,
                                                          "chords": [[c["t"] - start, c["d"], c["root"], c["quality"]] for c in chords]}))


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

    parts: dict[str, list[Path]] = {"": [], "bass ": []}
    for folder in (work, work / "heavy", work / "hum", work / "speaker"):
        if not folder.is_dir():
            raise SystemExit(f"{folder} is missing: make it with \"home\" first.")
        some = [named(folder, "learn-acoustic", "learn-electric"), [n for n in named(folder, "bass-learn") if folder != work or not n.endswith("directinput")]]
        if folder != work:
            some = [names[::2] for names in some]
        play(godot, folder, "signs", [n for names in some for n in names], at_once)
        for part, names in zip(parts.values(), some):
            part += [folder / f"{n}.signs" for n in names]
    lines = ["## How the signs of note_check.gd weigh up: small decision trees, made by scripts/measure_ears.py from recordings of",
             "## real guitars (GuitarSet and Guitar-TECHS, both CC BY 4.0; see credits.gd). Don't edit by hand.", "extends RefCounted", "", "const TREES := {"]
    for part, files in parts.items():
        rows = np.concatenate([np.fromfile(f, np.float32).reshape(-1, 15) for f in files])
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
    p.add_argument("what", choices=["prepare", "home", "measure", "train"])
    p.add_argument("folder", type=Path)
    p.add_argument("more", nargs="*", help="prepare: the folder to make; home: how it should sound")
    p.add_argument("--godot", default="godot")
    p.add_argument("--half", default="test", choices=["learn", "test"], help="measure: which half of the recordings")
    p.add_argument("--song", type=Path, default=ROOT / "godot/songs/demo", help="home: what the loudspeakers play")
    p.add_argument("--under", type=float, default=6.0, help="home: how many dB quieter than the player")
    p.add_argument("--at-once", type=int, default=4)
    args = p.parse_args()
    if args.what == "prepare":
        prepare(args.folder, Path(args.more[0]))
    elif args.what == "home":
        for how in args.more:
            if how not in HOMES:
                p.error(f"{how}? Choose from {', '.join(HOMES)}.")
        with ThreadPoolExecutor(args.at_once) as pool:
            list(pool.map(lambda how: home(args.folder, how, args.song, args.under), args.more))
    elif args.what == "train":
        train(args.folder.resolve(), args.godot, args.at_once)
    else:
        measure(args.folder.resolve(), args.godot, args.half, args.at_once)


if __name__ == "__main__":
    main()
