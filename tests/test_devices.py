"""Where the trained models run (devices.py), with a stand-in for PyTorch: the tests don't have the real one."""
import sys
import types

import pytest

from riffline.engine import devices


@pytest.fixture
def torch(monkeypatch):
    """A PyTorch that sees the cards in `there` and notes what's done with them."""
    fake = types.ModuleType("torch")
    fake.there, fake.freed = set(), []
    fake.cuda = types.SimpleNamespace(is_available=lambda: "cuda" in fake.there, empty_cache=lambda: fake.freed.append("cuda"))
    fake.mps = types.SimpleNamespace(empty_cache=lambda: fake.freed.append("mps"))
    fake.backends = types.SimpleNamespace(
        cuda=types.SimpleNamespace(matmul=types.SimpleNamespace(allow_tf32=True)), cudnn=types.SimpleNamespace(allow_tf32=True),
        mps=types.SimpleNamespace(is_available=lambda: "mps" in fake.there))
    monkeypatch.setitem(sys.modules, "torch", fake)
    return fake


def test_a_model_runs_on_the_graphics_card_if_there_is_one(torch):
    assert devices.on_best(lambda device: device, "it") == "cpu"
    torch.there = {"cuda"}
    assert devices.on_best(lambda device: device, "it") == "cuda" and torch.freed == ["cuda"]
    # As exact as the processor, or a song's beats depend on where they were found.
    assert not torch.backends.cuda.matmul.allow_tf32 and not torch.backends.cudnn.allow_tf32


def test_only_what_was_tried_on_a_macs_graphics_runs_there(torch):
    torch.there = {"mps"}
    assert devices.on_best(lambda device: device, "it") == "cpu"
    assert devices.on_best(lambda device: device, "it", mac=True) == "mps" and torch.freed == ["mps"]


def test_the_processor_takes_over_when_the_card_cant(torch, capsys):
    torch.there = {"cuda"}
    tried = []

    def run(device):
        tried.append(device)
        if device != "cpu":
            raise RuntimeError("CUDA out of memory")
        return 7
    assert devices.on_best(run, "separating the instruments") == 7 and tried == ["cuda", "cpu"]
    assert torch.freed == ["cuda"]  # (what the failed try had is given back)
    said = capsys.readouterr()
    assert "separating the instruments" in said.err and "out of memory" in said.err and said.out == ""  # (stdout is the game's)


def test_what_the_processor_cant_do_either_is_a_problem(torch):
    torch.there = {"cuda"}
    with pytest.raises(ValueError):
        devices.on_best(lambda device: int("no"), "it")
