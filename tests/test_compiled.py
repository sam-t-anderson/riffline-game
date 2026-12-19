"""Each running analyser keeps its compiled code in a folder of its own (engine/compiled.py)."""

import os
import subprocess
import sys
from pathlib import Path

import pytest

from riffline.engine import compiled

ROOT = Path(__file__).resolve().parent.parent
HOLD = """
import sys
from pathlib import Path
from riffline.engine import compiled
print(compiled.set_up(Path(sys.argv[1])), flush=True)
sys.stdin.read()
"""


def start(root: Path, **more) -> subprocess.Popen:
    """Another program that takes a folder and keeps it until it's told to stop."""
    env = {k: v for k, v in os.environ.items() if k not in ("NUMBA_CACHE_DIR", compiled.OURS)} | {"PYTHONPATH": str(ROOT / "src"), **more}
    p = subprocess.Popen([sys.executable, "-c", HOLD, str(root)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=env)
    p.place = p.stdout.readline().strip()
    return p


def test_two_at_once_never_share_and_the_next_one_gets_it_back(tmp_path):
    first, second = start(tmp_path), start(tmp_path)
    try:
        assert Path(first.place) == tmp_path / "0" and Path(second.place) == tmp_path / "1"
        first.kill()  # however it ends
        first.wait()
        third = start(tmp_path)
        assert Path(third.place) == tmp_path / "0"
        third.communicate("")
    finally:
        for p in (first, second):
            p.kill()
            p.communicate()


def test_the_players_own_choice_stays_but_not_a_parents(tmp_path):
    asked = start(tmp_path, NUMBA_CACHE_DIR=str(tmp_path / "mine"))
    assert asked.place == "None"
    child = start(tmp_path, NUMBA_CACHE_DIR=str(tmp_path / "7"), **{compiled.OURS: str(tmp_path / "7")})
    assert Path(child.place) == tmp_path / "0"
    for p in (asked, child):
        p.communicate("")


def test_when_all_are_taken_or_nothing_can_be_written(tmp_path, monkeypatch):
    monkeypatch.setattr(compiled, "PLACES", 1)
    one, held = compiled.claim(tmp_path)
    two, _ = compiled.claim(tmp_path)
    assert one == tmp_path / "0" and two.is_dir() and tmp_path not in two.parents
    held.close()
    assert compiled.claim(tmp_path)[0] == one
    (tmp_path / "a file").write_text("")
    assert compiled.claim(tmp_path / "a file" / "x")[0].is_dir()


USE = """
import os, sys
sys.frozen = True  # as in the analyser shipped with the game
from pathlib import Path
from riffline.engine import compiled
compiled.set_up(Path(sys.argv[1]))
sys.path.insert(0, sys.argv[2])
import numba, fastlib
f = fastlib.f  # in a shipped program the path of its source is relative, and there is no such file
f.__code__ = f.__code__.replace(co_filename=os.path.join("somelib", "core", "fast.py"))
f = numba.jit(nopython=True, cache=True)(f)
print(f(41), sum(f.stats.cache_hits.values()))
"""


def test_the_shipped_analysers_folder_is_the_same_wherever_it_starts(tmp_path):
    pytest.importorskip("numba")
    env = {k: v for k, v in os.environ.items() if k not in ("NUMBA_CACHE_DIR", compiled.OURS)} | {"PYTHONPATH": str(ROOT / "src")}
    (tmp_path / "lib").mkdir()
    (tmp_path / "lib" / "fastlib.py").write_text("def f(x):\n    return x + 1\n")
    said = []
    for k in range(2):
        here = tmp_path / f"started here {k}"
        here.mkdir()
        run = subprocess.run([sys.executable, "-c", USE, str(tmp_path / "cache"), str(tmp_path / "lib")], cwd=here, env=env, capture_output=True, text=True, timeout=120)
        assert run.returncode == 0, run.stderr
        said.append(run.stdout.split())
    assert said == [["42", "0"], ["42", "1"]]  # compiled once, found again from another folder
    saved = [f for f in (tmp_path / "cache" / "0").rglob("*") if f.is_file()]
    assert {f.suffix for f in saved} == {".nbi", ".nbc"} and saved[0].parent.name.startswith("core_")


def test_every_command_that_compiles_is_listed():
    """What uses numba (through librosa) must claim a folder first."""
    from riffline.cli import COMPILES
    from riffline.engine_main import ENGINE_COMMANDS

    assert set(COMPILES) - {"evaluate"} <= set(ENGINE_COMMANDS)
    assert {"analyze", "notes", "voices", "attach-audio"} <= set(COMPILES)
