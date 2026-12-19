"""Lessons and "Learn this song". godot/tests/run_tests.gd pins the same numbers,
so the Python and Godot games teach the same lessons."""
from pathlib import Path

import riffline.game as game
from riffline.game.lessons import learn_song, tutorials
from riffline.game.song import load_song
from riffline.game.targets import build_targets

LESSONS = {
    "guitar": [("guitar-tune", 1, 0, 6.857), ("guitar-open", 2, 24, 27.429), ("guitar-frets", 2, 16, 20.571), ("guitar-power", 2, 16, 18.0), ("guitar-chords", 2, 24, 27.429), ("guitar-four", 2, 32, 31.579), ("guitar-strum", 2, 48, 30.0), ("guitar-hammer", 2, 18, 27.429)],
    "bass": [("bass-tune", 1, 0, 6.857), ("bass-open", 2, 16, 20.571), ("bass-roots", 2, 16, 18.0), ("bass-eighths", 2, 64, 26.667), ("bass-fifths", 2, 32, 28.571), ("bass-hammer", 2, 18, 27.429)],
    "keys": [("keys-c", 2, 16, 20.571), ("keys-scale", 2, 16, 18.0), ("keys-triads", 2, 32, 34.286), ("keys-rhythm", 2, 34, 30.0)],
    "drums": [("drums-kicksnare", 2, 16, 18.0), ("drums-hats", 2, 32, 18.0), ("drums-rock", 2, 48, 16.0), ("drums-reading", 2, 36, 18.0), ("drums-fill", 2, 48, 17.857), ("drums-openhat", 2, 50, 17.857)],
    "pads": [("pads-find", 2, 12, 17.143), ("pads-kicksnare", 2, 16, 18.0), ("pads-hats", 2, 32, 18.0), ("pads-rock", 2, 48, 16.0), ("pads-reading", 2, 36, 18.0), ("pads-fill", 2, 48, 17.857), ("pads-openhat", 2, 50, 17.857)],
}


def test_tutorials_match_the_godot_port():
    got = {inst: [(l.id, len(l.steps), len(build_targets(l.song, l.play_as, 4).targets), round(l.song.duration, 3))
                  for l in lessons] for inst, lessons in tutorials().items()}
    assert got == LESSONS


def test_learn_song_walkthrough():
    song = load_song(Path(game.__file__).parent / "assets" / "songs" / "demo", "builtin")
    probe = build_targets(song, "guitar", 2).targets
    lesson = learn_song(song, "guitar", lambda a, b: any(a <= t.t < b for t in probe))
    titles = [s.title for s in lesson.steps]
    assert len(titles) == 15
    assert titles[:4] == ["About this song", "Tune up", "Intro: slowly", "Intro: up to speed"]
    assert lesson.steps[0].text == "This song is in D minor at about 99 BPM. It uses these chords: Dm, Bb, F, A."
    assert titles[-1] == "The whole song"
