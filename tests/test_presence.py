"""Parts nobody plays, and notes that only leaked in from another instrument or are still ringing."""
import numpy as np
import pytest

from riffline.engine import pipeline
from riffline.engine.notes import Note
from riffline.engine.pipeline import Options, analyze
from riffline.engine.presence import Presence, Struck

SR = 22050


def tone(level_db, seconds=20.0, hz=220.0):
    return 10 ** (level_db / 20) * np.sin(2 * np.pi * hz * np.arange(int(seconds * SR)) / SR)


def test_tells_playing_from_leakage():
    rng = np.random.default_rng(1)
    quiet_start = tone(-20)
    quiet_start[: 8 * SR] = tone(-62, 8)  # comes in at eight seconds: before that, the others leak in
    stems = {"bass": tone(-12, hz=80), "guitar": quiet_start, "vocals": rng.normal(0, 10 ** (-65 / 20), 20 * SR), "keys": np.zeros(20 * SR)}
    playing = Presence(stems, sum(stems.values()), SR)
    assert [playing.absent(name) for name in stems] == [False, False, True, True]
    assert not playing.absent("drums")  # no such stem: nothing to tell by
    notes = [Note(t, 0.4, 60, 0.8) for t in (1.0, 5.0, 9.0, 15.0)]
    assert [n.t for n in playing.heard("guitar", notes)] == [9.0, 15.0]
    assert playing.heard("vocals", notes) == [] and playing.heard("bass", notes) == notes and playing.heard("drums", notes) == notes
    spoken = [{"t": 2.0, "d": 0.2}, {"t": 12.0, "d": 0.2}]
    assert playing.heard("guitar", spoken, lambda s: s["t"], lambda s: s["d"]) == spoken[1:]


def test_a_part_that_plays_once_is_there():
    once = np.zeros(60 * SR)
    once[30 * SR: 34 * SR] = tone(-15, 4)  # a four-second solo in a minute
    playing = Presence({"guitar": once}, tone(-12, 60, 80) + once, SR)
    assert not playing.absent("guitar") and len(playing.heard("guitar", [Note(31.0, 0.5, 60, 0.8)])) == 1


def test_soft_hits_belong_to_the_beat_around_them():
    drums = np.zeros(20 * SR)
    for t in np.arange(10, 20, 1.0):  # the drummer comes in at ten seconds: a kick every second
        drums[int(t * SR): int((t + 0.1) * SR)] = tone(-10, 0.1, 60)
    playing = Presence({"drums": drums + tone(-70)}, tone(-12, hz=200) + drums, SR)
    hats = [Note(t, 0.0, 42, 0.3) for t in (2.5, 5.5, 12.5, 16.5)]
    assert [h.t for h in playing.heard("drums", hats, around=1.0)] == [12.5, 16.5] and playing.heard("drums", hats) == []


def test_an_offset_is_silence():
    playing = Presence({"vocals": np.full(10 * SR, 0.02)}, tone(-12, 10), SR)
    assert playing.absent("vocals")


@pytest.mark.slow
def test_an_instrumental_has_no_singer(tmp_path, monkeypatch):
    """Separating always gives a vocals part: here, the faint remains of the others."""
    import synth
    import soundfile as sf

    audio, _ = synth.song([("Verse", 6, "verse", 0.6)])
    path = tmp_path / "instrumental.wav"
    sf.write(path, audio, synth.SR)

    def separated(stereo, sr):
        rest = np.zeros_like(stereo)
        return {"bass": stereo, "drums": stereo, "guitar": stereo * 0.0008, "keys": rest, "vocals": stereo * 0.0012, "other": stereo}

    monkeypatch.setattr(pipeline, "demucs_available", lambda: True)
    monkeypatch.setattr(pipeline, "separate_demucs", separated)
    for name in ("beat_this_available", "chordia_available", "basic_pitch_available", "transkun_available"):
        monkeypatch.setattr(pipeline, name, lambda: False)
    chart = analyze(path, tmp_path / "out", Options(write_audio=False))
    assert chart["analysis"]["separation"].startswith("demucs")
    assert "vocals" not in chart["tracks"] and chart["tracks"]["guitar"]["source"] == "chords"
    assert chart["tracks"]["bass"]["notes"] and chart["tracks"]["drums"]["notes"]


def plucked(*notes, seconds=8.0):
    """(start, midi, dB, seconds until the player stops it) each."""
    out = np.zeros(int(seconds * SR))
    for start, midi, db, held in notes:
        t = np.arange(int(held * SR)) / SR
        hz = 440.0 * 2 ** ((midi - 69) / 12)
        sound = sum(np.sin(2 * np.pi * hz * k * t) / k ** 2 for k in range(1, 5)) * np.exp(-t / 1.5) * np.minimum(1, (held - t) / 0.02)
        a = int(start * SR)
        out[a: a + len(sound)] += (10 ** (db / 20) * sound)[: len(out) - a]
    return out


def test_only_what_was_struck_in_a_part_is_its_own():
    piano = plucked((1.0, 52, -12, 2.0), (4.5, 64, -12, 1.0))
    guitar = plucked((2.0, 57, -12, 3.0), (6.0, 57, -12, 1.5)) + 0.03 * piano  # (some of the piano is left in it)
    ear = Struck({"guitar": guitar, "keys": piano}, SR)
    leaked, faint_octave, from_nowhere = Note(1.0, 1.0, 52, 0.8), Note(6.0, 0.5, 69, 0.3), Note(4.0, 0.5, 57, 0.8)
    kept = ear.guitar([leaked, Note(2.0, 1.0, 57, 0.8), from_nowhere, Note(6.0, 1.0, 57, 0.8), faint_octave])
    assert [(n.t, n.midi) for n in kept] == [(2.0, 57), (6.0, 57)]


@pytest.mark.parametrize("midi", [40, 52, 64])
def test_a_riff_on_one_string_keeps_its_notes(midi):
    """Struck nine times a second a string never gets quiet in between, so hardly any of it is louder than what came before."""
    times = np.arange(1.0, 5.0, 1 / 9)
    level = np.random.default_rng(3).normal(-12, 1, len(times))
    riff = plucked(*[(t, midi, db, 1 / 9) for t, db in zip(times, level)])
    ear = Struck({"guitar": riff, "keys": plucked((1.0, 60, -12, 2.0))}, SR)
    assert len(ear.guitar([Note(float(t), 1 / 9, midi, 0.8) for t in times])) == len(times)
    # What leaked in isn't a riff, however often it's heard.
    ear = Struck({"guitar": 0.03 * riff + plucked((6.0, 70, -12, 1.0)), "keys": riff}, SR)
    assert ear.guitar([Note(float(t), 1 / 9, midi, 0.8) for t in times]) == []


def test_two_listeners_for_the_keys():
    """What the piano model misses counts when it's plain to see, and only once when both hear it."""
    keys = plucked((1.0, 60, -12, 1.5), (3.0, 64, -12, 1.5), (5.0, 67, -40, 1.5))
    ear = Struck({"keys": keys, "guitar": plucked((6.0, 50, -12, 1.0))}, SR)
    piano = [Note(1.0, 0.8, 60, 0.6), Note(1.8, 0.6, 60, 0.6)]  # (the second is the first, ringing on)
    others = [Note(1.02, 1.4, 60, 0.6), Note(3.0, 1.4, 64, 0.6), Note(3.5, 0.9, 64, 0.6), Note(5.0, 1.4, 67, 0.6), Note(6.0, 1.0, 50, 0.6)]
    kept = ear.keys(piano, others)
    assert [(n.t, n.midi) for n in kept] == [(1.0, 60), (3.0, 64)]
    assert [n.d for n in kept] == pytest.approx([1.4, 1.4])  # each is one long note
    assert ear.keys([], []) == [] and ear.guitar([Note(7.99, 0.2, 60, 0.8), Note(30.0, 0.2, 60, 0.8), Note(1.0, 0.2, 5, 0.8)]) == []


@pytest.mark.parametrize("alone", [False, True])
def test_a_songs_notes_are_checked_against_its_parts(alone, tmp_path, monkeypatch):
    """Not in a recording of one instrument, which has no others' leftovers in it."""
    import soundfile as sf

    piano = plucked((1.0, 52, -12, 2.0), (4.5, 64, -12, 1.0)) * (0.03 if alone else 1.0)
    guitar = plucked((2.0, 57, -12, 3.0), (6.0, 57, -12, 1.5)) + (0.0 if alone else 0.03) * piano
    stems = {"guitar": guitar, "keys": piano, "drums": plucked((0.5, 30, -30, 0.1))}
    for name, sound in {**stems, "song": sum(stems.values())}.items():
        sf.write(tmp_path / f"{name}.wav", sound, SR)
    monkeypatch.setattr(pipeline, "basic_pitch_available", lambda: True)
    monkeypatch.setattr(pipeline, "transkun_available", lambda: False)
    monkeypatch.setattr(pipeline, "transcribe_basic_pitch", lambda *_, **__: [
        Note(1.0, 1.0, 52, 0.8), Note(2.0, 1.0, 57, 0.8), Note(3.5, 1.0, 57, 0.8), Note(6.0, 1.0, 57, 0.8)])
    chart = analyze(tmp_path / "song.wav", tmp_path / "out", Options(
        write_audio=False, beats="builtin", chords="builtin", instruments=("guitar", "keys"),
        stems={name: str(tmp_path / f"{name}.wav") for name in stems}))
    assert [n["t"] for n in chart["tracks"]["guitar"]["notes"]] == ([2.0, 3.5, 6.0] if alone else [2.0, 6.0])
    if not alone:
        assert [n["midi"] for n in chart["tracks"]["keys"]["notes"]] == [52]
