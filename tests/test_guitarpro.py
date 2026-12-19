"""Guitar Pro tabs (guitarpro.py) and the order bars are played in (order.py).

The files are put together here, byte by byte for versions 3 to 5 and as XML for 6 to 8. The reader was
also compared with 235 files Guitar Pro itself wrote (docs/EVALUATION.md), which aren't in the repository.
"""

import io
import struct
import zipfile

import pytest

from riffline.engine import score as sc
from riffline.engine.order import Signs, play_order

E = (64, 59, 55, 50, 45, 40)  # as the files list them: the highest string first


# ---- building files: .gp3, .gp4, .gp5 ---------------------------------------------------------------

def i32(n: int) -> bytes:
    return struct.pack("<i", n)


def text(s: str) -> bytes:
    raw = s.encode("cp1252")
    return i32(len(raw) + 1) + bytes([len(raw)]) + raw


def fixed(s: str, room: int) -> bytes:
    raw = s.encode("cp1252")
    return bytes([len(raw)]) + raw.ljust(room, b"\0")


def note(fret: int, kind: int = 1, effects: bytes = b"", level: int = 6, v: int = 510) -> bytes:
    """kind: 1 as usual, 2 tied, 3 dead. effects: what follows the note when it has any."""
    out = bytes([0x20 | 0x10 | (0x08 if effects else 0), kind, level, fret & 0xFF])
    return out + (b"\0" if v >= 500 else b"") + effects


def beat(value: int, notes: dict[int, bytes], v: int = 510, dot: bool = False, tuplet: int = 0, rest: bool = False,
         mix: bytes = b"", effects: bytes = b"") -> bytes:
    """value: 0 a quarter, 1 an eighth, -1 a half... notes: string (0 = the highest) -> note()."""
    flags = (0x01 if dot else 0) | (0x20 if tuplet else 0) | (0x40 if rest else 0) | (0x10 if mix else 0) | (0x08 if effects else 0)
    out = bytes([flags]) + (b"\x02" if rest else b"") + struct.pack("<b", value) + (i32(tuplet) if tuplet else b"")
    out += effects + mix + bytes([sum(1 << (6 - s) for s in notes)]) + b"".join(notes[s] for s in sorted(notes))
    return out + (b"\0\0" if v >= 500 else b"")


def tempo_change(bpm: int, v: int) -> bytes:
    return (b"\xff" + (b"\0" * 16 if v >= 500 else b"") + b"\xff" * 6 + (text("") if v >= 500 else b"") + i32(bpm) + b"\0"
            + (b"\0" if v >= 510 else b"") + (b"\0" if v >= 400 else b"") + (b"\0" if v >= 500 else b"")
            + (text("") * 2 if v >= 510 else b""))


def binary(v: int, bars: list[dict], tracks: list[dict], music: list[list[list[bytes]]], tempo: int = 120,
           lyrics: str = "", marks: dict[int, int] | None = None, title: str = "Tune", artist: str = "Somebody") -> bytes:
    """A whole file. music: bar -> track -> beats."""
    out = fixed(f"FICHIER GUITAR PRO v{v // 100}.{v % 100:02d}", 30)
    out += text(title) + text("") + text(artist) + text("") * (6 if v >= 500 else 5) + i32(1) + text("a notice")
    if v < 500:
        out += b"\0"
    if v >= 400:
        out += i32(1) + i32(1) + i32(len(lyrics)) + lyrics.encode("cp1252") + (i32(1) + i32(0)) * 4
    if v >= 510:
        out += b"\0" * 19
    if v >= 500:
        out += b"\0" * 30 + text("%TITLE%") * 11
    out += i32(tempo) + (b"\0" if v >= 510 else b"") + i32(0) + (b"\0" if v >= 400 else b"")
    for c in range(64):
        out += i32(next((t["program"] for k, t in enumerate(tracks) if t.get("channel", k + 1) == c + 1), 0)) + b"\0" * 8
    if v >= 500:
        out += b"".join(struct.pack("<h", (marks or {}).get(k, -1)) for k in range(19)) + i32(0)
    out += i32(len(bars)) + i32(len(tracks))
    for k, b in enumerate(bars):
        flags = (0x01 | 0x02 if "time" in b else 0) | (0x04 if b.get("start") else 0) | (0x08 if b.get("times") else 0) \
            | (0x10 if b.get("ending") else 0) | (0x20 if b.get("name") else 0)
        out += (b"\0" if v >= 500 and k else b"") + bytes([flags]) + bytes(b.get("time", ()))
        if b.get("times"):
            out += bytes([b["times"] - (0 if v >= 500 else 1)])
        if b.get("ending") and v < 500:
            out += bytes([b["ending"]])
        if b.get("name"):
            out += text(b["name"]) + b"\0" * 4
        if b.get("ending") and v >= 500:
            out += bytes([b["ending"]])
        if v >= 500:
            out += (b"\0" * 4 if "time" in b else b"") + (b"" if b.get("ending") else b"\0") + b"\0"
    for k, t in enumerate(tracks):
        out += (b"\0" if v >= 500 and (k == 0 or v == 500) else b"") + bytes([1 if t.get("drums") else 0]) + fixed(t["name"], 40)
        strings = t.get("strings", E)
        out += i32(len(strings)) + b"".join(i32(s) for s in (*strings, *[0] * (7 - len(strings)))) + i32(1)
        out += i32(t.get("channel", k + 1)) + i32(k + 1) + i32(24) + i32(t.get("capo", 0)) + b"\0" * 4
        if v >= 500:
            out += b"\0" * (49 if v >= 510 else 44) + (text("") * 2 if v >= 510 else b"")
    if v >= 500:
        out += b"\0" * (2 if v == 500 else 1)
    for bar in music:
        for beats in bar:
            out += i32(len(beats)) + b"".join(beats) + ((i32(0) + b"\0") if v >= 500 else b"")
    return out


# ---- building files: .gpx and .gp -------------------------------------------------------------------

def gpif(bars: list[str], beats: list[list[str]], notes: list[str], track: str = "", tail: str = "", head: str = "") -> bytes:
    """One track, one voice. bars: what's in each MasterBar; beats: bar -> what's in each Beat (its notes by
    number); notes: what's in each Note."""
    numbers, out, k = [], "", 0
    for bar in beats:
        numbers.append(" ".join(str(k + j) for j in range(len(bar))))
        for b in bar:
            out += f'<Beat id="{k}">{b}</Beat>'
            k += 1
    track = track or f'<GeneralMidi table="Instrument"><Program>29</Program></GeneralMidi>{tuning()}'
    return (f"<GPIF><Score><Title><![CDATA[Tune]]></Title><Artist>Somebody</Artist></Score><MasterTrack>{head}<Automations>"
            f'<Automation><Type>Tempo</Type><Bar>0</Bar><Position>0</Position><Value>100 2</Value></Automation>{tail}</Automations></MasterTrack>'
            f'<Tracks><Track id="0"><Name>Lead</Name>{track}</Track></Tracks><MasterBars>'
            + "".join(f"<MasterBar><Time>4/4</Time><Bars>{i}</Bars>{b}</MasterBar>" for i, b in enumerate(bars)) + "</MasterBars><Bars>"
            + "".join(f'<Bar id="{i}"><Voices>{i} -1 -1 -1</Voices></Bar>' for i in range(len(bars))) + "</Bars><Voices>"
            + "".join(f'<Voice id="{i}"><Beats>{n}</Beats></Voice>' for i, n in enumerate(numbers)) + f"</Voices><Beats>{out}</Beats><Notes>"
            + "".join(f'<Note id="{i}">{n}</Note>' for i, n in enumerate(notes)) + "</Notes><Rhythms>"
            '<Rhythm id="0"><NoteValue>Quarter</NoteValue></Rhythm><Rhythm id="1"><NoteValue>Eighth</NoteValue><PrimaryTuplet num="3" den="2"/></Rhythm>'
            '<Rhythm id="2"><NoteValue>Half</NoteValue><AugmentationDot count="1"/></Rhythm></Rhythms></GPIF>').encode()


def tuning(pitches: str = "40 45 50 55 59 64", capo: int = 0) -> str:
    return (f'<Properties><Property name="Tuning"><Pitches>{pitches}</Pitches></Property>'
            f'<Property name="CapoFret"><Fret>{capo}</Fret></Property></Properties>')


def xbeat(*notes: int, rhythm: int = 0, more: str = "") -> str:
    return f'<Rhythm ref="{rhythm}"/>{more}' + (f"<Notes>{' '.join(map(str, notes))}</Notes>" if notes else "")


def xnote(string: int, fret: int, *marks: str, more: str = "") -> str:
    props = "".join(f'<Property name="{m}"><Enable/></Property>' if "<" not in m else m for m in marks)
    return (f'{more}<Properties><Property name="String"><String>{string}</String></Property>'
            f'<Property name="Fret"><Fret>{fret}</Fret></Property>{props}</Properties>')


def zipped(data: bytes) -> bytes:
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w") as z:
        z.writestr("VERSION", "7.0")
        z.writestr("Content/score.gpif", data)
    return out.getvalue()


def container(data: bytes, squeeze: bool) -> bytes:
    """A .gpx: a page for the file's name and blocks, then the blocks; perhaps squeezed."""
    sector, blocks = 0x1000, (len(data) + 0xFFF) // 0x1000
    entry = i32(2) + b"score.gpif".ljust(0x88, b"\0") + i32(len(data)) + i32(0) + b"".join(i32(k + 2) for k in range(blocks))
    plain = b"BCFS" + b"\xff" * sector + entry.ljust(sector, b"\0") + data.ljust(blocks * sector, b"\0")
    if not squeeze:
        return plain
    bits, at = [], 0
    while at < len(plain):  # runs of the same byte become copies, the rest goes byte by byte
        run = 1
        while run < 200 and at and at + run <= len(plain) and plain[at:at + run] == plain[at - 1:at] * run:
            run += 1
        if run > 24:
            for n in (1, 2, 4, 8):  # what's there doubles: one back, two back...
                bits.append("1" + f"{8:04b}" + f"{n:08b}"[::-1] + f"{n:08b}"[::-1])
                at += n
            continue
        bits.append("0" + "10" + f"{plain[at]:08b}")  # (one byte: the count is written backwards)
        at += 1
    joined = "".join(bits)
    joined += "0" * (-len(joined) % 8)
    return b"BCFZ" + i32(len(plain)) + bytes(int(joined[k:k + 8], 2) for k in range(0, len(joined), 8))


def read(tmp_path, data: bytes, name: str) -> sc.Score:
    (tmp_path / name).write_bytes(data)
    return sc.read(tmp_path / name)


def music(s: sc.Score, part: int = 0) -> list[tuple]:
    return [(round(n.q, 3), round(n.d, 3), n.midi, n.string, n.fret, n.tech) for n in s.parts[part].notes]


# ---- reading ---------------------------------------------------------------------------------------

@pytest.mark.parametrize("v", [300, 406, 500, 510])
def test_every_older_version(tmp_path, v):
    tracks = [{"name": "Lead", "program": 29}, {"name": "Low", "program": 33, "strings": (43, 38, 33, 26), "capo": 2},
              {"name": "Kit", "program": 0, "channel": 10, "drums": True}]
    bars = [{"time": (4, 4), "start": True, "name": "Verse"}, {"times": 2}, {"time": (3, 8)}]
    b = lambda value, notes, **k: beat(value, {s: note(f, v=v) for s, f in notes.items()}, v, **k)
    played = [[[b(0, {0: 3, 1: 5}), b(0, {}, rest=True), b(-1, {5: 0})], [b(-2, {3: 0})], [b(0, {0: 36}), b(0, {0: 38, 1: 42})]],
              [[b(1, {2: 2}, tuplet=3)] * 3 + [b(0, {2: 4}, dot=True, mix=tempo_change(90, v))], [], []],
              [[b(1, {0: 0})], [], []]]
    s = read(tmp_path, binary(v, bars, tracks, played), f"x.gp{v // 100}")
    assert (s.kind, s.title, s.artist) == ("tab", "Tune", "Somebody")
    assert [(p.name, p.role, p.strings, p.capo) for p in s.parts] == [
        ("Lead", "guitar", (40, 45, 50, 55, 59, 64), 0), ("Low", "bass", (28, 35, 40, 45), 2), ("Kit", "drums", None, 0)]
    lead = music(s)
    assert lead[:3] == [(0.0, 1.0, 64, 4, 5, ""), (0.0, 1.0, 67, 5, 3, ""), (2.0, 2.0, 40, 0, 0, "")]
    assert [n[0] for n in lead[3:7]] == [4.0, 4.333, 4.667, 5.0] and lead[6][1] == 1.5  # a triplet, then dotted
    assert [n[0] for n in lead if n[2] == 40] == [2.0, 10.0]  # the repeat
    assert music(s, 1)[0] == (0.0, 4.0, 28, 0, 0, "")  # a drop D bass with a capo
    assert [(n[0], n[2]) for n in music(s, 2)[:3]] == [(0.0, 36), (1.0, 38), (1.0, 42)]
    assert s.tempos == [(0.0, 120.0), (5.0, 90.0), (13.0, 90.0)] and s.meters == [(0.0, 4, 4), (16.0, 3, 8)]


@pytest.mark.parametrize("v", [300, 406, 510])
def test_how_older_tabs_say_a_note_is_played(tmp_path, v):
    more = lambda first, second=0: bytes([first]) + (bytes([second]) if v >= 400 else b"")
    bend = more(0x01) + b"\x01" + i32(100) + i32(2) + i32(0) + i32(0) + b"\0" + i32(60) + i32(100) + b"\0"
    b = lambda value, *of, **k: beat(value, dict(of), v, **k)
    one = [b(0, (1, note(5, effects=more(0x02), v=v))), b(0, (1, note(7, effects=more(0x02), v=v))), b(0, (1, note(5, v=v))), b(0, (1, note(5, 3, v=v)))]
    two = [b(0, (2, note(7, effects=bend, v=v))), b(0, (2, note(7, 2, v=v))), b(0, (0, note(3, effects=more(0x10) + b"\x02\x06\0\x01" + (b"\0" if v >= 500 else b""), v=v))),
           b(0, (3, note(7, effects=more(0, 0x10) + b"\x01", v=v))) if v >= 400 else b(0, (3, note(7, v=v)), effects=b"\x04")]
    s = read(tmp_path, binary(v, [{"time": (4, 4)}, {}], [{"name": "Lead", "program": 29}], [[one], [two]]), "x.gp")
    assert music(s) == [(0.0, 1.0, 64, 4, 5, ""), (1.0, 1.0, 66, 4, 7, "hammer"), (2.0, 1.0, 64, 4, 5, "pull"),  # (a dead note is left out)
                        (4.0, 2.0, 62, 3, 7, "bend"),  # tied into the next beat
                        (6.0, 1.0, 67, 5, 3, ""),  # its grace note left out, and nothing after it out of step
                        (7.0, 1.0, 69, 2, 7, "harmonic")]  # touched at 7: an octave and a fifth above the open D
    assert s.parts[0].notes[3].bend == 2.0


def test_slides_tremolo_lyrics_and_signs_in_version_5(tmp_path):
    slide, tremolo = bytes([0, 0x08, 0x02]), bytes([0, 0x04, 0x02])
    b = lambda f, effects=b"": beat(0, {0: note(f, effects=effects)})
    bars = [[[b(1, slide), b(5), b(7, tremolo), beat(0, {}, rest=True)]], [[b(8)] * 4], [[b(10)] * 4]]
    s = read(tmp_path, binary(510, [{"time": (4, 4)}, {}, {}], [{"name": "Voice", "program": 52}], bars, lyrics="one mor-ning [2nd time] here+we go",
                              marks={4: 1, 8: 3}), "x.gp5")  # Fine in the first bar, D.C. al Fine in the third
    assert [(n.q, n.midi, n.tech, n.lyric) for n in s.parts[0].notes[:6]] == [
        (0.0, 65, "", "one"), (1.0, 69, "slide", "mor-"), (2.0, 71, "", "ning"), (2.25, 71, "", ""), (2.5, 71, "", ""), (2.75, 71, "", "")]
    assert [n.lyric for n in s.parts[0].notes if n.q >= 4][:2] == ["here we", "go"]
    assert max(n.q for n in s.parts[0].notes) == 14.75 and len([n for n in s.parts[0].notes if n.midi == 74]) == 4


def test_endings_before_version_5_count_up(tmp_path):
    b = lambda f: [[beat(-2, {0: note(f, v=406)}, 406)]]
    bars = [{"time": (4, 4), "start": True}, {"ending": 2, "times": 3}, {"ending": 3}, {}]  # "up to 2", "up to 3"
    s = read(tmp_path, binary(406, bars, [{"name": "Lead", "program": 29}], [b(0), b(1), b(2), b(3)]), "x.gp4")
    assert [n.fret for n in s.parts[0].notes] == [0, 1, 0, 1, 0, 2, 3]


NEW = gpif(
    ['<Directions><Target>Segno</Target></Directions>', '<Repeat start="true" end="false" count="0"/>',
     '<AlternateEndings>1</AlternateEndings><Repeat start="false" end="true" count="2"/>', '<AlternateEndings>2</AlternateEndings>',
     '<Directions><Jump>DaSegnoAlFine</Jump></Directions>'],
    [[xbeat(0, more="<Lyrics><Line>La</Line></Lyrics>"), xbeat(1), xbeat(2), xbeat(3)], [xbeat(4, rhythm=1)] * 3 + [xbeat(5, rhythm=2)],
     [xbeat(6, 7)], [xbeat(8), xbeat(9, more="<GraceNotes>BeforeBeat</GraceNotes>"), xbeat(10)], [xbeat(11, more="<Tremolo>1/2</Tremolo>"), xbeat(12)]],
    [xnote(5, 5, "HopoOrigin"), xnote(5, 8, "HopoDestination", "HopoOrigin"), xnote(5, 5, "HopoDestination"), xnote(5, 5, "Muted"),
     xnote(4, 3), xnote(4, 5, '<Property name="Slide"><Flags>2</Flags></Property>'), xnote(4, 7), xnote(0, 0),
     xnote(0, 3, more='<Tie origin="true" destination="false"/>'), xnote(0, 5), xnote(0, 3, more='<Tie origin="false" destination="true"/>'),
     xnote(3, 12, '<Property name="HarmonicType"><HType>Natural</HType></Property>', '<Property name="HarmonicFret"><HFret>12</HFret></Property>'),
     xnote(2, 2, "Bended", '<Property name="BendOriginValue"><Float>0</Float></Property>', '<Property name="BendDestinationValue"><Float>50</Float></Property>')],
    tail="<Automation><Type>Tempo</Type><Bar>3</Bar><Position>0.5</Position><Value>60 3</Value></Automation>")


@pytest.mark.parametrize("name,pack", [("x.gp", zipped), ("x.gpx", lambda d: container(d, True)), ("y.gpx", lambda d: container(d, False))])
def test_newer_versions(tmp_path, name, pack):
    s = read(tmp_path, pack(NEW), name)
    assert (s.title, s.artist, s.parts[0].name, s.parts[0].program, s.parts[0].role) == ("Tune", "Somebody", "Lead", 29, "guitar")
    verse = [(0.0, 1.0, 69, 5, 5, ""), (1.0, 1.0, 72, 5, 8, "hammer"), (2.0, 1.0, 69, 5, 5, "pull")]  # (and a dead note)
    repeated = [(0.0, 0.333, 62, 4, 3, ""), (0.333, 0.333, 62, 4, 3, ""), (0.667, 0.333, 62, 4, 3, ""), (1.0, 3.0, 64, 4, 5, "")]
    first = [(0.0, 1.0, 40, 0, 0, ""), (0.0, 1.0, 66, 4, 7, "slide")]
    second = [(0.0, 2.0, 43, 0, 3, "")]  # tied, over a grace note
    last = [(0.0, 0.5, 67, 3, 12, "harmonic"), (0.5, 0.5, 67, 3, 12, ""), (1.0, 1.0, 52, 2, 2, "bend")]  # the first struck twice
    played = [verse, repeated, first, repeated, second, last, verse, repeated, second, last]  # D.S. al Fine, with no Fine
    assert music(s) == [(round(4.0 * k + n[0], 3), *n[1:]) for k, bar in enumerate(played) for n in bar]
    assert s.parts[0].notes[0].lyric == "La" and s.parts[0].notes[16].bend == 1.0
    assert s.tempos[:2] == [(0.0, 100.0), (18.0, 90.0)]  # sixty dotted quarters


def test_drums_a_pickup_and_the_same_again(tmp_path):
    kit = ('<InstrumentSet><Type>drumKit</Type><Elements><Element><Articulations><Articulation><OutputMidiNumber>38</OutputMidiNumber></Articulation>'
           '<Articulation><OutputMidiNumber>46</OutputMidiNumber></Articulation></Articulations></Element></Elements></InstrumentSet>')
    hit = lambda k: f"<InstrumentArticulation>{k}</InstrumentArticulation>" + xnote(0, 0)
    data = gpif(["", "", ""], [[xbeat(0)], [xbeat(0), xbeat(1), xbeat(0), xbeat(1)], []], [hit(0), hit(1)], track=kit, head="<Anacrusis/>")
    data = data.replace(b'<Bar id="2">', b'<Bar id="2"><SimileMark>Simple</SimileMark>')
    s = read(tmp_path, zipped(data), "x.gp")
    assert s.parts[0].drums and s.parts[0].role == "drums" and s.parts[0].strings is None
    assert [(n.q, sc.GM_DRUMS[n.midi]) for n in s.parts[0].notes] == [(0.0, "snare")] + [
        (1.0 + k, "snare" if k % 2 == 0 else "hihat-open") for k in range(8)]
    assert s.meters == [(0.0, 1, 4), (1.0, 4, 4)]


def test_damaged_tabs(tmp_path):
    whole = binary(510, [{"time": (4, 4)}, {}, {}], [{"name": "Lead", "program": 29}], [[[beat(0, {0: note(k)})] * 4] for k in range(3)])
    assert len(read(tmp_path, whole, "x.gp5").parts[0].notes) == 12
    assert len(read(tmp_path, whole[:-20], "x.gp5").parts[0].notes) == 8  # cut short: the bars before are good
    for bad in (whole[:900], whole[:40], b"\x18FICHIER GUITAR PRO v9.99" + b"\0" * 40, b"BCFZ" + i32(2 ** 30) + b"abc", b"BCFS" + b"\0" * 9000,
                zipped(b"<GPIF/>"), zipped(b"<GPIF><Tracks"), container(NEW, True)[:300]):
        with pytest.raises(sc.ScoreError):
            read(tmp_path, bad, "x.gp5")


def test_a_note_at_the_end_of_time_is_refused(tmp_path):
    bars = [{"time": (255, 1)}] + [{}] * 300
    music_ = [[[]]] * 300 + [[[beat(0, {0: note(1)})]]]
    with pytest.raises(sc.ScoreError, match="too long"):
        read(tmp_path, binary(510, bars, [{"name": "Lead", "program": 29}], music_), "x.gp5")


# ---- the order of bars --------------------------------------------------------------------------------

def order(n: int, **signs) -> list[int]:
    return [bar for bar, _ in play_order(n, Signs(**signs))]


def test_repeats_one_after_another_and_in_each_other():
    assert order(3, ends={1: 2}) == [0, 1, 0, 1, 2]  # no sign at the start: from the beginning
    assert order(4, starts={0}, ends={0: 2, 2: 2}) == [0, 0, 1, 2, 1, 2, 3]  # the second goes back to the first's end
    assert order(4, starts={0}, ends={0: 2, 2: 2}, nested=True) == [0, 0, 1, 2, 0, 0, 1, 2, 3]  # Guitar Pro: to its start
    assert order(5, starts={0, 1}, ends={2: 2, 4: 2}, nested=True) == [0, 1, 2, 1, 2, 3, 4] * 2
    assert order(3, starts={0, 1}) == [0, 1, 2]


def test_endings():
    assert order(5, starts={0}, ends={1: 3, 2: 3}, endings={1: {1}, 2: {2}, 3: {3}}) == [0, 1, 0, 2, 0, 3, 4]
    assert order(5, starts={0}, ends={3: 4}, endings={1: {1, 3}, 2: {2}}) == [0, 1, 0, 2, 3, 0, 1, 0, 4]  # nothing is for the fourth
    assert order(4, starts={0}, ends={2: 3}, endings={1: {1}, 2: {2, 3}}) == [0, 1, 0, 2, 0, 2, 3]  # back without a sign
    assert order(4, starts={0}, endings={1: {1}, 2: {2}}) == [0, 1, 2, 3]  # nothing repeats
    assert play_order(3, Signs(ends={1: 2}, endings={1: {1}, 2: {2}})) == [(0, 1), (1, 1), (0, 2), (2, 2)]


def test_jumps():
    capo = {"jumps": {2: [("start", set())]}}
    assert order(4, starts={0}, ends={1: 2}, **capo) == [0, 1, 0, 1, 2, 0, 1, 2, 3]  # repeats aren't taken again
    assert order(4, ends={2: 2}, **capo) == [0, 1, 2, 0, 1, 2, 0, 1, 2, 3]  # the jump waits for the last time through
    assert order(4, leave={1: {"fine"}}, jumps={2: [("start", {"fine"})]}) == [0, 1, 2, 0, 1]
    assert order(4, leave={1: {"fine"}}, **capo) == [0, 1, 2, 0, 1, 2, 3]  # a plain D.C. passes it
    coda = {"places": {"segno": [1], "coda": [5]}, "leave": {2: {"coda"}}, "jumps": {3: [("segno", {"coda"})]}}
    assert order(7, starts={6}, ends={6: 2}, **coda) == [0, 1, 2, 3, 1, 2, 5, 6, 6]  # after the coda they're taken
    assert order(3, jumps={1: [("segno", set())]}) == [0, 1, 2]  # nowhere to go
    twice = {"places": {"segno": [0, 3]}, "jumps": {1: [("segno", set())], 4: [("segno", set())]}}
    assert order(6, **twice) == [0, 1, 0, 1, 2, 3, 4, 3, 4, 5]  # each to the sign before it


def test_a_score_that_never_ends_stops():
    assert len(play_order(200, Signs(starts={0}, ends={199: 9999}))) > 20_000
