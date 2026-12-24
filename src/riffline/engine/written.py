"""Exact notes for a song from a MIDI file, a Guitar Pro tab or a score.

score.py reads the file, align.py finds it in the song's recording, and here its parts become the
chart's tracks: in the recording's time and key, with the score's strings, frets, techniques and
words when it has them. The rest of the chart stays. The score's bars replace the ones that were
heard, and its chord symbols the chords, if it has any.

The chart as it was is kept in chart.original.json, as the chart editor does.

A file with no recording becomes a song too (make_song): at its own tempo, played by band.py.
"""

from __future__ import annotations

import json
import re
import shutil
from pathlib import Path

import numpy as np

from . import padkit
from .align import MATCHES, SR, Found, Piece, Recording, find
from .analysis import difficulty_levels, meter_from_downbeats
from .chords import ChordSegment, voice_keys
from .files import write_json
from .instruments import KEYS_RANGE, TUNINGS, Tuning
from .notes import Note
from .score import GM_DRUMS, Part, Score, ScoreNote, read, suggest
from .theory import ChordName, name_to_pc, pc_name
from .voices import LISTENER

INSTRUMENTS = ("guitar", "bass", "keys", "drums", "vocals")
SOURCE = {"midi": "MIDI file", "score": "sheet music", "tab": "Guitar Pro tab"}
HIGHEST = {"guitar": 88, "bass": 69}  # MIDI: what live_audio.gd hears
CYMBALS = {"hihat", "hihat-open", "hihat-pedal", "ride"}


class NoMatch(ValueError):
    """The score isn't of this song."""


def describe(path: str | Path) -> dict:
    """What's in a file, for choosing parts: {"title", "kind", "parts": [{"name", "notes", ...}], "suggest"}."""
    score = read(path)
    parts = []
    for part in score.parts:
        pitches = [n.midi for n in part.notes]
        parts.append({"name": part.name, "notes": len(part.notes), "drums": part.drums, "role": part.role,
                      "lowest": min(pitches), "highest": max(pitches), "lyrics": sum(1 for n in part.notes if n.lyric),
                      "tab": part.strings is not None})
    return {"title": score.title, "kind": score.kind, "parts": parts, "suggest": suggest(score),
            "chords": len(score.chords)}


def choice(score: Score, use: dict[str, list[int]] | None) -> dict[str, list[Part]]:
    use = suggest(score) if use is None else use
    out: dict[str, list[Part]] = {}
    for instrument, numbers in use.items():
        if instrument not in INSTRUMENTS:
            raise ValueError(f"Riffline has no {instrument!r} part")
        for k in numbers:
            if not 0 <= k < len(score.parts):
                raise ValueError(f"There is no part {k} in this file")
        if numbers:
            out[instrument] = [score.parts[k] for k in numbers]
    if not out:
        raise ValueError("Choose a part of the file for at least one instrument")
    return out


# ---- into the recording's time ---------------------------------------------------------------------

class Clock:
    """Score positions -> seconds in the recording, for every time they're played there."""

    def __init__(self, pieces: list[Piece], duration: float):
        self.pieces = pieces
        self.duration = duration
        self.stops = [min(duration, b.t[0]) for b in pieces[1:]] + [duration]

    def moments(self, q: float, d: float = 0.0) -> list[tuple[float, float]]:
        out = []
        for piece, stop in zip(self.pieces, self.stops):
            if not piece.q[0] - 0.3 <= q <= piece.q[-1] + 0.3:
                continue
            t = float(piece.time(q))
            if -0.05 <= t < stop - 0.02:
                end = min(float(piece.time(q + d)), self.duration)
                out.append((max(0.0, t), max(0.05, end - max(0.0, t))))
        return out

    def share(self) -> float:
        """How much of the recording the score covers."""
        return float(sum(p.t[-1] - p.t[0] for p in self.pieces) / max(self.duration, 1e-6))


def _played(parts: list[Part], clock: Clock) -> list[tuple[float, float, ScoreNote]]:
    """(time, length, note) for all of the parts' notes, in order, each pitch once at a time."""
    out = []
    for part in parts:
        for n in part.notes:
            out += [(t, d, n) for t, d in clock.moments(n.q, n.d)]
    out.sort(key=lambda x: (x[0], x[2].midi))
    kept: list[tuple[float, float, ScoreNote]] = []
    last: dict[int, float] = {}
    for t, d, n in out:
        if t - last.get(n.midi, -1.0) >= 0.03:
            kept.append((t, d, n))
            last[n.midi] = t
    return kept


# ---- tracks ----------------------------------------------------------------------------------------

def fretted(instrument: str, parts: list[Part], clock: Clock, shift: int, chords: list, beats, flats: bool) -> dict:
    from .pipeline import _fretted_track

    played = _played(parts, clock)
    down = 0
    if instrument == "bass" and all(p.strings is None for p in parts):
        # Bass is written an octave above where it sounds, and not every program says so.
        while np.median([n.midi for _, _, n in played]) + shift - down > 52:
            down += 12
    tab = next((p for p in parts if p.strings), None)
    known = tuning_of(instrument, tab.strings, shift, tab.capo) if tab else None
    notes, places = [], []
    for t, d, n in played:
        if n.tech == "harmonic" and n.midi + shift > HIGHEST[instrument]:
            continue  # the game doesn't listen that far up
        notes.append(Note(t, d, n.midi + shift - down, n.vel, n.tech, n.bend))
        places.append((n.string, n.fret) if known and n.string is not None and n.string < len(known.strings) else None)
    track = _fretted_track(instrument, notes, chords, np.asarray(beats), flats, known, places)
    return track


def tuning_of(instrument: str, strings: tuple[int, ...], shift: int = 0, capo: int = 0) -> Tuning:
    """The tuning a tablature is in, where the recording sounds: one we know, or the file's own. `strings` are
    as they sound open, above the capo; frets count from there."""
    strings = tuple(s + shift for s in strings)
    below = tuple(s - capo for s in strings)
    known = next((t for t in TUNINGS[instrument] if t.strings == below), None)
    if known and not capo:
        return known
    name = known.name if known else " ".join(pc_name(s) for s in below)
    return Tuning("file", f"{name}, capo {capo}" if capo else name, strings, 0.0, capo)


def keys(parts: list[Part], clock: Clock, shift: int, beats) -> list[dict]:
    low, high = KEYS_RANGE
    played = [(t, d, n) for t, d, n in _played(parts, clock) if low <= n.midi + shift <= high]
    levels = difficulty_levels([t for t, _, _ in played], np.asarray(beats))
    return [{"t": round(t, 4), "d": round(d, 4), "midi": n.midi + shift, "vel": round(n.vel, 2), "diff": level}
            for (t, d, n), level in zip(played, levels)]


def drums(parts: list[Part], clock: Clock, beats) -> list[dict]:
    from .instruments import DRUM_PIECES

    hits, last = [], {}
    for t, _, n in _played(parts, clock):
        piece = GM_DRUMS.get(n.midi)
        if piece and t - last.get(piece, -1.0) >= 0.03:
            hits.append((t, piece, n.vel))
            last[piece] = t
    levels = difficulty_levels([t for t, _, _ in hits], np.asarray(beats))
    return [{"t": round(t, 4), "piece": piece, "midi": DRUM_PIECES[piece], "vel": round(vel, 2),
             "diff": max(level, 2) if piece in CYMBALS else level} for (t, piece, vel), level in zip(hits, levels)]


def vocals(parts: list[Part], clock: Clock, shift: int, before: dict, kind: str) -> dict:
    """The tune, one note at a time, and its words. A tune written in another octave than it's sung in
    (tenors often are) moves to where the singer was heard."""
    tune: list[list] = []
    for t, d, n in _played(parts, clock):
        if tune and t - tune[-1][0] < 0.03:  # two at once: the tune is on top
            if n.midi > tune[-1][2].midi:
                tune[-1] = [t, d, n]
            continue
        tune.append([t, d, n])
    for a, b in zip(tune, tune[1:]):
        a[1] = max(0.05, min(a[1], b[0] - a[0]))
    heard = [n["midi"] for n in before.get("notes", [])]
    octave = 0
    if len(heard) >= 8 and tune:
        octave = 12 * round((float(np.median(heard)) - float(np.median([n.midi + shift for _, _, n in tune]))) / 12.0)
    notes = [{"t": round(t, 4), "d": round(d, 4), "midi": n.midi + shift + octave, "vel": round(n.vel, 2), "diff": 1}
             for t, d, n in tune]
    words, line, starts = [], -1, set()
    for part in parts:
        starts |= {round(q, 3) for q in part.lines}
    inside = False  # a word is still going on
    for t, d, n in tune:
        if not n.lyric:
            if words and t - (words[-1]["t"] + words[-1]["d"]) < 0.12:  # a syllable held over several notes
                words[-1]["d"] = round(t + d - words[-1]["t"], 3)
            continue
        text = n.lyric.rstrip("-")
        if inside and words:
            words[-1]["text"] += text
            words[-1]["d"] = round(t + d - words[-1]["t"], 3)
        else:
            if round(n.q, 3) in starts or line < 0 or len(starts) < 2 and (
                    t - (words[-1]["t"] + words[-1]["d"]) > 0.6 or sum(w["line"] == line for w in words[-12:]) >= 9):
                line += 1
            several = text.split() or [text]  # (some programs put more than one word on a note)
            words += [{"t": round(t + d * k / len(several), 3), "d": round(d / len(several), 3), "text": word, "line": line}
                      for k, word in enumerate(several)]
        inside = n.lyric.endswith("-")
    track = {**before, "instrument": "vocals", "source": kind, "notes": notes, "listener": LISTENER}
    if before.get("spoken") and notes:  # rapped lines stay, where nothing is written
        track["spoken"] = [s for s in before["spoken"]
                           if not any(n["t"] < s["t"] + s["d"] and s["t"] < n["t"] + n["d"] for n in notes)]
    if words:
        track["lyrics"], track["lyricsSource"], track["lyricsTimed"] = words, kind, True
    track.setdefault("lyrics", [])
    return track


# ---- beats, bars, chords, pads ------------------------------------------------------------------------

def beats_of(score: Score) -> tuple[list[float], list[float]]:
    """Where the score's beats and bar starts are (quarters). 6/8 has two beats, 7/8 seven."""
    beats, downs = [], []
    for q, n, kind in score.bars():
        step, count = 4.0 / kind, n
        if kind >= 8 and n % 3 == 0 and n > 3:
            step, count = step * 3, n // 3
        elif kind < 4:
            step, count = 1.0, round(n * 4.0 / kind)
        downs.append(q)
        beats += [q + step * k for k in range(count)]
    return beats, downs


def new_bars(chart: dict, score: Score, clock: Clock) -> dict | None:
    """The chart's "tempo" with the score's beats where it plays, and the old ones elsewhere."""
    old = chart["tempo"]
    written, downs = beats_of(score)
    beats = sorted(t for q in written for t, _ in clock.moments(q))
    if len(beats) < 8:
        return None
    gap = float(np.median(np.diff(beats)))
    if gap > 0.95:  # written at half the speed people count it
        beats = sorted(beats + [(a + b) / 2 for a, b in zip(beats, beats[1:]) if b - a < 1.5 * gap])
        gap /= 2
    starts = np.array(sorted(t for q in downs for t, _ in clock.moments(q)))
    if score.kind == "midi" and not score.meters and len(old.get("downbeats", [])) >= 4:
        # The file doesn't say where its bars start: where the analyser heard them.
        per = int(old.get("beatsPerBar", 4))
        heard = np.asarray(old["downbeats"], dtype=float)
        near = [sum(float(np.min(np.abs(heard - b))) < 0.25 * gap for b in beats[k::per]) for k in range(per)]
        starts = np.array(beats[int(np.argmax(near))::per])
    covered = [(p.t[0] - 0.6 * gap, p.t[-1] + 0.6 * gap) for p in clock.pieces]
    outside = lambda t: not any(a <= t <= b for a, b in covered)
    beats = sorted(beats + [float(b) for b in old.get("beats", []) if outside(b)])
    beats = [b for k, b in enumerate(beats) if k == 0 or b - beats[k - 1] > 0.4 * gap]
    downbeats = sorted([float(d) for d in starts] + [float(d) for d in old.get("downbeats", []) if outside(d)])
    downbeats = [d for k, d in enumerate(downbeats) if k == 0 or d - downbeats[k - 1] > 0.6 * gap]
    return {"bpm": round(60.0 / float(np.median(np.diff(beats))), 2), "beats": [round(b, 4) for b in beats],
            "downbeats": [round(d, 4) for d in downbeats], "beatsPerBar": meter_from_downbeats(beats, downbeats)}


def move_sections(sections: list[dict], downbeats: list[float], duration: float) -> None:
    """Section starts go to the new bar lines nearest to them, and say which bars they are."""
    if len(downbeats) < 2 or not sections:
        return
    downs = np.asarray(downbeats)
    bar = float(np.median(np.diff(downs)))

    def snap(t: float) -> float:
        k = int(np.argmin(np.abs(downs - t)))
        return float(downs[k]) if abs(downs[k] - t) < 0.75 * bar and t > 0.01 and t < duration - 0.01 else t

    for s in sections:
        s["start"], s["end"] = round(snap(float(s["start"])), 3), round(snap(float(s["end"])), 3)
    sections[:] = [s for s in sections if s["end"] - s["start"] > 0.2]
    for s in sections:
        if "bars" in s:
            first = int(np.searchsorted(downs, s["start"] - 0.05)) + 1
            last = max(first, int(np.searchsorted(downs, s["end"] - 0.05)))
            s["bars"] = [first, last]
            if re.match(r"Bars \d", s.get("name", "")):
                s["name"] = f"Bars {first}–{last}"


def chords_of(chart: dict) -> list[ChordSegment]:
    """The chart's chords, as the analyser had them."""
    out = []
    tracks = chart.get("tracks", {})
    for c in (tracks.get("keys", {}).get("chords") or tracks.get("guitar", {}).get("chords") or []):
        bass = c.get("name", "").partition("/")[2]
        suffix = {"maj": "", "min": "m"}.get(c.get("quality", "maj"), c.get("quality", ""))
        out.append(ChordSegment(float(c["t"]), float(c["d"]),
                                ChordName(name_to_pc(c["root"]), suffix, name_to_pc(bass) if bass else None)))
    return out


def written_chords(score: Score, clock: Clock, shift: int) -> list[ChordSegment]:
    out = []
    for q, d, chord in score.chords:
        moved = ChordName((chord.root + shift) % 12, chord.suffix, None if chord.bass is None else (chord.bass + shift) % 12)
        out += [ChordSegment(t, length, moved) for t, length in clock.moments(q, d)]
    out.sort(key=lambda c: c.t)
    for a, b in zip(out, out[1:]):
        a.d = max(0.05, min(a.d, b.t - a.t))
    return out


NEAREST = {"hihat-open": ("hihat",), "hihat-pedal": ("hihat",), "hihat": ("hihat-open",), "ride": ("crash", "hihat"),
           "crash": ("ride",), "tom1": ("tom2", "tom3"), "tom2": ("tom1", "tom3"), "tom3": ("tom2", "tom1")}


def move_pads(chart: dict, changed: set[str]) -> None:
    """The song's own pad kit keeps its sounds; when they're played follows the new notes."""
    pads = chart.get("pads")
    if not pads:
        return
    sound = {s["key"]: s["id"] for s in pads["sounds"]}
    group = {s["id"]: s["group"] for s in pads["sounds"]}
    again = {g for g in ("drums", "bass") if g in changed and any(v == g for v in group.values())}
    events = [e for e in pads["notes"] if group.get(e["pad"]) not in again]
    if "drums" in again:
        for h in chart["tracks"]["drums"]["notes"]:
            pad = next((sound[k] for k in (h["piece"], *NEAREST.get(h["piece"], ())) if k in sound), None)
            if pad:
                events.append({"t": h["t"], "pad": pad, "diff": max(padkit.DRUM_LEVEL.get(h["piece"], 2), int(h["diff"]))})
    if "bass" in again:
        for n in chart["tracks"]["bass"]["notes"]:
            pad = next((sound[k] for k in (f"bass:{n['midi'] + up}" for up in (0, 12, -12, 24, -24)) if k in sound), None)
            if pad:
                events.append({"t": n["t"], "pad": pad, "diff": 3})
    seen = set()
    pads["notes"] = [e for e in sorted(events, key=lambda e: (e["t"], e["pad"]))
                     if (e["t"], e["pad"]) not in seen and not seen.add((e["t"], e["pad"]))]


def put_in(chart: dict, score: Score, parts: dict[str, list[Part]], clock: Clock, shift: int, file: str,
           bars: bool = True) -> None:
    """The chart with the chosen parts' notes in it."""
    from .pipeline import _chord_dict, _guitar_chords

    tracks = chart.setdefault("tracks", {})
    kind = SOURCE[score.kind]
    flats = "b" in chart.get("key", {}).get("tonic", "") or any("b" in c.get("root", "") for c in tracks.get("keys", {}).get("chords", []))
    duration = float(chart["song"]["durationSec"])
    if bars:
        tempo = new_bars(chart, score, clock)
        if tempo:
            chart["tempo"] = {**chart["tempo"], **tempo}
            move_sections(chart.get("sections", []), tempo["downbeats"], duration)
    beats = chart["tempo"]["beats"]
    chords = written_chords(score, clock, shift) if len(score.chords) >= 4 else []
    new_chords = bool(chords)
    chords = chords or chords_of(chart)
    for name, chosen in parts.items():
        if name in ("guitar", "bass"):
            tracks[name] = fretted(name, chosen, clock, shift, chords, beats, flats)
        elif name == "keys":
            tracks[name] = {"range": list(KEYS_RANGE), "chords": [], **tracks.get(name, {}), "instrument": "keys",
                            "notes": keys(chosen, clock, shift, beats)}
        elif name == "drums":
            tracks[name] = {"instrument": "drums", "notes": drums(chosen, clock, beats)}
        else:
            tracks[name] = vocals(chosen, clock, shift, tracks.get("vocals", {}), kind)
        tracks[name]["source"] = kind
        chart.setdefault("analysis", {}).setdefault("transcription", {})[name] = kind
        chart["analysis"].setdefault("from", {})[name] = {"file": file, "part": " + ".join(p.name for p in chosen)}
    if new_chords:
        levels = difficulty_levels([c.t for c in chords], np.asarray(beats))
        if "keys" in tracks:
            tracks["keys"]["chords"] = [_chord_dict(c, flats, level, midi=list(voice_keys(c.chord, *KEYS_RANGE)))
                                        for c, level in zip(chords, levels)]
        guitar = tracks.get("guitar")
        if guitar and "guitar" not in parts and guitar.get("tuning"):
            others = [Tuning(a["id"], a["name"], tuple(a["strings"]), 0.0) for a in guitar["tuning"].get("alternatives", [])]
            guitar["chords"] = _guitar_chords(chords, tuple(guitar["tuning"]["strings"]), np.asarray(beats), flats, others)
        chart["analysis"]["chords"] = kind
    sure = set(parts) | ({"chords"} if new_chords else set())
    for section in chart.get("sections", []):
        for name in sure & set(section.get("confidence", {})):
            section["confidence"][name] = 1.0
        section["unsure"] = [x for x in section.get("unsure", []) if x not in parts]
    move_pads(chart, set(parts))
    chart.pop("levels", None)  # the game chooses each note's difficulty again


# ---- a song in the library ------------------------------------------------------------------------------

def load_sounds(folder: Path, chart: dict, report) -> Recording:
    import librosa
    import soundfile as sf

    def mono(path: Path) -> np.ndarray:
        y, rate = sf.read(str(path), always_2d=True, dtype="float32")
        return librosa.resample(y.mean(axis=1), orig_sr=rate, target_sr=SR)

    audio = chart.get("audio", {})
    if not (folder / audio.get("mix", "mix.ogg")).is_file():
        raise ValueError("This song has no recording to line the notes up with")
    mix = mono(folder / audio.get("mix", "mix.ogg"))
    stems = {}
    for k, (name, file) in enumerate(sorted(audio.get("stems", {}).items())):
        report("Listening to the recording", 0.05 + 0.04 * k)
        if (folder / file).is_file():
            stems[name] = mono(folder / file)
    report("Listening to the recording", 0.3)
    return Recording(mix, stems, float(chart.get("reference", {}).get("offsetCents", 0.0)))


def attach(folder: str | Path, path: str | Path, use: dict[str, list[int]] | None = None, progress=None) -> dict:
    """Give an analysed song the notes of a MIDI file or score. Returns {"match", "covered", "shift",
    "notes": {instrument: how many}}; raises NoMatch when the file is for another song."""
    report = progress or (lambda stage, fraction: None)
    folder, path = Path(folder), Path(path)
    chart_path = folder / "chart.json"
    chart = json.loads(chart_path.read_text(encoding="utf-8"))
    report("Reading the notes", 0.01)
    score = read(path)
    parts = choice(score, use)
    recording = load_sounds(folder, chart, report)
    found = find(score, recording, chart["tempo"]["beats"], lambda f: report("Lining up the notes", 0.35 + 0.55 * f))
    if found.match < MATCHES:
        raise NoMatch("These notes don't fit this recording. Is it the same song, and the same version of it?")
    report("Writing the chart", 0.92)
    chart = json.loads(chart_path.read_text(encoding="utf-8"))  # (that took a while: the game can have changed it meanwhile)
    clock = Clock(found.pieces, float(chart["song"]["durationSec"]))
    put_in(chart, score, parts, clock, found.shift, path.name)
    empty = [name for name in parts if not chart["tracks"][name]["notes"]]
    if empty:
        raise NoMatch("Those parts have nothing to play in this recording")
    chart["analysis"]["match"] = round(found.match, 2)
    original = folder / "chart.original.json"
    if not original.exists():
        shutil.copyfile(chart_path, original)
    save(chart, chart_path)
    report("Done", 1.0)
    return {"match": round(found.match, 2), "covered": round(clock.share(), 2), "shift": found.shift, "sure": found.sure,
            "notes": {name: len(chart["tracks"][name]["notes"]) for name in parts}}


def save(chart: dict, path: Path) -> None:
    """All of it or nothing: a chart cut short by a full disk would lose the song."""
    write_json(path, chart)


# ---- a song with no recording -----------------------------------------------------------------------------

LEAD = 1.0  # seconds of silence before the first note
TOO_LONG = 30 * 60.0


def make_song(path: str | Path, out_dir: str | Path, use: dict[str, list[int]] | None = None, title: str | None = None,
              artist: str | None = None, progress=None) -> dict:
    """A song folder from a MIDI file or score alone."""
    from .. import __version__
    from datetime import datetime, timezone

    from . import band
    from .analysis import detect_key, make_sections
    from .chords import recognise_chords
    from .decode import Writer, write_ogg
    from .loudness import measure
    from .structure import structure_sections

    report = progress or (lambda stage, fraction: None)
    path, out_dir = Path(path), Path(out_dir)
    report("Reading the notes", 0.02)
    score = read(path)
    if use is None:
        use = suggest(score)
        if not use:  # nothing says what it's for: the busiest part to the keys, which can play anything
            use = {"keys": [max(range(len(score.parts)), key=lambda i: len(score.parts[i].notes))]}
    parts = choice(score, use)
    if not score.tempo_given and score.kind == "score":  # (a MIDI file that doesn't say goes at 120, by its rules)
        score.tempos = [(0.0, 100.0)]
    if score.seconds(score.end) > TOO_LONG:
        raise ValueError("This file is longer than half an hour")
    start = min(n.q for p in score.parts for n in p.notes)
    first = max((q for q, _, _ in score.bars() if q <= start + 0.01), default=0.0)  # skip empty bars before the music
    knots = np.unique(np.concatenate([np.arange(first, score.end + 1.01), [q for q, _ in score.tempos if q > first]]))
    times = LEAD + np.array([score.seconds(q) - score.seconds(first) for q in knots])
    duration = float(times[-1]) + 1.5
    clock = Clock([Piece(knots, times)], duration)

    report("Playing it", 0.1)
    chosen = {id(p) for ps in parts.values() for p in ps}
    tracks = {name: [(p, _played([p], clock)) for p in ps] for name, ps in parts.items()}
    rest = [(p, _played([p], clock)) for p in score.parts if id(p) not in chosen]
    for p, played in rest:  # a second guitar, a string section: in the backing, on their own
        tracks.setdefault("drums" if p.drums and "drums" not in parts else "other", []).append((p, played))
    stems = band.play(tracks, duration)
    mix = np.sum(list(stems.values()), axis=0)

    report("Finding the key and chords", 0.6)
    beats, downs = beats_of(score)
    beats = np.array([float(clock.pieces[0].time(q)) for q in beats if q >= first - 0.01])
    downbeats = np.array([float(clock.pieces[0].time(q)) for q in downs if q >= first - 0.01])
    per_bar = meter_from_downbeats(beats, downbeats)
    edges = np.append(beats, duration)
    chroma, low = np.zeros((12, len(beats))), np.zeros((12, len(beats)))
    for part in score.parts:
        for t, d, n in ([] if part.drums else _played([part], clock)):
            a, b = int(np.searchsorted(edges, t + 0.03)) - 1, int(np.searchsorted(edges, t + d - 0.03))
            for k in range(max(0, a), min(len(beats), max(b, a + 1))):
                share = min(t + d, edges[k + 1]) - max(t, edges[k])
                chroma[n.midi % 12, k] += max(0.0, share) * n.vel
                low[n.midi % 12, k] += max(0.0, share) * n.vel if n.midi < 48 else 0.0
    key = detect_key(chroma)
    sounding = chroma.sum(axis=0)
    samples = (edges * band.SR).astype(int)
    loud = np.array([np.sqrt(np.mean(np.square(mix[:, a:max(b, a + 1)]))) for a, b in zip(samples[:-1], samples[1:])])
    chords = written_chords(score, clock, 0) if len(score.chords) >= 4 else \
        recognise_chords(chroma, beats, sounding, duration, bass=np.where(low.any(axis=0), low.argmax(axis=0), -1),
                         key=(name_to_pc(key["tonic"]), key["mode"]))
    sections = structure_sections(downbeats, duration, beats, chroma, 20 * np.log10(loud + 1e-6), per_bar) or \
        make_sections(downbeats, duration)
    for s in sections:
        s["confidence"], s["unsure"] = {}, []
    chart = {
        "format": "riffline-chart", "version": 1,
        "song": {"title": title or score.title, "artist": artist or score.artist, "album": "", "durationSec": round(duration, 3),
                 "sourceFile": path.name},
        "analysis": {"engineVersion": __version__, "createdAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                     "separation": "played by Riffline", "beats": SOURCE[score.kind], "chords": SOURCE[score.kind], "transcription": {}},
        "audio": {"mix": "mix.ogg", "stems": {name: f"stems/{name}.ogg" for name in stems}},
        "tempo": {"bpm": round(60.0 / float(np.median(np.diff(beats))), 2) if len(beats) > 1 else 100.0,
                  "beats": [round(float(b), 4) for b in beats], "downbeats": [round(float(d), 4) for d in downbeats],
                  "beatsPerBar": per_bar},
        "sections": sections, "key": key, "reference": {"a4Hz": 440.0, "offsetCents": 0.0}, "tracks": {},
    }
    score.chords = []
    flats = "b" in key["tonic"]
    from .pipeline import _chord_dict

    levels = difficulty_levels([c.t for c in chords], beats)
    chart["tracks"]["keys"] = {"instrument": "keys", "range": list(KEYS_RANGE), "source": "chords", "notes": [],
                               "chords": [_chord_dict(c, flats, level, midi=list(voice_keys(c.chord, *KEYS_RANGE)))
                                          for c, level in zip(chords, levels)]}
    put_in(chart, score, parts, clock, 0, path.name, bars=False)
    if not chart["tracks"]["keys"]["notes"] and not chords:
        del chart["tracks"]["keys"]

    report("Writing audio", 0.75)
    out_dir.mkdir(parents=True, exist_ok=True)
    with Writer() as files:
        files.write(out_dir / "mix.ogg", mix, band.SR)
        for name, y in stems.items():
            files.write(out_dir / "stems" / f"{name}.ogg", y, band.SR)
        files.finish()
    loudness = measure(mix, band.SR)
    if loudness:
        chart["audio"]["loudness"] = loudness
    pads = padkit.build(stems, band.SR, chart["tracks"], chords, flats, out_dir, write_ogg)
    if pads:
        chart["pads"] = pads
    save(chart, out_dir / "chart.json")
    report("Done", 1.0)
    return chart
