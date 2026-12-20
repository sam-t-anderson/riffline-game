"""Guitar Pro tabs: .gp3, .gp4 and .gp5 (a stream of bytes) and .gpx and .gp (XML in an archive).

Both kinds are read into the same bars, beats and notes, and those into a Score, like a MIDI file or
MusicXML (score.py), so tabs line up with recordings the same way. Kept: every string and fret, the
tuning and capo, hammer-ons, pull-offs, slides, bends, natural harmonics at the pitch they sound,
tremolo picking written out, repeats and jumps, tempo changes, lyrics and drums. Left out: dead notes
(they have no pitch to play) and grace notes, as in sheet music.

The layouts of the files were worked out by the people behind TuxGuitar, PyGuitarPro and alphaTab.
"""

from __future__ import annotations

import io
import re
import struct
import xml.etree.ElementTree as ET
import zipfile
from dataclasses import dataclass, field

from .order import MOST as LONGEST, Signs, play_order
from .text import mend
from .score import LARGEST, Part, Score, ScoreError, ScoreNote, harmonic

VELOCITY = (0.14, 0.25, 0.38, 0.5, 0.63, 0.75, 0.87, 1.0)  # ppp to fff
USUAL = 5  # forte, Guitar Pro's own default
PLUCKED = {*range(24, 40), 15, 104, 105, 106, 107}  # General MIDI guitars, basses and their relatives


@dataclass
class _Note:
    string: int | None = None  # 0 = the lowest
    fret: int = 0
    midi: int | None = None  # for what has no strings
    level: int = USUAL
    tie: bool = False
    dead: bool = False
    legato: bool = False  # the next note on this string is a hammer-on or pull-off
    slide: bool = False  # ...or slid to without picking
    tapped: bool = False
    bend: float = 0.0  # semitones
    harmonic: float | None = None  # the fret touched


@dataclass
class _Beat:
    d: float
    notes: list[_Note] = field(default_factory=list)
    grace: bool = False
    tremolo: float = 0.0  # quarters between strokes
    lyric: str = ""


@dataclass
class _Bar:
    beats: int = 4
    kind: int = 4
    start: bool = False
    times: int = 0  # how often it's played in all, if a repeat ends here
    endings: set[int] = field(default_factory=set)
    marks: list[str] = field(default_factory=list)  # "Segno", "DaCapoAlFine"...
    tempos: list[tuple[float, float]] = field(default_factory=list)


@dataclass
class _Track:
    name: str = ""
    program: int | None = None
    drums: bool = False
    strings: list[int] = field(default_factory=list)  # lowest first, without the capo
    count: int = 0  # how many strings the file says it has
    capo: int = 0
    kit: list[int] = field(default_factory=list)  # General MIDI notes of the sounds its drum notes name
    bars: list[list[list[_Beat]]] = field(default_factory=list)  # bar -> voice -> beats


def is_tab(data: bytes) -> bool:
    if data[:4] in (b"BCFZ", b"BCFS") or data[1:19] == b"FICHIER GUITAR PRO":
        return True
    if data[:2] == b"PK":
        with zipfile.ZipFile(io.BytesIO(data)) as z:
            return "Content/score.gpif" in z.namelist()
    return False


def read_tab(data: bytes) -> Score:
    if data[1:19] == b"FICHIER GUITAR PRO":
        return _Binary(data).read()
    if data[:2] == b"PK":
        with zipfile.ZipFile(io.BytesIO(data)) as z:
            if z.getinfo("Content/score.gpif").file_size > LARGEST:
                raise ScoreError("This file is too big to be a tab")
            return _read_gpif(z.read("Content/score.gpif"))
    return _read_gpif(_from_container(data))


# ---- bars and beats -> a score ----------------------------------------------------------------------

def _assemble(title: str, artist: str, bars: list[_Bar], tracks: list[_Track], tempo: float, pickup: bool) -> Score:
    score = Score(title=title, artist=artist, kind="tab", tempo_given=True)
    lengths = [b.beats * 4.0 / b.kind for b in bars]
    if pickup and bars:
        inside = max((sum(beat.d for beat in voice) for t in tracks if t.bars for voice in t.bars[0]), default=0.0)
        if 0.01 < inside < lengths[0]:
            lengths[0] = inside
    signs = Signs(nested=True)
    for i, b in enumerate(bars):
        if b.start:
            signs.starts.add(i)
        if b.times > 1:
            signs.ends[i] = b.times
        if b.endings:
            signs.endings[i] = b.endings
        for mark in b.marks:
            _sign(signs, i, mark)
    order = play_order(len(bars), signs)
    if len(order) > LONGEST:
        raise ScoreError("This tab repeats without end")

    starts, at = [], 0.0
    score.tempos = [(0.0, tempo)]
    for i, _ in order:
        starts.append(at)
        for q, bpm in bars[i].tempos:
            if 10.0 <= bpm <= 600.0:
                score.tempos = [t for t in score.tempos if abs(t[0] - at - q) > 0.001] + [(at + q, bpm)]
        beats, kind = bars[i].beats, bars[i].kind
        short = abs(lengths[i] - beats * 4.0 / kind) > 0.01
        if short:
            eighths = max(1, round(lengths[i] * 2))
            beats, kind = (eighths // 2, 4) if eighths % 2 == 0 else (eighths, 8)
        if short or not score.meters or score.meters[-1][1:] != (beats, kind):
            score.meters.append((at, beats, kind))
        at += lengths[i]
    for track in tracks:
        score.parts.append(_part(track, order, starts))
    return score


def _sign(signs: Signs, bar: int, mark: str) -> None:
    """Guitar Pro's names for its signs: "Segno", "DaDoubleCoda", "DaCapoAlFine", "DaSegnoSegnoAlCoda"..."""
    mark = mark.lower()
    if mark in ("coda", "doublecoda", "segno", "segnosegno"):
        signs.places.setdefault(mark, []).append(bar)
    elif mark == "fine":
        signs.leave.setdefault(bar, set()).add("fine")
    elif mark in ("dacoda", "dadoublecoda"):
        signs.leave.setdefault(bar, set()).add(mark[2:])
    else:
        found = re.fullmatch(r"da(capo|segnosegno|segno)(?:al(\w+))?", mark)
        if found:
            signs.jumps.setdefault(bar, []).append(("start" if found.group(1) == "capo" else found.group(1), {found.group(2)} - {None}))


def _part(track: _Track, order: list, starts: list[float]) -> Part:
    part = Part(track.name.strip() or "Track", drums=track.drums, program=track.program, capo=track.capo)
    if not track.drums and 4 <= len(track.strings) <= 8 and min(track.strings) >= 12 and \
            (track.program is None or track.program in PLUCKED):
        part.strings = tuple(s + track.capo for s in track.strings)
    last: dict[tuple, ScoreNote] = {}  # by voice and string: what's tied to, hammered from or slid from
    coming: dict[tuple, str] = {}
    for (i, _), q0 in zip(order, starts):
        if i >= len(track.bars):
            continue
        for v, voice in enumerate(track.bars[i]):
            q = q0
            for beat in voice:
                if beat.grace:
                    coming.clear()  # (a slide or hammer-on from a note that isn't kept)
                    continue
                lyric = "" if track.drums else beat.lyric
                for n in beat.notes:
                    note = _add(part, track, n, beat, q, v, last, coming)
                    if note is not None and lyric:
                        note.lyric, lyric = lyric, ""  # one note of a chord carries the word
                q += beat.d
    words = 0
    for n in sorted((n for n in part.notes if n.lyric), key=lambda n: n.q):  # tabs have no lines of lyrics:
        if words == 0:  # about eight words each
            part.lines.add(n.q)
        words += 1
        if re.search(r"[.!?;]$", n.lyric) or words >= 8 and not n.lyric.endswith("-"):
            words = 0
    return part


def _add(part: Part, track: _Track, n: _Note, beat: _Beat, q: float, voice: int, last: dict, coming: dict) -> ScoreNote | None:
    if n.midi is not None:
        midi = n.midi
    elif n.string is not None and n.string < len(track.strings):
        midi = track.strings[n.string] + track.capo + n.fret
    else:
        return None
    key = (voice, n.string if n.string is not None else f"m{midi}")
    if n.tie and key in last:
        last[key].d = q + beat.d - last[key].q
        _expect(n, key, coming)
        return None
    how = coming.pop(key, "")
    if n.dead:
        last.pop(key, None)
        return None
    rings = harmonic(n.harmonic) if n.harmonic is not None and n.string is not None else None
    if rings is not None:
        midi = track.strings[n.string] + track.capo + rings
    if how == "legato":
        before = last.get(key)
        how = "" if before is None or before.midi == midi else "hammer" if midi > before.midi else "pull"
    if n.tapped:
        how = "hammer"
    if rings is not None and not how:
        how = "harmonic"
    bend = min(3.0, round(n.bend * 2) / 2)
    if bend >= 0.5 and not how:
        how = "bend"
    tab = part.strings is not None
    note = ScoreNote(q, beat.d, midi, VELOCITY[min(7, max(0, n.level))], n.string if tab else None, n.fret if tab else None,
                     how, bend if how == "bend" else 0.0)
    part.notes.append(note)
    last[key] = note
    _expect(n, key, coming)
    if 0.0 < beat.tremolo < beat.d - 0.01:  # struck over and over
        count = min(64, round(beat.d / beat.tremolo))
        note.d = beat.d / count
        for k in range(1, count):
            part.notes.append(ScoreNote(q + k * note.d, note.d, midi, note.vel * 0.9, note.string, note.fret))
    return note


def _expect(n: _Note, key: tuple, coming: dict) -> None:
    if n.slide:
        coming[key] = "slide"
    elif n.legato:
        coming[key] = "legato"


def _sing(track: _Track, text: str, first_bar: int) -> None:
    """Lyrics typed under a track: a word for each beat, "-" between syllables, "+" for a space."""
    syllables = []
    for word in re.sub(r"\[[^\]]*\]", " ", text).split():
        pieces = [p for p in word.split("-") if p]
        syllables += [p.replace("+", " ") + ("-" if k + 1 < len(pieces) else "") for k, p in enumerate(pieces)]
    k = 0
    for bar in track.bars[max(0, first_bar):]:
        for beat in (bar[0] if bar else []):
            if k < len(syllables) and beat.notes and not beat.grace and not all(n.tie for n in beat.notes):
                beat.lyric = syllables[k]
                k += 1


# ---- .gpx and .gp: XML ---------------------------------------------------------------------------------

def _from_container(data: bytes) -> bytes:
    """score.gpif from a .gpx file: a little file system, usually squeezed."""
    if data[:4] == b"BCFZ":
        data = _unsqueeze(data)
    if data[:4] != b"BCFS":
        raise ScoreError("This isn't a Guitar Pro 6 tab")
    data = data[4:]
    sector = 0x1000

    def number(at: int) -> int:
        return struct.unpack_from("<I", data, at)[0] if at + 4 <= len(data) else 0

    for at in range(sector, len(data) - 0x98, sector):
        if number(at) != 2 or data[at + 4:at + 131].split(b"\0")[0] != b"score.gpif":
            continue
        size, out = number(at + 0x8C), []
        for k in range((sector - 0x94) // 4):
            block = number(at + 0x94 + 4 * k)
            if not block:
                break
            out.append(data[block * sector:(block + 1) * sector])
        return b"".join(out)[:size]
    raise ScoreError("There is no tab in this file")


def _unsqueeze(data: bytes) -> bytes:
    """BCFZ: single bytes and copies of what came before, packed bit by bit."""
    wanted = struct.unpack_from("<I", data, 4)[0]
    if wanted > LARGEST:
        raise ScoreError("This file is too big to be a tab")
    end, at = len(data) * 8, 64
    out = bytearray()

    def bits(n: int) -> int:
        nonlocal at
        first, last = at >> 3, (at + n + 7) >> 3
        value = int.from_bytes(data[first:last], "big") >> (last * 8 - at - n) & ((1 << n) - 1)
        at += n
        return value

    def backwards(n: int) -> int:  # the lowest bit comes first
        return int(f"{bits(n):0{n}b}"[::-1], 2) if n else 0

    while len(out) < wanted and at + 3 <= end:
        if bits(1):
            width = bits(4)
            if at + 2 * width > end:
                break
            back, size = backwards(width), backwards(width)
            start = len(out) - back
            if start < 0:
                raise ScoreError("This tab is damaged")
            out += out[start:start + min(back, size)]
        else:
            count = backwards(2)
            if at + 8 * count > end:
                break
            out += bytes(bits(8) for _ in range(count))
    return bytes(out[:wanted])


VALUE = {"Long": 16.0, "DoubleWhole": 8.0, "Whole": 4.0, "Half": 2.0, "Quarter": 1.0, "Eighth": 0.5, "16th": 0.25, "32nd": 0.125,
         "64th": 0.0625, "128th": 0.03125, "256th": 0.015625}
TEMPO_UNIT = {1: 0.5, 2: 1.0, 3: 1.5, 4: 2.0, 5: 3.0}  # an eighth, quarter, dotted quarter, half, dotted half
LEVELS = {name: k for k, name in enumerate(("PPP", "PP", "P", "MP", "MF", "F", "FF", "FFF"))}
# Guitar Pro 6 numbers its drums by what they are and how they're hit -> General MIDI notes.
GP6_DRUMS = [(36, 36, 36), (38, 38, 37), (56, 56, 56), (56, 56, 56), (56, 56, 56), (43, 43, 43), (45, 45, 45), (47, 47, 47),
             (48, 48, 48), (50, 50, 50), (42, 46, 46), (44, 44, 44), (57, 57, 57), (49, 49, 49), (55, 55, 55), (51, 51, 53), (52, 52, 52)]


def _numbers(text: str | None) -> list[int]:
    return [int(x) for x in re.findall(r"-?\d+", text or "")]


def _read_gpif(data: bytes) -> Score:
    if b"<!ENTITY" in data[:4096]:
        raise ScoreError("This isn't a Guitar Pro tab")
    root = ET.fromstring(data)
    if root.find("MasterBars") is None or root.find("Tracks") is None:
        raise ScoreError("This isn't a Guitar Pro tab")
    by_id = {tag: {e.get("id"): e for e in root.findall(f"{tag}s/{tag}")} for tag in ("Bar", "Voice", "Beat", "Note", "Rhythm")}
    lengths = {k: _rhythm(e) for k, e in by_id["Rhythm"].items()}

    written = root.findall("Tracks/Track")
    tracks = [_gpif_track(e) for e in written]
    staves = [max(1, len(e.findall("Staves/Staff"))) for e in written]
    bars = []
    for m in root.findall("MasterBars/MasterBar"):
        time = _numbers(m.findtext("Time")) or [4, 4]
        bar = _Bar(max(1, time[0]), time[1] if len(time) > 1 and time[1] > 0 else 4)
        repeat = m.find("Repeat")
        if repeat is not None:
            bar.start = repeat.get("start") == "true"
            bar.times = int(repeat.get("count") or 2) if repeat.get("end") == "true" else 0
        bar.endings = set(_numbers(m.findtext("AlternateEndings")))
        bar.marks = [(mark.text or "").strip() for mark in m.findall("Directions/*")]
        bars.append(bar)
        numbers, k = _numbers(m.findtext("Bars")), 0
        for track, count in zip(tracks, staves):
            voices = []
            for number in numbers[k:k + count]:
                voices += _gpif_bar(by_id["Bar"].get(str(number)), by_id, lengths, track)
            track.bars.append(voices)
            k += count
    tempo = 120.0
    for a in root.findall("MasterTrack/Automations/Automation"):
        value = (a.findtext("Value") or "").split()
        if (a.findtext("Type") or "").strip() != "Tempo" or not value:
            continue
        bpm = float(value[0]) * TEMPO_UNIT.get(int(value[1]) if len(value) > 1 else 2, 1.0)
        k, position = int(a.findtext("Bar") or 0), float(a.findtext("Position") or 0.0)
        if k == 0 and position <= 0.0:
            tempo = bpm if 10.0 <= bpm <= 600.0 else tempo
        elif 0 <= k < len(bars):
            bars[k].tempos.append((position * bars[k].beats * 4.0 / bars[k].kind, bpm))
    for e, track in zip(written, tracks):
        line = e.find("Lyrics/Line")
        text = (line.findtext("Text") or "").strip() if line is not None else ""
        if text and not any(beat.lyric for bar in track.bars for voice in bar for beat in voice):
            _sing(track, text, int(line.findtext("Offset") or 0))
    about = root.find("Score")
    title, artist = ((about.findtext(tag) or "").strip() if about is not None else "" for tag in ("Title", "Artist"))
    return _assemble(title, artist, bars, tracks, tempo, root.find("MasterTrack/Anacrusis") is not None)


def _rhythm(e: ET.Element) -> float:
    d = VALUE.get((e.findtext("NoteValue") or "Quarter").strip(), 1.0)
    dots = e.find("AugmentationDot")
    if dots is not None:
        d *= 2.0 - 0.5 ** int(dots.get("count") or 1)
    for tag in ("PrimaryTuplet", "SecondaryTuplet"):
        tuplet = e.find(tag)
        if tuplet is not None and int(tuplet.get("num") or 0) > 0:
            d *= int(tuplet.get("den") or 1) / int(tuplet.get("num"))
    return d


def _property(e: ET.Element, name: str) -> ET.Element | None:
    return next((p for p in e.iter("Property") if p.get("name") == name), None)


def _gpif_track(e: ET.Element) -> _Track:
    track = _Track((e.findtext("Name") or "").strip())
    midi = e.find("GeneralMidi")
    program = e.findtext("Sounds/Sound/MIDI/Program") or (midi.findtext("Program") if midi is not None else None)
    track.program = int(program) if program and program.strip().isdigit() else None
    track.drums = (e.findtext("InstrumentSet/Type") or "").strip() == "drumKit" or midi is not None and midi.get("table") == "Percussion"
    tuning, capo = _property(e, "Tuning"), _property(e, "CapoFret")
    if tuning is not None and not track.drums:
        track.strings = _numbers(tuning.findtext("Pitches"))
    if capo is not None:
        track.capo = max(0, (_numbers(capo.findtext("Fret")) or [0])[0])
    for a in e.findall("InstrumentSet/Elements/Element/Articulations/Articulation"):
        track.kit.append((_numbers(a.findtext("OutputMidiNumber")) or [0])[0])
    return track


def _gpif_bar(bar: ET.Element | None, by_id: dict, lengths: dict, track: _Track) -> list[list[_Beat]]:
    if bar is None:
        return []
    voices = []
    for number in _numbers(bar.findtext("Voices")):
        voice = by_id["Voice"].get(str(number))
        if voice is not None:
            voices.append([_gpif_beat(by_id["Beat"][str(b)], by_id, lengths, track)
                           for b in _numbers(voice.findtext("Beats")) if str(b) in by_id["Beat"]])
    back = {"Simple": 1, "FirstOfDouble": 2, "SecondOfDouble": 2}.get((bar.findtext("SimileMark") or "").strip(), 0)
    if back and len(track.bars) >= back and not any(beat.notes for voice in voices for beat in voice):
        return track.bars[-back]  # the sign for "the same again"
    return voices


def _gpif_beat(e: ET.Element, by_id: dict, lengths: dict, track: _Track) -> _Beat:
    rhythm = e.find("Rhythm")
    beat = _Beat(lengths.get(rhythm.get("ref") if rhythm is not None else "", 1.0), grace=e.find("GraceNotes") is not None)
    tremolo = _numbers(e.findtext("Tremolo"))
    if len(tremolo) == 2 and tremolo[1] > 0:
        beat.tremolo = tremolo[0] / tremolo[1]
    beat.lyric = next((t.text.strip() for t in e.findall("Lyrics/Line") if (t.text or "").strip()), "")
    level = LEVELS.get((e.findtext("Dynamic") or "").strip(), USUAL)
    for number in _numbers(e.findtext("Notes")):
        note = by_id["Note"].get(str(number))
        if note is not None:
            beat.notes.append(_gpif_note(note, level, track))
    return beat


def _gpif_note(e: ET.Element, level: int, track: _Track) -> _Note:
    p = {x.get("name"): x for x in e.findall("Properties/Property")}

    def number(name: str, tag: str) -> float | None:
        text = p[name].findtext(tag) if name in p else None
        return float(text) if text and text.strip() else None

    note = _Note(level=level)
    tie = e.find("Tie")
    note.tie = tie is not None and tie.get("destination") == "true"
    string, fret, midi = number("String", "String"), number("Fret", "Fret"), number("Midi", "Number")
    if track.drums:
        element, way = number("Element", "Element"), number("Variation", "Variation")
        if element is not None:  # Guitar Pro 6
            note.midi = GP6_DRUMS[int(element)][min(2, int(way or 0))] if 0 <= element < len(GP6_DRUMS) else 0
        else:
            k = (_numbers(e.findtext("InstrumentArticulation")) or [0])[0]
            note.midi = track.kit[k] if 0 <= k < len(track.kit) else int(midi or fret or 0)
        return note
    if string is not None and fret is not None and track.strings:
        note.string, note.fret = int(string), int(fret)
    elif midi is not None:
        note.midi = int(midi)
    elif number("Tone", "Step") is not None:  # Guitar Pro 6, on a staff without strings
        note.midi = int(12 * (number("Octave", "Number") or 0) + number("Tone", "Step"))
    note.dead = "Muted" in p
    note.legato = "HopoOrigin" in p
    note.slide = bool(int(number("Slide", "Flags") or 0) & 2)
    note.tapped = "LeftHandTapped" in p or "Tapped" in p
    if "Bended" in p:
        note.bend = max(number(f"Bend{part}Value", "Float") or 0.0 for part in ("Origin", "Middle", "Destination")) / 50.0
    if "HarmonicType" in p and (p["HarmonicType"].findtext("HType") or "").strip() == "Natural":
        note.harmonic = number("HarmonicFret", "HFret")
    return note


# ---- .gp3, .gp4 and .gp5: bytes ------------------------------------------------------------------------

class _Binary:
    """Reads along the file. What's skipped is sound settings, colours, fingerings and how it looks."""

    def __init__(self, data: bytes):
        self.data, self.at = data, 0
        self.version = 0

    # -- pieces --
    def skip(self, n: int) -> None:
        self.at += n

    def take(self, n: int) -> bytes:
        if n < 0 or self.at + n > len(self.data):
            raise ScoreError("This tab is damaged")
        self.at += n
        return self.data[self.at - n:self.at]

    def byte(self) -> int:
        return self.take(1)[0]

    def signed(self) -> int:
        return struct.unpack("<b", self.take(1))[0]

    def short(self) -> int:
        return struct.unpack("<h", self.take(2))[0]

    def int(self) -> int:
        return struct.unpack("<i", self.take(4))[0]

    @staticmethod
    def _decode(raw: bytes) -> str:
        try:
            return raw.decode("utf-8")
        except UnicodeDecodeError:
            plain = raw.decode("latin-1")
            mended = mend(plain)  # Russian, Japanese...
            return mended if mended != plain else raw.decode("cp1252", errors="replace")

    def text(self) -> str:  # its size and one more, its size again, the words
        self.int()
        return self._decode(self.take(self.byte()))

    def long_text(self) -> str:
        return self._decode(self.take(self.int()))

    def fixed_text(self, room: int) -> str:
        used = self.byte()
        return self._decode(self.take(room)[:used])

    def count(self, most: int) -> int:
        n = self.int()
        if not 0 <= n <= most:
            raise ScoreError("This tab is damaged")
        return n

    # -- the file --
    # Where the signs are, in the order the file lists them.
    MARKS = ("Coda", "DoubleCoda", "Segno", "SegnoSegno", "Fine", "DaCapo", "DaCapoAlCoda", "DaCapoAlDoubleCoda", "DaCapoAlFine",
             "DaSegno", "DaSegnoAlCoda", "DaSegnoAlDoubleCoda", "DaSegnoAlFine", "DaSegnoSegno", "DaSegnoSegnoAlCoda",
             "DaSegnoSegnoAlDoubleCoda", "DaSegnoSegnoAlFine", "DaCoda", "DaDoubleCoda")

    def read(self) -> Score:
        found = re.search(r"v(\d)\.(\d\d)", self.fixed_text(30))
        self.version = v = int(found.group(1) + found.group(2)) if found else 0
        if not 300 <= v <= 510:
            raise ScoreError("This is a kind of Guitar Pro tab Riffline doesn't know")
        title, _subtitle, artist, _album, _words = (self.text() for _ in range(5))
        for _ in range(4 if v >= 500 else 3):  # who the music is by (5), copyright, who wrote the tab, instructions
            self.text()
        for _ in range(self.count(1000)):
            self.text()
        if v < 500:
            self.skip(1)  # triplet feel
        singer, lyrics = 0, []
        if v >= 400:
            singer = self.int()
            lyrics = [(self.int(), self.long_text()) for _ in range(5)]
        if v >= 510:
            self.skip(19)
        if v >= 500:
            self.skip(30)  # the page
            for _ in range(11):  # ...and its headers, and the tempo's name
                self.text()
        tempo = self.int()
        if v >= 510:
            self.skip(1)
        self.skip(5 if v >= 400 else 4)  # key
        channels = []
        for _ in range(64):
            channels.append(self.int())
            self.skip(8)
        marks = []
        if v >= 500:
            marks = [self.short() for _ in range(19)]
            self.skip(4)
        n_bars, n_tracks = self.count(LONGEST), self.count(1000)
        bars = self.bars(n_bars)
        for kind, at in zip(self.MARKS, marks):
            if 1 <= at <= n_bars:
                bars[at - 1].marks.append(kind)
        tracks = [self.track(k, channels) for k in range(n_tracks)]
        if v >= 500:
            self.skip(2 if v == 500 else 1)
        try:
            for bar in bars:
                for track in tracks:
                    track.bars.append([self.voice(track, bar) for _ in range(2 if v >= 500 else 1)])
                    if v >= 500:
                        self.skip(1)
        except (ScoreError, struct.error):  # cut short, or with something unknown in it
            if not any(voice for t in tracks for voices in t.bars[1:] for voice in voices):
                raise  # (if most of a song came before, that is still good)
        if lyrics and 1 <= singer <= len(tracks) and lyrics[0][1].strip():
            _sing(tracks[singer - 1], lyrics[0][1], lyrics[0][0] - 1)
        return _assemble(title.strip(), artist.strip(), bars, tracks, float(tempo) if 10 <= tempo <= 600 else 120.0, False)

    def bars(self, n: int) -> list[_Bar]:
        bars: list[_Bar] = []
        v = self.version
        for i in range(n):
            if v >= 500 and i:
                self.skip(1)
            flags = self.byte()
            before = bars[-1] if bars else _Bar()
            bar = _Bar(before.beats, before.kind, start=bool(flags & 0x04))
            if flags & 0x01:
                bar.beats = max(1, self.byte())
            if flags & 0x02:
                bar.kind = self.byte() or 4
            if flags & 0x08:
                bar.times = self.byte() + (0 if v >= 500 else 1)
            if flags & 0x10 and v < 500:
                bar.endings = self.older_endings(self.byte(), bars)
            if flags & 0x20:
                self.text()
                self.skip(4)
            if flags & 0x10 and v >= 500:
                which = self.byte()
                bar.endings = {k + 1 for k in range(8) if which >> k & 1}
            if flags & 0x40:
                self.skip(2)
            if v >= 500:
                if flags & 0x03:
                    self.skip(4)
                if not flags & 0x10:
                    self.skip(1)
                self.skip(1)  # triplet feel
            bars.append(bar)
        return bars

    @staticmethod
    def older_endings(upto: int, bars: list[_Bar]) -> set[int]:
        """Before version 5 a bar says up to which time it's for; the endings before it have had theirs."""
        taken: set[int] = set()
        for bar in reversed(bars):
            if bar.times and bar is not bars[-1]:
                break
            taken |= bar.endings
            if bar.start:
                break
        return set(range(1, min(8, upto) + 1)) - taken

    def track(self, number: int, channels: list[int]) -> _Track:
        v = self.version
        if v >= 500 and (number == 0 or v == 500):
            self.skip(1)
        flags = self.byte()
        track = _Track(self.fixed_text(40))
        n = self.int()
        tuning = [self.int() for _ in range(7)][:max(0, min(7, n))]
        self.skip(4)  # port
        channel = self.int()
        self.skip(8)  # effects channel, frets
        track.capo = max(0, self.int())
        self.skip(4)  # colour
        track.drums = bool(flags & 0x01) or channel == 10
        track.program = channels[channel - 1] if 1 <= channel <= 64 and 0 <= channels[channel - 1] < 128 else None
        track.strings = [] if track.drums else tuning[::-1]
        track.count = len(tuning)
        if v >= 500:
            self.skip(49 if v >= 510 else 44)
            if v >= 510:
                self.text()
                self.text()
        return track

    def voice(self, track: _Track, bar: _Bar) -> list[_Beat]:
        at, voice = 0.0, []
        for _ in range(self.count(1000)):
            beat = self.beat(track, bar, at)
            at += beat.d
            voice.append(beat)
        return voice

    def beat(self, track: _Track, bar: _Bar, at: float) -> _Beat:
        v = self.version
        flags = self.byte()
        empty = bool(flags & 0x40) and self.byte() == 0
        d = 4.0 / 2 ** (self.signed() + 2)
        if flags & 0x01:
            d *= 1.5
        if flags & 0x20:
            n = self.int()
            if 3 <= n <= 13:
                d *= (2 if n == 3 else 4 if n < 8 else 8) / n
        beat = _Beat(0.0 if empty else d)
        if flags & 0x02:
            self.chord()
        if flags & 0x04:
            self.text()
        harmonics, tapped = self.beat_effects() if flags & 0x08 else (False, False)
        if flags & 0x10:
            tempo = self.mix()
            if tempo > 0:
                bar.tempos = [t for t in bar.tempos if abs(t[0] - at) > 0.001] + [(at, float(tempo))]
        strings = self.byte()
        for s in range(7):  # the highest string first
            if not strings >> (6 - s) & 1:
                continue
            note = self.note(beat)
            note.tapped = tapped
            if harmonics and note.harmonic is None:
                note.harmonic = float(note.fret)
            if track.drums:
                note.midi, note.dead = note.fret, False
            elif s < track.count:
                note.string = track.count - 1 - s
            beat.notes.append(note)
        if v >= 500 and self.short() & 0x0800:
            self.skip(1)
        return beat

    def chord(self) -> None:
        v = self.version
        if v >= 500:
            self.skip(17 + 22 + 4 + 4 + 28 + 6 + 26)
        elif self.byte():
            self.skip(16 + 22 + 4 + 4 + 28 + 6 + 26 if v >= 400 else 25 + 35 + 4 + 24 + 36)
        else:
            self.text()
            if self.int() > 0:
                self.skip(4 * (7 if v >= 406 else 6))

    def beat_effects(self) -> tuple[bool, bool]:
        """Whether all its notes are natural harmonics (only version 3 says it here), and whether they're tapped."""
        v = self.version
        flags = self.byte()
        more = self.byte() if v >= 400 else 0
        tapped = False
        if flags & 0x20:
            tapped = self.byte() == 1  # 2 is slapped, 3 popped
            self.skip(0 if v >= 400 else 4)
        if more & 0x04:
            self.points()
        if flags & 0x40:
            self.skip(2)
        if more & 0x02:
            self.skip(1)
        return v < 400 and bool(flags & 0x04), tapped

    def points(self) -> float:
        """The highest point of a bend, in semitones."""
        self.skip(5)
        top = 0
        for _ in range(self.count(200)):
            self.skip(4)
            top = max(top, self.int())
            self.skip(1)
        return top / 50.0

    def mix(self) -> int:
        """A change of sound: only the tempo matters here (-1: the same)."""
        v = self.version
        self.skip(1 + (16 if v >= 500 else 0))
        changes = [self.signed() for _ in range(6)]
        if v >= 500:
            self.text()
        tempo = self.int()
        self.skip(sum(c >= 0 for c in changes))
        if tempo >= 0:
            self.skip(2 if v >= 510 else 1)
        if v >= 400:
            self.skip(1)
        if v >= 500:
            self.skip(1)
        if v >= 510:
            self.text()
            self.text()
        return tempo

    def note(self, beat: _Beat) -> _Note:
        v = self.version
        flags = self.byte()
        note = _Note()
        if flags & 0x20:
            kind = self.byte()
            note.tie, note.dead = kind == 2, kind == 3
        if flags & 0x01 and v < 500:
            self.skip(2)
        if flags & 0x10:
            note.level = self.signed() - 1
        if flags & 0x20:
            note.fret = self.signed()
        if flags & 0x80:
            self.skip(2)
        if v >= 500:
            self.skip(9 if flags & 0x01 else 1)
        if flags & 0x08:
            self.note_effects(note, beat)
        return note

    def note_effects(self, note: _Note, beat: _Beat) -> None:
        v = self.version
        flags = self.byte()
        more = self.byte() if v >= 400 else 0
        if flags & 0x01:
            note.bend = self.points()
        if flags & 0x10:
            self.skip(5 if v >= 500 else 4)  # a grace note
        if more & 0x04:
            beat.tremolo = {1: 0.5, 2: 0.25, 3: 0.125}.get(self.byte(), 0.0)
        if more & 0x08:
            kind = self.signed()
            note.slide = bool(kind & 2) if v >= 500 else kind == 2
        if more & 0x10:
            kind = self.signed()
            if kind == 1:
                note.harmonic = float(note.fret)
            if v >= 500:
                self.skip({2: 3, 3: 1}.get(kind, 0))
        if more & 0x20:
            self.skip(2)  # trill
        note.legato = bool(flags & 0x02)
