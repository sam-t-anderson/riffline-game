"""The song's own pad kit (finger drumming), cut from its stems."""
import numpy as np

from riffline.engine import padkit
from riffline.engine.chords import ChordSegment
from riffline.engine.theory import ChordName

SR = 8000


def stems(seconds: float = 8.0) -> dict:
    n = int(seconds * SR)
    t = np.arange(n) / SR
    drums = np.zeros((2, n), dtype=np.float32)
    for hit in np.arange(0.5, seconds, 0.5):
        i = int(hit * SR)
        drums[:, i:i + 400] += np.exp(-np.arange(400) / 80.0)
    bass = np.tile(0.5 * np.sin(2 * np.pi * 55 * t), (2, 1)).astype(np.float32)
    keys = np.tile(0.3 * np.sin(2 * np.pi * 220 * t), (2, 1)).astype(np.float32)
    return {"drums": drums, "bass": bass, "keys": keys}


def tracks() -> dict:
    drums = [{"t": float(x), "piece": "kick" if k % 2 == 0 else "snare", "vel": 0.9, "diff": 1}
             for k, x in enumerate(np.arange(0.5, 8.0, 0.5))]
    drums += [{"t": 0.75, "piece": "hihat", "vel": 0.6, "diff": 2}]
    bass = [{"t": float(x), "d": 0.9, "midi": 33 if k % 2 == 0 else 38} for k, x in enumerate(np.arange(0.5, 8.0, 1.0))]
    return {"drums": {"notes": drums}, "bass": {"notes": bass}}


def chords() -> list:
    return [ChordSegment(0.5, 2.0, ChordName(9, "m")), ChordSegment(2.5, 2.0, ChordName(2, "")),
            ChordSegment(4.5, 2.0, ChordName(9, "m"))]


def test_kit_layout_and_levels(tmp_path):
    written = []
    kit = padkit.build(stems(), SR, tracks(), chords(), False, tmp_path, lambda p, a, sr: written.append(p))
    groups = {s["group"] for s in kit["sounds"]}
    assert groups == {"drums", "bass", "chords"}
    rows = {s["group"]: s["pad"][0] for s in kit["sounds"]}
    assert rows["drums"] < 2 <= rows["bass"] < 4 <= rows["chords"]  # drums at the bottom, chords on top
    assert {s["label"] for s in kit["sounds"] if s["group"] == "chords"} == {"Am", "D"}  # one pad per chord
    assert len(written) == len(kit["sounds"])
    levels = {e["diff"] for e in kit["notes"]}
    assert levels == {1, 2, 3, 4}
    kicks = [e for e in kit["notes"] if e["pad"] == next(s["id"] for s in kit["sounds"] if s["key"] == "kick")]
    assert all(e["diff"] == 1 for e in kicks)  # Easy: kick and snare


def test_cut_sounds_are_clean():
    clip = padkit._cut(np.ones((2, 8000), dtype=np.float32) * 0.2, SR, 0.1, 0.25)
    assert clip.shape == (2, 2000)
    assert np.isclose(np.abs(clip).max(), 0.9)  # normalised
    assert abs(clip[0, -1]) < 0.01  # faded out: no click at the end


def test_no_drum_stem_no_kit():
    assert padkit.build({"bass": stems()["bass"]}, SR, tracks(), chords(), False, None, None) is None
