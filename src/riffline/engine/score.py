"""Written music: MIDI files, MusicXML scores and Guitar Pro tabs, read into one shape (Score).

A MIDI file or a score says exactly which notes a part has; align.py finds out when each is
played in a recording. Positions here are in quarter notes from the start, as the music is
played: repeats, endings, D.C. and D.S. are written out, tied notes are one note, and
transposing instruments are at the pitch they sound.

Reads Standard MIDI Files (.mid, .midi, .kar; formats 0 and 1) and MusicXML (.musicxml, .xml,
.mxl), which MuseScore, Guitar Pro, Sibelius, Dorico and Finale all export, with the strings and
frets of tablature. Nothing else is needed to read them.
"""

from __future__ import annotations

import io
import re
import struct
import xml.etree.ElementTree as ET
import zipfile
from bisect import bisect_right
from dataclasses import dataclass, field
from pathlib import Path

from .order import MOST as LONGEST, Signs, play_order
from .text import artist_and_title, encoding_of
from .theory import ChordName

MIDI_EXTENSIONS = (".mid", ".midi", ".kar")
XML_EXTENSIONS = (".musicxml", ".xml", ".mxl")
TAB_EXTENSIONS = (".gp", ".gpx", ".gp5", ".gp4", ".gp3")  # Guitar Pro: guitarpro.py
EXTENSIONS = MIDI_EXTENSIONS + XML_EXTENSIONS + TAB_EXTENSIONS
LARGEST = 64 * 1024 * 1024  # bytes: a score is never near this

# General MIDI percussion -> the pieces of a kit. Cowbells, shakers and the like have none.
GM_DRUMS = {35: "kick", 36: "kick", 37: "snare", 38: "snare", 39: "snare", 40: "snare", 41: "tom3", 43: "tom3",
            42: "hihat", 22: "hihat", 44: "hihat-pedal", 46: "hihat-open", 26: "hihat-open", 45: "tom2", 47: "tom2",
            48: "tom1", 50: "tom1", 49: "crash", 52: "crash", 55: "crash", 57: "crash", 51: "ride", 53: "ride", 59: "ride"}


# Where a string sounds when it's only touched, by fret: semitones above the open string.
HARMONIC = {12.0: 12, 7.0: 19, 19.0: 19, 5.0: 24, 24.0: 24, 4.0: 28, 9.0: 28, 16.0: 28, 3.2: 31, 2.7: 34, 2.4: 36}


def harmonic(fret: float) -> int | None:
    """How far above the open string a natural harmonic sounds, or None where there isn't one. Whole frets do:
    2 is 2.4 and 3 is 3.2, with nothing in between."""
    touched = min(HARMONIC, key=lambda f: abs(f - fret))
    return HARMONIC[touched] if abs(touched - fret) < 0.45 else None


class ScoreError(ValueError):
    """The file can't be used, with a message for the player."""


@dataclass
class ScoreNote:
    q: float  # quarter notes from the start
    d: float
    midi: int
    vel: float = 0.8
    string: int | None = None  # 0 = the lowest string, as in charts
    fret: int | None = None
    tech: str = ""  # "hammer", "pull", "slide", "bend" or "harmonic" (then midi is where it sounds)
    bend: float = 0.0  # semitones
    lyric: str = ""  # the syllable sung on it; ends in "-" when the word goes on


@dataclass
class Part:
    name: str
    notes: list[ScoreNote] = field(default_factory=list)
    drums: bool = False
    program: int | None = None  # General MIDI sound, 0-127
    strings: tuple[int, ...] | None = None  # tablature: each open string's pitch, lowest first (with the capo)
    capo: int = 0
    lines: set[float] = field(default_factory=set)  # where a new line of the lyrics starts

    @property
    def role(self) -> str:
        """The instrument in the game this part is most likely for, or ""."""
        return role_of(self)


@dataclass
class Score:
    title: str = ""
    artist: str = ""
    parts: list[Part] = field(default_factory=list)
    tempos: list[tuple[float, float]] = field(default_factory=list)  # (quarter, quarters a minute)
    meters: list[tuple[float, int, int]] = field(default_factory=list)  # (quarter, beats, beat type)
    chords: list[tuple[float, float, ChordName]] = field(default_factory=list)  # (quarter, length, chord)
    kind: str = "midi"  # or "score" or "tab"
    tempo_given: bool = False  # the file says how fast it goes (else 120 is made up)

    @property
    def end(self) -> float:
        return max((n.q + n.d for p in self.parts for n in p.notes), default=0.0)

    def seconds(self, q: float) -> float:
        """When a position comes at the file's own tempo."""
        if not hasattr(self, "_clock"):
            tempos = sorted(self.tempos) or [(0.0, 120.0)]
            if tempos[0][0] > 0:
                tempos.insert(0, (0.0, tempos[0][1]))
            at, clock = 0.0, []
            for i, (start, bpm) in enumerate(tempos):
                if i:
                    at += (start - tempos[i - 1][0]) * 60.0 / tempos[i - 1][1]
                clock.append((start, at, 60.0 / bpm))
            self._clock = clock
            self._starts = [c[0] for c in clock]
        start, at, per = self._clock[max(0, bisect_right(self._starts, q) - 1)]
        return at + (q - start) * per

    def bars(self) -> list[tuple[float, int, int]]:
        """(quarter it starts at, beats, beat type) of each bar up to the end."""
        out: list[tuple[float, int, int]] = []
        meters = sorted(self.meters) or [(0.0, 4, 4)]
        if meters[0][0] > 0:
            meters.insert(0, (0.0, *meters[0][1:]))
        for i, (start, n, kind) in enumerate(meters):
            stop = meters[i + 1][0] if i + 1 < len(meters) else max(self.end, start + 0.01)
            length = n * 4.0 / kind
            q = start
            while q < stop - 0.01 and len(out) < LONGEST:
                out.append((q, n, kind))
                q += length
        return out


def read(path: str | Path) -> Score:
    path = Path(path)
    try:
        if path.stat().st_size > LARGEST:
            raise ScoreError(f"{path.name} is too big to be a score")
        data = path.read_bytes()
    except OSError as e:
        raise ScoreError(f"Couldn't open {path.name}: {e.strerror or e}") from e
    try:
        from .guitarpro import is_tab, read_tab

        score = read_midi(data) if data[:4] in (b"MThd", b"RIFF") else read_tab(data) if is_tab(data) else read_musicxml(data)
    except ScoreError:
        raise
    except (ValueError, LookupError, ArithmeticError, TypeError, struct.error, ET.ParseError, zipfile.BadZipFile, EOFError,
            NotImplementedError, RuntimeError) as e:  # (the last two: a zip with a password, or packed some other way)
        raise ScoreError(f"{path.name} isn't a MIDI file, Guitar Pro tab or MusicXML score Riffline can read") from e
    for part in score.parts:
        part.notes = sorted((n for n in part.notes if 0 <= n.midi <= 127 and n.d > 0 and n.q >= -0.01), key=lambda n: (n.q, n.midi))
    score.parts = [p for p in score.parts if p.notes]
    if score.end > LONGEST:
        raise ScoreError(f"{path.name} is too long")
    if not score.parts:
        raise ScoreError(f"There are no notes in {path.name}")
    score.title = score.title.strip()
    if not score.title:
        artist, score.title = artist_and_title(path.stem)
        score.artist = score.artist or artist
    return score


def beside(audio: str | Path) -> Path | None:
    """A MIDI file or score next to a recording, with its name: the player's way of saying they belong together."""
    for extension in EXTENSIONS:
        found = Path(audio).with_suffix(extension)
        if found.is_file():
            return found
    return None


# ---- which part is which ---------------------------------------------------------------------------

NAMES = (("drums", r"drum|percuss|kit\b|bater[ií]a|schlagzeug|batterie"),
         ("vocals", r"vocal|voice|voz|sing|choir|chor|melod|lead vox|\bvox|soprano|alto|tenor|lyric|canto|gesang|chant"),
         ("bass", r"\bbass|bajo|basse|basso|e-bass|contrabass|double bass"),
         ("guitar", r"guitar|gtr|guitarra|guitare|gitarre|chitarra|banjo|ukulele|mandolin|strat|les paul"),
         ("keys", r"piano|key|organ|synth|teclado|clav|rhodes|wurl|harpsi|accord|klavier|right hand|left hand|"
                  r"string|pad\b|brass|marimba|vibra|harp|bell"))


def role_of(part: Part) -> str:
    if part.drums:
        return "drums"
    name = part.name.lower()
    for role, pattern in NAMES:
        if re.search(pattern, name) and role != "drums":
            return role
    if part.strings:
        return "bass" if len(part.strings) in (4, 5) and min(part.strings) < 35 else "guitar"
    if any(n.lyric for n in part.notes):
        return "vocals"
    if part.program is not None:
        p = part.program
        if 32 <= p <= 39:
            return "bass"
        if 24 <= p <= 31 or p in (104, 105, 106, 107):
            return "guitar"
        if p < 24 or 88 <= p <= 103:
            return "keys"
        if 52 <= p <= 54 or p == 85:
            return "vocals"
    return ""


def suggest(score: Score) -> dict[str, list[int]]:
    """A first choice of part(s) for each instrument in the game: {"guitar": [2], "keys": [0, 1]}."""
    by_role: dict[str, list[int]] = {}
    for i, part in enumerate(score.parts):
        if part.role:
            by_role.setdefault(part.role, []).append(i)
    if not by_role and len(score.parts) <= 2:  # a piano piece rarely says so
        by_role["keys"] = list(range(len(score.parts)))
    out = {}
    for role, found in by_role.items():
        if role == "keys":  # two hands are often two parts; a string section isn't more piano
            piano = [i for i in found if re.search(r"piano|hand|klavier", score.parts[i].name.lower())
                     or (score.parts[i].program or 0) < 8 and score.parts[i].program is not None]
            out[role] = (piano or found[:1])[:2]
        elif role == "drums":
            out[role] = found
        else:  # the busiest one: the main guitar rather than three notes of a second
            out[role] = [max(found, key=lambda i: (bool(role == "vocals" and any(n.lyric for n in score.parts[i].notes)),
                                                   len({round(n.q, 3) for n in score.parts[i].notes})))]
    if not out and score.parts:  # a string quartet, a flute: the keys can play anything
        out["keys"] = [max(range(len(score.parts)), key=lambda i: len(score.parts[i].notes))]
    return {role: out[role] for role in ("guitar", "bass", "keys", "drums", "vocals") if role in out}


# ---- MIDI -----------------------------------------------------------------------------------------

def _settle_words(score: Score, karaoke: list[tuple[float, str]]) -> list[tuple[float, str]]:
    """A MIDI file doesn't say what its texts are in, and a syllable alone is too little to tell. So they're read
    byte by byte (latin-1) and put right here, all of them together."""
    karaoke = [(t, text.replace("\x00", "")) for t, text in karaoke]  # (texts often end in a 0)
    texts = [score.title, *(p.name for p in score.parts), *(t for _, t in karaoke)]
    encoding = encoding_of("\n".join(texts).encode("latin-1"))

    def right(text: str) -> str:
        raw = text.encode("latin-1")
        for e in (encoding, "utf-8", "cp1252"):
            try:
                return raw.decode(e).replace("\x00", "")
            except UnicodeDecodeError:
                continue
        return text

    score.title = right(score.title)
    for p in score.parts:
        p.name = right(p.name)
    return [(q, right(t)) for q, t in karaoke]


def read_midi(data: bytes) -> Score:
    if data[:4] == b"RIFF":  # an .rmi: the same file in a wrapper
        data = data[data.index(b"MThd"):]
    length, kind, _count, division = struct.unpack(">IHHH", data[4:14])
    if kind > 1:
        raise ScoreError("This MIDI file holds separate patterns, not a song")
    if division & 0x8000:  # ticks of a film frame: no beats in it, so a second counts as two quarters (120)
        per_quarter = (256 - (division >> 8)) * (division & 0xFF) / 2.0
    else:
        per_quarter = float(division or 480)
    score = Score(kind="midi")
    at = 8 + length
    tracks = []
    while at + 8 <= len(data):
        tag, size = data[at:at + 4], struct.unpack(">I", data[at + 4:at + 8])[0]
        if tag == b"MTrk":
            tracks.append(data[at + 8:at + 8 + size])
        at += 8 + size
    karaoke: list[tuple[float, str]] = []
    for number, track in enumerate(tracks):
        _read_track(score, track, per_quarter, number, karaoke)
    karaoke = _settle_words(score, karaoke)
    if karaoke:
        _give_lyrics(score, karaoke)
    score.tempo_given = bool(score.tempos) and not division & 0x8000
    return score


def _read_track(score: Score, data: bytes, per_quarter: float, number: int, karaoke: list) -> None:
    i, tick, status = 0, 0, 0
    name = ""
    parts: dict[int, Part] = {}
    sounding: dict[tuple[int, int], list[tuple[int, int]]] = {}
    programs: dict[int, int] = {}

    def varlen() -> int:
        nonlocal i
        value = 0
        while True:
            b = data[i]
            i += 1
            value = (value << 7) | (b & 0x7F)
            if not b & 0x80:
                return value

    def stop(channel: int, key: int) -> None:
        started = sounding.get((channel, key))
        if not started:
            return
        begun, velocity = started.pop(0)
        part = parts.setdefault(channel, Part("", drums=channel == 9))
        part.notes.append(ScoreNote(begun / per_quarter, max(tick - begun, 1) / per_quarter, key, velocity / 127.0))

    try:
        while i < len(data):
            tick += varlen()
            b = data[i]
            if b & 0x80:
                i += 1
                if b < 0xF0:
                    status = b
            else:
                b = status  # running status: the same kind of event again
                if not b:
                    raise ScoreError("This MIDI file is damaged")
            if b == 0xFF:
                what = data[i]
                i += 1
                size = varlen()
                body = data[i:i + size]
                i += size
                q = tick / per_quarter
                if what == 0x2F:
                    break
                if what == 0x51 and size == 3:
                    micro = int.from_bytes(body, "big")
                    if micro:
                        score.tempos.append((q, 60e6 / micro))
                elif what == 0x58 and size >= 2 and body[0]:
                    score.meters.append((q, body[0], 2 ** body[1]))
                elif what == 0x03 and not name:
                    name = body.decode("latin-1").strip(" \t\r\n\0")
                    if number == 0:
                        score.title = name
                elif what == 0x05 or (what == 0x01 and tick > 0 and not body.startswith(b"@")):
                    karaoke.append((q, ("" if what == 0x05 else "\x01") + body.decode("latin-1")))
                continue
            if b in (0xF0, 0xF7):
                i += varlen()
                continue
            channel, kind = b & 0x0F, b & 0xF0
            first = data[i]
            second = data[i + 1] if kind not in (0xC0, 0xD0) else 0
            i += 1 if kind in (0xC0, 0xD0) else 2
            if kind == 0x90 and second:
                if sounding.get((channel, first)):  # struck again while it sounds
                    stop(channel, first)
                sounding.setdefault((channel, first), []).append((tick, second))
            elif kind == 0x80 or kind == 0x90:
                stop(channel, first)
            elif kind == 0xC0:
                programs.setdefault(channel, first)
    except IndexError:
        pass  # cut short: what came before is still good
    for channel, key in [k for k, v in sounding.items() if v]:
        stop(channel, key)
    for channel in sorted(parts):
        part = parts[channel]
        part.program = programs.get(channel)
        part.name = name if len(parts) == 1 and name else \
            f"{name} ({channel + 1})" if name and not part.drums else ("Drums" if part.drums else f"Channel {channel + 1}")
        score.parts.append(part)


def _give_lyrics(score: Score, events: list[tuple[float, str]]) -> None:
    """Lyric events -> the part whose notes they fall on. Real lyric events win over plain text ones
    (.kar files use those); a "/", "\\" or line break starts a new line, and a space ends a word."""
    proper = [(q, t) for q, t in events if not t.startswith("\x01")]
    chosen = proper or [(q, t[1:]) for q, t in events]
    if len(chosen) < 4:
        return
    chosen.sort(key=lambda e: e[0])
    times = [q for q, t in chosen if re.search(r"\w", t)]
    best, hits = None, 0
    for part in score.parts:
        if part.drums:
            continue
        starts = sorted(n.q for n in part.notes)
        near = sum(1 for q in times if any(abs(starts[j] - q) < 0.13
                                           for j in (bisect_right(starts, q) - 1, bisect_right(starts, q)) if 0 <= j < len(starts)))
        # As many syllables as notes: a busy piano has a note near every syllable too.
        score_ = near / max(len(times), 1) + 0.5 * min(1.0, len(times) / max(len(starts), 1))
        if score_ > hits:
            best, hits = part, score_
    if best is None or hits < 0.6:
        return
    starts = sorted(best.notes, key=lambda n: (n.q, -n.midi))
    marks = [n.q for n in starts]
    spaced = any(re.search(r"\s", t.strip("\r\n/\\")) for _, t in chosen)
    previous: ScoreNote | None = None
    new_line = True
    for q, text in chosen:
        if re.match(r"\s*[/\\\r\n]", text):
            new_line = True
        begins_word = bool(re.match(r"\s", text.lstrip("/\\\r\n"))) or new_line
        ends_line = bool(re.search(r"[\r\n/\\]\s*$", text))
        word = text.strip(" \t\r\n/\\")
        if not re.search(r"\w", word):
            new_line = new_line or ends_line
            continue
        j = bisect_right(marks, q + 0.13) - 1
        if j < 0:
            j = 0
        while j > 0 and marks[j - 1] == marks[j]:
            j -= 1
        note = starts[j]
        # Without any spaces each event is a word, unless it ends in a hyphen.
        if spaced and previous is not None and previous.lyric and not begins_word \
                and not previous.lyric.endswith(("-", " ")):
            previous.lyric += "-"
        note.lyric = (note.lyric.rstrip("-") + word) if note.lyric else word
        if spaced and re.search(r"\s$", text.rstrip("\r\n/\\")):
            note.lyric += " "
        if new_line:
            best.lines.add(note.q)
        new_line = ends_line
        previous = note
    for n in best.notes:
        n.lyric = n.lyric.strip()


# ---- MusicXML -------------------------------------------------------------------------------------

STEP = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
KIND = {"major": "", "minor": "m", "dominant": "7", "major-seventh": "maj7", "minor-seventh": "m7", "diminished": "dim",
        "augmented": "aug", "diminished-seventh": "dim7", "half-diminished": "m7b5", "major-minor": "mmaj7",
        "major-sixth": "6", "minor-sixth": "m6", "dominant-ninth": "9", "major-ninth": "maj7", "minor-ninth": "m7",
        "dominant-11th": "7", "major-11th": "maj7", "minor-11th": "m7", "dominant-13th": "7", "major-13th": "maj7",
        "minor-13th": "m7", "suspended-second": "sus2", "suspended-fourth": "sus4", "power": "5", "augmented-seventh": "aug"}
BEAT_UNIT = {"whole": 4.0, "half": 2.0, "quarter": 1.0, "eighth": 0.5, "16th": 0.25}


def _open_xml(data: bytes) -> ET.Element:
    if data[:2] == b"PK":
        with zipfile.ZipFile(io.BytesIO(data)) as z:
            names = z.namelist()
            inside = None
            if "META-INF/container.xml" in names:
                for e in ET.fromstring(_unpack(z, "META-INF/container.xml")).iter():
                    if e.tag.split("}")[-1] == "rootfile" and e.get("full-path") in names:
                        inside = e.get("full-path")
                        break
            inside = inside or next((n for n in names if n.lower().endswith((".xml", ".musicxml"))
                                     and not n.startswith("META-INF")), None)
            if inside is None:
                raise ScoreError("There is no score in this file")
            data = _unpack(z, inside)
    if b"<!ENTITY" in data[:4096]:
        raise ScoreError("This file isn't a plain MusicXML score")
    try:
        return ET.fromstring(data)
    except ET.ParseError:  # some say they're in another encoding than they are
        encoding = "utf-16" if data[:2] in (b"\xff\xfe", b"\xfe\xff") else "utf-8-sig"
        text = data.decode(encoding, errors="replace")
        return ET.fromstring(re.sub(r"^(\s*<\?xml[^>]*?)\s+encoding\s*=\s*([\"'])[^\"']*\2", r"\1", text, count=1))


def _unpack(z: zipfile.ZipFile, name: str) -> bytes:
    if z.getinfo(name).file_size > LARGEST:
        raise ScoreError("This file is too big to be a score")
    return z.read(name)


def _number(e: ET.Element | None, default: float = 0.0) -> float:
    try:
        return float((e.text or "").strip()) if e is not None else default
    except ValueError:
        return default


def _pitch(e: ET.Element, step: str, alter: str, octave: str) -> int:
    return (12 * (int(_number(e.find(octave))) + 1) + STEP[(e.findtext(step) or "C").strip().upper()]
            + round(_number(e.find(alter))))


def read_musicxml(data: bytes) -> Score:
    root = _open_xml(data)
    for e in root.iter():  # some programs put everything in a namespace
        if "}" in e.tag:
            e.tag = e.tag.split("}")[-1]
    if root.tag == "score-timewise":  # bars holding parts: turned into parts holding bars
        parts: dict[str, ET.Element] = {}
        for bar in root.findall("measure"):
            for p in bar.findall("part"):
                home = parts.setdefault(p.get("id", ""), ET.Element("part", {"id": p.get("id", "")}))
                m = ET.SubElement(home, "measure", dict(bar.attrib))
                m.extend(list(p))
        written = list(parts.values())
    elif root.tag == "score-partwise":
        written = root.findall("part")
    else:
        raise ScoreError("This file isn't a MusicXML score")
    if not written:
        raise ScoreError("There are no parts in this score")
    score = Score(kind="score", title=root.findtext("work/work-title") or root.findtext("movement-title") or "")

    bars_of = [p.findall("measure") for p in written]
    n_bars = max(len(b) for b in bars_of)
    lengths = _bar_lengths(bars_of, n_bars)
    order = play_order(n_bars, _signs(bars_of))
    if len(order) > LONGEST:
        raise ScoreError("This score repeats without end")
    starts, at = [], 0.0
    for bar, _ in order:
        starts.append(at)
        at += lengths[bar]

    info = {s.get("id"): s for s in root.iter("score-part")}
    for index, (p, bars) in enumerate(zip(written, bars_of)):
        about = info.get(p.get("id"))
        _read_part(score, about if about is not None else ET.Element("score-part"), bars, order, starts, lengths, index == 0)
    # Chords last until the next one.
    score.chords.sort(key=lambda c: c[0])
    end = max(at, score.end)
    score.chords = [(q, (score.chords[i + 1][0] if i + 1 < len(score.chords) else end) - q, c)
                    for i, (q, _, c) in enumerate(score.chords) if c is not None]
    score.chords = [c for c in score.chords if c[1] > 0.01]
    score.tempo_given = bool(score.tempos)
    return score


def _bar_lengths(bars_of: list, n_bars: int) -> list[float]:
    """How long each written bar is, in quarters: what's in it (a pickup bar is short), else its meter."""
    longest = [0.0] * n_bars
    meter = [4.0] * n_bars
    for bars in bars_of:
        divisions, quarter = 1.0, 4.0
        for i, bar in enumerate(bars):
            at = far = 0.0
            for e in bar:
                if e.tag == "attributes":
                    divisions = _number(e.find("divisions"), divisions) or divisions
                    time = e.find("time")
                    if time is not None and time.find("beats") is not None:
                        beats = sum(int(x) for x in re.findall(r"\d+", time.findtext("beats") or "4"))
                        quarter = beats * 4.0 / (_number(time.find("beat-type"), 4.0) or 4.0)
                elif e.tag == "note" and e.find("chord") is None and e.find("grace") is None:
                    at += _number(e.find("duration")) / divisions
                elif e.tag == "backup":
                    at -= _number(e.find("duration")) / divisions
                elif e.tag == "forward":
                    at += _number(e.find("duration")) / divisions
                far = max(far, at)
            longest[i] = max(longest[i], far)
            meter[i] = quarter
    return [a if a > 0.01 else m for a, m in zip(longest, meter)]


def _signs(bars_of: list) -> Signs:
    """Repeats, endings and jumps. Every part of a score has the same ones, so the first that has any will do."""
    for bars in bars_of:
        signs = Signs()
        inside: set[int] | None = None
        for i, bar in enumerate(bars):
            closes = False
            for line in bar.findall("barline"):
                repeat, ending = line.find("repeat"), line.find("ending")
                if ending is not None:
                    if ending.get("type") == "start":
                        inside = {int(x) for x in re.findall(r"\d+", ending.get("number", "1"))} or {1}
                    else:
                        closes = True
                if repeat is not None:
                    if repeat.get("direction") == "forward":
                        signs.starts.add(i)
                    else:
                        signs.ends[i] = max(2, int(repeat.get("times") or 2))
            if inside:
                signs.endings.setdefault(i, set()).update(inside)
            if closes:
                inside = None
            for sound in bar.iter("sound"):
                for mark in ("segno", "coda", "dacapo", "dalsegno", "tocoda", "fine"):
                    if sound.get(mark) in (None, "no"):
                        continue
                    if mark in ("segno", "coda"):
                        signs.places.setdefault(mark, []).append(i)
                    elif mark in ("tocoda", "fine"):
                        signs.leave.setdefault(i, set()).add("coda" if mark == "tocoda" else "fine")
                    else:  # (MusicXML doesn't say "al Coda" or "al Fine": whichever comes)
                        signs.jumps.setdefault(i, []).append(("start" if mark == "dacapo" else "segno", {"coda", "fine"}))
        if signs != Signs():
            return signs
    return Signs()


def _read_part(score: Score, about: ET.Element, bars: list, order: list, starts: list, lengths: list, first: bool) -> None:
    name = (about.findtext("part-name") or "").strip() or "Part"
    if name.lower().startswith("musicxml"):
        name = (about.findtext("score-instrument/instrument-name") or name).strip()
    part = Part(name)
    kit = {}
    for m in about.findall("midi-instrument"):
        if m.find("midi-unpitched") is not None:
            kit[m.get("id")] = int(_number(m.find("midi-unpitched"))) - 1
        if m.find("midi-program") is not None and part.program is None:
            part.program = int(_number(m.find("midi-program"))) - 1
        if int(_number(m.find("midi-channel"))) == 10:
            part.drums = True

    read = [_Bar() for _ in bars]
    state = _State()
    for i, bar in enumerate(bars):
        _read_bar(bar, read[i], state, part, kit)
    if part.drums:
        for bar in read:  # a drum part's notes all go on the kit, whatever the staff calls them
            bar.notes = [n for n in bar.notes if n.tab is False]
    elif any(n.tab for bar in read for n in bar.notes) and any(not n.tab for bar in read for n in bar.notes):
        _merge_tab(read)  # the same notes on a staff and on tablature

    open_ties: dict[tuple, ScoreNote] = {}
    for (i, through), q0 in zip(order, starts):
        if i >= len(read):
            continue
        bar = read[i]
        for n in bar.notes:
            q = q0 + n.at
            key = (n.midi, n.voice if n.string is None else f"s{n.string}")
            if n.tie_stop and key in open_ties and abs(open_ties[key].q + open_ties[key].d - q) < 0.02:
                open_ties[key].d = q + n.d - open_ties[key].q
                if not n.tie_start:
                    del open_ties[key]
                continue
            lyric = n.lyrics.get(through) or (n.lyrics.get(1) if len(n.lyrics) <= 1 or through == 1 else "") or ""
            note = ScoreNote(q, n.d, n.midi, n.vel, n.string, n.fret, n.tech, n.bend, lyric)
            part.notes.append(note)
            if n.tie_start:
                open_ties[key] = note
            else:
                open_ties.pop(key, None)
        for at, bpm in bar.tempos:
            if bpm > 0 and not any(abs(q - q0 - at) < 0.01 for q, _ in score.tempos):
                score.tempos.append((q0 + at, bpm))
        for at, chord in bar.chords:
            if not any(abs(q - q0 - at) < 0.01 for q, _, _ in score.chords):
                score.chords.append((q0 + at, 0.0, chord))
        if first:
            beats, kind = bar.meter
            # A pickup (or a bar split by a repeat) is shorter than its meter says.
            if abs(lengths[i] - beats * 4.0 / kind) > 0.01:
                eighths = round(lengths[i] * 2)
                beats, kind = (eighths // 2, 4) if eighths % 2 == 0 else (eighths, 8)
                beats = max(1, beats)
            if not score.meters or score.meters[-1][1:] != (beats, kind) or abs(lengths[i] - beats * 4.0 / kind) > 0.01:
                score.meters.append((q0, beats, kind))
    if not part.drums and part.strings is None:
        for n in part.notes:
            n.string = n.fret = None  # without a tuning, a string's number says nothing
    phrase = 0
    for n in sorted(part.notes, key=lambda n: n.q):  # printed lyrics have no lines: about eight words each
        if n.lyric:
            if phrase == 0:
                part.lines.add(n.q)
            phrase += 1
            if re.search(r"[.!?;]$", n.lyric) or phrase >= 9 and not n.lyric.endswith("-"):
                phrase = 0
    score.parts.append(part)


@dataclass
class _Written:
    at: float
    d: float
    midi: int
    voice: str
    tab: bool
    vel: float = 0.8
    string: int | None = None
    fret: int | None = None
    tech: str = ""
    bend: float = 0.0
    tie_start: bool = False
    tie_stop: bool = False
    lyrics: dict[int, str] = field(default_factory=dict)


class _Bar:
    def __init__(self) -> None:
        self.notes: list[_Written] = []
        self.tempos: list[tuple[float, float]] = []
        self.chords: list[tuple[float, ChordName | None]] = []
        self.meter = (4, 4)


class _State:
    """What carries on from bar to bar."""

    def __init__(self) -> None:
        self.divisions = 1.0
        self.meter = (4, 4)
        self.transpose: dict[str, int] = {}
        self.tab_staves: set[str] = set()
        self.lines: dict[str, int] = {}
        self.slide_from: set[str] = set()


def _read_bar(bar: ET.Element, out: _Bar, state: _State, part: Part, kit: dict) -> None:
    at = began = 0.0
    for e in bar:
        if e.tag == "attributes":
            _attributes(e, state, part)
        elif e.tag == "backup":
            at -= _number(e.find("duration")) / state.divisions
        elif e.tag == "forward":
            at += _number(e.find("duration")) / state.divisions
        elif e.tag == "direction" or e.tag == "sound":
            offset = _number(e.find("offset")) / state.divisions
            bpm = 0.0
            for sound in ([e] if e.tag == "sound" else e.findall("sound")):
                bpm = float(sound.get("tempo") or 0.0)
            mark = e.find("direction-type/metronome")
            if not bpm and mark is not None and mark.find("per-minute") is not None:
                unit = BEAT_UNIT.get(mark.findtext("beat-unit") or "quarter", 1.0) * (1.5 if mark.find("beat-unit-dot") is not None else 1.0)
                found = re.search(r"\d+(?:\.\d+)?", mark.findtext("per-minute") or "")
                bpm = float(found.group()) * unit if found else 0.0
            if 10.0 <= bpm <= 600.0:
                out.tempos.append((at + offset, bpm))
        elif e.tag == "harmony":
            out.chords.append((at + _number(e.find("offset")) / state.divisions, _harmony(e)))
        elif e.tag == "note":
            if e.find("grace") is not None:
                continue
            d = _number(e.find("duration")) / state.divisions
            if e.find("chord") is None:
                began = at
                at += d
            if e.find("rest") is None and e.find("cue") is None:
                note = _note(e, began, d, state, part, kit)
                if note is not None:
                    out.notes.append(note)
    out.meter = state.meter


def _attributes(e: ET.Element, state: _State, part: Part) -> None:
    state.divisions = _number(e.find("divisions"), state.divisions) or state.divisions
    time = e.find("time")
    if time is not None and time.find("beats") is not None:
        beats = sum(int(x) for x in re.findall(r"\d+", time.findtext("beats") or "4"))
        state.meter = (max(1, beats), int(_number(time.find("beat-type"), 4.0)) or 4)
    for t in e.findall("transpose"):
        state.transpose[t.get("number", "")] = round(_number(t.find("chromatic"))) + 12 * round(_number(t.find("octave-change")))
    for clef in e.findall("clef"):
        staff = clef.get("number", "1")
        sign = (clef.findtext("sign") or "").upper()
        if sign == "TAB":
            state.tab_staves.add(staff)
        elif sign:
            state.tab_staves.discard(staff)
            if sign == "PERCUSSION":
                part.drums = True
    for details in e.findall("staff-details"):
        tuned = {}
        for s in details.findall("staff-tuning"):
            tuned[int(s.get("line", "1"))] = _pitch(s, "tuning-step", "tuning-alter", "tuning-octave")
        if len(tuned) >= 4 and part.strings is None:
            capo = int(_number(details.find("capo")))
            part.capo = capo
            strings = [tuned[line] + capo for line in sorted(tuned)]
            part.strings = tuple(strings if strings[0] <= strings[-1] else strings[::-1])


def _note(e: ET.Element, at: float, d: float, state: _State, part: Part, kit: dict) -> _Written | None:
    staff = e.findtext("staff") or "1"
    tab = staff in state.tab_staves
    vel = min(1.0, max(0.1, float(e.get("dynamics") or 0.0) / 100.0 * 90.0 / 127.0)) if e.get("dynamics") else 0.8
    unpitched, pitch = e.find("unpitched"), e.find("pitch")
    if unpitched is not None:
        part.drums = True
        instrument = e.find("instrument")
        midi = kit.get(instrument.get("id")) if instrument is not None else None
        if midi is None:
            midi = _drum_by_place(unpitched, e.findtext("notehead") or "")
        return _Written(at, d, midi, e.findtext("voice") or "1", False, vel)
    if pitch is None:
        return None
    midi = _pitch(pitch, "step", "alter", "octave")
    if part.drums:
        instrument = e.find("instrument")
        if instrument is not None and instrument.get("id") in kit:
            midi = kit[instrument.get("id")]
        return _Written(at, d, midi, e.findtext("voice") or "1", False, vel)
    if (e.findtext("notehead") or "").strip() in ("x", "cross"):
        return None  # a dead note, or one only spoken: there is no pitch to play
    midi += state.transpose.get(staff, state.transpose.get("", 0))
    note = _Written(at, d, midi, e.findtext("voice") or "1", tab, vel)
    ties = {t.get("type") for t in e.findall("tie")} | {t.get("type") for t in e.findall("notations/tied")}
    note.tie_start, note.tie_stop = "start" in ties, "stop" in ties
    technical = e.find("notations/technical")
    if technical is not None:
        if technical.find("string") is not None and technical.find("fret") is not None and part.strings:
            string = len(part.strings) - int(_number(technical.find("string")))
            if 0 <= string < len(part.strings):
                note.string, note.fret = string, int(_number(technical.find("fret")))
                note.midi = part.strings[string] + note.fret
                if technical.find("harmonic/natural") is not None and harmonic(note.fret) is not None:
                    note.tech, note.midi = "harmonic", part.strings[string] + harmonic(note.fret)
        for mark, tech in (("hammer-on", "hammer"), ("pull-off", "pull")):
            if any(m.get("type") == "stop" for m in technical.findall(mark)):
                note.tech = tech
        bend = max((_number(b.find("bend-alter")) for b in technical.findall("bend")), default=0.0)
        if bend > 0:
            note.tech, note.bend = "bend", min(3.0, bend)
    for mark in ("slide", "glissando"):
        if any(m.get("type") == "stop" for m in e.findall(f"notations/{mark}")):
            note.tech = "slide"
    for lyric in e.findall("lyric"):
        text = "".join(t.text or "" for t in lyric if t.tag in ("text", "elision")).strip()
        if text:
            number = re.search(r"\d+", lyric.get("number", "1"))
            goes_on = (lyric.findtext("syllabic") or "single") in ("begin", "middle")
            note.lyrics.setdefault(int(number.group()) if number else 1, text + ("-" if goes_on and not text.endswith("-") else ""))
    return note


# Where each piece is usually written on a percussion staff, when the score doesn't say what it is:
# (step, octave) -> General MIDI note, for an ordinary notehead and for a cross.
DRUM_PLACE = {("F", 4): (36, 36), ("E", 4): (36, 36), ("C", 5): (38, 37), ("G", 5): (48, 42), ("A", 5): (49, 49),
              ("B", 5): (49, 49), ("F", 5): (48, 51), ("E", 5): (48, 51), ("D", 5): (45, 45), ("A", 4): (43, 43),
              ("G", 4): (43, 43), ("D", 4): (44, 44), ("B", 4): (45, 45), ("C", 6): (49, 49)}


def _drum_by_place(unpitched: ET.Element, head: str) -> int:
    place = ((unpitched.findtext("display-step") or "C").upper(), int(_number(unpitched.find("display-octave"), 5)))
    plain, cross = DRUM_PLACE.get(place, (38, 42))
    if head == "circle-x" and cross == 42:
        return 46
    return cross if head in ("x", "circle-x", "cross", "diamond") else plain


def _harmony(e: ET.Element) -> ChordName | None:
    """A chord symbol; None for "no chord" and for one this can't name."""
    root = e.find("root")
    kind = (e.findtext("kind") or "major").strip()
    if root is None or kind == "none":
        return None

    def pc(of: ET.Element, tag: str) -> int:
        return (STEP[(of.findtext(f"{tag}-step") or "C").strip().upper()] + round(_number(of.find(f"{tag}-alter")))) % 12

    suffix = KIND.get(kind, "")
    for degree in e.findall("degree"):
        if (degree.findtext("degree-type") or "") == "add" and _number(degree.find("degree-value")) == 9 and suffix == "":
            suffix = "add9"
    bass = e.find("bass")
    chord = ChordName(pc(root, "root"), suffix)
    low = pc(bass, "bass") if bass is not None else None
    return ChordName(chord.root, suffix, low if low is not None and low != chord.root else None)


def _merge_tab(bars: list[_Bar]) -> None:
    """Guitar parts are often written twice, on a staff and on tablature: keep each note once, with the
    tablature's string and fret and whatever either says about how it's played."""
    for bar in bars:
        tab = [n for n in bar.notes if n.tab]
        staff = [n for n in bar.notes if not n.tab]
        if not tab:
            continue
        spare = list(tab)
        kept = []
        for n in staff:
            twin = next((t for t in spare if abs(t.at - n.at) < 0.01 and (t.midi - n.midi) % 12 == 0), None)
            if twin is None:
                kept.append(n)
                continue
            spare.remove(twin)
            twin.d = max(twin.d, n.d)
            twin.tech, twin.bend = twin.tech or n.tech, twin.bend or n.bend
            twin.tie_start, twin.tie_stop = twin.tie_start or n.tie_start, twin.tie_stop or n.tie_stop
            twin.lyrics = twin.lyrics or n.lyrics
        # A bar with tablature: that is what's played. Staff notes with no twin are only kept without it.
        bar.notes = sorted(tab, key=lambda n: (n.at, n.midi)) if len(kept) * 2 <= len(staff) else sorted(tab + kept, key=lambda n: (n.at, n.midi))
