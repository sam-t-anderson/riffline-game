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
    assert os.environ["HF_HOME"] == str(here / "models" / "hf")
    assert os.environ["HF_HUB_OFFLINE"] == "1"


def script(name):
    import importlib.util
    from pathlib import Path

    spec = importlib.util.spec_from_file_location(name, Path(__file__).resolve().parent.parent / "scripts" / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def test_an_ffmpeg_ships_with_what_it_needs(tmp_path, monkeypatch):
    """ffprobe and the libraries of a "shared" build, in a folder the analyser looks in."""
    build_engine = script("build_engine")
    source = tmp_path / "ffmpeg-n9-shared"
    (source / "bin").mkdir(parents=True)
    for name in ("ffmpeg.exe", "ffprobe.exe", "ffplay.exe", "avcodec-63.dll", "swscale-10.dll"):
        (source / "bin" / name).write_bytes(b"x")
    (source / "LICENSE.txt").write_text("LGPL")
    app = tmp_path / "app"
    build_engine.ship_ffmpeg(source / "bin" / "ffmpeg.exe", app)
    assert sorted(p.name for p in (app / "ffmpeg").iterdir()) == \
        ["LICENSE.txt", "avcodec-63.dll", "ffmpeg.exe", "ffprobe.exe", "swscale-10.dll"]
    isolated_env(monkeypatch)
    engine_main.configure_frozen(app, tmp_path / "cache")
    assert os.environ["RIFFLINE_FFMPEG"] == str(app / "ffmpeg" / "ffmpeg.exe")
    from riffline.engine.decode import find_ffprobe
    assert find_ffprobe() == str(app / "ffmpeg" / "ffprobe.exe")


def test_a_linux_ffmpeg_keeps_its_libraries_where_it_looks_for_them(tmp_path, monkeypatch):
    """In ../lib, each once, by the name programs ask for (libavcodec.so.63)."""
    build_engine = script("build_engine")
    source = tmp_path / "ffmpeg-n9-shared"
    for name in ("bin/ffmpeg", "bin/ffprobe", "bin/ffplay", "lib/libavcodec.so", "lib/libavcodec.so.63", "lib/libavcodec.so.63.24.100",
                 "lib/libavutil.so.61", "lib/libavutil.so.61.19.100", "LICENSE.txt"):
        (source / name).parent.mkdir(parents=True, exist_ok=True)
        (source / name).write_bytes(b"x")
    app = tmp_path / "app"
    build_engine.ship_ffmpeg(source / "bin" / "ffmpeg", app)
    shipped = sorted(p.relative_to(app / "ffmpeg").as_posix() for p in (app / "ffmpeg").rglob("*") if p.is_file())
    assert shipped == ["LICENSE.txt", "bin/ffmpeg", "bin/ffprobe", "lib/libavcodec.so.63", "lib/libavutil.so.61"]
    assert build_engine.shipped_ffmpeg(app) == app / "ffmpeg" / "bin" / "ffmpeg"
    isolated_env(monkeypatch)
    engine_main.configure_frozen(app, tmp_path / "cache")
    assert os.environ["RIFFLINE_FFMPEG"] == str(app / "ffmpeg" / "bin" / "ffmpeg")
    from riffline.engine.decode import find_ffprobe
    assert find_ffprobe() == str(app / "ffmpeg" / "bin" / "ffprobe")


def test_models_must_be_the_tested_ones(tmp_path):
    import hashlib

    fetch_models = script("fetch_models")
    (tmp_path / "snapshots").mkdir()
    (tmp_path / "snapshots" / "a.bin").write_bytes(b"weights")
    good = {"a.bin": hashlib.sha256(b"weights").hexdigest()}
    assert fetch_models.check([tmp_path], good) == []
    assert "missing" in fetch_models.check([tmp_path], good | {"b.bin": "00"})[0]
    (tmp_path / "snapshots" / "a.bin").write_bytes(b"other weights")
    assert "tested" in fetch_models.check([tmp_path], good)[0]


def test_frozen_setup_without_bundled_models_caches_downloads(tmp_path, monkeypatch):
    isolated_env(monkeypatch)
    engine_main.configure_frozen(tmp_path / "app", tmp_path / "cache")
    assert os.environ["HF_HOME"] == str(tmp_path / "cache" / "hf")
    assert "HF_HUB_OFFLINE" not in os.environ and "RIFFLINE_FFMPEG" not in os.environ


def test_the_shipped_analyser_has_every_command_the_game_uses():
    import re
    from pathlib import Path

    scripts = Path(__file__).resolve().parent.parent / "godot" / "scripts"
    used = set()
    for script in scripts.rglob("*.gd"):
        used |= set(re.findall(r'engine\.slice\(1\) \+ \["([a-z0-9-]+)"', script.read_text(encoding="utf-8")))
    assert {"analyze", "loudness", "lyrics", "mp3"} <= used
    assert used <= set(engine_main.ENGINE_COMMANDS), used - set(engine_main.ENGINE_COMMANDS)
