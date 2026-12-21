"""The optional trained models: one that breaks never costs the player the whole song."""
import sys
import types
from pathlib import Path

import pytest
import soundfile as sf

from riffline.engine import lyrics, models, pipeline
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
    assert thresholds["kick"] > drum_model.HIHAT_THRESHOLD  # (the other pieces keep theirs)
