"""Hammer-ons, pull-offs, slides and bends on a synthetic bass line with known answers."""

import synth
from riffline.engine.fretting import assign_frets
from riffline.engine.notes import transcribe_pyin
from riffline.engine.techniques import detect

LINE = [("pick", 40, 0.5), ("hammer", 42, 0.4), ("pull", 40, 0.4), ("rest", 0, 0.2),
        ("pick", 45, 0.4), ("slide", 52, 0.5), ("rest", 0, 0.2),
        ("pick", 50, 0.25), ("bend", 52, 0.6), ("rest", 0, 0.2),
        ("pick", 43, 0.3), ("pick", 45, 0.3), ("hammer", 47, 0.3), ("rest", 0, 0.2),
        ("pick", 52, 0.4), ("slide", 45, 0.5, 0.12)]


def found_at(found, t, tol=0.06):
    near = [n for n in found if abs(n.t - t) <= tol and n.d > 0.1]
    return near[0] if near else None


def test_techniques_from_the_pitch_line():
    y, truth = synth.legato_line(LINE)
    found = detect(transcribe_pyin(y, synth.SR, (23, 67)), y, synth.SR, (23, 67))
    events = [e for e in truth if e["kind"] != "rest"]
    for k, event in enumerate(events):
        if event["kind"] == "bend":
            continue  # folded into the picked note before it (checked below)
        n = found_at(found, event["arrive"])
        assert n is not None and n.midi == event["midi"], event
        bent_next = k + 1 < len(events) and events[k + 1]["kind"] == "bend"
        if event["kind"] == "pick":
            assert n.tech == ("bend" if bent_next else ""), (event, n.tech)  # picked notes aren't legato
        elif event["kind"] in ("hammer", "pull"):
            assert n.tech == event["kind"], (event, n.tech)
        else:
            assert n.tech == "slide", (event, n.tech)  # wide moves: 7 semitones
    bend = [n for n in found if n.tech == "bend"]
    assert len(bend) == 1 and bend[0].midi == 50 and bend[0].bend == 2.0
    assert not any(n.midi == 51 for n in found)  # the bend's in-between note is gone


def test_legato_notes_stay_on_their_string():
    # D (open string) then a hammer-on to A: alone, the A is easiest on the G string; played
    # with the fretting hand from the D it must be on the D string.
    strings = (28, 33, 38, 43)
    free = assign_frets([0.0, 0.3], [38, 45], strings)
    legato = assign_frets([0.0, 0.3], [38, 45], strings, legato=[False, True])
    assert free.positions[1][0] != free.positions[0][0]
    assert legato.positions[1][0] == legato.positions[0][0]
