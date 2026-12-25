"""Where the trained models run (devices.py), with a stand-in for PyTorch: the tests don't have the real one."""
import subprocess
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


def test_pytorch_is_loaded_before_the_lyrics_model():
    """The other way round, the first model on an NVIDIA card ends the program (devices.before_ctranslate2). In a program
    of its own, where nothing is loaded yet."""
    code = ("import sys, types; from riffline.engine import devices, lyrics, pipeline\n"
            "order = []\n"
            "pipeline.before_ctranslate2 = lambda: order.append('torch')\n"
            "lyrics.transcriber_available = lambda: order.append('faster-whisper')\n"
            "import numpy, soundfile, tempfile, pathlib\n"
            "at = pathlib.Path(tempfile.mkdtemp())\n"
            "tone = numpy.sin(numpy.arange(22050 * 4) * 0.06) * (numpy.arange(22050 * 4) % 11025 < 6000)\n"
            "soundfile.write(at / 'x.wav', tone, 22050)\n"
            "pipeline.analyze(at / 'x.wav', at / 'out', pipeline.Options(separation='none', beats='builtin', chords='builtin',\n"
            "    transcription='builtin', write_audio=False))\n"
            "print(order[:2])")
    said = subprocess.run([sys.executable, "-c", code], capture_output=True, text=True, timeout=300)
    assert said.stdout.strip().endswith("['torch', 'faster-whisper']"), said.stdout + said.stderr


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


def test_the_processor_takes_over_from_a_card_thats_gone(torch, monkeypatch):
    """After its driver started again, say, even giving back its memory fails."""
    torch.there = {"cuda"}

    def gone(*_):
        raise RuntimeError("Returning 710 (CUDA_ERROR_ASSERT) from cuMemFree_v2")
    torch.cuda.empty_cache = gone
    assert devices.on_best(lambda device: 7 if device == "cpu" else gone(), "hearing the drums") == 7


def test_the_lyrics_models_library_comes_after_pytorch(tmp_path, monkeypatch):
    (tmp_path / "torch.py").write_text("")
    monkeypatch.syspath_prepend(tmp_path)
    monkeypatch.delitem(sys.modules, "torch", raising=False)
    devices.before_ctranslate2()
    assert sys.modules.pop("torch").__file__ == str(tmp_path / "torch.py")


def test_what_the_processor_cant_do_either_is_a_problem(torch):
    torch.there = {"cuda"}
    with pytest.raises(ValueError):
        devices.on_best(lambda device: int("no"), "it")
