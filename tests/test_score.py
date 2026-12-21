"""Reading MIDI files and MusicXML scores (src/riffline/engine/score.py)."""

import io
import struct
import zipfile

import pytest

from riffline.engine import score as sc


def varlen(n: int) -> bytes:
    out = [n & 0x7F]
    while n > 0x7F:
        n >>= 7
        out.append((n & 0x7F) | 0x80)
    return bytes(reversed(out))


def midi(tracks: list[list[tuple[int, bytes]]], division: int = 480, kind: int = 1) -> bytes:
    """Tracks of (tick, message) -> a MIDI file."""
    data = b"MThd" + struct.pack(">IHHH", 6, kind, len(tracks), division)
    for events in tracks:
        body, at = b"", 0
        for tick, message in sorted(events, key=lambda e: e[0]):
            body += varlen(tick - at) + message
            at = tick
        body += b"\x00\xff\x2f\x00"
        data += b"MTrk" + struct.pack(">I", len(body)) + body
    return data


def meta(kind: int, body: bytes) -> bytes:
    return bytes([0xFF, kind]) + varlen(len(body)) + body


def note(channel: int, key: int, at: int, length: int, velocity: int = 100) -> list:
    return [(at, bytes([0x90 | channel, key, velocity])), (at + length, bytes([0x80 | channel, key, 0]))]


def read(tmp_path, data: bytes | str, name: str = "song.mid") -> sc.Score:
    path = tmp_path / name
    path.write_bytes(data.encode("utf-8") if isinstance(data, str) else data)
    return sc.read(path)


def xml(measures: str, parts: str = '<score-part id="P1"><part-name>Piano</part-name></score-part>') -> str:
    return (f'<?xml version="1.0"?><score-partwise version="4.0"><work><work-title>Tune</work-title></work>'
            f'<part-list>{parts}</part-list><part id="P1">{measures}</part></score-partwise>')


def bar(content: str, number: int = 1) -> str:
    return f'<measure number="{number}">{content}</measure>'


START = "<attributes><divisions>2</divisions><time><beats>4</beats><beat-type>4</beat-type></time></attributes>"


def n(step: str, octave: int, duration: int, extra: str = "") -> str:
    return (f"<note><pitch><step>{step[0]}</step>{'<alter>1</alter>' if '#' in step else '<alter>-1</alter>' if 'b' in step[1:] else ''}"
            f"<octave>{octave}</octave></pitch><duration>{duration}</duration>{extra}</note>")


# ---- MIDI ------------------------------------------------------------------------------------------

def test_midi_parts_tempo_and_meter(tmp_path):
    conductor = [(0, meta(3, b"My song")), (0, meta(0x51, (500000).to_bytes(3, "big"))), (0, meta(0x58, bytes([3, 2, 24, 8]))),
                 (1440, meta(0x51, (1000000).to_bytes(3, "big")))]
    lead = [(0, meta(3, b"Lead guitar")), (0, bytes([0xC0, 29]))] + note(0, 64, 0, 480) + note(0, 67, 480, 960)
    drums = note(9, 36, 0, 10) + note(9, 38, 480, 10) + note(9, 42, 960, 10)
    s = read(tmp_path, midi([conductor, lead, drums]))
    assert s.title == "My song" and s.kind == "midi" and s.tempo_given
    assert [(p.name, p.role, p.drums) for p in s.parts] == [("Lead guitar", "guitar", False), ("Drums", "drums", True)]
    assert [(x.q, x.d, x.midi) for x in s.parts[0].notes] == [(0.0, 1.0, 64), (1.0, 2.0, 67)]
    assert s.seconds(3.0) == pytest.approx(1.5) and s.seconds(4.0) == pytest.approx(2.5)  # 120, then 60
    assert s.bars()[:2] == [(0.0, 3, 4)]
    assert sc.suggest(s) == {"guitar": [0], "drums": [1]}


def test_midi_in_one_track_is_split_by_channel(tmp_path):
    events = [(0, bytes([0xC0, 0])), (0, bytes([0xC1, 33]))] + note(0, 72, 0, 240) + note(1, 40, 0, 480) + note(9, 35, 0, 1)
    s = read(tmp_path, midi([events], kind=0))
    assert [(p.role, len(p.notes)) for p in s.parts] == [("keys", 1), ("bass", 1), ("drums", 1)]


def test_midi_running_status_and_notes_never_let_go(tmp_path):
    # Three notes sharing one status byte, note-ons with velocity 0 as note-offs, and one that never ends.
    body = bytes([0, 0x90, 60, 90, 0x60, 60, 0, 0, 62, 90, 0x60, 62, 0, 0, 64, 90, 0x60]) + meta(0x2F, b"")
    data = b"MThd" + struct.pack(">IHHH", 6, 0, 1, 96) + b"MTrk" + struct.pack(">I", len(body)) + body
    s = read(tmp_path, data)
    assert [(x.midi, x.q, round(x.d, 2)) for x in s.parts[0].notes] == [(60, 0.0, 1.0), (62, 1.0, 1.0), (64, 2.0, 1.0)]


def test_midi_cut_short_keeps_what_it_has(tmp_path):
    whole = midi([note(0, 60, 0, 480) + note(0, 62, 480, 480) + note(0, 64, 960, 480)])
    assert len(read(tmp_path, whole[:-12]).parts[0].notes) >= 2


def test_karaoke_in_old_encodings(tmp_path):
    """A MIDI file doesn't say what its words are in, and it has them in pieces."""
    for encoding, name, pieces in (("cp1251", "Голос", ["Рас", "свет ", "над ", "мо", "ей ", "ре", "кой "]), ("cp932", "うた", list("よあけのそらに")),
                                   ("cp1252", "Voz", ["Ma", "ña", "na ", "se", "rá ", "un ", "día "]), ("utf-8", "Głos", ["Żół", "ta ", "łód", "ka ", "pły", "nie ", "świt "])):
        tune = [(0, meta(3, name.encode(encoding)))]
        for k, word in enumerate(pieces):
            tune += note(0, 60 + k, k * 480, 400) + [(k * 480, meta(5, word.encode(encoding)))]
        part = read(tmp_path, midi([tune])).parts[0]
        assert part.name == name and "".join(n.lyric.rstrip("-") for n in part.notes) == "".join(pieces).replace(" ", ""), encoding


def test_texts_ending_in_a_zero(tmp_path):
    """Many programs end a MIDI text with a 0 byte: that mustn't make every text read as UTF-16."""
    pieces = ["Ma", "ña", "na ", "se", "rá ", "un ", "día "]
    tune = [(0, meta(3, "Voz".encode() + b"\x00"))]
    for k, word in enumerate(pieces):
        tune += note(0, 60 + k, k * 480, 400) + [(k * 480, meta(5, word.encode() + b"\x00"))]
    part = read(tmp_path, midi([tune])).parts[0]
    assert part.name == "Voz" and "".join(n.lyric.rstrip("-") for n in part.notes) == "".join(pieces).replace(" ", "")


def test_midi_lyrics_go_to_the_tune(tmp_path):
    tune = [(0, meta(3, b"Lead"))]
    for k, word in enumerate([b"First ", b"light ", b"com", b"ing ", b"\r\nov", b"er "]):
        tune += note(0, 60 + k, k * 480, 400) + [(k * 480, meta(5, word))]
    busy = [(0, meta(3, b"Piano"))] + [e for k in range(24) for e in note(1, 50, k * 120, 100)]
    s = read(tmp_path, midi([tune, busy]))
    lead = s.parts[0]
    assert [x.lyric for x in lead.notes] == ["First", "light", "com-", "ing", "ov-", "er"]
    assert lead.lines == {0.0, 4.0} and not any(x.lyric for x in s.parts[1].notes)


# ---- MusicXML ---------------------------------------------------------------------------------------

def test_ties_chords_pickup_and_two_staves(tmp_path):
    s = read(tmp_path, xml(
        bar(START + n("G", 4, 2))  # a pickup of one beat
        + bar(n("C", 4, 8, '<tie type="start"/>') + n("E", 4, 8).replace("<note>", "<note><chord/>") + "<backup><duration>8</duration></backup>" + n("C", 3, 4) + n("G", 3, 4), 2)
        + bar(n("C", 4, 4, '<tie type="stop"/>') + "<note><rest/><duration>4</duration></note>", 3)), "t.musicxml")
    got = [(x.q, x.d, x.midi) for x in s.parts[0].notes]
    assert (0.0, 1.0, 67) in got and (1.0, 6.0, 60) in got  # tied over the bar line: one note
    assert (1.0, 4.0, 64) in got  # the chord's other note, at the same time
    assert (1.0, 2.0, 48) in got and (3.0, 2.0, 55) in got
    assert s.title == "Tune" and s.meters[0] == (0.0, 1, 4) and s.meters[1] == (1.0, 4, 4)


def names(s: sc.Score) -> str:
    return "".join("CDEFGAB"[[0, 2, 4, 5, 7, 9, 11].index(x.midi % 12)] for x in s.parts[0].notes)


def test_repeats_with_two_endings(tmp_path):
    ending = lambda number, kind: f'<barline location="{"left" if kind == "start" else "right"}"><ending number="{number}" type="{kind}"/>'
    s = read(tmp_path, xml(
        bar(START + n("C", 4, 8))
        + bar('<barline location="left"><repeat direction="forward"/></barline>' + n("D", 4, 8), 2)
        + bar(ending(1, "start") + "</barline>" + n("E", 4, 8) + ending(1, "stop") + '<repeat direction="backward"/></barline>', 3)
        + bar(ending(2, "start") + "</barline>" + n("F", 4, 8) + ending(2, "stop") + "</barline>", 4)
        + bar(n("G", 4, 8), 5)), "t.xml")
    assert names(s) == "CDEDFG"
    assert [x.q for x in s.parts[0].notes] == [0, 4, 8, 12, 16, 20]


def test_three_times_and_da_capo_al_fine(tmp_path):
    three = xml(bar(START + n("C", 4, 8)) + bar(n("D", 4, 8) + '<barline><repeat direction="backward" times="3"/></barline>', 2)
                + bar(n("E", 4, 8), 3))
    assert names(read(tmp_path, three, "t.xml")) == "CDCDCDE"
    fine = xml(bar(START + n("C", 4, 8)) + bar(n("D", 4, 8) + '<direction><sound fine="yes"/></direction>', 2)
               + bar(n("E", 4, 8) + '<direction><sound dacapo="yes"/></direction>', 3))
    assert names(read(tmp_path, fine, "t.xml")) == "CDECD"


def test_dal_segno_al_coda(tmp_path):
    mark = lambda what: f'<direction><sound {what}="1"/></direction>'
    s = read(tmp_path, xml(bar(START + n("C", 4, 8)) + bar(mark("segno") + n("D", 4, 8), 2) + bar(n("E", 4, 8) + mark("tocoda"), 3)
                           + bar(n("F", 4, 8) + mark("dalsegno"), 4) + bar(mark("coda") + n("G", 4, 8), 5)), "t.xml")
    assert names(s) == "CDEFDEG"


def test_tab_gives_strings_frets_and_techniques_once(tmp_path):
    tuning = "".join(f'<staff-tuning line="{i + 1}"><tuning-step>{a}</tuning-step><tuning-octave>{o}</tuning-octave></staff-tuning>'
                     for i, (a, o) in enumerate([("D", 2), ("A", 2), ("D", 3), ("G", 3), ("B", 3), ("E", 4)]))
    clefs = ('<clef number="1"><sign>G</sign></clef><clef number="2"><sign>TAB</sign></clef>'
             f'<staff-details number="2"><staff-lines>6</staff-lines>{tuning}</staff-details>')
    place = lambda string, fret, more="": f"<staff>2</staff><notations><technical><string>{string}</string><fret>{fret}</fret>{more}</technical></notations>"
    s = read(tmp_path, xml(bar(START.replace("</attributes>", clefs + "</attributes>")
                               + n("D", 2, 4, "<staff>1</staff>") + n("E", 2, 4, "<staff>1</staff>")
                               + "<backup><duration>8</duration></backup>"
                               + n("D", 2, 4, place(6, 0)) + n("E", 2, 4, place(6, 2, '<hammer-on type="stop"/>')))), "t.xml")
    part = s.parts[0]
    assert part.strings == (38, 45, 50, 55, 59, 64) and part.role == "keys"  # (it's named Piano)
    assert [(x.midi, x.string, x.fret, x.tech) for x in part.notes] == [(38, 0, 0, ""), (40, 0, 2, "hammer")]


def test_transposing_parts_sound_where_they_sound(tmp_path):
    horn = START.replace("</attributes>", "<transpose><chromatic>-2</chromatic><octave-change>-1</octave-change></transpose></attributes>")
    assert read(tmp_path, xml(bar(horn + n("D", 4, 8))), "t.xml").parts[0].notes[0].midi == 62 - 14


def test_drums_by_instrument_and_by_place(tmp_path):
    parts = ('<score-part id="P1"><part-name>Kit</part-name><score-instrument id="I"><instrument-name>Open</instrument-name>'
             '</score-instrument><midi-instrument id="I"><midi-channel>10</midi-channel><midi-unpitched>47</midi-unpitched></midi-instrument></score-part>')
    hit = lambda step, octave, extra="": (f"<note><unpitched><display-step>{step}</display-step><display-octave>{octave}</display-octave>"
                                          f"</unpitched><duration>2</duration>{extra}</note>")
    s = read(tmp_path, xml(bar(START + hit("G", 5, '<instrument id="I"/>') + hit("F", 4) + hit("C", 5)
                               + hit("G", 5, "<notehead>x</notehead>")), parts), "t.xml")
    assert s.parts[0].drums and [sc.GM_DRUMS[x.midi] for x in s.parts[0].notes] == ["hihat-open", "kick", "snare", "hihat"]


def test_lyrics_chords_tempo_and_verses(tmp_path):
    word = lambda number, kind, text: f'<lyric number="{number}"><syllabic>{kind}</syllabic><text>{text}</text></lyric>'
    chord = '<harmony><root><root-step>B</root-step><root-alter>-1</root-alter></root><kind>minor-seventh</kind></harmony>'
    s = read(tmp_path, xml(bar(START + '<direction><sound tempo="90"/></direction>' + chord
                               + n("C", 4, 4, word(1, "begin", "mor") + word(2, "single", "night"))
                               + n("D", 4, 4, word(1, "end", "ning") + word(2, "single", "falls"))
                               + '<barline><repeat direction="backward"/></barline>')
                           + bar("<harmony><root><root-step>F</root-step></root><kind>major</kind></harmony>" + n("E", 4, 8), 2)), "t.xml")
    assert [x.lyric for x in s.parts[0].notes] == ["mor-", "ning", "night", "falls", ""]
    assert s.tempos[0] == (0.0, 90.0)
    assert [(q, d, c.name(True)) for q, d, c in s.chords] == [(0.0, 4.0, "Bbm7"), (4.0, 4.0, "Bbm7"), (8.0, 4.0, "F")]


def test_compressed_scores_and_timewise_ones(tmp_path):
    inside = xml(bar(START + n("A", 4, 8)))
    packed = io.BytesIO()
    with zipfile.ZipFile(packed, "w") as z:
        z.writestr("META-INF/container.xml", '<container><rootfiles><rootfile full-path="a/score.xml"/></rootfiles></container>')
        z.writestr("a/score.xml", inside)
    assert read(tmp_path, packed.getvalue(), "t.mxl").parts[0].notes[0].midi == 69
    timewise = ('<score-timewise><part-list><score-part id="P1"><part-name>Flute</part-name></score-part></part-list>'
                f'<measure number="1"><part id="P1">{START}{n("B", 4, 8)}</part></measure>'
                f'<measure number="2"><part id="P1">{n("C", 5, 8)}</part></measure></score-timewise>')
    assert [(x.q, x.midi) for x in read(tmp_path, timewise, "t.xml").parts[0].notes] == [(0.0, 71), (4.0, 72)]


@pytest.mark.parametrize("data,name", [(b"", "a.mid"), (b"MThd\x00\x00", "a.mid"), (b"not music", "a.mid"), (b"<html></html>", "a.xml"),
                                       (b"PK\x03\x04broken", "a.mxl"), (midi([[]]), "a.mid"), (xml(bar(START)).encode(), "a.xml"),
                                       (b'<!DOCTYPE x [<!ENTITY a "aaaa">]><score-partwise/>', "a.xml")])
def test_files_that_are_no_use_say_so(tmp_path, data, name):
    with pytest.raises(sc.ScoreError):
        read(tmp_path, data, name)


def test_beside_a_recording(tmp_path):
    (tmp_path / "Song.musicxml").write_text("x")
    assert sc.beside(tmp_path / "Song.mp3") == tmp_path / "Song.musicxml"
    assert sc.beside(tmp_path / "Other.mp3") is None
