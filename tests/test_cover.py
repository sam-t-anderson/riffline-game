"""Album covers: from inside the file, or from a picture beside it."""
import subprocess

import numpy as np
import pytest
import soundfile as sf

from riffline.engine.cover import beside, save_cover
from riffline.engine.decode import find_ffmpeg

needs_ffmpeg = pytest.mark.skipif(not find_ffmpeg(), reason="needs ffmpeg")


def ffmpeg(*args):
    subprocess.run([find_ffmpeg(), "-y", "-loglevel", "error", *map(str, args)], check=True)


def size_and_color(path):
    """(width, height, average RGB) of a picture, decoded by ffmpeg."""
    raw = subprocess.run([find_ffmpeg(), "-loglevel", "error", "-i", str(path), "-vf", "scale=1:1", "-f", "rawvideo",
                          "-pix_fmt", "rgb24", "-"], check=True, capture_output=True).stdout
    info = subprocess.run([find_ffmpeg(), "-hide_banner", "-i", str(path)], capture_output=True, text=True).stderr
    width, height = next(part for part in info.replace(",", " ").split() if "x" in part and part.replace("x", "").isdigit()
                         and not part.startswith("0x")).split("x")
    return int(width), int(height), tuple(raw[:3])


@pytest.fixture
def song(tmp_path):
    audio = tmp_path / "music" / "Song.wav"
    audio.parent.mkdir()
    sf.write(audio, 0.1 * np.sin(np.arange(44100) / 20), 44100)
    (tmp_path / "out").mkdir()
    return audio


@needs_ffmpeg
def test_the_picture_inside_the_file(song, tmp_path):
    art = tmp_path / "art.png"
    ffmpeg("-f", "lavfi", "-i", "color=red:s=900x900", "-frames:v", "1", art)
    ffmpeg("-f", "lavfi", "-i", "color=blue:s=300x300", "-frames:v", "1", song.parent / "cover.jpg")  # the file's own wins
    tagged = song.with_suffix(".mp3")
    ffmpeg("-i", song, "-i", art, "-map", "0:a", "-map", "1:v", "-c:v", "mjpeg", "-disposition:v", "attached_pic", tagged)
    found = save_cover(tagged, tmp_path / "out")
    width, height, (r, g, b) = size_and_color(found)
    assert (width, height) == (512, 512) and r > 200 and g < 60 and b < 60


@needs_ffmpeg
def test_a_picture_beside_the_file(song, tmp_path):
    assert save_cover(song, tmp_path / "out") is None and not (tmp_path / "out" / "cover.jpg").exists()
    ffmpeg("-f", "lavfi", "-i", "color=blue:s=300x200", "-frames:v", "1", song.parent / "Folder.png")
    width, height, (r, g, b) = size_and_color(save_cover(song, tmp_path / "out"))
    assert (width, height) == (300, 200) and b > 200 and r < 60  # small ones aren't blown up


@needs_ffmpeg
def test_a_music_videos_first_frame_is_not_a_cover(tmp_path):
    video = tmp_path / "clip.mkv"
    ffmpeg("-f", "lavfi", "-i", "color=green:s=320x240:d=1", "-f", "lavfi", "-i", "sine=d=1", "-c:v", "mpeg4", "-c:a", "flac", video)
    (tmp_path / "out").mkdir()
    assert save_cover(video, tmp_path / "out") is None


def test_the_usual_names_and_the_songs_own(tmp_path):
    for name in ("Folder.jpg", "random.png", "notes.txt"):
        (tmp_path / name).write_bytes(b"")
    assert beside(tmp_path / "Song.flac").name == "Folder.jpg"
    (tmp_path / "song.png").write_bytes(b"")
    assert beside(tmp_path / "Song.flac").name == "song.png"
    assert beside(tmp_path / "nowhere" / "Song.flac") is None
