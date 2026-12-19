"""A saved performance as an MP3: the same length, in time, with its title."""
import numpy as np
import pytest
import soundfile as sf

from riffline.cli import main


@pytest.mark.parametrize("sr", [44100, 48000, 96000])
def test_a_wav_as_an_mp3(tmp_path, sr):
    t = np.arange(sr * 12) / sr
    tone = np.stack([0.5 * np.sin(2 * np.pi * 440 * t), 0.5 * np.sin(2 * np.pi * 660 * t)], axis=1)
    tone[: sr * 7] = 0.0  # it comes in at seven seconds
    sf.write(tmp_path / "in.wav", tone, sr, subtype="PCM_16")
    out = tmp_path / "Me, live \u266a.mp3"
    assert main(["mp3", str(tmp_path / "in.wav"), str(out), "--title", "Song (drums)"]) == 0
    heard, rate = sf.read(out)
    assert heard.shape[1] == 2 and abs(len(heard) / rate - 12.0) < 0.001
    starts = np.argmax(np.abs(heard[:, 0]) > 0.2) / rate
    assert abs(starts - 7.0) < 0.005
    later = heard[int(8 * rate):int(9 * rate)]
    assert [round(np.argmax(np.abs(np.fft.rfft(later[:, c]))) / 10) * 10 for c in range(2)] == [440, 660]
    assert sf.SoundFile(out).title == "Song (drums)"
    assert out.stat().st_size < 12 * 30000


def test_no_wav_to_turn_into_one(tmp_path, capsys):
    assert main(["mp3", str(tmp_path / "gone.wav"), str(tmp_path / "out.mp3")]) == 1
    assert "error" in capsys.readouterr().err
