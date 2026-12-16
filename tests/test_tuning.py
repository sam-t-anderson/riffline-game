"""Fixes that came from checking the engine against real recordings."""
import numpy as np

from riffline.engine.analysis import _regularise, fix_half_beat_slips, refine_relative_key
from riffline.engine.chords import ChordSegment
from riffline.engine.theory import ChordName, name_to_pc

SR = 22050


def kick_track(times, length):
    y = np.zeros(int(length * SR), dtype=np.float32)
    burst = np.sin(2 * np.pi * 60 * np.arange(int(0.12 * SR)) / SR) * np.exp(-np.arange(int(0.12 * SR)) / (0.03 * SR))
    for t in times:
        i = int(t * SR)
        y[i:i + len(burst)] += burst[: len(y) - i]
    return y


def test_half_beat_slip_is_moved_back_onto_the_kick():
    beats = np.arange(0.0, 30.0, 0.5)
    # The tracker followed the off-beat from 10 s to 20 s; the kick stayed on the beat.
    tracked = np.where((beats >= 10) & (beats < 20), beats + 0.25, beats)
    fixed = fix_half_beat_slips(tracked, kick_track(beats, 31), SR)
    assert np.max(np.abs(fixed - beats[: len(fixed)])) < 0.03
    assert abs(len(fixed) - len(beats)) <= 1


def test_syncopated_kicks_leave_the_grid_alone():
    beats = np.arange(0.0, 30.0, 0.5)
    # A rock pattern: kicks on beats 1 and 3, plus the "and" of 3 in every bar.
    kicks = [b for k, b in enumerate(beats) if k % 4 in (0, 2)] + [b + 0.25 for k, b in enumerate(beats) if k % 4 == 2]
    assert np.array_equal(fix_half_beat_slips(beats, kick_track(kicks, 31), SR), beats)


def test_regularise_fills_gaps_and_drops_doubles():
    beats = np.array([0.0, 0.5, 1.0, 2.0, 2.5, 2.7, 3.0, 3.5])
    out = _regularise(beats)
    assert np.allclose(out, [0.0, 0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5])


def chords_at(names, bar=2.0):
    def chord(n):
        minor = n.endswith("m")
        return ChordName(name_to_pc(n[:-1] if minor else n), "m" if minor else "")
    return [ChordSegment(i * bar, bar, chord(n)) for i, n in enumerate(names)]


def test_relative_minor_wins_when_phrases_start_on_it():
    key = {"tonic": "D", "mode": "major", "name": "D major", "confidence": 0.8, "alternatives": []}
    progression = ["Bm", "G", "D", "A"] * 8  # a B minor song whose phrases all start on Bm
    downbeats = np.arange(0.0, 64.0, 2.0)
    out = refine_relative_key(key, chords_at(progression), downbeats)
    assert out["name"] == "B minor" and out["mode"] == "minor"


def test_key_stays_when_phrases_start_on_its_tonic():
    key = {"tonic": "C", "mode": "major", "name": "C major", "confidence": 0.8, "alternatives": []}
    progression = ["C", "G", "Am", "F"] * 8
    out = refine_relative_key(key, chords_at(progression), np.arange(0.0, 64.0, 2.0))
    assert out is key
