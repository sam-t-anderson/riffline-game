"""Album covers: the picture inside the audio file, or beside it, kept with the song as cover.jpg."""

from __future__ import annotations

import subprocess
from pathlib import Path

from .decode import find_ffmpeg

SIZE = 512  # pixels: sharp at every size the game shows
NAMES = ("cover", "folder", "front", "album", "albumart")  # what music players look for beside the songs
TYPES = (".jpg", ".jpeg", ".png", ".webp")


def beside(audio: Path) -> Path | None:
    """A cover in the same folder: named after the song, or one of the usual names."""
    try:
        pictures = {p.stem.lower(): p for p in audio.parent.iterdir() if p.suffix.lower() in TYPES and p.is_file()}
    except OSError:
        return None
    for name in (audio.stem.lower(), *NAMES):
        if name in pictures:
            return pictures[name]
    return None


def _convert(ffmpeg: str, source: Path, streams: list[str], out: Path) -> bool:
    scale = f"scale='min({SIZE},iw)':'min({SIZE},ih)':force_original_aspect_ratio=decrease"
    try:
        subprocess.run([ffmpeg, "-y", "-loglevel", "error", "-i", str(source), *streams, "-an", "-sn", "-frames:v", "1",
                        "-vf", scale, "-q:v", "3", "-update", "1", str(out)], check=True, timeout=30,
                       capture_output=True, stdin=subprocess.DEVNULL)
    except (subprocess.SubprocessError, OSError):
        out.unlink(missing_ok=True)
        return False
    return out.is_file() and out.stat().st_size > 0


def save_cover(audio: str | Path, folder: str | Path) -> Path | None:
    """Write the song's cover into `folder` as cover.jpg. None when it has none (or without ffmpeg)."""
    audio, out = Path(audio), Path(folder) / "cover.jpg"
    ffmpeg = find_ffmpeg()
    if not ffmpeg:
        return None
    # Only attached pictures ("v" without "V"): a music video's first frame isn't a cover.
    if _convert(ffmpeg, audio, ["-map", "0:v", "-map", "-0:V"], out):
        return out
    picture = beside(audio)
    return out if picture and _convert(ffmpeg, picture, [], out) else None
