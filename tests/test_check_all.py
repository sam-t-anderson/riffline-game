"""The local checker runs the same test plays as CI."""
import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("check_all", ROOT / "scripts" / "check_all.py")
check_all = importlib.util.module_from_spec(spec)
spec.loader.exec_module(check_all)


def test_reads_the_plays_from_ci():
    instruments, skills = check_all.ci_plays((ROOT / ".github/workflows/ci.yml").read_text(encoding="utf-8"))
    assert skills == ["perfect", "good", "bad"]
    assert {"keys", "drums", "vocals-rap", "band:keys+drums+pads"} <= set(instruments)
    assert len(instruments) == len(set(instruments)) >= 12


def test_knows_the_screen_sizes():
    assert len(check_all.screen_sizes()) == 4 and "1280x760" in check_all.screen_sizes()
