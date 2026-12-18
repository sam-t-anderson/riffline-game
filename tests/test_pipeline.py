"""End-to-end: synthesize the demo song (known answers) and analyze it."""

import importlib.util
import json
from pathlib import Path

import pytest

from riffline.engine.pipeline import Options, analyze

pytestmark = pytest.mark.slow

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "make_demo_song.py"


@pytest.fixture(scope="module")
def demo(tmp_path_factory):
    spec = importlib.util.spec_from_file_location("make_demo_song", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    out = tmp_path_factory.mktemp("demo")
    module.main(str(out))
    return out, json.loads((out / "truth.json").read_text())


def bass_match(chart_notes, truth_notes, tol=0.06):
    hits = 0
    for truth in truth_notes:
        if any(abs(n["t"] - truth["t"]) <= tol and n["midi"] == truth["midi"] for n in chart_notes):
            hits += 1
    return hits / len(truth_notes)


def check_common(chart, truth):
    assert chart["format"] == "riffline-chart"
    bpm = chart["tempo"]["bpm"]
    assert min(abs(bpm - truth["bpm"]), abs(bpm - truth["bpm"] * 2), abs(bpm - truth["bpm"] / 2)) < 3
    assert chart["key"]["name"] in ("D minor", "F major")
    chords = chart["tracks"]["guitar"]["chords"]
    assert [c["name"] for c in chords] == [c["name"] for c in truth["chords"]]
    for found, expected in zip(chords, truth["chords"]):
        assert abs(found["t"] - expected["t"]) < 0.05
    # Bars start on the first chord, not on beat 3 (kick lands on 1 and 3).
    # The first chord starts a bar (a tracker may also mark the count-in bar before it).
    assert min(abs(d - truth["chords"][0]["t"]) for d in chart["tempo"]["downbeats"]) < 0.05


def test_with_provided_stems(demo, tmp_path):
    folder, truth = demo
    stems = {name: str(folder / "stems" / f"{name}.wav") for name in ("bass", "guitar", "keys", "drums")}
    chart = analyze(folder / "mix.wav", tmp_path / "out", Options(stems=stems, transcription="builtin"))
    check_common(chart, truth)
    assert chart["analysis"]["separation"] == "provided"
    bass = chart["tracks"]["bass"]
    assert bass["tuning"]["id"] == "drop-d"
    assert bass_match(bass["notes"], truth["bass"]) > 0.8
    assert chart["tracks"]["guitar"]["tuning"]["id"] == "drop-d"
    kicks = [n for n in chart["tracks"]["drums"]["notes"] if n["piece"] == "kick"]
    truth_kicks = [d for d in truth["drums"] if d["piece"] == "kick"]
    assert abs(len(kicks) - len(truth_kicks)) <= len(truth_kicks) * 0.2
    assert (tmp_path / "out" / "mix.ogg").exists()
    assert (tmp_path / "out" / "stems" / "bass.ogg").exists()


def test_mix_only_fallback(demo, tmp_path):
    folder, truth = demo
    chart = analyze(folder / "mix.wav", tmp_path / "out", Options(separation="none", transcription="builtin"))
    check_common(chart, truth)
    assert chart["analysis"]["separation"] == "hpss"
    assert bass_match(chart["tracks"]["bass"]["notes"], truth["bass"]) > 0.5
    # Without separation, the low guitar chords' attacks used to count as kicks (16 extra).
    kicks = [n["t"] for n in chart["tracks"]["drums"]["notes"] if n["piece"] == "kick"]
    truth_kicks = [d["t"] for d in truth["drums"] if d["piece"] == "kick"]
    real = sum(1 for k in kicks if min(abs(k - t) for t in truth_kicks) < 0.05)
    assert real / len(kicks) >= 0.95 and real >= 0.95 * len(truth_kicks)


def test_waltz_with_verses_and_choruses(tmp_path):
    """3/4 time and section names, end to end on the mix alone."""
    import sys

    import soundfile as sf

    sys.path.insert(0, str(Path(__file__).parent))
    import synth

    plan = [("Intro", 2, "intro", 0.2), ("Verse", 8, "verse", 0.3), ("Chorus", 8, "chorus", 0.9),
            ("Verse", 8, "verse", 0.3), ("Chorus", 8, "chorus", 0.9), ("Outro", 4, "intro", 0.2)]
    y, truth = synth.song(plan, beats_per_bar=3, bpm=120.0)
    sf.write(str(tmp_path / "waltz.wav"), y, synth.SR)
    chart = analyze(tmp_path / "waltz.wav", tmp_path / "out", Options(separation="none", transcription="builtin"))
    assert chart["tempo"]["beatsPerBar"] == 3
    assert [s["name"] for s in chart["sections"]] == ["Intro", "Verse 1", "Chorus 1", "Verse 2", "Chorus 2", "Outro"]
    for found, expected in zip(chart["sections"][1:], truth["sections"][1:]):
        assert abs(found["start"] - expected["start"]) < 0.1
