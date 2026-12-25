"""The measurement tool (riffline evaluate) and the engine pieces it measures."""
import json

import numpy as np
import pytest

from riffline.engine.notes import Note, drop_octave_ghosts
from riffline.engine.theory import parse_chord_label


@pytest.mark.parametrize("label, name", [
    ("B:maj", "B"), ("Ab:dim", "Abdim"), ("C#:min7", "C#m7"), ("E:maj/3", "E/G#"), ("A:min/b3", "Am/C"),
    ("G:sus4(b7)", "G7sus4"), ("D:hdim7", "Dm7b5"), ("Bb:maj6", "Bb6"), ("C:min/5", "Cm/G"),
])
def test_chord_labels(label, name):
    assert parse_chord_label(label).name(flats="b" in name) == name


def test_no_chord_label():
    assert parse_chord_label("N") is None and parse_chord_label("") is None


def test_octave_ghosts_are_dropped_but_real_octaves_stay():
    bass = Note(1.0, 0.5, 40, 0.9)
    ghost = Note(1.01, 0.4, 52, 0.5)  # its overtone, quieter, inside it
    loud_octave = Note(2.0, 0.5, 64, 0.9)
    root = Note(2.0, 0.5, 52, 0.6)  # an octave below a louder note: both are played
    kept = drop_octave_ghosts([bass, ghost, root, loud_octave])
    assert ghost not in kept and bass in kept and loud_octave in kept and root in kept


# ---- metrics --------------------------------------------------------------------------------------

mir_eval = pytest.importorskip("mir_eval")
from riffline.evaluation import metrics  # noqa: E402
from riffline.evaluation.loaders import LOADERS  # noqa: E402


def test_perfect_chart_scores_full_marks():
    ref_notes = (np.array([[0.5, 1.0], [1.0, 1.5]]), np.array([40.0, 43.0]))
    chart = {"song": {"durationSec": 4.0},
             "tempo": {"bpm": 120.0, "beats": [0.5, 1.0, 1.5, 2.0], "downbeats": [0.5]},
             "key": {"name": "E minor"},
             "tracks": {"keys": {"chords": [{"t": 0.0, "d": 2.0, "root": "E", "quality": "min"},
                                            {"t": 2.0, "d": 2.0, "root": "C", "quality": "maj"}]},
                        "bass": {"notes": [{"t": 0.5, "d": 0.5, "midi": 40}, {"t": 1.0, "d": 0.5, "midi": 43}]},
                        "drums": {"notes": [{"t": 0.5, "piece": "kick"}, {"t": 1.0, "piece": "snare"}]}}}
    est_i, est_l = metrics.chart_chords(chart)
    assert metrics.chord_scores(np.array([[0, 2], [2, 4]]), ["E:min", "C:maj"], est_i, est_l)["chord_majmin"] == 1.0
    assert metrics.key_scores("E minor", "E minor")["key_exact"] == 1.0
    assert metrics.key_scores("E minor", "G major")["key_weighted"] == pytest.approx(0.3)
    assert metrics.tempo_scores(60.0, 120.0) == {"tempo_acc1": 0.0, "tempo_acc2": 1.0}
    notes = metrics.note_scores(*ref_notes, *metrics.chart_notes(chart, "bass"), "bass")
    assert notes["bass_f"] == 1.0 and notes["bass_game"] == 1.0
    drums = metrics.drum_scores({"kick": np.array([0.5]), "snare": np.array([1.0])}, metrics.chart_drums(chart))
    assert drums["drums_kick_f"] == 1.0 and drums["drums_snare_f"] == 1.0


def test_game_window_is_more_forgiving():
    ref = (np.array([[1.0, 1.5]]), np.array([60.0]))
    late = (np.array([[1.1, 1.6]]), np.array([60.0]))  # 100 ms late: a miss for research, a hit in the game
    scores = metrics.note_scores(*ref, *late, "keys")
    assert scores["keys_f"] == 0.0 and scores["keys_game"] == 1.0


def test_guitarset_loader(tmp_path):
    import soundfile as sf

    jams = {"annotations": [
        {"namespace": "note_midi", "data": [{"time": 0.5, "duration": 0.4, "value": 52.03}]},
        {"namespace": "beat_position", "data": [{"time": 0.0, "value": {"position": 1}},
                                                 {"time": 0.5, "value": {"position": 2}}]},
        {"namespace": "tempo", "data": [{"value": 120.0}]},
        {"namespace": "key_mode", "data": [{"value": "Eb:major"}]},
        {"namespace": "chord", "data": [{"time": 0.0, "duration": 2.0, "value": "D#:maj"}]},
        {"namespace": "chord", "data": [{"time": 0.0, "duration": 2.0, "value": "D#:sus2(7)/1"}]},
    ]}
    (tmp_path / "00_BN1-129-Eb_comp.jams").write_text(json.dumps(jams))
    sf.write(str(tmp_path / "00_BN1-129-Eb_comp_mic.wav"), np.zeros(4410, dtype=np.float32), 44100)
    ref = next(LOADERS["guitarset"](tmp_path))
    assert ref.genre == "latin" and ref.key == "Eb major" and ref.bpm == 120.0
    assert list(ref.downbeats) == [0.0] and ref.chords[1] == ["D#:maj"]  # the lead sheet, not the voicing
    assert list(ref.notes["guitar"][1]) == [52.0]


# ---- the torchaudio stand-in for the models ---------------------------------------------------------

def test_mel_filterbank_matches_librosa():
    pytest.importorskip("torch")
    import importlib.util
    import sys

    import librosa

    from riffline.engine import models

    if importlib.util.find_spec("torchaudio") is not None:
        pytest.skip("the real torchaudio is installed; the stand-in isn't used")
    sys.modules.pop("torchaudio", None)
    try:
        models._install_torchaudio_shim()
        ta = sys.modules["torchaudio"]
        for scale, htk in (("htk", True), ("slaney", False)):
            fb = ta.functional.melscale_fbanks(1025, 30.0, 11000.0, 128, 22050, norm=None, mel_scale=scale)
            ref = librosa.filters.mel(sr=22050, n_fft=2048, n_mels=128, fmin=30, fmax=11000, htk=htk, norm=None).T
            assert np.abs(fb.numpy() - ref).max() < 1e-4
    finally:
        sys.modules.pop("torchaudio", None)


def test_hybrid_adds_only_missing_hats():
    from riffline.engine.drums import DrumHit
    from riffline.engine.pipeline import add_missing_hats

    model = [DrumHit(1.0, "kick", 0.9), DrumHit(1.0, "hihat", 0.6), DrumHit(1.5, "snare", 0.8)]
    band = [DrumHit(1.01, "hihat", 0.5), DrumHit(1.25, "hihat", 0.4), DrumHit(1.5, "snare", 0.7)]
    out = add_missing_hats(model, band)
    hats = sorted(h.t for h in out if h.piece == "hihat")
    assert hats == [1.0, 1.25]  # the near-duplicate at 1.01 and the band snare are not added
    assert len([h for h in out if h.piece == "snare"]) == 1


def test_two_guitars_are_one_part(tmp_path, monkeypatch):
    """Tiny AAM has a file for each instrument: all the guitars' notes count, and a plain "Piano" is keys."""
    from types import SimpleNamespace as Made

    from riffline.evaluation import loaders

    files = {"ElectricGuitarLead": (1.0, 64), "AcousticGuitar": (2.0, 52), "Piano": (3.0, 60), "TenorSax": (4.0, 58)}
    for part in files:
        (tmp_path / f"0001_{part}.mid").touch()
    (tmp_path / "0001_mix.wav").touch()
    (tmp_path / "0001_beatinfo.arff").write_text("@DATA\n0.0,1,1,'Fmaj'\n0.5,1,2,'Fmaj'\n", encoding="utf-8")
    (tmp_path / "0001_segments.arff").write_text("@DATA\n0.0,'A',120,'Fmaj','[]','[]'\n", encoding="utf-8")

    def read(path):
        start, pitch = files[path.stem.split("_")[1]]
        return Made(instruments=[Made(notes=[Made(start=start, end=start + 0.5, pitch=pitch)])])
    monkeypatch.setattr(loaders, "_read_midi", read)
    [song] = loaders.tinyaam(tmp_path)
    assert {part: notes[1].tolist() for part, notes in song.notes.items()} == {"guitar": [64.0, 52.0], "keys": [60.0]}
