"""What the test bot's reports are held to."""
import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("check_playtest", ROOT / "scripts" / "check_playtest.py")
check_playtest = importlib.util.module_from_spec(spec)
spec.loader.exec_module(check_playtest)


def _report(recognised: float, picture_ms: float, credited: int = 0) -> dict:
    return {"drums/good": {"counts": {"judged_hit_of_intended_miss": credited, "judged_hit_of_wrong": 0, "intended_misses": 7},
                           "recognised_%": recognised, "accuracy_%": 50.0, "failed": True, "failed_at_%": 40.0, "frame_ms": {"median": picture_ms}}}


def test_only_a_simulated_phone_may_be_too_slow_to_judge():
    late = _report(70.0, 160.0, credited=3)
    assert len(check_playtest.problems(late)) == 2  # usually that's too few notes, and notes for nothing
    assert check_playtest.problems(late, slow=True) == []
    assert len(check_playtest.problems(_report(70.0, 16.7), slow=True)) == 1  # quick enough: held to the usual
    assert len(check_playtest.problems(_report(20.0, 160.0), slow=True)) == 1  # not understood at all


def test_a_simulated_phones_sound_has_gaps():
    sung = {"vocals/good": _report(85.0, 16.7)["drums/good"]}
    assert check_playtest.problems(sung, slow=True) == [] and len(check_playtest.problems(sung)) == 1
    for credited, fine in ((2, True), (3, False)):
        plucked = {"guitar/good": _report(95.0, 40.0, credited)["drums/good"]}
        assert (check_playtest.problems(plucked, slow=True) == []) == fine
        assert len(check_playtest.problems(plucked)) == 1
