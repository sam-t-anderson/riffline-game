"""Rapped and spoken vocals: the rhythm is found, and singing is left alone."""
import numpy as np
import pytest

from riffline.engine import lyrics
from riffline.engine.notes import VOICE_HOP, VOICE_SR, Note, transcribe_vocals
from riffline.engine.pipeline import Options, Words, find_words, vocals_track
from riffline.engine.speech import transcribe_speech
from riffline.engine.voices import LISTENER
from test_vocals import SR, sung


def spoken(starts, total, seed=3, sr=SR):
    """A voice talking: each syllable a vowel-like buzz whose pitch slides, after a short hiss."""
    rng = np.random.default_rng(seed)
    out = np.zeros(int(total * sr))
    for start in starts:
        n = int(0.16 * sr)
        t = np.arange(n) / sr
        f0 = rng.uniform(170, 230) * 2 ** (np.linspace(0, rng.choice([-5, -4, 4, 5]), n) / 12)
        phase = 2 * np.pi * np.cumsum(f0) / sr
        formants = rng.uniform(450, 800), rng.uniform(1100, 2200)
        voice = np.zeros(n)
        for h in range(1, 20):
            f = h * 200.0
            voice += np.sin(h * phase) * (np.exp(-((f - formants[0]) / 200) ** 2) + 0.6 * np.exp(-((f - formants[1]) / 250) ** 2) + 0.05)
        shape = np.minimum(1, t / 0.025) * np.minimum(1, (t[-1] - t) / 0.05)
        i = int(start * sr)
        out[i:i + n] += 0.15 * voice * shape
        hiss = int(0.03 * sr)
        out[i - hiss:i] += rng.normal(0, 0.01, hiss)
    return out


STARTS = [0.5 + 0.22 * i for i in range(12)] + [3.8 + 0.18 * i for i in range(14)]


def test_rap_becomes_syllables_in_time():
    y = spoken(STARTS, 7.0)
    kept, found = transcribe_speech(y, SR, transcribe_vocals(y, SR))
    assert kept == []
    assert len(found) == pytest.approx(len(STARTS), abs=1)
    lag = [min((f["t"] - s for f in found), key=abs) for s in STARTS]
    assert max(abs(x) for x in lag) < 0.05, lag
    assert all(a["t"] + a["d"] <= b["t"] for a, b in zip(found, found[1:]))


@pytest.mark.parametrize("seconds", [0.6, 0.22, 0.13])
def test_singing_is_never_taken_for_speech(seconds):
    """Slow, quick and very quick melodies: the notes stay exactly as they were."""
    scale = [60, 62, 64, 65, 67, 69, 71, 72]
    vibrato = 0.4 if seconds > 0.2 else 0.1  # a cycle takes ~0.18 s: very quick notes have no room for one
    y = sung([(scale[i * 3 % 8], seconds) for i in range(int(6 / seconds))], vibrato=vibrato)
    notes = transcribe_vocals(y, SR)
    kept, found = transcribe_speech(y, SR, notes)
    assert kept == notes and found == []


def test_how_fast_the_words_come_tells_too():
    """Two phrases that hold their pitch 60% of the time: the slower one is just sung, the quicker just rapped."""
    y = spoken(STARTS, 7.0)
    frames = VOICE_SR / VOICE_HOP
    at = np.arange(int(7.0 * frames)) / frames % 0.5
    pitch = 60.0 + np.maximum(0.0, at - 0.28) * 40.0

    def found(said, pitch=pitch):
        return {"quick" if s["t"] > 3.5 else "slow" for s in transcribe_speech(y, SR, [], pitch, said)[1]}
    assert found(0) == {"quick"}, "without words, it goes by the sound alone"
    assert found(15) == {"quick"}, "nor do three syllables a second change anything"
    assert found(30) == {"slow", "quick"}, "a song full of words is rap"
    assert found(6) == set(), "one with few is sung"
    assert found(1) == {"quick"}, "one syllable isn't all that's said: a line that names the writer, or hardly any was heard"
    steady = 60.0 + np.maximum(0.0, at - 0.42) * 40.0
    assert found(30, steady) == set(), "however many words there are, a tune is a tune"


def test_a_shout_or_two_does_not_make_a_song_rap():
    song = sung([(67, 0.5), (69, 0.4), (72, 0.9), (69, 0.6)] * 12)
    y = np.concatenate([song, np.zeros(SR), spoken(STARTS[:5], 2.0)])
    notes = transcribe_vocals(y, SR)
    assert transcribe_speech(y, SR, notes) == (notes, [])


def test_a_rapped_verse_then_a_sung_hook():
    hook = sung([(67, 0.6), (69, 0.6), (72, 0.9), (69, 0.6)])
    y = np.concatenate([spoken(STARTS[:12], 4.0), hook])
    kept, found = transcribe_speech(y, SR, transcribe_vocals(y, SR))
    assert [n.midi for n in kept] == [67, 69, 72, 69]
    assert len(found) == pytest.approx(12, abs=1) and found[-1]["t"] < 3.5


def test_drums_and_noise_in_the_stem_are_not_a_voice():
    rng = np.random.default_rng(1)
    y = np.zeros(5 * SR)
    for k in range(20):
        i, n = int(k * 0.25 * SR), int(0.1 * SR)
        y[i:i + n] += rng.normal(0, 0.3, n) * np.exp(-np.arange(n) / SR / 0.03)
    assert transcribe_speech(y, SR, []) == ([], [])
    assert transcribe_speech(rng.normal(0, 0.02, 4 * SR), SR, [])[1] == []
    assert transcribe_speech(np.zeros(SR), SR, []) == ([], [])


def test_lyrics_line_up_with_rapped_syllables(tmp_path):
    words = tmp_path / "song.txt"
    words.write_text("one two three\nfour", encoding="utf-8")
    syllables = [{"t": 1.0 + 0.25 * i, "d": 0.15, "vel": 0.8} for i in range(3)] + [{"t": 4.0, "d": 0.2, "vel": 0.8}]
    found = find_words(tmp_path / "x.wav", {}, Options(lyrics=str(words)))
    track = vocals_track([], found, 6.0, syllables)
    assert track["source"] == "speech" and track["notes"] == [] and track["spoken"] == syllables
    assert found.said() == 4, "four syllables, and it would hear nine in ten of them"
    assert track["listener"] == LISTENER, "nothing to hear better, with nothing sung either"
    assert Words(found.lines, "provided", [[1.0, "one"], [1.2, "banana"], [2.0, "banana"]]).said() == 7, "what was heard counts"
    assert Words(found.lines, "provided", [[1.0, "one"]]).said() == 4, "...unless it's little of what there is"
    twice = lyrics.parse("[00:01.00]un dos tres\n[00:01.00]one two three\n[00:04.00]cuatro\n[00:04.00]four")
    assert Words(twice, "lrc file").said() == 4, "five syllables: a translation isn't sung"
    assert [(w["text"], w["t"]) for w in track["lyrics"]] == [("one", 1.0), ("two", 1.25), ("three", 1.5), ("four", 4.0)]
    melody_only = vocals_track([Note(1.0, 0.5, 60)], Words(), 6.0)
    assert "spoken" not in melody_only
