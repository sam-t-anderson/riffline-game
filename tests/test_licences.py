"""The licence texts that ship with the analyser (scripts/collect_licences.py)."""
import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("collect_licences", ROOT / "scripts" / "collect_licences.py")
licences = importlib.util.module_from_spec(spec)
spec.loader.exec_module(licences)


def headings(text: str) -> list[str]:
    lines = text.split("\n")
    return [lines[i + 1].split(" ")[0].lower() for i in range(len(lines) - 3)
            if lines[i] == lines[i + 3] == licences.RULE and lines[i + 2].startswith("Licence: ")]


def test_lists_what_the_analyser_needs_and_what_that_needs():
    text, notes = licences.collect(full=False)
    names = headings(text)
    assert names[0] == "python"
    assert {"numpy", "scipy", "librosa", "soundfile", "numba", "llvmlite"} <= set(names)  # the last two through librosa
    assert not {"pygame-ce", "sounddevice", "pytest"} & set(names)
    assert len(names) == len(set(names))
    assert "Redistribution and use in source and binary forms" in text
    # (A small package may come without its text: the build says so, and it's added by hand.)
    assert not [n for n in notes if any(big in n for big in ("numpy", "scipy", "librosa", "soundfile", "soxr"))]


def test_packages_that_leave_their_licence_out():
    """Both are in the full analyser (the lyrics model)."""
    for name, words in (("ctranslate2", "MIT License"), ("tokenizers", "Apache License")):
        assert words in (ROOT / "scripts" / "licences" / f"{name}.txt").read_text(encoding="utf-8")


def test_the_game_carries_the_projects_own_licence():
    assert (ROOT / "godot/assets/LICENSE.txt").read_text(encoding="utf-8") == (ROOT / "LICENSE").read_text(encoding="utf-8")
    presets = (ROOT / "godot/export_presets.cfg").read_text(encoding="utf-8")
    assert presets.count("assets/LICENSE.txt") == presets.count("include_filter=") >= 5
