"""The optional trained models: one that breaks never costs the player the whole song."""
import contextlib
import sys
import types
from pathlib import Path

import numpy as np
import pytest
import soundfile as sf

from riffline.engine import devices, lyrics, models, pipeline, separate
from riffline.engine.pipeline import Helpers, Options, analyze

sys.path.insert(0, str(Path(__file__).resolve().parent))
import synth  # noqa: E402


def broken(*_, **__):
    raise AttributeError("module 'torch.jit' has no attribute 'script'")


def test_a_part_is_done_without_its_model(capsys):
    helpers = Helpers()
    assert helpers.run("sum", False, sum, [1, 2]) == 3 and helpers.failed == []
    assert helpers.run("transkun", False, broken) is None and helpers.failed == ["transkun"]
    assert "transkun failed" in capsys.readouterr().err
    with pytest.raises(AttributeError):  # asked for by name: say so instead
        helpers.run("transkun", True, broken)


@pytest.mark.slow
def test_a_song_is_charted_when_every_model_breaks(tmp_path, monkeypatch):
    audio, truth = synth.song([("Verse", 6, "verse", 0.6)])
    path = tmp_path / "song.wav"
    sf.write(path, audio, synth.SR)
    for name in ("demucs_available", "beat_this_available", "chordia_available", "basic_pitch_available", "transkun_available"):
        monkeypatch.setattr(pipeline, name, lambda: True)
    for name in ("separate_demucs", "track_beats_neural", "recognise_chords_neural", "transcribe_basic_pitch", "transcribe_piano"):
        monkeypatch.setattr(pipeline, name, broken)
    chart = analyze(path, tmp_path / "out", Options(write_audio=False))
    assert chart["analysis"]["failed"] == ["beat-this", "demucs", "lv-chordia"]
    assert (chart["analysis"]["separation"], chart["analysis"]["beats"], chart["analysis"]["chords"]) == \
        ("hpss", "builtin", "templates")
    assert len(chart["tempo"]["beats"]) > 15 and chart["tracks"]["drums"]["notes"] and chart["tracks"]["bass"]["notes"]
    with pytest.raises(AttributeError):
        analyze(path, tmp_path / "out", Options(write_audio=False, separation="demucs"))


def test_drums_without_their_model(tmp_path, monkeypatch):
    """One that breaks: the drums are heard the built-in way, unless the model was asked for."""
    audio, _ = synth.song([("Verse", 4, "verse", 0.6)])
    path = tmp_path / "song.wav"
    sf.write(path, audio, synth.SR)
    monkeypatch.setattr(pipeline.drum_model, "available", lambda: True)
    monkeypatch.setattr(pipeline.drum_model, "detect", broken)
    quick = dict(write_audio=False, instruments=("drums",), separation="hpss", beats="builtin", chords="templates")
    chart = analyze(path, tmp_path / "out", Options(**quick))
    assert chart["analysis"]["failed"] == ["drum-model"]
    assert chart["tracks"]["drums"]["source"] == "band-onsets" and chart["tracks"]["drums"]["notes"]
    with pytest.raises(AttributeError):
        analyze(path, tmp_path / "out", Options(**quick, drums="neural"))


def test_chords_a_card_cant_do_go_to_the_processor(monkeypatch):
    """lv-chordia takes the card whenever PyTorch counts one, and a long song is too much for it."""
    torch, tried = types.ModuleType("torch"), []
    torch.load = None
    torch.cuda = types.SimpleNamespace(is_available=lambda: True, device_count=lambda: 1, empty_cache=lambda: None)
    exact = types.SimpleNamespace(allow_tf32=False)
    torch.backends = types.SimpleNamespace(cuda=types.SimpleNamespace(matmul=exact), cudnn=exact)

    def chord_recognition(path, vocabulary):
        tried.append(torch.cuda.device_count())
        if tried[-1]:
            raise RuntimeError("cuDNN error: CUDNN_STATUS_NOT_SUPPORTED")
        return [{"start_time": 0, "end_time": 2, "chord": "C:maj"}]
    package, common = types.ModuleType("lv_chordia"), types.ModuleType("lv_chordia.mir.common")
    package.chord_recognition = chord_recognition
    common.CACHE_DATA_PATH = "."
    for name, module in (("torch", torch), ("lv_chordia", package), ("lv_chordia.mir", types.ModuleType("lv_chordia.mir")),
                         ("lv_chordia.mir.common", common)):
        monkeypatch.setitem(sys.modules, name, module)
    assert models.recognise_chords_neural(np.zeros(22050, dtype=np.float32), 22050) == [(0.0, 2.0, "C:maj")]
    assert tried == [1, 0] and torch.cuda.device_count() == 1  # (and it's counted again afterwards)


def test_separating_starts_with_a_whole_model_each_time(monkeypatch):
    """A model that ran out of the card's memory halfway there is no use to the processor."""
    class Tensor(np.ndarray):
        def cpu(self):
            return self

        def numpy(self):
            return np.asarray(self)

    class Model:
        samplerate, sources, where = 44100, ["drums", "piano"], "cpu"

        def eval(self):
            return self

    def apply_model(model, wav, device, **_):
        if model.where != "cpu":
            raise RuntimeError("CUDA out of memory")
        model.where = device
        if device != "cpu":
            raise RuntimeError("CUDA out of memory")
        return np.stack([wav[0], wav[0] * 0]).view(Tensor)[None]
    torch = types.ModuleType("torch")
    torch.float32, torch.Tensor = np.float32, Tensor
    torch.tensor = lambda x, dtype: np.array(x, dtype).view(Tensor)
    torch.no_grad = contextlib.nullcontext
    package, apply, pretrained = (types.ModuleType(n) for n in ("demucs", "demucs.apply", "demucs.pretrained"))
    apply.apply_model, pretrained.get_model = apply_model, lambda name: Model()
    for name, module in (("torch", torch), ("demucs", package), ("demucs.apply", apply), ("demucs.pretrained", pretrained)):
        monkeypatch.setitem(sys.modules, name, module)
    monkeypatch.setattr(devices, "cards", lambda mac=False: ["cuda"])
    monkeypatch.setattr(devices, "free", lambda device: None)
    sound = np.random.default_rng(0).standard_normal((2, 4410)).astype(np.float32)
    stems = separate.separate_demucs(sound, 44100)
    assert set(stems) == {"drums", "keys"} and np.allclose(stems["drums"], sound - sound.mean(), atol=1e-4)


def test_the_lyrics_model_loads_without_its_file_reader(monkeypatch):
    """PyAV is left out of shipped analysers; faster-whisper only needs the name to exist."""
    monkeypatch.setitem(sys.modules, "av", None)  # as if it weren't installed
    lyrics._install_av_shim()
    assert isinstance(sys.modules["av"], types.ModuleType)


def test_only_the_chord_models_own_files_are_trusted(tmp_path, monkeypatch):
    """Files elsewhere keep PyTorch's safe loading; afterwards everything does."""
    asked = []
    torch = types.ModuleType("torch")
    torch.load = load = lambda file, *_, **kwargs: asked.append((Path(file).name, kwargs.get("weights_only")))
    common = types.ModuleType("lv_chordia.mir.common")
    common.CACHE_DATA_PATH = str(tmp_path / "weights")
    for name, module in (("torch", torch), ("lv_chordia", types.ModuleType("lv_chordia")),
                         ("lv_chordia.mir", types.ModuleType("lv_chordia.mir")), ("lv_chordia.mir.common", common)):
        monkeypatch.setitem(sys.modules, name, module)
    with models._own_weights():
        torch.load(str(tmp_path / "weights" / "chords.sdict"))
        torch.load(str(tmp_path / "somewhere" / "else.pt"))
    assert asked == [("chords.sdict", False), ("else.pt", None)] and torch.load is load


def test_hi_hats_are_not_held_to_the_trained_threshold():
    """The trained 0.7 missed most hi-hats in drums separated from a full mix (docs/EVALUATION.md)."""
    import pytest
    from riffline.engine import drum_model

    if not drum_model.available():
        pytest.skip("no drum model here")
    _, thresholds = drum_model._model()
    assert thresholds["hihat"] <= drum_model.HIHAT_THRESHOLD and thresholds["hihat-open"] <= drum_model.HIHAT_THRESHOLD
    assert thresholds["ride"] <= drum_model.RIDE_THRESHOLD
    assert thresholds["kick"] > drum_model.HIHAT_THRESHOLD  # (the other pieces keep theirs)
