import subprocess
import threading

import numpy as np
import pytest
import soundfile as sf

from riffline.engine import decode
from riffline.engine.decode import Writer, find_ffmpeg, load_audio, write_ogg

ffmpeg = find_ffmpeg()
needs_ffmpeg = pytest.mark.skipif(ffmpeg is None, reason="ffmpeg not installed")

# (extension, ffmpeg encoder arguments)
FORMATS = [
    ("mp3", ["-c:a", "libmp3lame", "-b:a", "192k"]),
    ("flac", ["-c:a", "flac"]),
    ("m4a", ["-c:a", "aac", "-b:a", "192k"]),       # AAC
    ("caf", ["-c:a", "alac"]),                       # ALAC
    ("aiff", ["-c:a", "pcm_s16be"]),
    ("opus", ["-c:a", "libopus", "-b:a", "128k"]),
    ("wma", ["-c:a", "wmav2", "-b:a", "192k"]),
]


@pytest.fixture(scope="module")
def sine_wav(tmp_path_factory):
    path = tmp_path_factory.mktemp("audio") / "sine.wav"
    t = np.arange(44100 * 2) / 44100
    sf.write(str(path), (0.5 * np.sin(2 * np.pi * 440 * t)).astype(np.float32), 44100)
    return path


@needs_ffmpeg
@pytest.mark.parametrize("ext,codec", FORMATS, ids=[f[0] for f in FORMATS])
def test_decodes_format(sine_wav, tmp_path, ext, codec):
    target = tmp_path / f"sine.{ext}"
    result = subprocess.run([ffmpeg, "-v", "error", "-y", "-i", str(sine_wav), *codec, str(target)],
                            capture_output=True)
    if result.returncode != 0:
        pytest.skip(f"this ffmpeg build can't encode {ext}: {result.stderr.decode()[-200:]}")
    audio = load_audio(target, sr=44100, channels=2)
    assert audio.shape[0] == 2
    assert abs(audio.shape[1] / 44100 - 2.0) < 0.1
    spectrum = np.abs(np.fft.rfft(audio[0, 4410:4410 + 32768]))
    peak_hz = np.argmax(spectrum) * 44100 / 32768
    assert abs(peak_hz - 440) < 3


def write_dsf(path, freq=440.0, seconds=0.5, rate=2_822_400):
    """Minimal DSD64 stereo DSF file: 1-bit second-order sigma-delta of a sine.

    ffmpeg decodes DSD but can't encode it, so the test writes the file itself.
    """
    import struct

    n = int(seconds * rate) // 8 * 8
    x = 0.5 * np.sin(2 * np.pi * freq * np.arange(n) / rate)
    bits = np.empty(n, dtype=np.uint8)
    i1 = i2 = 0.0
    y = 0.0
    for k in range(n):  # second-order modulator
        i1 += x[k] - y
        i2 += i1 - y
        y = 1.0 if i2 >= 0 else -1.0
        bits[k] = 1 if y > 0 else 0
    data = np.packbits(bits, bitorder="little")  # DSF stores LSB first
    block = 4096
    padded = np.zeros(-(-len(data) // block) * block, dtype=np.uint8)
    padded[: len(data)] = data
    body = b"".join(padded[i:i + block].tobytes() * 2
                    for i in range(0, len(padded), block))  # L block, R block
    fmt = struct.pack("<4sQIIIIIIQII", b"fmt ", 52, 1, 0, 2, 2, rate, 1, n, block, 0)
    data_chunk = struct.pack("<4sQ", b"data", 12 + len(body)) + body
    total = 28 + len(fmt) + len(data_chunk)
    header = struct.pack("<4sQQQ", b"DSD ", 28, total, 0)
    path.write_bytes(header + fmt + data_chunk)


@needs_ffmpeg
def test_decodes_dsd(tmp_path):
    target = tmp_path / "sine.dsf"
    write_dsf(target)
    audio = load_audio(target, sr=44100, channels=2)
    assert abs(audio.shape[1] / 44100 - 0.5) < 0.05
    spectrum = np.abs(np.fft.rfft(audio[0, 2000:2000 + 16384]))
    peak_hz = np.argmax(spectrum) * 44100 / 16384
    assert abs(peak_hz - 440) < 5


def test_write_ogg_roundtrip(tmp_path):
    audio = np.zeros((2, 44100), dtype=np.float32)
    audio[:, :] = 0.25 * np.sin(2 * np.pi * 220 * np.arange(44100) / 44100)
    write_ogg(tmp_path / "x.ogg", audio, 44100)
    data, sr = sf.read(str(tmp_path / "x.ogg"))
    assert sr == 44100 and data.shape[1] == 2


def test_files_written_while_something_else_goes_on(tmp_path):
    """The same files as one after another; what goes wrong with one is known at the end."""
    tone = 0.25 * np.sin(2 * np.pi * 220 * np.arange(44100) / 44100, dtype=np.float32)
    songs = {f"{i}.ogg": np.stack([tone, tone * i / 6]) for i in range(6)}
    with Writer() as files:
        for name, audio in songs.items():
            files.write(tmp_path / "at once" / name, audio, 44100)
        files.finish()
    for name, audio in songs.items():
        write_ogg(tmp_path / name, audio, 44100)
        assert np.array_equal(sf.read(tmp_path / name)[0], sf.read(tmp_path / "at once" / name)[0])
    (tmp_path / "in the way").write_text("a file, not a folder")
    with pytest.raises(OSError):
        with Writer() as files:
            files.write(tmp_path / "in the way" / "x.ogg", tone, 44100)
            files.finish()


def test_after_a_problem_the_rest_isnt_written(tmp_path, monkeypatch):
    began, go_on = threading.Event(), threading.Event()
    written = []

    def slowly(path, audio, sr):
        began.set()
        go_on.wait(10)
        written.append(path)
    monkeypatch.setattr(decode, "write_ogg", slowly)
    with pytest.raises(ZeroDivisionError):
        with Writer(at_once=1) as files:
            for i in range(5):
                files.write(f"{i}.ogg", None, 44100)
            began.wait(10)
            threading.Timer(0.2, go_on.set).start()
            1 / 0
    assert written == ["0.ogg"]
