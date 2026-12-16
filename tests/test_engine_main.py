"""The standalone analyser's entry point (riffline-engine)."""
import os

from riffline import engine_main


def test_no_command_prints_help_instead_of_starting_the_game(capsys):
    assert engine_main.main([]) == 0
    assert "song analyser" in capsys.readouterr().out
    assert engine_main.main(["play"]) == 2  # the game isn't part of the analyser


def test_info_json_runs(capsys):
    assert engine_main.main(["info", "--json"]) == 0
    assert '"version"' in capsys.readouterr().out


def isolated_env(monkeypatch):
    """configure_frozen sets variables; keep them out of the other tests."""
    env = {k: v for k, v in os.environ.items()
           if k not in ("RIFFLINE_FFMPEG", "NUMBA_CACHE_DIR", "HF_HOME", "HF_HUB_OFFLINE", "TORCH_HOME")}
    monkeypatch.setattr(os, "environ", env)


def test_frozen_setup_uses_files_beside_the_program(tmp_path, monkeypatch):
    isolated_env(monkeypatch)
    here, cache = tmp_path / "app", tmp_path / "cache"
    (here / "models" / "hf").mkdir(parents=True)
    (here / "ffmpeg.exe").write_bytes(b"")
    engine_main.configure_frozen(here, cache)
    assert os.environ["RIFFLINE_FFMPEG"] == str(here / "ffmpeg.exe")
    assert os.environ["NUMBA_CACHE_DIR"] == str(cache / "numba")
    assert os.environ["HF_HOME"] == str(here / "models" / "hf")
    assert os.environ["HF_HUB_OFFLINE"] == "1"


def test_frozen_setup_without_bundled_models_caches_downloads(tmp_path, monkeypatch):
    isolated_env(monkeypatch)
    engine_main.configure_frozen(tmp_path / "app", tmp_path / "cache")
    assert os.environ["HF_HOME"] == str(tmp_path / "cache" / "hf")
    assert "HF_HUB_OFFLINE" not in os.environ and "RIFFLINE_FFMPEG" not in os.environ
