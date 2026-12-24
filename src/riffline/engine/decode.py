"""Decode any audio file to float32 PCM.

ffmpeg does the work for every format it knows (which is nearly all of them,
DSD included). Without ffmpeg, libsndfile still covers WAV, FLAC, AIFF and OGG.
The engine never restricts what may be imported: if a decoder can read it, it
can be charted.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
from concurrent.futures import Future, ThreadPoolExecutor
from pathlib import Path

import numpy as np

from .text import artist_and_title, mend

# Extensions offered in file pickers. Not a whitelist: anything ffmpeg decodes works.
AUDIO_EXTENSIONS = {
    ".mp3": "MP3",
    ".flac": "FLAC",
    ".wav": "WAV",
    ".wave": "WAV",
    ".aif": "AIFF",
    ".aiff": "AIFF",
    ".aifc": "AIFF-C",
    ".m4a": "AAC / ALAC (MPEG-4 audio)",
    ".aac": "AAC (ADTS)",
    ".alac": "ALAC",
    ".caf": "Core Audio Format",
    ".dsf": "DSD (DSF)",
    ".dff": "DSD (DSDIFF)",
    ".ogg": "Ogg Vorbis",
    ".oga": "Ogg audio",
    ".opus": "Opus",
    ".wma": "Windows Media Audio",
    ".ape": "Monkey's Audio",
    ".wv": "WavPack",
    ".tta": "True Audio",
    ".mpc": "Musepack",
    ".ac3": "Dolby Digital",
    ".mka": "Matroska audio",
    ".webm": "WebM audio",
    ".mp4": "MPEG-4 (audio track)",
    ".mkv": "Matroska (audio track)",
    ".mov": "QuickTime (audio track)",
}

SNDFILE_EXTENSIONS = {".wav", ".wave", ".flac", ".aif", ".aiff", ".aifc", ".ogg", ".oga", ".mp3"}


class DecodeError(RuntimeError):
    pass


def find_ffmpeg() -> str | None:
    """RIFFLINE_FFMPEG, then PATH, then the imageio-ffmpeg wheel if installed."""
    env = os.environ.get("RIFFLINE_FFMPEG")
    if env and Path(env).exists():
        return env
    found = shutil.which("ffmpeg")
    if found:
        return found
    try:
        import imageio_ffmpeg  # type: ignore

        return imageio_ffmpeg.get_ffmpeg_exe()
    except Exception:
        return None


def find_ffprobe() -> str | None:
    ffmpeg = find_ffmpeg()
    if ffmpeg:
        sibling = Path(ffmpeg).with_name(Path(ffmpeg).name.replace("ffmpeg", "ffprobe"))
        if sibling.exists():
            return str(sibling)
    return shutil.which("ffprobe")


def read_tags(path: str | Path) -> dict:
    """Title/artist/album/duration from the file's tags, best effort."""
    path = Path(path)
    artist, title = artist_and_title(path.stem)
    info = {"title": title, "artist": artist, "album": "", "durationSec": None}
    ffprobe = find_ffprobe()
    if ffprobe:
        try:
            out = subprocess.run(
                [ffprobe, "-v", "error", "-show_entries", "format=duration:format_tags",
                 "-of", "json", str(path)],
                capture_output=True, timeout=30, check=True,
            ).stdout
            fmt = json.loads(out or b"{}").get("format", {})
            tags = {k.lower(): mend(str(v)) for k, v in (fmt.get("tags") or {}).items()}
            if tags.get("title"):  # else the file's name is all there is
                info["title"], info["artist"] = tags["title"], ""
            info["artist"] = tags.get("artist") or tags.get("album_artist") or info["artist"]
            info["album"] = tags.get("album") or ""
            if fmt.get("duration"):
                info["durationSec"] = float(fmt["duration"])
            # Unsynced lyrics: ID3 USLT shows up as "lyrics-eng" and the like, Vorbis/FLAC as
            # LYRICS or UNSYNCEDLYRICS, MP4 as ©lyr.
            for k, v in tags.items():
                if k.startswith(("lyrics", "unsyncedlyrics", "\u00a9lyr")) and str(v).strip():
                    info["lyrics"] = str(v)
                    break
        except (subprocess.SubprocessError, ValueError, OSError):
            pass
    return info


def load_audio(path: str | Path, sr: int = 44100, channels: int = 2) -> np.ndarray:
    """Decode to float32 of shape (channels, samples) at the given sample rate."""
    path = Path(path)
    if not path.exists():
        raise DecodeError(f"File not found: {path}")
    ffmpeg = find_ffmpeg()
    if ffmpeg:
        return _load_ffmpeg(ffmpeg, path, sr, channels)
    if path.suffix.lower() in SNDFILE_EXTENSIONS:
        return _load_sndfile(path, sr, channels)
    raise DecodeError(
        f"Decoding {path.suffix or 'this file'} needs ffmpeg. Install ffmpeg, put it on PATH "
        "or set RIFFLINE_FFMPEG to its location."
    )


def _load_ffmpeg(ffmpeg: str, path: Path, sr: int, channels: int) -> np.ndarray:
    cmd = [
        ffmpeg, "-nostdin", "-hide_banner", "-loglevel", "error",
        "-i", str(path), "-map", "0:a:0", "-vn",
        "-ac", str(channels), "-ar", str(sr),
        "-f", "f32le", "-acodec", "pcm_f32le", "pipe:1",
    ]
    proc = subprocess.run(cmd, capture_output=True)
    if proc.returncode != 0 or not proc.stdout:
        message = proc.stderr.decode("utf-8", "replace").strip().splitlines()
        raise DecodeError(f"ffmpeg could not decode {path.name}: {message[-1] if message else 'no audio stream'}")
    audio = np.frombuffer(proc.stdout, dtype="<f4")
    audio = audio[: len(audio) - len(audio) % channels]
    return audio.reshape(-1, channels).T.copy()


def _load_sndfile(path: Path, sr: int, channels: int) -> np.ndarray:
    import soundfile as sf

    data, file_sr = sf.read(str(path), dtype="float32", always_2d=True)
    data = data.T
    if data.shape[0] != channels:
        mono = data.mean(axis=0, keepdims=True)
        data = np.repeat(mono, channels, axis=0)
    if file_sr != sr:
        import librosa

        data = librosa.resample(data, orig_sr=file_sr, target_sr=sr)
    return data.astype(np.float32)


class Writer:
    """Writes sound files while something else goes on. Each takes a core a second or more for every minute of song, so
    several are written at once, and nobody waits for them before the end:

        with Writer() as files:
            files.write(path, audio, sr)
            ...
            files.finish()
    """

    def __init__(self, at_once: int = 4) -> None:
        self._pool = ThreadPoolExecutor(at_once, thread_name_prefix="writing")
        self._files: list[Future] = []

    def write(self, path: str | Path, audio: np.ndarray, sr: int) -> None:
        """Like `write_ogg`, some time before `finish` returns. `audio` mustn't change until then."""
        self._files.append(self._pool.submit(write_ogg, path, audio, sr))

    def finish(self) -> None:
        """Wait for all of them. What went wrong with one goes wrong here."""
        for file in self._files:
            file.result()
        self._files.clear()

    def __enter__(self) -> Writer:
        return self

    def __exit__(self, *problem) -> None:
        self._pool.shutdown(wait=True, cancel_futures=True)  # (after a problem elsewhere, the rest isn't written)


def write_ogg(path: str | Path, audio: np.ndarray, sr: int, quality: float = 0.6) -> None:
    """Write (channels, samples) float audio as Ogg Vorbis, which every Chromium plays."""
    import soundfile as sf

    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    audio = np.asarray(audio, dtype=np.float32)
    if audio.ndim == 1:
        audio = audio[None, :]
    frames = audio.T
    block = sr * 10
    with sf.SoundFile(str(path), "w", samplerate=sr, channels=frames.shape[1],
                      format="OGG", subtype="VORBIS", compression_level=1.0 - quality) as f:
        for start in range(0, len(frames), block):
            f.write(np.clip(frames[start:start + block], -1.0, 1.0))  # (a block at a time: several files are written at once)
