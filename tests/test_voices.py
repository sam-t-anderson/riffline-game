"""Two voices at once: the tune under a harmony, the harmony itself, and how notes are sung."""
import json

import numpy as np
import pytest

from riffline.engine.notes import join_slides, sung_notes, transcribe_vocals
from riffline.engine.speech import transcribe_speech
from riffline.engine.voices import LISTENER, SR, add_to_song, lead_and_harmony

TUNE = [(0.4, 0.5, 60), (0.95, 0.45, 62), (1.45, 0.9, 64), (2.4, 0.45, 65), (2.9, 0.45, 64), (3.4, 0.9, 62),
        (4.4, 0.45, 60), (4.9, 0.45, 64), (5.4, 1.2, 67), (6.7, 0.5, 65), (7.25, 0.5, 64), (7.8, 1.2, 60)]
THIRD = {60: 64, 62: 65, 64: 67, 65: 69, 67: 71}  # up two steps of C major


def voice(notes, total=9.5, level=1.0, seed=1, vib=0.3, scoop=0.0, fall=0.0):
    """Somebody singing: harmonics shaped by a vowel, vibrato that comes in late, a little drift."""
    rng = np.random.default_rng(seed)
    out = np.zeros(int(total * SR))
    for t, d, midi in notes:
        s = np.arange(int(d * SR)) / SR
        pitch = midi + vib * np.clip((s - 0.15) / 0.15, 0, 1) * np.sin(2 * np.pi * rng.normal(5.6, 0.2) * s + rng.uniform(0, 6))
        pitch = pitch - scoop * np.exp(-s / 0.11) + fall * np.clip((s - (d - 0.2)) / 0.2, 0, 1) ** 1.3
        hz = 440 * 2 ** ((pitch - 69) / 12)
        phase = 2 * np.pi * np.cumsum(hz) / SR
        formants = [(800, 130), (1150, 150), (2900, 200)] if rng.random() < 0.5 else [(450, 110), (1900, 160), (2600, 200)]
        x = np.zeros(len(s))
        for h in range(1, 22):
            f = h * hz.mean()
            if f < SR * 0.45:
                x += (0.03 + sum(1 / (1 + ((f - c) / w) ** 2) for c, w in formants)) / h ** 0.9 * np.sin(h * phase)
        x *= np.minimum(1, s / 0.03) * np.minimum(1, (d - s) / 0.05)
        a = int(t * SR)
        out[a:a + len(x)] += x / np.sqrt(np.mean(x ** 2)) * 0.1
    return out * level


def room(x, wet=0.25, seconds=1.0):
    from scipy.signal import fftconvolve

    n = int(seconds * SR)
    tail = np.random.default_rng(4).normal(0, 1, n) * np.exp(-np.arange(n) / SR * 6.9 / seconds)
    return x + wet * fftconvolve(x, tail / np.sqrt(np.sum(tail ** 2)))[: len(x)]


def share(truth, notes):
    """How much of the true singing time the notes cover at the right pitch."""
    found = sum(max(0.0, min(t + d, n.t + n.d) - max(t, n.t)) for t, d, m in truth for n in notes if n.midi == m)
    return found / sum(d for _, d, _ in truth)


def test_the_tune_survives_a_harmony_and_the_harmony_is_found():
    third = [(t, d, THIRD[m]) for t, d, m in TUNE]
    both = room(voice(TUNE) + voice(third, level=0.6, seed=2))
    assert share(TUNE, transcribe_vocals(both, SR)) < 0.6  # following one voice loses the thread
    lead, harmony = lead_and_harmony(both, SR)
    assert share(TUNE, lead) > 0.93
    assert share(third, harmony) > 0.9


def test_a_harmony_only_in_the_chorus():
    below = [(t, d, m - 5) for t, d, m in TUNE if t > 4]
    lead, harmony = lead_and_harmony(room(voice(TUNE) + voice(below, level=0.6, seed=3)), SR)
    assert share(TUNE, lead) > 0.9 and share(below, harmony) > 0.75
    assert min(n.t for n in harmony) > 4.1


@pytest.mark.parametrize("wet", [0.1, 0.5])
def test_one_singer_in_an_echoing_room_has_no_harmony(wet):
    alone = room(voice(TUNE), wet)
    lead, harmony = lead_and_harmony(alone, SR)
    assert harmony == [] and share(TUNE, lead) > 0.95


def test_doubled_vocals_are_one_voice():
    twice = voice(TUNE) + voice([(t + 0.015, d, m) for t, d, m in TUNE], level=0.8, seed=7)
    assert lead_and_harmony(room(twice), SR)[1] == []


def takes(count, cents, ms, breath, seed):
    """One singer recorded several times over, as on most records: never quite together, with breath."""
    rng = np.random.default_rng(seed)
    out = 0.0
    for k in range(count):
        notes = [(max(0.0, t + rng.normal(0, ms / 1000)), d, m + rng.normal(0, cents / 100)) for t, d, m in TUNE]
        out = out + voice(notes, level=1.0 if k == 0 else 0.85, seed=seed * 10 + k)
    return out + rng.normal(0, breath, len(out))


@pytest.mark.parametrize("count, cents, ms, breath, wet", [(2, 15, 20, 0.002, 0.4), (3, 30, 30, 0.006, 0.5), (1, 0, 0, 0.03, 0.5)])
def test_stacked_and_breathy_vocals_are_one_tune(count, cents, ms, breath, wet):
    """Real voices are like this: pYIN is unsure of them, and their own overtones sound like a second one."""
    for seed in (1, 2):
        y = room(takes(count, cents, ms, breath, seed), wet)
        lead, harmony = lead_and_harmony(y, SR)
        assert harmony == [] and share(TUNE, lead) > 0.9, (seed, share(TUNE, lead), harmony)
        assert transcribe_speech(y, SR, lead) == (lead, [])  # nor is it rap


def test_a_voice_lost_just_as_a_note_begins():
    """A gap inside the first frames of a slide stopped the whole import."""
    pitch = np.full(80, np.nan)
    pitch[10:60] = 60.0
    pitch[10:16] = [57.0, np.nan, 58.0, 58.5, 59.0, 59.4]
    notes = sung_notes(pitch, np.ones(80))
    assert [n.midi for n in notes if n.d > 0.3] == [60] and all(np.isfinite(n.slide_in) for n in notes)


def test_silence():
    assert lead_and_harmony(np.zeros(SR), SR) == ([], [])
    assert lead_and_harmony(np.zeros(100), SR) == ([], [])


def test_vibrato_is_marked_where_it_is():
    held = [(0.4 + 1.4 * i, 1.2, m) for i, m in enumerate([60, 64, 62, 67, 65])]
    plain, _ = lead_and_harmony(voice(held, 8, vib=0.0), SR)
    shaken, _ = lead_and_harmony(voice(held, 8, vib=0.4), SR)
    assert [n.vib for n in plain] == [0.0] * 5
    assert len(shaken) == 5 and all(0.2 <= n.vib <= 0.6 for n in shaken), [n.vib for n in shaken]


def test_scoops_and_falls_belong_to_their_note():
    held = [(0.4 + 1.4 * i, 0.9, m) for i, m in enumerate([60, 64, 62, 67, 65])]
    scooped = join_slides(lead_and_harmony(voice(held, 8, vib=0.0, scoop=3.0), SR)[0])
    assert [n.midi for n in scooped] == [60, 64, 62, 67, 65]
    assert sum(-4 <= n.slide_in <= -1 for n in scooped) >= 4, [n.slide_in for n in scooped]
    fallen = join_slides(lead_and_harmony(voice(held, 8, vib=0.0, fall=-3.0), SR)[0])
    assert [n.midi for n in fallen] == [60, 64, 62, 67, 65]
    assert all(-4 <= n.slide_out <= -1 for n in fallen), [n.slide_out for n in fallen]


def test_a_fast_run_stays_a_run():
    run = [(0.4 + 0.14 * i, 0.13, 60 + [0, 2, 4, 5, 7, 5, 4, 2][i % 8]) for i in range(16)]
    assert len(join_slides(lead_and_harmony(voice(run, 4, vib=0.0), SR)[0])) == 16


def test_the_game_knows_the_newest_listener():
    from pathlib import Path

    game = Path(__file__).parents[1] / "godot" / "scripts" / "screens" / "library.gd"
    assert f"const LISTENER := {LISTENER} " in game.read_text(encoding="utf-8")


def test_listening_again_to_a_song_already_imported(tmp_path):
    import soundfile

    (tmp_path / "stems").mkdir()
    third = [(t, d, THIRD[m]) for t, d, m in TUNE]
    soundfile.write(tmp_path / "stems" / "vocals.wav", room(voice(TUNE) + voice(third, level=0.6, seed=2)), SR)
    chart = {"audio": {"stems": {"vocals": "stems/vocals.wav"}}, "tracks": {"vocals": {
        "instrument": "vocals", "notes": [{"t": 0.4, "d": 0.5, "midi": 60}], "lyrics": [{"t": 0.4, "d": 0.5, "text": "la", "line": 0}]}}}
    (tmp_path / "chart.json").write_text(json.dumps(chart), encoding="utf-8")
    found = add_to_song(tmp_path)
    track = json.loads((tmp_path / "chart.json").read_text(encoding="utf-8"))["tracks"]["vocals"]
    assert found["harmony"] >= 8 and track["voices"] == 2 and len(track["notes"]) >= 10 and len(track["lyrics"]) == 1
    assert add_to_song(tmp_path) is None  # done already
    found_before = json.loads((tmp_path / "chart.json").read_text(encoding="utf-8"))
    found_before["tracks"]["vocals"].pop("listener")  # by an older analyser: offered again
    (tmp_path / "chart.json").write_text(json.dumps(found_before), encoding="utf-8")
    assert add_to_song(tmp_path)["harmony"] >= 8
    soundfile.write(tmp_path / "mix.wav", 60 * voice(TUNE), SR, subtype="FLOAT")  # a song this stem is only a trace in
    chart["audio"]["mix"] = "mix.wav"
    (tmp_path / "chart.json").write_text(json.dumps(chart), encoding="utf-8")
    assert add_to_song(tmp_path) == {"notes": 0, "harmony": 0}
    chart["analysis"] = {"edited": True}
    (tmp_path / "chart.json").write_text(json.dumps(chart), encoding="utf-8")
    assert add_to_song(tmp_path)["notes"] == 1  # a tune put right by hand is left alone
