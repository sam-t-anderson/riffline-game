import numpy as np
import pytest

from riffline.engine.analysis import detect_key, difficulty_levels
from riffline.engine.chords import voice_bass, voice_guitar, voice_keys
from riffline.engine.fretting import assign_frets, infer_tuning
from riffline.engine.instruments import GUITAR_TUNINGS, tuning_by_id
from riffline.engine.theory import KK_MAJOR, KK_MINOR, ChordName, midi_name, name_chord, name_to_pc

E_STD = GUITAR_TUNINGS[0].strings


@pytest.mark.parametrize("pitches,expected", [
    ([60, 64, 67], "C"),
    ([57, 60, 64], "Am"),
    ([43, 47, 50, 53], "G7"),
    ([40, 47, 52], "E5"),
    ([52, 55, 60], "C/E"),
    ([62, 65, 69, 72], "Dm7"),
    ([62, 67, 69], "Dsus4"),
])
def test_name_chord(pitches, expected):
    assert name_chord(pitches).name() == expected


def test_name_chord_rejects_single_notes():
    assert name_chord([60]) is None
    assert name_chord([60, 72]) is None


def test_note_names():
    assert midi_name(60) == "C4"
    assert midi_name(40) == "E2"
    assert midi_name(70, flats=True) == "Bb4"
    assert name_to_pc("Bb") == 10 and name_to_pc("F#") == 6


@pytest.mark.parametrize("tonic,mode", [(4, "minor"), (7, "major"), (2, "minor"), (10, "major")])
def test_detect_key_from_profile(tonic, mode):
    profile = np.roll(KK_MINOR if mode == "minor" else KK_MAJOR, tonic)
    key = detect_key(np.asarray(profile))
    assert key["mode"] == mode and name_to_pc(key["tonic"]) == tonic


def test_open_e_major_shape():
    frets, midi = voice_guitar(ChordName(4, ""), E_STD)
    assert frets == (0, 2, 2, 1, 0, 0)
    assert midi == (40, 47, 52, 56, 59, 64)


def test_guitar_voicing_follows_tuning():
    drop_d = tuning_by_id("guitar", "drop-d").strings
    frets, midi = voice_guitar(ChordName(2, "5"), drop_d)
    assert frets[:3] == (0, 0, 0)  # one-finger (open) D5 in Drop D
    assert {m % 12 for m in midi} == {2, 9}


def test_bass_and_keys_voicings():
    frets, midi = voice_bass(ChordName(7, ""), (28, 33, 38, 43))
    assert midi == (43,) and frets == (None, None, None, 0)
    assert voice_keys(ChordName(0, "")) == (48, 60, 64, 67)


def test_frets_prefer_one_position():
    # A minor pentatonic run from the 5th fret.
    pitches = [45, 48, 50, 52, 55, 57, 60]
    times = [i * 0.25 for i in range(len(pitches))]
    result = assign_frets(times, pitches, E_STD)
    frets = [f for _, f in result.positions]
    assert max(frets) - min(f for f in frets if f > 0) <= 3


def riff(notes, step=0.25):
    return [i * step for i in range(len(notes))], notes


def test_infer_e_standard():
    times, pitches = riff([40, 43, 45, 40, 43, 46, 45, 40, 43, 45, 43, 40] * 4)
    assert infer_tuning("guitar", times, pitches)[0].tuning.id == "e-standard"


def test_infer_drop_d():
    # Low D power chords: D5, F5, G5.
    times, pitches = [], []
    for i, root in enumerate([38, 38, 41, 43, 38, 38, 41, 36 + 2] * 4):
        for p in (root, root + 7, root + 12):
            times.append(i * 0.3)
            pitches.append(p)
    assert infer_tuning("guitar", times, pitches)[0].tuning.id == "drop-d"


def test_infer_half_step_down():
    times, pitches = riff([39, 42, 44, 39, 42, 45, 44, 39, 42, 44, 42, 39] * 4)
    assert infer_tuning("guitar", times, pitches)[0].tuning.id == "eb-standard"


def test_difficulty_levels():
    beats = np.arange(0, 8, 0.5)
    times = [0.0, 0.25, 0.5, 0.625, 0.8]
    assert difficulty_levels(times, beats) == [1, 2, 1, 3, 4]
