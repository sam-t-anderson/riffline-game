"""Ground truth from openly licensed datasets, in one shape (Reference).

Each loader takes the folder a dataset was unpacked into and yields References.
Only datasets whose audio and annotations are openly licensed are used (see
docs/EVALUATION.md); nothing here is shipped with the game.
"""

from __future__ import annotations

import json
import re
from dataclasses import dataclass, field
from pathlib import Path
from typing import Callable, Iterator

import numpy as np


@dataclass
class Reference:
    name: str
    dataset: str
    genre: str
    audio: str
    beats: np.ndarray | None = None
    downbeats: np.ndarray | None = None
    bpm: float | None = None
    key: str | None = None  # "Eb major"
    chords: tuple[np.ndarray, list[str]] | None = None  # intervals, mir_eval labels
    notes: dict[str, tuple[np.ndarray, np.ndarray]] = field(default_factory=dict)  # instrument -> intervals, MIDI
    drums: dict[str, np.ndarray] = field(default_factory=dict)  # piece -> onset times


def _find(root: Path, pattern: str) -> list[Path]:
    return sorted(root.rglob(pattern))


# ---- GuitarSet (CC BY 4.0): solo acoustic guitar, 5 styles ---------------------------------------

GUITARSET_GENRES = {"BN": "latin", "Funk": "funk", "Jazz": "jazz", "Rock": "rock", "SS": "folk"}


def guitarset(root: Path) -> Iterator[Reference]:
    """GuitarSet v1.1: JAMS annotations + audio_mono-mic. Notes per string, beats with bar
    positions, tempo, key, and the lead-sheet chords that were played."""
    audio = {p.name.replace("_mic.wav", ""): p for p in _find(root, "*_mic.wav")}
    for jams in _find(root, "*.jams"):
        base = jams.stem
        if base not in audio:
            continue
        d = json.loads(jams.read_text(encoding="utf-8"))
        style = re.match(r"\d+_([A-Za-z]+)\d", base)
        ref = Reference(base, "guitarset", GUITARSET_GENRES.get(style.group(1) if style else "", "other"),
                        str(audio[base]))
        notes, chords_seen = [], 0
        for a in d["annotations"]:
            ns, data = a["namespace"], a["data"]
            if ns == "note_midi":
                notes += [(n["time"], n["time"] + n["duration"], round(n["value"])) for n in data]
            elif ns == "beat_position":
                ref.beats = np.array([b["time"] for b in data])
                ref.downbeats = np.array([b["time"] for b in data if b["value"]["position"] == 1])
            elif ns == "tempo" and data:
                ref.bpm = float(data[0]["value"])
            elif ns == "key_mode" and data:
                tonic, mode = str(data[0]["value"]).split(":")
                ref.key = f"{tonic} {mode}"
            elif ns == "chord":
                chords_seen += 1
                if chords_seen == 1:  # the lead sheet the player was given
                    ref.chords = (np.array([[c["time"], c["time"] + c["duration"]] for c in data]),
                                  [c["value"] for c in data])
        if notes:
            arr = np.array(sorted(notes), dtype=float)
            ref.notes["guitar"] = (arr[:, :2], arr[:, 2])
        yield ref


# ---- the built-in demo song (synthesized, exact truth) -------------------------------------------

def _chord_label(name: str) -> str:
    """"Dm" -> "D:min", "Bb" -> "Bb:maj", "A7" -> "A:7"."""
    m = re.match(r"([A-G][b#]?)(.*)", name)
    root, rest = m.group(1), m.group(2)
    return f"{root}:" + {"": "maj", "m": "min", "7": "7", "m7": "min7", "maj7": "maj7", "5": "5"}.get(rest, rest)


def demo(root: Path) -> Iterator[Reference]:
    """Folders written by scripts/make_demo_song.py: mix.wav (or .ogg) + truth.json."""
    for truth_path in _find(root, "truth.json"):
        folder = truth_path.parent
        audio = next((folder / n for n in ("mix.wav", "mix.flac", "mix.ogg") if (folder / n).exists()), None)
        if audio is None:
            continue
        t = json.loads(truth_path.read_text(encoding="utf-8"))
        ref = Reference(folder.name, "demo", "rock", str(audio), bpm=t["bpm"], key=t["key"])
        ref.chords = (np.array([[c["t"], c["t"] + c["d"]] for c in t["chords"]]),
                      [_chord_label(c["name"]) for c in t["chords"]])
        if t.get("bass"):
            ref.notes["bass"] = (np.array([[n["t"], n["t"] + 0.2] for n in t["bass"]]),
                                 np.array([n["midi"] for n in t["bass"]], dtype=float))
        for hit in t.get("drums", []):
            ref.drums.setdefault(hit["piece"], []).append(hit["t"])
        ref.drums = {k: np.array(sorted(v)) for k, v in ref.drums.items()}
        yield ref


# ---- MIDI helpers -------------------------------------------------------------------------------

GM_DRUMS = {35: "kick", 36: "kick", 37: "snare", 38: "snare", 39: "snare", 40: "snare", 42: "hihat", 44: "hihat",
            46: "hihat-open", 41: "tom3", 43: "tom3", 45: "tom2", 47: "tom2", 48: "tom1", 50: "tom1",
            49: "crash", 52: "crash", 55: "crash", 57: "crash", 51: "ride", 53: "ride", 59: "ride"}


def _read_midi(path: Path):
    """pretty_midi, tolerating files with impossible key signatures (some generated MIDI)."""
    import mido.midifiles.meta as meta
    import pretty_midi

    if not getattr(meta, "_riffline_tolerant", False):
        base = meta._META_SPEC_BY_TYPE["key_signature"].__class__

        class TolerantKey(base):
            def decode(self, message, data):
                try:
                    super().decode(message, data)
                except Exception:
                    message.key = "C"

        meta.add_meta_spec(TolerantKey)
        meta._riffline_tolerant = True
    return pretty_midi.PrettyMIDI(str(path))


def _notes_array(notes) -> tuple[np.ndarray, np.ndarray]:
    arr = np.array(sorted((n.start, n.end, n.pitch) for n in notes), dtype=float).reshape(-1, 3)
    return arr[:, :2], arr[:, 2]


def _drum_hits(notes, mapping=GM_DRUMS) -> dict[str, np.ndarray]:
    hits: dict[str, list[float]] = {}
    for n in notes:
        piece = mapping.get(n.pitch)
        if piece:
            hits.setdefault(piece, []).append(n.start)
    return {k: np.array(sorted(v)) for k, v in hits.items()}


# ---- STAR Drums (preview): real songs with re-synthesized drums, 18 drum classes -------------------

STAR_CLASSES = {"BD": "kick", "SD": "snare", "CHH": "hihat", "PHH": "hihat", "OHH": "hihat-open",
                "HT": "tom1", "MT": "tom2", "LT": "tom3", "CRC": "crash", "SPC": "crash", "CHC": "crash",
                "RD": "ride", "RB": "ride"}


def stardrums(root: Path) -> Iterator[Reference]:
    """Mixes in */audio/mix/*.flac with */annotation/*.txt (time, class, velocity). The audio is
    CC BY-NC(-SA) for most items: local measurement only."""
    for ann in _find(root, "*.txt"):
        if ann.parent.name != "annotation":
            continue
        audio = ann.parent.parent / "audio" / "mix" / (ann.stem + ".flac")
        if not audio.exists():
            continue
        hits: dict[str, list[float]] = {}
        for line in ann.read_text(encoding="utf-8").splitlines():
            parts = line.split()
            if len(parts) >= 2 and parts[1] in STAR_CLASSES:
                hits.setdefault(STAR_CLASSES[parts[1]], []).append(float(parts[0]))
        genre = "rock" if "Rock" in ann.stem else "mixed"
        yield Reference(ann.stem, "stardrums", genre, str(audio), drums={k: np.array(sorted(v)) for k, v in hits.items()})


# ---- Tiny AAM: synthesized multitracks with every annotation --------------------------------------

AAM_PARTS = {"bass": ("ElectricBass", "OrganBass", "DoubleBassPizz", "SynthBass"),
             "keys": ("Piano", "BrightPiano", "ElectricPiano", "GrandPiano", "UprightPiano"),
             "guitar": ("AcousticGuitar", "ElectricGuitarClean", "ElectricGuitarCrunch", "ElectricGuitarLead")}


def _arff_rows(path: Path) -> list[list[str]]:
    import csv

    lines = [l for l in path.read_text(encoding="utf-8").splitlines() if l and not l.startswith("@")]
    return list(csv.reader(lines, quotechar="'"))


def _aam_label(name: str) -> str:
    m = re.match(r"([A-G][#b]?)(maj|min)?", name)
    return f"{m.group(1)}:{m.group(2) or 'maj'}" if m else "N"


def tinyaam(root: Path) -> Iterator[Reference]:
    for beatinfo in _find(root, "*_beatinfo.arff"):
        track = beatinfo.name.split("_")[0]
        audio = next(iter(_find(root, f"{track}_mix.*")), None)
        if audio is None:
            continue
        rows = _arff_rows(beatinfo)
        times = np.array([float(r[0]) for r in rows])
        ref = Reference(track, "tinyaam", "synthetic", str(audio), beats=times,
                        downbeats=np.array([float(r[0]) for r in rows if r[2].strip() == "1"]))
        segments = _arff_rows(beatinfo.with_name(f"{track}_segments.arff"))
        if segments:
            ref.bpm = float(segments[0][2])
            tonic = re.match(r"([A-G][#b]?)(maj|min)", segments[0][3])
            if tonic:
                ref.key = f"{tonic.group(1)} {'major' if tonic.group(2) == 'maj' else 'minor'}"
        end = float(segments[-1][0]) if segments else times[-1] + 1.0
        intervals, labels = [], []
        for i, r in enumerate(rows):
            stop = float(rows[i + 1][0]) if i + 1 < len(rows) else end
            label = _aam_label(r[3])
            if labels and labels[-1] == label:
                intervals[-1][1] = stop
            else:
                intervals.append([float(r[0]), stop])
                labels.append(label)
        ref.chords = (np.array(intervals), labels)
        parts: dict[str, list] = {}
        for midi in _find(root, f"{track}_*.mid"):
            part = midi.stem.split("_", 1)[1]
            notes = [n for inst in _read_midi(midi).instruments for n in inst.notes]
            if part == "Drums":
                ref.drums = _drum_hits(notes)
                continue
            for instrument, names in AAM_PARTS.items():
                if part in names:
                    parts.setdefault(instrument, []).extend(notes)
        ref.notes.update({instrument: _notes_array(notes) for instrument, notes in parts.items() if notes})  # (two guitars are one part)
        yield ref


# ---- Guitar-TECHS (music excerpts): electric guitar, per-string MIDI ------------------------------

def guitartechs(root: Path) -> Iterator[Reference]:
    for midi in _find(root, "midi_*.mid"):
        number = midi.stem.split("_")[1]
        audio = next(iter(_find(root, f"micamp_{number}.wav")), None)
        if audio is None:
            continue
        notes = [n for inst in _read_midi(midi).instruments for n in inst.notes]
        ref = Reference(f"excerpt_{number}", "guitartechs", "rock", str(audio))
        if notes:
            ref.notes["guitar"] = _notes_array(notes)
        yield ref


# ---- Beat datasets: BRID (Brazilian samba styles) and Candombe (Afro-Uruguayan) ---------------------

BRID_STYLES = {"SA": "samba", "PA": "partido alto", "SE": "samba-enredo", "MA": "marcha", "CA": "capoeira"}


def brid(root: Path) -> Iterator[Reference]:
    """Mixtures only ("[0001] M4-01-SA"): Annotations/beats/*.beats (time, beat in bar) + tempo/*.bpm."""
    audio = {p.stem: p for p in list(root.rglob("*.wav")) + list(root.rglob("*.flac"))}
    for beats_file in _find(root, "*.beats"):
        stem = beats_file.stem
        if stem not in audio or "] M" not in stem:
            continue
        rows = [l.split() for l in beats_file.read_text(encoding="utf-8").splitlines() if l.strip()]
        ref = Reference(stem, "brid", "latin", str(audio[stem]),
                        beats=np.array([float(r[0]) for r in rows]),
                        downbeats=np.array([float(r[0]) for r in rows if len(r) > 1 and r[1] == "1"]))
        bpm_file = beats_file.parent.parent / "tempo" / (stem + ".bpm")
        if bpm_file.exists():
            ref.bpm = float(bpm_file.read_text().split()[0])
        yield ref


def candombe(root: Path) -> Iterator[Reference]:
    """candombe_annotations/with_bar_number/*.csv (time, bar.beat) next to the audio."""
    audio = {p.stem: p for p in list(root.rglob("*.wav")) + list(root.rglob("*.flac")) + list(root.rglob("*.mp3"))}
    for csv_file in _find(root, "*.csv"):
        if csv_file.parent.name != "with_bar_number" or csv_file.stem not in audio:
            continue
        rows = [l.split(",") for l in csv_file.read_text(encoding="utf-8").splitlines() if l.strip()]
        beats = np.array([float(r[0]) for r in rows])
        ref = Reference(csv_file.stem, "candombe", "latin", str(audio[csv_file.stem]), beats=beats,
                        downbeats=np.array([float(r[0]) for r in rows if r[1].strip().endswith(".1")]))
        if len(beats) > 8:
            ref.bpm = 60.0 / float(np.median(np.diff(beats)))
        yield ref


# ---- BabySlakh: 20 songs rendered from MIDI, every part known --------------------------------------

SLAKH_PARTS = {"Bass": "bass", "Piano": "keys", "Guitar": "guitar"}


def babyslakh(root: Path) -> Iterator[Reference]:
    """Track*/mix.wav, metadata.yaml (stem -> inst_class, is_drum), MIDI/Sxx.mid, all_src.mid."""
    import yaml

    for meta_file in _find(root, "metadata.yaml"):
        folder = meta_file.parent
        mix = folder / "mix.wav"
        if not mix.exists():
            continue
        meta = yaml.safe_load(meta_file.read_text(encoding="utf-8"))
        ref = Reference(folder.name, "babyslakh", "pop", str(mix))
        full = folder / "all_src.mid"
        if full.exists():
            pm = _read_midi(full)
            ref.beats, ref.downbeats = pm.get_beats(), pm.get_downbeats()
            changes = pm.get_tempo_changes()[1]
            if len(changes):
                ref.bpm = float(changes[0])
        parts: dict[str, list] = {}
        for stem, info in (meta.get("stems") or {}).items():
            midi = folder / "MIDI" / f"{stem}.mid"
            # (BabySlakh's "audio_rendered" flags are all false; the stem file tells the truth.)
            if not midi.exists() or not (folder / "stems" / f"{stem}.wav").exists():
                continue
            notes = [n for inst in _read_midi(midi).instruments for n in inst.notes]
            if info.get("is_drum"):
                for piece, times in _drum_hits(notes).items():
                    ref.drums[piece] = np.sort(np.concatenate([ref.drums.get(piece, np.zeros(0)), times]))
            elif info.get("inst_class") in SLAKH_PARTS:
                parts.setdefault(SLAKH_PARTS[info["inst_class"]], []).extend(notes)
        for instrument, notes in parts.items():
            if notes:
                ref.notes[instrument] = _notes_array(notes)
        yield ref


# ---- Schubert Winterreise: classical (voice and piano), chords, key, bars ---------------------------

def _semicolon_rows(path: Path) -> list[list[str]]:
    lines = path.read_text(encoding="utf-8").splitlines()
    return [[c.strip().strip('"') for c in l.split(";")] for l in lines[1:] if l.strip()]


SEMITONE_DEGREE = ["1", "b2", "2", "b3", "3", "4", "b5", "5", "b6", "6", "b7", "7"]


def _degree_bass(label: str) -> str:
    """"B:dim7/C" (bass as a note name) -> "B:dim7/b2" (as an interval, which mir_eval expects)."""
    from ..engine.theory import name_to_pc

    head, _, bass = label.partition("/")
    if not bass or not re.fullmatch(r"[A-G][#b]*", bass):
        return label
    root = head.split(":")[0]
    try:
        return f"{head}/{SEMITONE_DEGREE[(name_to_pc(bass) - name_to_pc(root)) % 12]}"
    except (KeyError, ValueError):
        return head


def winterreise(root: Path) -> Iterator[Reference]:
    """01_RawData/audio_wav/Schubert_D911-01_HU33.wav with 02_Annotations ann_audio_chord, _measure
    and ann_audio_globalkey.csv."""
    ann = next(iter(_find(root, "02_Annotations")), None)
    if ann is None:
        return
    keys = {(r[0], r[1]): r[2] for r in _semicolon_rows(ann / "ann_audio_globalkey.csv")}
    for wav in _find(root, "Schubert_D911-*.wav"):
        if wav.parent.name != "audio_wav":  # 03_ExtraMaterial holds other (shortened) versions
            continue
        work, perf = wav.stem.rsplit("_", 1)
        chord_csv = ann / "ann_audio_chord" / f"{wav.stem}.csv"
        if not chord_csv.exists():
            continue
        ref = Reference(wav.stem, "winterreise", "classical", str(wav))
        rows = _semicolon_rows(chord_csv)
        ref.chords = (np.array([[float(r[0]), float(r[1])] for r in rows]), [_degree_bass(r[2]) for r in rows])
        measures = ann / "ann_audio_measure" / f"{wav.stem}.csv"
        if measures.exists():
            ref.downbeats = np.array([float(r[0]) for r in _semicolon_rows(measures)])
        key = keys.get((work, perf))
        if key:
            tonic, mode = key.split(":")
            ref.key = f"{tonic} {'minor' if mode.startswith('min') else 'major'}"
        yield ref


LOADERS: dict[str, Callable[[Path], Iterator[Reference]]] = {
    "demo": demo,
    "guitarset": guitarset,
    "stardrums": stardrums,
    "tinyaam": tinyaam,
    "guitartechs": guitartechs,
    "babyslakh": babyslakh,
    "brid": brid,
    "candombe": candombe,
    "winterreise": winterreise,
}
