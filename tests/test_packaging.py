"""What a release needs to carry, and the version it says it is."""
import importlib.util
import re
import sys
import time
from pathlib import Path

import pytest

import riffline

ROOT = Path(__file__).resolve().parent.parent
GODOT = ROOT / "godot"


def test_one_version_everywhere():
    presets = (GODOT / "export_presets.cfg").read_text(encoding="utf-8")
    version = riffline.__version__
    assert f'config/version="{version}"' in (GODOT / "project.godot").read_text(encoding="utf-8")
    assert f'version = "{version}"' in (ROOT / "pyproject.toml").read_text(encoding="utf-8")
    assert set(re.findall(r'(?:short_version|version/name)="(.+)"', presets)) == {version}
    assert set(re.findall(r'(?:file|product)_version="(.+)"', presets)) == {version + ".0"}


def test_the_demos_sounds_are_exported_as_they_are():
    """The game reads a song's .ogg files itself. Imported the usual way, Godot leaves them out of an
    export and puts its own copy in, and the demo would be silent."""
    sounds = sorted((GODOT / "songs").rglob("*.ogg"))
    assert len(sounds) > 10
    for sound in sounds:
        assert 'importer="keep"' in sound.with_name(sound.name + ".import").read_text(encoding="utf-8"), sound


def test_a_stuck_export_is_stopped():
    sys.path.insert(0, str(ROOT / "scripts"))
    spec = importlib.util.spec_from_file_location("package_game", ROOT / "scripts" / "package_game.py")
    package_game = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(package_game)
    started = time.time()
    assert package_game.run_for([sys.executable, "-c", "import time; time.sleep(60)"], 1.0) is False
    assert time.time() - started < 15
    assert package_game.run_for([sys.executable, "-c", "pass"], 30.0) is True
    with pytest.raises(SystemExit):
        package_game.run_for([sys.executable, "-c", "raise SystemExit(3)"], 30.0)
