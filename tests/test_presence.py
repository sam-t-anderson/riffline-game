"""Parts nobody plays, and notes that only leaked in from another instrument."""
import numpy as np
import pytest

from riffline.engine import pipeline
from riffline.engine.notes import Note
from riffline.engine.pipeline import Options, analyze
from riffline.engine.presence import Presence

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
