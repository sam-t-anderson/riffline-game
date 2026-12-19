"""Loudness: the standard's reference values, and adding it to songs analysed before."""
import json

import numpy as np
import pytest
import soundfile as sf

from riffline.cli import main
from riffline.engine.loudness import add_to_song, measure


def tone(hz, level_db, seconds=5.0, sr=48000):
    return 10 ** (level_db / 20) * np.sin(2 * np.pi * hz * np.arange(int(seconds * sr)) / sr)


@pytest.mark.parametrize("sr", [44100, 48000])
def test_the_standards_reference_tone(sr):
    """BS.1770: a 997 Hz sine at 0 dBFS in one channel reads -3.01 LUFS, in two 0.0."""
    one = measure(tone(997, 0, sr=sr), sr)
    assert one["lufs"] == pytest.approx(-3.0, abs=0.1) and one["peakDb"] == pytest.approx(0.0, abs=0.1)
    two = measure(np.stack([tone(997, -20, sr=sr)] * 2), sr)
    assert two["lufs"] == pytest.approx(-20.0, abs=0.1) and two["peakDb"] == pytest.approx(-20.0, abs=0.1)


def test_quiet_passages_and_silence_do_not_count():
    loud, quiet = tone(997, -20, 6), tone(997, -50, 6)
    assert measure(np.concatenate([loud, quiet, np.zeros(48000 * 4)]), 48000)["lufs"] == \
        pytest.approx(measure(loud, 48000)["lufs"], abs=0.3)
    assert measure(np.zeros(48000), 48000) is None
    assert measure(tone(997, -20, 0.1), 48000) is None


def test_bass_counts_for_less_than_treble():
    assert measure(tone(40, -20), 48000)["lufs"] < measure(tone(997, -20), 48000)["lufs"] - 4
    assert measure(tone(4000, -20), 48000)["lufs"] > measure(tone(997, -20), 48000)["lufs"] + 2


def test_adds_it_to_a_library_and_keeps_the_rest(tmp_path, capsys):
    for name in ("one", "two"):
        (tmp_path / name).mkdir()
        sf.write(tmp_path / name / "mix.wav", tone(997, -20 if name == "one" else -10), 48000)
        (tmp_path / name / "chart.json").write_text(json.dumps(
            {"format": "riffline-chart", "song": {"title": "Ä " + name}, "audio": {"mix": "mix.wav", "stems": {}}}), encoding="utf-8")
    (tmp_path / "broken").mkdir()
    (tmp_path / "broken" / "chart.json").write_text("not json", encoding="utf-8")
    assert main(["loudness", str(tmp_path)]) == 0
    chart = json.loads((tmp_path / "one" / "chart.json").read_text(encoding="utf-8"))
    assert chart["audio"]["loudness"]["lufs"] == pytest.approx(-23.0, abs=0.2)
    assert chart["song"]["title"] == "Ä one" and not list(tmp_path.glob("*/*.new"))
    assert "broken" in capsys.readouterr().err
    assert add_to_song(tmp_path / "one") is None  # already there
    assert add_to_song(tmp_path / "one", again=True) is not None
