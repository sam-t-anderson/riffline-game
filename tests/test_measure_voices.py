"""scripts/measure_voices.py: how voices found are scored against singers whose notes are known."""
import importlib.util
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("measure_voices", ROOT / "scripts" / "measure_voices.py")
measure_voices = importlib.util.module_from_spec(spec)
spec.loader.exec_module(measure_voices)


def test_two_voices_scored():
    upper = np.array([72.1, 72.0, 71.9, np.nan])  # (a little sharp or flat still rounds to the note)
    lower = np.array([64.0, 64.0, np.nan, np.nan])
    found = [{72, 64}, {72}, {72, 60}, set()]
    s = measure_voices.score([upper, lower], found, 0.0)
    assert s["found"] == 4 / 5  # of the 5 voice-moments singing, 4 found
    assert s["right"] == 4 / 5  # of the 5 notes found, 4 are sung (60 isn't)
    assert s["both"] == 1 / 2  # where both sing, both found once out of twice


def test_tuning_is_allowed_for():
    sharp = np.array([60.4, 60.4])
    assert measure_voices.score([sharp], [{60}, {60}], 0.4)["found"] == 1.0
    assert measure_voices.score([sharp], [{60}, {60}], 0.0)["found"] == 1.0  # (60.4 rounds to 60 anyway)
    assert measure_voices.score([np.array([60.6, 60.6])], [{60}, {60}], 0.0)["found"] == 0.0
