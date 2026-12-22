"""Entry point of `riffline-engine`, the song analyser shipped with the Godot game.

It is the `riffline` command without the Python game: `analyze`, `info`, `formats`.
Built into a standalone program by scripts/build_engine.py, so players need no
Python. When frozen it also looks beside itself for:

    ffmpeg/          ffmpeg and ffprobe with their libraries (or just ffmpeg(.exe) itself):
                     decodes AAC, ALAC, DSD, WMA and other formats, and reads titles and artists.
                     On Linux the programs are in ffmpeg/bin, their libraries in ffmpeg/lib
    models/hf/       Demucs weights (the "full" build), used offline
"""

from __future__ import annotations

import multiprocessing
import os
import sys
from pathlib import Path

ENGINE_COMMANDS = ("analyze", "info", "formats", "midi-out", "video", "attach-audio", "lyrics", "loudness",
                   "voices", "mp3", "text", "notes")


def cache_dir() -> Path:
    """Where a frozen engine may write (its own folder can be read-only)."""
    if sys.platform == "win32":
        base = Path(os.environ.get("LOCALAPPDATA") or Path.home() / "AppData" / "Local")
        return base / "Riffline" / "cache"
    if sys.platform == "darwin":
        return Path.home() / "Library" / "Caches" / "Riffline"
    return Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "riffline"


def configure_frozen(here: Path, cache: Path) -> None:
    """Point ffmpeg and the model caches at the right places. (Compiled code: engine/compiled.py.)"""
    for place in (here / "ffmpeg", here / "ffmpeg" / "bin", here):
        for name in ("ffmpeg.exe", "ffmpeg"):
            if (place / name).is_file():
                os.environ.setdefault("RIFFLINE_FFMPEG", str(place / name))
    bundled = here / "models" / "hf"
    if bundled.is_dir():
        os.environ.setdefault("HF_HOME", str(bundled))
        os.environ.setdefault("HF_HUB_OFFLINE", "1")  # the weights are here: never go online
    else:
        os.environ.setdefault("HF_HOME", str(cache / "hf"))
    bundled_torch = here / "models" / "torch"
    os.environ.setdefault("TORCH_HOME", str(bundled_torch if bundled_torch.is_dir() else cache / "torch"))
    os.environ.setdefault("HF_HUB_DISABLE_TELEMETRY", "1")
    nvidia = here / "_internal" / "nvidia"
    if sys.platform == "win32" and nvidia.is_dir():  # the GPU build: where NVIDIA's libraries are, before PyTorch loads
        folders = sorted({str(dll.parent) for dll in nvidia.rglob("*.dll")})
        for folder in folders:
            os.add_dll_directory(folder)
        os.environ["PATH"] = os.pathsep.join(folders + [os.environ.get("PATH", "")])


def main(argv: list[str] | None = None) -> int:
    multiprocessing.freeze_support()
    argv = list(sys.argv[1:] if argv is None else argv)
    if getattr(sys, "frozen", False):
        configure_frozen(Path(sys.executable).resolve().parent, cache_dir())
    if not argv or (argv[0] not in ENGINE_COMMANDS and argv[0] not in ("-h", "--help", "--version")):
        print("riffline-engine: Riffline's song analyser.\n\n"
              "  riffline-engine analyze FILE -o FOLDER   chart a song\n"
              "  riffline-engine info [--json]            show what's available\n"
              "  riffline-engine formats                  list importable formats\n\n"
              "The game runs this for you when you import songs.")
        return 0 if not argv else 2
    from riffline.cli import main as cli_main

    return cli_main(argv)


if __name__ == "__main__":
    sys.exit(main())
