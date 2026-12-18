"""Time signatures, tempo changes and verse/chorus names on synthetic songs with known answers."""

import librosa
import numpy as np
import pytest

import synth
from riffline.engine.analysis import detect_meter, find_bars, local_tempo, meter_from_downbeats, track_beats, HOP
from riffline.engine.structure import number_names, structure_sections

POP = [("Intro", 2, "intro", 0.2), ("Verse", 8, "verse", 0.3), ("Chorus", 8, "chorus", 0.9),
       ("Verse", 8, "verse", 0.3), ("Chorus", 8, "chorus", 0.9), ("Bridge", 4, "bridge", 0.5),
       ("Chorus", 8, "chorus", 0.9), ("Outro", 4, "intro", 0.2)]
POP_NAMES = ["Intro", "Verse 1", "Chorus 1", "Verse 2", "Chorus 2", "Bridge", "Chorus 3", "Outro"]


def beat_f_measure(truth, found, window=0.07):
    """F-measure of found beats against true ones (each true beat matched once, within ±70 ms)."""
    truth, found = np.asarray(truth, dtype=float), np.asarray(found, dtype=float)
    if not len(truth) or not len(found):
        return 0.0
    used = np.zeros(len(found), dtype=bool)
    hits = 0
    for t in truth:
        free = np.flatnonzero(~used & (np.abs(found - t) <= window))
        if len(free):
            used[free[np.argmin(np.abs(found[free] - t))]] = True
            hits += 1
    precision, recall = hits / len(found), hits / len(truth)
    return 0.0 if hits == 0 else 2 * precision * recall / (precision + recall)


def features(y, beats):
    """What the pipeline gives the structure step: beat-synchronous chroma,
    loudness and tone colour, and the harmonic change used to find bars."""
    sr = synth.SR
    chroma = librosa.feature.chroma_cqt(y=y, sr=sr, hop_length=HOP, fmin=librosa.note_to_hz("C2"), n_octaves=6)
    frames = librosa.time_to_frames(beats, sr=sr, hop_length=HOP)
    frames = frames[(frames > 0) & (frames < chroma.shape[1])]
    cs = librosa.util.sync(chroma, frames, aggregate=np.median)
    rms = librosa.feature.rms(y=y, hop_length=HOP)[0][: chroma.shape[1]]
    loud = 20 * np.log10(librosa.util.sync(rms[None, :], frames, aggregate=np.mean)[0] + 1e-6)
    mfcc = librosa.feature.mfcc(y=y, sr=sr, n_mfcc=13, hop_length=HOP)[1:, : chroma.shape[1]]
    tone = librosa.util.sync(mfcc, frames, aggregate=np.mean)
    times = np.concatenate([[0.0], librosa.frames_to_time(frames, sr=sr, hop_length=HOP)])[: cs.shape[1]]
    unit = cs / (np.linalg.norm(cs, axis=0, keepdims=True) + 1e-9)
    change = (1.0 - np.sum(unit[:, 1:] * unit[:, :-1], axis=0))[: len(beats)]
    return times, cs, loud, tone, change


def analyse(plan, beats_per_bar=4, bpm=100.0):
    y, truth = synth.song(plan, beats_per_bar=beats_per_bar, bpm=bpm)
    _, beats = track_beats(y, synth.SR)
    times, cs, loud, tone, change = features(y, beats)
    downbeats, per_bar = find_bars(beats, librosa.effects.percussive(y), synth.SR, harmonic_change=change)
    sections = structure_sections(downbeats, len(y) / synth.SR, times, cs, loud, per_bar, timbre=tone)
    return truth, beats, downbeats, per_bar, sections


def starts_match(found, truth, tol=0.1):
    """Every section after the first starts where the truth's does."""
    return all(abs(f["start"] - t["start"]) <= tol for f, t in zip(found[1:], truth[1:]))


@pytest.mark.parametrize("per_bar,bpm", [(4, 100.0), (3, 120.0)])
def test_meter_and_sections(per_bar, bpm):
    truth, beats, downbeats, found_per_bar, sections = analyse(POP, per_bar, bpm)
    assert found_per_bar == per_bar
    assert beat_f_measure(np.asarray(truth["beats"]), beats) > 0.97
    # Bars start where the truth's do (the tracker may skip the very first one).
    assert all(np.min(np.abs(np.asarray(truth["downbeats"]) - d)) < 0.06 for d in downbeats)
    assert sections is not None
    assert [s["name"] for s in sections] == POP_NAMES
    assert starts_match(sections, truth["sections"])
    assert sections[0]["start"] == 0.0
    assert all(a["end"] == b["start"] for a, b in zip(sections, sections[1:]))  # no gaps or overlaps


def test_chorus_with_the_verse_chords_is_told_apart_by_its_sound():
    plan = [("Verse", 8, "verse", 0.2), ("Chorus", 8, "verse", 0.95), ("Verse", 8, "verse", 0.2),
            ("Chorus", 8, "verse", 0.95)]
    truth, _, _, _, sections = analyse(plan)
    assert [s["name"] for s in sections] == ["Verse 1", "Chorus 1", "Verse 2", "Chorus 2"]
    assert starts_match(sections, truth["sections"])


def test_a_song_that_never_changes_keeps_bar_numbers():
    _, _, _, _, sections = analyse([("Verse", 16, "verse", 0.3), ("Verse", 16, "verse", 0.3)])
    assert sections is None


def test_tempo_change_is_followed():
    plan = [("A", 12, "verse", 0.4, 96.0), ("B", 12, "chorus", 0.6, 132.0)]
    y, truth = synth.song(plan)
    _, beats = track_beats(y, synth.SR)
    assert beat_f_measure(np.asarray(truth["beats"]), beats) > 0.95
    # A steady song keeps the single-tempo tracker.
    steady, _ = synth.song([("A", 24, "verse", 0.4)])
    env = librosa.onset.onset_strength(y=steady, sr=synth.SR, hop_length=HOP)
    assert local_tempo(env, synth.SR, 100.0) is None


def test_detect_meter_needs_a_clear_pattern():
    rng = np.random.default_rng(1)
    assert detect_meter(rng.random(96)) == 4  # no accent pattern: assume 4/4
    waltz = np.tile([3.0, 0.2, 0.4], 32)
    assert detect_meter(waltz) == 3
    assert detect_meter(np.tile([3.0, 0.2, 1.5, 0.2], 24)) == 4
    assert detect_meter(waltz[:12]) == 4  # too short to tell


def test_meter_from_downbeats():
    beats = np.arange(0, 60, 0.5)
    assert meter_from_downbeats(beats, beats[::3]) == 3
    assert meter_from_downbeats(beats, beats[::4]) == 4
    # One odd bar doesn't change the song's meter.
    downs = np.concatenate([beats[0:16:4], beats[18:80:4]])
    assert meter_from_downbeats(beats, downs) == 4
    assert meter_from_downbeats(beats, beats[:1]) == 4


def test_number_names():
    assert number_names(["Intro", "Verse", "Chorus", "Verse", "Chorus", "Bridge", "Chorus", "Outro"]) == POP_NAMES
    assert number_names(["Verse", "Bridge", "Verse", "Bridge"]) == ["Verse 1", "Bridge 1", "Verse 2", "Bridge 2"]


def test_a_low_note_is_not_a_kick():
    """A kick's sound drops into its low thud; a low guitar or bass note stays at its pitch."""
    from riffline.engine.drums import _pitched_low_note

    sr = synth.SR
    pad = np.zeros(int(0.1 * sr))
    kick = np.concatenate([pad, synth.demo.kick(0.4)])
    power_chord = np.concatenate([pad, sum(synth.demo.tone(m, 0.5, 12, 1.0, 2.5) for m in (38, 45, 50))])
    assert not _pitched_low_note(kick, sr, 0.1)
    assert _pitched_low_note(power_chord, sr, 0.1)
