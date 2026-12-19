"""Exact notes from a file, lined up with a recording (align.py, written.py) and songs made from a file
alone (band.py)."""

import copy
import json

import numpy as np
import pytest

from riffline.cli import main
from riffline.engine import align, written
from riffline.engine.score import Part, Score, ScoreNote
from riffline.engine.score import read as read_score
from test_score import meta, midi, note

WAYS = {"A": [(9, 0), (5, 1), (0, 1), (7, 1)], "B": [(2, 0), (9, 0), (4, 0), (4, 0)], "C": [(5, 1), (7, 1), (0, 1), (9, 0)]}
MAJOR, MINOR = (0, 4, 7), (0, 3, 7)


def tune(form: str = "ABAC", seed: int = 5) -> Score:
    """A made-up song of eight-bar parts: a tune with words, guitar chords, bass, drums."""
    rng = np.random.default_rng(seed)
    s = Score(title="Made up", kind="midi", tempo_given=True)
    s.tempos, s.meters = [(0.0, 112.0)], [(0.0, 4, 4)]
    lead, guitar, bass, kit = Part("Lead vocal"), Part("Guitar", program=27), Part("Bass", program=33), Part("Drums", drums=True)
    lines = {c: [(float(q), int(rng.integers(0, 3)), float(rng.choice([0.5, 1.0]))) for q in np.sort(rng.choice(64, 20, replace=False)) / 2]
             for c in "ABC"}
    for k, c in enumerate(form):
        for b in range(8):
            q = (k * 8 + b) * 4.0
            root, major = WAYS[c][b % 4]
            chord = MAJOR if major else MINOR
            for e in (0, 1.5, 3) if c != "B" else (0, 2):
                guitar.notes += [ScoreNote(q + e, 1.0, 48 + root + i, 0.8) for i in chord]
            for e in range(4 if c == "B" else 8):
                bass.notes.append(ScoreNote(q + e * (1.0 if c == "B" else 0.5), 0.45, 28 + (root - 4) % 12, 0.8))
            for e in range(8):
                kit.notes.append(ScoreNote(q + e / 2, 0.1, 42, 0.6))
            for e, piece in ((0, 36), (1, 38), (2, 36), (2.5 if c == "A" else 2, 36), (3, 38)):
                kit.notes.append(ScoreNote(q + e, 0.1, piece, 0.9))
        for j, (at, degree, d) in enumerate(lines[c]):
            root, major = WAYS[c][int(at // 4) % 4]
            lead.notes.append(ScoreNote(k * 32 + at, d, 60 + root + (MAJOR if major else MINOR)[degree], 0.8, lyric=f"la{j}"))
    s.parts = [lead, guitar, bass, kit]
    for p in s.parts:
        p.notes = sorted({(n.q, n.midi): n for n in p.notes}.values(), key=lambda n: (n.q, n.midi))
    return s


def to_midi(s: Score, bpm: float, up: int = 0, meter: bool = True) -> bytes:
    tracks = [[(0, meta(3, s.title.encode())), (0, meta(0x51, round(60e6 / bpm).to_bytes(3, "big")))]
              + ([(0, meta(0x58, bytes([4, 2, 24, 8])))] if meter else [])]
    for channel, p in enumerate(s.parts):
        channel = 9 if p.drums else channel
        events = [(0, meta(3, p.name.encode()))] + ([(0, bytes([0xC0 | channel, p.program]))] if p.program is not None else [])
        for n in p.notes:
            events += note(channel, n.midi + (0 if p.drums else up), round(n.q * 480), max(1, round(n.d * 480)), round(n.vel * 127))
            if n.lyric:
                events.append((round(n.q * 480), meta(5, (n.lyric + " ").encode())))
        tracks.append(events)
    return midi(tracks)


@pytest.fixture(scope="module")
def song(tmp_path_factory):
    """(folder of a song played at 112, its chart, the score it was played from)"""
    folder = tmp_path_factory.mktemp("made")
    s = tune()
    (folder / "made up.mid").write_bytes(to_midi(s, 112.0))
    chart = written.make_song(folder / "made up.mid", folder / "song")
    return folder / "song", chart, s


def test_a_song_from_a_file_alone(song):
    folder, chart, s = song
    assert {k: v["source"] for k, v in chart["tracks"].items()} == dict.fromkeys(("guitar", "bass", "keys", "drums", "vocals"), "MIDI file") | {"keys": "chords"}
    assert chart["tempo"]["bpm"] == pytest.approx(112.0, abs=0.1) and chart["tempo"]["beatsPerBar"] == 4
    assert chart["key"]["name"] in ("A minor", "C major")
    assert len(chart["tracks"]["drums"]["notes"]) == len(s.parts[3].notes)
    times = [n["t"] for n in chart["tracks"]["bass"]["notes"]]
    assert times[0] == pytest.approx(1.0, abs=0.001) and times[1] - times[0] == pytest.approx(60 / 112 / 2, abs=0.001)
    assert all((folder / f).is_file() for f in [chart["audio"]["mix"], *chart["audio"]["stems"].values()])
    assert set(chart["audio"]["stems"]) == {"guitar", "bass", "drums", "vocals"} and chart["pads"]["notes"]
    assert chart["tracks"]["vocals"]["lyrics"][0]["text"] == "la0"
    # What is heard starts when the chart says.
    import soundfile as sf

    y, rate = sf.read(folder / "stems" / "drums.ogg", dtype="float32")
    assert np.abs(y).max() < 1.0 and rate == 2 * align.SR
    attacks = align.attack_curve(y.mean(axis=1)[::2])
    step = align.FINE / align.SR
    for hit in chart["tracks"]["drums"]["notes"][8:60]:
        k = int(hit["t"] / step)
        assert abs(int(np.argmax(attacks[k - 12:k + 13])) - 12) * step < 0.012


def fresh(song, tmp_path):
    """The song as if it had only been analysed, not so well: every third note missing, no words."""
    import shutil

    folder, chart, _ = song
    home = tmp_path / "song"
    shutil.copytree(folder, home)
    chart = copy.deepcopy(chart)
    for track in chart["tracks"].values():
        track["notes"] = [n for k, n in enumerate(track["notes"]) if k % 3]
        track["source"] = "heard"
    chart["tracks"]["vocals"].pop("lyrics")
    chart["sections"] = [{"name": "Verse 1", "start": 1.1, "end": 18.2, "bars": [1, 8], "confidence": {"bass": 0.3}, "unsure": ["bass", "drums"]}]
    chart["levels"] = 2
    (home / "chart.json").write_text(json.dumps(chart), encoding="utf-8")
    return home


def test_notes_from_a_file_in_another_key_and_tempo(song, tmp_path):
    _, chart, s = song
    home = fresh(song, tmp_path)
    file = tmp_path / "from the web.mid"
    file.write_bytes(to_midi(s, 90.0, up=2))
    seen = []
    result = written.attach(home, file, {"bass": [2], "drums": [3], "vocals": [0]}, lambda stage, done: seen.append(done))
    assert result["shift"] == -2 and result["match"] > 0.9 and result["covered"] > 0.9 and result["sure"]
    assert seen == sorted(seen) and seen[-1] == 1.0
    new = json.loads((home / "chart.json").read_text(encoding="utf-8"))
    for name in ("bass", "drums", "vocals"):
        a, b = chart["tracks"][name]["notes"], new["tracks"][name]["notes"]
        assert len(a) == len(b) and new["tracks"][name]["source"] == "MIDI file"
        assert [(n["midi"], n.get("piece")) for n in a] == [(n["midi"], n.get("piece")) for n in b]
        assert np.max(np.abs([x["t"] - y["t"] for x, y in zip(a, b)])) < 0.04
    assert [w["text"] for w in new["tracks"]["vocals"]["lyrics"]] == [w["text"] for w in chart["tracks"]["vocals"]["lyrics"]]
    assert new["tracks"]["guitar"]["source"] == "heard" and "levels" not in new  # not asked for; levels chosen again
    assert new["sections"][0]["unsure"] == [] and new["sections"][0]["confidence"]["bass"] == 1.0
    assert new["sections"][0]["start"] == pytest.approx(1.0, abs=0.04)
    assert new["analysis"]["from"]["bass"] == {"file": "from the web.mid", "part": "Bass"}
    original = json.loads((home / "chart.original.json").read_text(encoding="utf-8"))
    assert original["tracks"]["bass"]["source"] == "heard"
    assert not (home / "chart.new").exists()


def test_a_tab_keeps_its_strings_and_frets(song, tmp_path):
    """The bass line as a Guitar Pro tab, half a step up and all on one string, with the bass tuned for it."""
    from test_guitarpro import beat, binary
    from test_guitarpro import note as tab_note

    _, chart, s = song
    home = fresh(song, tmp_path)
    bars = []
    for b in range(32):
        inside = {n.q - 4 * b: n for n in s.parts[2].notes if 4 * b <= n.q < 4 * b + 4}
        bars.append([[beat(1, {3: tab_note(inside[q].midi + 1 - 23)} if q in inside else {}, rest=q not in inside) for q in np.arange(0, 4, 0.5)]])
    (tmp_path / "tab.gp5").write_bytes(binary(510, [{"time": (4, 4)}] + [{}] * 31, [{"name": "Bass", "program": 33, "strings": (43, 38, 33, 23)}], bars, 112))
    result = written.attach(home, tmp_path / "tab.gp5", {"bass": [0]})
    assert result["shift"] == -1 and result["match"] >= 0.5
    track = json.loads((home / "chart.json").read_text(encoding="utf-8"))["tracks"]["bass"]
    old = chart["tracks"]["bass"]["notes"]
    assert track["source"] == "Guitar Pro tab" and track["tuning"]["name"] == "A# G# C# F#" and {n["string"] for n in track["notes"]} == {0}
    right = [any(abs(n["t"] - m["t"]) < 0.04 and n["midi"] == m["midi"] for m in old) for n in track["notes"]]
    assert np.mean(right) > 0.95 and len(track["notes"]) > 0.9 * len(old)


def test_a_capo_is_in_the_tunings_name():
    e = (40, 45, 50, 55, 59, 64)
    up = tuple(m + 3 for m in e)
    with_capo = written.tuning_of("guitar", up, 0, 3)
    assert (with_capo.id, with_capo.name, with_capo.strings) == ("file", "E Standard, capo 3", up)
    about = with_capo.as_dict(1.0)
    assert about["capo"] == 3 and about["named"] == list(e) and "capo" not in written.tuning_of("guitar", e).as_dict()
    assert written.tuning_of("guitar", up, -1, 3).name == "E♭ Standard (half step down), capo 3"


def test_a_harmonic_sounds_above_its_fret():
    part = Part("Guitar", [ScoreNote(0, 1, 69, string=2, fret=7, tech="harmonic"), ScoreNote(1, 1, 100, string=5, fret=2, tech="harmonic"),
                           ScoreNote(2, 1, 50, string=2, fret=0)], strings=(40, 45, 50, 55, 59, 64))
    notes = written.fretted("guitar", [part], clock([([0, 8], [0, 4])]), 0, [], np.arange(0, 5, 0.5), False)["notes"]
    assert [(n["midi"], n["string"], n["fret"], n.get("tech")) for n in notes] == [(69, 2, 7, "harmonic"), (50, 2, 0, None)]  # one is too high to hear


def test_a_score_with_a_part_more_than_the_recording(song, tmp_path):
    """The web's version has a verse the recording leaves out, and none of its last part."""
    _, chart, s = song
    home = fresh(song, tmp_path)
    longer = tune("ABBA")  # the recording is ABAC: the last part of it isn't there at all
    file = tmp_path / "other.mid"
    file.write_bytes(to_midi(longer, 112.0))
    result = written.attach(home, file, {"bass": [2]})
    new = json.loads((home / "chart.json").read_text(encoding="utf-8"))["tracks"]["bass"]["notes"]
    old = chart["tracks"]["bass"]["notes"]
    right = [any(abs(n["t"] - m["t"]) < 0.04 and n["midi"] == m["midi"] for m in old) for n in new]
    assert np.mean(right) > 0.95 and 0.6 * len(old) < len(new) < 0.85 * len(old) and result["covered"] < 0.85


def test_another_songs_notes_are_turned_down(song, tmp_path):
    home = fresh(song, tmp_path)
    before = (home / "chart.json").read_bytes()
    rng = np.random.default_rng(2)
    other = Score(title="Other", kind="midi", tempos=[(0.0, 140.0)], meters=[(0.0, 4, 4)])
    other.parts = [Part("Piano", [ScoreNote(q / 2, 0.5, int(rng.integers(50, 80))) for q in range(300)], program=0)]
    file = tmp_path / "other.mid"
    file.write_bytes(to_midi(other, 140.0))
    with pytest.raises(written.NoMatch):
        written.attach(home, file)
    assert (home / "chart.json").read_bytes() == before and not (home / "chart.original.json").exists()
    assert main(["notes", str(file), str(home)]) == 3


def test_the_last_notes_are_on_time_when_the_recording_rings_on():
    """Waiting at the score's last cell isn't slow playing, and neither is a beat heard in the fade-out."""
    cells = np.concatenate([np.zeros(6), np.arange(40), np.full(20, 39)])
    times = 1.0 + 0.1 * np.arange(len(cells))
    for fits in (True, False):
        piece = align._smooth(cells, times, 4.0, fits)
        assert abs(float(piece.time(9.75)) - (1.0 + 0.1 * 45)) < 0.011 and abs(float(piece.time(0.0)) - (1.0 + 0.1 * 6)) < 0.011
    steady = np.arange(40) * 0.5
    assert list(align._without_strays(np.concatenate([[-3.0], steady, [21.4, 24.0]]))) == list(steady)
    slowing = np.concatenate([steady, steady[-1] + np.cumsum([0.55, 0.6, 0.65])])  # a last bar played slower stays
    assert len(align._without_strays(slowing)) == len(slowing)


def test_after_a_pause_the_score_goes_on_where_it_was():
    """The same eight bars four times, with a long pause in the recording: not back to the first time."""
    rng = np.random.default_rng(1)
    bars = np.tile(rng.normal(size=(12, 32)), 4)
    heard = np.concatenate([bars[:, :64], rng.normal(size=(12, 20)), bars[:, 64:]], axis=1)
    fit = (bars - bars.mean(0)).T @ (heard - heard.mean(0))
    way, _ = align.path((fit / fit.std()).astype(np.float32), align.STEP_ON_BEATS)
    assert list(way[:64]) == list(range(64)) and list(way[-60:]) == list(range(68, 128))


# ---- the pieces of it, without sound --------------------------------------------------------------------

def clock(pieces, duration=100.0):
    return written.Clock([align.Piece(np.array(q, dtype=float), np.array(t, dtype=float)) for q, t in pieces], duration)


def test_notes_played_twice_and_left_out():
    c = clock([([0, 8], [1, 5]), ([4, 12], [5, 9])])  # quarters 4 to 8 come twice, at half a second each
    assert [t for t, _ in c.moments(6.0)] == [4.0, 6.0]
    assert [t for t, _ in c.moments(2.0, 1.0)] == [2.0] and c.moments(2.0, 1.0)[0][1] == pytest.approx(0.5)
    assert c.moments(20.0) == []


def test_tab_tuned_down_with_the_recording():
    e = (40, 45, 50, 55, 59, 64)
    assert written.tuning_of("guitar", e).id == "e-standard"
    assert written.tuning_of("guitar", e, -1).id == "eb-standard"
    seven = written.tuning_of("guitar", (35, *e))
    assert seven.id == "file" and seven.name == "B E A D G B E" and len(seven.strings) == 7
    part = Part("Guitar", [ScoreNote(k, 1.0, 45, string=0, fret=5) for k in range(6)], strings=e)
    track = written.fretted("guitar", [part], clock([([0, 8], [0, 4])]), -1, [], np.arange(0, 5, 0.5), True)
    assert track["tuning"]["id"] == "eb-standard" and track["tuning"]["confidence"] == 1.0
    assert {(n["midi"], n["string"], n["fret"]) for n in track["notes"]} == {(44, 0, 5)}  # as written, not an open A


def test_bass_written_an_octave_up_comes_down():
    part = Part("Bass", [ScoreNote(k, 1.0, 57 + k % 3) for k in range(8)])
    track = written.fretted("bass", [part], clock([([0, 8], [0, 4])]), 0, [], np.arange(0, 5, 0.5), False)
    assert {n["midi"] for n in track["notes"]} == {45, 46, 47}


def test_the_tune_moves_to_the_singers_octave_and_is_one_voice():
    part = Part("Voice", [ScoreNote(k, 1.5, 72) for k in range(10)] + [ScoreNote(2, 1, 64)])
    heard = {"notes": [{"t": k, "d": 1, "midi": 59 + k % 3} for k in range(10)], "lyrics": [{"t": 1, "d": 1, "text": "mine", "line": 0}],
             "spoken": [{"t": 1.0, "d": 0.2}, {"t": 30.0, "d": 0.2}]}
    track = written.vocals([part], clock([([0, 10], [0, 10])]), 0, heard, "MIDI file")
    assert {n["midi"] for n in track["notes"]} == {60} and len(track["notes"]) == 10
    assert all(a["t"] + a["d"] <= b["t"] + 1e-6 for a, b in zip(track["notes"], track["notes"][1:]))
    assert track["lyrics"][0]["text"] == "mine" and track["spoken"] == [{"t": 30.0, "d": 0.2}]  # its own words stay


def test_syllables_become_words_and_lines():
    part = Part("Voice", [ScoreNote(k, 0.9, 60, lyric=w) for k, w in enumerate(["mor-", "ning", "light", "", "a-", "gain"])], lines={0.0, 4.0})
    words = written.vocals([part], clock([([0, 6], [0, 6])]), 0, {}, "sheet music")["lyrics"]
    assert [(w["text"], w["t"], w["line"]) for w in words] == [("morning", 0.0, 0), ("light", 2.0, 0), ("again", 4.0, 1)]
    assert words[0]["d"] == pytest.approx(1.9) and words[1]["d"] == pytest.approx(1.9)  # held over the note with no word


def test_bars_of_every_kind():
    s = Score(parts=[Part("x", [ScoreNote(0, 9.5, 60)])], meters=[(0.0, 6, 8), (3.0, 7, 8), (6.5, 3, 4)])
    beats, downs = written.beats_of(s)
    assert downs == [0.0, 3.0, 6.5] and beats == [0.0, 1.5, 3.0, 3.5, 4.0, 4.5, 5.0, 5.5, 6.0, 6.5, 7.5, 8.5]


def test_a_file_without_bars_uses_the_ones_heard():
    s = Score(parts=[Part("x", [ScoreNote(k, 1, 60) for k in range(32)])])
    old = {"tempo": {"beats": [k * 0.5 for k in range(40)], "downbeats": [1.0 + 2 * k for k in range(9)], "beatsPerBar": 4}}
    tempo = written.new_bars(old, s, clock([([0, 32], [0.02, 16.02])], 20.0))
    assert tempo["downbeats"][:3] == [1.02, 3.02, 5.02] and tempo["beatsPerBar"] == 4
    assert tempo["beats"][-1] == 19.5 and np.all(np.diff(tempo["beats"]) > 0.4)  # the old beats after the score ends


def test_pads_play_the_new_hits_with_the_old_sounds():
    sounds = [{"key": "kick", "id": "d0", "group": "drums"}, {"key": "hihat", "id": "d1", "group": "drums"}, {"key": "chord:Am", "id": "c0", "group": "chords"}]
    chart = {"pads": {"sounds": sounds, "notes": [{"t": 1, "pad": "d0", "diff": 1}, {"t": 2, "pad": "c0", "diff": 4}]},
             "tracks": {"drums": {"notes": [{"t": 3, "piece": "kick", "diff": 1}, {"t": 4, "piece": "hihat-open", "diff": 1}, {"t": 5, "piece": "tom1", "diff": 1}]}}}
    written.move_pads(chart, {"drums"})
    assert [(e["t"], e["pad"], e["diff"]) for e in chart["pads"]["notes"]] == [(2, "c0", 4), (3, "d0", 1), (4, "d1", 2)]


@pytest.mark.parametrize("name,bpm", [("a.mid", 120.0), ("a.musicxml", 100.0)])
def test_a_file_that_doesnt_say_how_fast(tmp_path, name, bpm):
    notes = [note(0, 60 + k % 5, k * 480, 480) for k in range(16)]
    written_notes = "".join(f"<note><pitch><step>{'CDEF'[k % 4]}</step><octave>4</octave></pitch><duration>1</duration></note>" for k in range(4))
    (tmp_path / "a.mid").write_bytes(midi([[e for n in notes for e in n]]))
    (tmp_path / "a.musicxml").write_text(
        '<score-partwise><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">'
        + "".join(f'<measure number="{b}">{"<attributes><divisions>1</divisions></attributes>" if b == 1 else ""}{written_notes}</measure>' for b in range(1, 5))
        + "</part></score-partwise>")
    chart = written.make_song(tmp_path / name, tmp_path / "song")
    assert chart["tempo"]["bpm"] == pytest.approx(bpm, abs=0.1)
    times = [n["t"] for n in chart["tracks"]["keys"]["notes"]]
    assert len(times) == 16 and times[4] - times[0] == pytest.approx(4 * 60 / bpm, abs=0.01)


def test_choosing_parts(tmp_path, capsys):
    s = tune("A")
    file = tmp_path / "x.mid"
    file.write_bytes(to_midi(s, 100.0))
    assert main(["notes", str(file)]) == 0
    about = json.loads(capsys.readouterr().out)
    assert about["suggest"] == {"guitar": [1], "bass": [2], "drums": [3], "vocals": [0]} and about["parts"][0]["lyrics"] == 20
    for bad in ({"tuba": [0]}, {"bass": [9]}, {}):
        with pytest.raises(ValueError):
            written.choice(read_score(file), bad)
