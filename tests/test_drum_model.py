"""Rides told from hi-hats by how they ring on (drum_model.tell_rides). Without the model: made-up sound and probabilities."""
import numpy as np

from riffline.engine import drum_model as dm

EVERY = 0.4  # seconds


def _cymbal(ring: float, seconds: float = 8.0) -> np.ndarray:
    """Bursts of noise every `EVERY` seconds that die away in `ring` seconds."""
    rng = np.random.default_rng(1)
    t = np.arange(int(seconds * dm.SR)) / dm.SR
    return (rng.standard_normal(len(t)) * np.exp(-(t % EVERY) / ring) * 0.2).astype(np.float32)


def _without_highs(y: np.ndarray) -> np.ndarray:
    """As from a recording made at a low rate."""
    from scipy.signal import butter, sosfiltfilt
    return sosfiltfilt(butter(12, 4000, fs=dm.SR, output="sos"), y).astype(np.float32)


def _heard(ride: float, seconds: float = 8.0) -> np.ndarray:
    prob = np.full((int(seconds * dm.SR / dm.HOP), len(dm.CLASSES)), 0.001, dtype=np.float32)
    for at in np.arange(0, seconds, EVERY)[1:]:
        f = round(at * dm.SR / dm.HOP)
        prob[f, dm.CLASSES.index("hihat")] = 0.8
        prob[f, dm.CLASSES.index("ride")] = ride
    return prob


def _pieces(y, prob):
    return [piece for _, piece, _ in dm.tell_rides(y, prob, dm.pick_hits(prob, {}))]


def test_a_hi_hat_that_rings_on_is_a_ride():
    assert _pieces(_cymbal(0.5), _heard(0.3)) == ["ride"] * 19


def test_a_short_one_stays_a_hi_hat():
    assert _pieces(_cymbal(0.03), _heard(0.3)) == ["hihat"] * 19


def test_an_open_hi_hat_the_model_is_sure_of_stays_one():
    assert _pieces(_cymbal(0.5), _heard(0.01)) == ["hihat"] * 19


def test_the_passage_decides_not_the_single_hit():
    prob = _heard(0.4)
    every_other = [round(at * dm.SR / dm.HOP) for at in np.arange(0, 8, 2 * EVERY)[1:]]
    prob[every_other, dm.CLASSES.index("ride")] = 0.08  # (on its own, too little for a ride)
    assert _pieces(_cymbal(0.5), prob) == ["ride"] * 19


def test_a_recording_without_highs_has_no_ring_to_judge_by():
    assert _pieces(_without_highs(_cymbal(0.03)), _heard(0.3)) == ["hihat"] * 19


def test_a_hit_heard_as_both_counts_once():
    prob = _heard(0.7)
    assert _pieces(_cymbal(0.5), prob) == ["ride"] * 19
    assert [p for _, p, _ in dm.pick_hits(prob, {})].count("ride") == 19


def test_no_hi_hats_and_no_sound():
    kicks = np.zeros((300, len(dm.CLASSES)), dtype=np.float32)
    kicks[100, 0] = 0.9
    assert _pieces(np.zeros(300 * dm.HOP, dtype=np.float32), kicks) == ["kick"]
    assert _pieces(np.zeros(dm.HOP, dtype=np.float32), _heard(0.3)[:20]) == []
    assert set(_pieces(np.zeros(8 * dm.SR, dtype=np.float32), _heard(0.3))) <= {"hihat", "ride"}  # (silence: no crash)


def _frames(**pieces) -> np.ndarray:
    """40 frames in which one hit (at frame 20) has these probabilities."""
    prob = np.full((40, len(dm.CLASSES)), 0.001, dtype=np.float32)
    for piece, p in pieces.items():
        prob[20, dm.CLASSES.index(piece.replace("_", "-"))] = p
    return prob


def test_a_cymbal_that_could_be_any_is_the_likeliest():
    prob = _frames(hihat=0.3, hihat_open=0.35, ride=0.3)
    assert dm.pick_hits(prob, {}) == []
    assert [piece for _, piece, _ in dm.pick_hits(dm.together(prob), {})] == ["hihat-open"]


def test_sure_hits_stay_as_they_are_and_other_pieces_too():
    prob = _frames(hihat=0.9, crash=0.8, kick=0.4, tom1=0.2)
    told = dm.together(prob)
    assert {piece for _, piece, _ in dm.pick_hits(told, {})} == {"hihat", "crash"}
    assert told[20, dm.CLASSES.index("kick")] == prob[20, dm.CLASSES.index("kick")]
    assert dm.together(prob[:3]).shape == (3, len(dm.CLASSES))  # (too short to have a passage)
