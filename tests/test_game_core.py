import math

import numpy as np
import pytest

from riffline.game.judge import AudioObservation, Judge
from riffline.game.pitch import CHORD_FIT, chord_fit, chord_presence, chroma, decimate, hz_to_midi, yin
from riffline.game.song import Song, builtin_songs
from riffline.game.targets import Part, Target, build_targets


def pluck(hz, sr=48000, seconds=0.2, harmonics=8):
    t = np.arange(int(sr * seconds)) / sr
    return sum(np.sin(2 * np.pi * k * hz * t) / k for k in range(1, harmonics + 1)) * np.exp(-t * 3)


@pytest.mark.parametrize("hz,profile", [(41.2, "bass"), (55.0, "bass"), (82.41, "guitar"),
                                        (110.0, "guitar"), (329.63, "guitar"), (987.77, "guitar")])
def test_yin_finds_string_pitches(hz, profile):
    sr = 48000
    factor = 8 if profile == "bass" else 4
    lo, hi = (28, 450) if profile == "bass" else (70, 1400)
    x = decimate(pluck(hz, sr), factor)
    found, clarity = yin(x, sr / factor, lo, hi)
    assert abs(hz_to_midi(found) - hz_to_midi(hz)) < 0.2
    assert clarity > 0.8


def test_yin_rejects_noise():
    rng = np.random.default_rng(1)
    found, _ = yin(rng.standard_normal(2048), 12000, 70, 1400)
    assert found == 0.0


def test_chroma_sees_a_chord():
    sr = 48000
    t = np.arange(8192) / sr
    c_major = sum(np.sin(2 * np.pi * 440 * 2 ** ((m - 69) / 12) * t) for m in (48, 52, 55, 60))
    frame = chroma(c_major, sr)
    assert chord_presence(frame, [60, 64, 67]) == 1.0
    assert chord_presence(frame, [61, 66, 70]) == 0.0


def test_chord_fit_rejects_a_chord_a_semitone_off():
    """Overtones of a chord a semitone off land on some of the right notes, so counting which
    notes are present accepted it; the share of sound on the chord's notes doesn't."""
    sr = 48000
    n = int(0.3 * sr)
    t = np.arange(n) / sr

    def pluck(m, start=0.0, gain=1.0):
        hz = 440 * 2 ** ((m - 69) / 12)
        tt = np.clip(t - start, 0, None)
        return gain * (t >= start) * np.exp(-4 * tt) * sum(np.sin(2 * np.pi * hz * h * tt) / h for h in range(1, 7))

    chords = {"G": [43, 47, 50, 55, 59, 67], "Am": [45, 52, 57, 60, 64], "D": [50, 57, 62, 66],
              "F": [41, 48, 53, 57, 60, 65], "A7": [45, 52, 55, 61, 64], "E5": [40, 47, 52]}
    previous = [40, 47, 52, 55, 59, 64]  # an E minor still ringing underneath
    for name, notes in chords.items():
        for shift in (0, 1, -1, 2):
            x = sum(pluck(m + shift, k * 0.012) for k, m in enumerate(notes)) + sum(pluck(m, 0, 0.3) for m in previous)
            fit = chord_fit(chroma(x[-int(0.128 * sr):], sr), notes)
            if shift == 0:
                assert fit >= CHORD_FIT, (name, fit)
            else:
                assert fit < CHORD_FIT, (name, shift, fit)


@pytest.fixture(scope="module")
def demo():
    return next(s for s in builtin_songs() if s.id == "demo")


@pytest.mark.parametrize("play_as", ["guitar", "bass", "keys", "drums", "pads"])
def test_targets_for_every_instrument(demo, play_as):
    easy = build_targets(demo, play_as, 1).targets
    expert = build_targets(demo, play_as, 4).targets
    assert easy and len(expert) >= len(easy)
    assert all(a.t <= b.t for a, b in zip(expert, expert[1:]))


def test_guitar_chord_targets_have_shapes(demo):
    targets = build_targets(demo, "guitar", 1).targets
    assert [t.label for t in targets[:4]] == ["Dm", "Bb", "F", "A"]
    assert all(p.string is not None and p.fret is not None for p in targets[0].parts)


def test_bass_targets_are_fretted_in_drop_d(demo):
    result = build_targets(demo, "bass", 4)
    assert result.tuning["id"] == "drop-d"
    first = result.targets[0]
    assert (first.parts[0].string, first.parts[0].fret) == (0, 0)  # open low D
    assert first.detail == "D string, fret 0"


def make(t, midis, kind="note"):
    return Target(id=0, t=t, d=0.2, kind=kind, parts=[Part(m) for m in midis], label="x", detail="x")


def test_judge_midi_chord_and_timing():
    targets = [make(1.0, [60, 64, 67], "chord"), make(2.0, [62])]
    for i, t in enumerate(targets):
        t.id = i
    judge = Judge(targets)
    judge.note(60, 1.01)
    judge.note(64, 1.02)
    assert targets[0].state == "pending"
    judge.note(67, 1.03)
    assert targets[0].state == "hit" and targets[0].judgement == "perfect"
    judge.note(62, 2.08)  # 80 ms late
    assert targets[1].judgement == "great"
    assert judge.stats.streak == 2


def test_judge_misses_and_wait_mode():
    targets = [make(1.0, [60]), make(1.5, [62])]
    judge = Judge(targets)
    judge.update(1.3)
    assert targets[0].state == "missed" and judge.stats.miss == 1
    judge.wait_mode = True
    judge.update(5.0)
    assert targets[1].state == "pending"  # waits instead of missing
    assert judge.next_pending() == [targets[1]]
    judge.note(62, 5.0)
    assert targets[1].state == "hit"


def test_judge_drums_and_octave_leniency():
    kick = Target(id=0, t=1.0, d=0, kind="drum", parts=[Part(36, lane="kick")], label="Kick", detail="Kick")
    judge = Judge([kick, make(2.0, [64])])
    assert judge.drum("snare", 1.0) is None
    assert judge.drum("kick", 1.04) is kick
    judge.note(52, 2.0)
    assert judge.targets[1].state == "pending"
    judge.octave_lenient = True
    judge.note(52, 2.0)
    assert judge.targets[1].state == "hit"


def test_judge_audio_note_and_chord():
    judge = Judge([make(1.0, [45]), make(2.0, [50, 57, 62], "chord")])
    # Wrong pitch: no hit.
    assert judge.audio(AudioObservation(1.05, 1.0, 47.0, 0.95, [])) is None
    # Right pitch, 20 cents sharp, attack at 1.02 s.
    hit = judge.audio(AudioObservation(1.05, 1.02, 45.2, 0.95, []))
    assert hit is judge.targets[0] and hit.judgement == "perfect"
    frame = [0.0] * 12
    for pc in (2, 9):  # D and A of a D5 chord, D appears twice
        frame[pc] = 1.0
    assert judge.audio(AudioObservation(2.1, 2.05, math.nan, 0.0, frame)) is judge.targets[1]


def test_judge_reset_for_loops():
    targets = [make(1.0, [60]), make(2.0, [62])]
    judge = Judge(targets)
    judge.autoplay(2.5)
    assert all(t.state == "hit" for t in targets)
    judge.reset(1.5)
    assert targets[0].state == "hit" and targets[1].state == "pending"
    assert judge.accuracy_in(0, 3) == 0.5


# ---- keyboard sizes ----------------------------------------------------------------------

from riffline.game.instruments import KEYBOARD_SIZES, fit_to_keyboard, keyboard_range  # noqa: E402
from riffline.game.render import make_layout  # noqa: E402


def test_keyboard_ranges():
    assert keyboard_range(88) == (21, 108)
    assert keyboard_range(61) == (36, 96)
    assert keyboard_range(25) == (48, 72)
    assert keyboard_range(49, lowest=48) == (48, 96)  # octave button pressed
    for size, low in KEYBOARD_SIZES.items():
        lo, hi = keyboard_range(size)
        assert hi - lo + 1 == size


def test_fit_to_keyboard_keeps_chord_shapes():
    assert fit_to_keyboard([60, 64, 67], 48, 72) == [60, 64, 67]
    assert fit_to_keyboard([84, 88, 91], 48, 72) == [60, 64, 67]  # whole chord down an octave
    assert fit_to_keyboard([24, 28, 31], 48, 72) == [48, 52, 55]  # whole chord up two
    # A chord wider than the keyboard: the shape moves as one, stragglers fold in.
    assert sorted(fit_to_keyboard([36, 60, 64, 67, 84], 48, 72)) == [48, 60, 64, 67, 72]


@pytest.mark.parametrize("size", sorted(KEYBOARD_SIZES))
def test_keys_targets_fit_every_keyboard(demo, size):
    low, high = keyboard_range(size)
    targets = build_targets(demo, "keys", 4, (low, high)).targets
    assert targets
    assert all(low <= p.midi <= high for t in targets for p in t.parts)


def test_full_piano_keeps_real_pitches(demo):
    plain = build_targets(demo, "keys", 4).targets
    fitted = build_targets(demo, "keys", 4, keyboard_range(88)).targets
    assert [[p.midi for p in t.parts] for t in plain] == [[p.midi for p in t.parts] for t in fitted]


# ---- drum lanes lead to the kit ------------------------------------------------------------

def test_drum_lanes_follow_the_kit():
    layout = make_layout("drums", "diagram", [], None, (36, 96), False, drum_style="lanes")
    assert [lane.key for lane in layout.lanes] == ["hihat", "crash", "snare", "tom1", "kick", "tom2", "tom3", "ride"]
    assert layout.lane_of(Part(36, lane="kick")) == 4  # its own lane, in the middle
    assert abs(sum(lane.w for lane in layout.lanes) - 1.0) < 1e-9
    for a, b in zip(layout.lanes, layout.lanes[1:]):
        assert abs(a.x + a.w - b.x) < 1e-9  # lanes touch, no gaps
    kick = layout.lanes[4]
    assert kick.w > layout.lanes[3].w  # the bass drum is bigger than a rack tom


def test_kick_bar_option_and_pads():
    bar = make_layout("drums", "diagram", [], None, (36, 96), False, drum_style="lanes-bar")
    assert bar.lane_of(Part(36, lane="kick")) == -1 and len(bar.lanes) == 7
    pads = make_layout("pads", "diagram", [], None, (36, 96), False, drum_style="kit")
    assert pads.kind == "drums" and pads.lane_of(Part(36, lane="kick")) == -1


# ---- the kit-shaped drum highway -----------------------------------------------------------

import pygame  # noqa: E402

from riffline.game.kit import KIT_MAP, KitView  # noqa: E402


def test_kit_style_covers_every_piece():
    layout = make_layout("drums", "names", [], None, (36, 96), False)  # "kit" is the default
    assert layout.kind == "kit"
    assert {lane.key for lane in layout.lanes} == set(KIT_MAP)
    assert all(layout.lane_of(Part(0, lane=key)) >= 0 for key in KIT_MAP)


def test_kit_is_laid_out_like_the_real_kit():
    kv = KitView(pygame.Rect(0, 74, 1280, 660), lookahead=2.4)
    screen = {p: (kv.x(u, d), kv.y(d)) for p, (u, d, _, _) in KIT_MAP.items()}
    # Seen from the throne: hi-hat left of snare, toms either side of the kick, ride far right.
    assert screen["hihat"][0] < screen["snare"][0] < screen["tom1"][0] < screen["kick"][0] < screen["tom2"][0]
    assert screen["tom2"][0] < screen["ride"][0] and screen["tom3"][0] > screen["kick"][0]
    # Crash at the back (highest on screen), then toms, then snare and floor tom at the front.
    assert screen["crash"][1] < screen["tom1"][1] < screen["kick"][1] < screen["snare"][1]
    for piece, (u, d, r, _) in KIT_MAP.items():  # every piece is fully on screen
        assert kv.rect.contains(kv.disc(u, d, r)), piece


def test_kit_notes_land_on_their_piece_on_time():
    kv = KitView(pygame.Rect(0, 74, 1280, 660), lookahead=2.4)
    for piece, (_, d, _, _) in KIT_MAP.items():
        assert kv.depth_of(piece, 10.0, 10.0) == d  # at the hit time the note is on the piece
        assert kv.depth_of(piece, 11.0, 10.0) > d  # earlier, it is further back on its track
    # Even the piece furthest back gets well over a second of warning.
    back = max(d for _, d, _, _ in KIT_MAP.values())
    assert (kv.FAR - back) / kv.speed > 1.5


def test_live_input_hears_one_attack_per_ringing_low_note(monkeypatch):
    """A low string's period is longer than an audio block: the level must not rise and
    fall with the wave, or a ringing note looks like a stream of new attacks."""
    import numpy as np

    from riffline.game import audio

    clock = [0.0]
    monkeypatch.setattr(audio.time, "perf_counter", lambda: clock[0])
    live = audio.LiveInput()
    live.profile = "bass"
    sr = live.sr
    t = np.arange(int(sr * 1.6)) / sr
    note = lambda start: np.where(t >= start, np.sin(2 * np.pi * 41.2 * (t - start)) * 0.5
                                  * np.exp(-4.0 * np.clip(t - start, 0, None)), 0.0)
    signal = (note(0.1) + note(0.9)).astype(np.float32)  # low E, then the same note again
    onsets = []
    for i in range(0, len(signal) - 256, 256):
        clock[0] = (i + 256) / sr
        live._callback(signal[i:i + 256, None], 256, None, None)
        if live.last_onset > float("-inf") and (not onsets or onsets[-1] != live.last_onset):
            onsets.append(live.last_onset)
    assert len(onsets) == 2, onsets
    assert abs(onsets[0] - 0.1) < 0.02 and abs(onsets[1] - 0.9) < 0.02


def test_chords_beside_notes_are_played_only_when_they_say_so():
    """A chart somebody edited: one note added to a part made of chords leaves its strums."""
    chords = [{"t": t, "d": 2.0, "name": n, "root": n, "quality": "maj", "diff": 1, "midi": [45, 49, 52], "frets": [None, 0, 2, 2, 2, 0]}
              for t, n in ((0.0, "A"), (2.0, "D"))]
    note = {"t": 1.25, "d": 0.2, "midi": 45, "string": 1, "fret": 0, "diff": 1}
    chart = {"song": {"title": "x", "durationSec": 4.0}, "key": {"tonic": "A", "mode": "major"}, "sections": [],
             "tempo": {"bpm": 120.0, "beats": [i * 0.5 for i in range(9)], "downbeats": [0.0, 2.0]},
             "tracks": {"guitar": {"instrument": "guitar", "tuning": None, "notes": [], "chords": chords}}}

    def played() -> int:
        return len(build_targets(Song("x", chart, None, "library"), "guitar", 4).targets)

    assert played() == 8
    chart["tracks"]["guitar"]["notes"] = [note]
    assert played() == 1  # the analyser's chords only name the notes
    for c in chords:
        c["strum"] = True
    assert played() == 9
    chords[1]["strum"] = False
    assert played() == 5
