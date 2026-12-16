"""Songs on disk: the built-in demo, the player's library, and generated lessons."""

from __future__ import annotations

import json
import os
from dataclasses import dataclass
from pathlib import Path

ASSETS = Path(__file__).parent / "assets"


def user_dir() -> Path:
    """Where the library and settings live (override with RIFFLINE_HOME)."""
    root = Path(os.environ.get("RIFFLINE_HOME") or Path.home() / "Riffline")
    root.mkdir(parents=True, exist_ok=True)
    return root


def library_dir() -> Path:
    path = user_dir() / "library"
    path.mkdir(parents=True, exist_ok=True)
    return path


class ChartError(ValueError):
    pass


def validate_chart(data: dict) -> dict:
    if not isinstance(data, dict) or data.get("format") != "riffline-chart":
        raise ChartError("Not a Riffline chart")
    if data.get("version", 0) > 1:
        raise ChartError(f"Chart version {data['version']} is newer than this game")
    data.setdefault("audio", {"mix": None, "stems": {}})
    data["audio"].setdefault("stems", {})
    data.setdefault("sections", [])
    data.setdefault("tracks", {})
    data.setdefault("reference", {"a4Hz": 440.0, "offsetCents": 0.0})
    data["tempo"].setdefault("downbeats", [])
    return data


@dataclass
class Song:
    id: str
    chart: dict
    folder: Path | None
    origin: str  # "builtin" | "library" | "lesson"

    @property
    def title(self) -> str:
        return self.chart["song"]["title"]

    @property
    def artist(self) -> str:
        return self.chart["song"].get("artist") or ""

    @property
    def duration(self) -> float:
        return float(self.chart["song"]["durationSec"])

    @property
    def flats(self) -> bool:
        key = self.chart.get("key") or {}
        tonic, mode = key.get("tonic", "C"), key.get("mode", "major")
        return "b" in tonic or (tonic == "F" if mode == "major" else tonic in ("D", "G", "C", "F"))

    def track(self, play_as: str) -> dict | None:
        return self.chart["tracks"].get("drums" if play_as == "pads" else play_as)

    def playable(self) -> list[str]:
        from .instruments import PLAY_AS

        return [p for p in PLAY_AS if self.track(p) and (self.track(p)["notes"] or self.track(p).get("chords"))]

    def audio_files(self) -> dict[str, Path]:
        """Stems when the song has them, else {"mix": file}."""
        if self.folder is None:
            return {}
        audio = self.chart["audio"]
        stems = {name: self.folder / rel for name, rel in audio.get("stems", {}).items()
                 if (self.folder / rel).exists()}
        if stems:
            return stems
        if audio.get("mix") and (self.folder / audio["mix"]).exists():
            return {"mix": self.folder / audio["mix"]}
        return {}


def load_song(folder: Path, origin: str) -> Song:
    chart = validate_chart(json.loads((folder / "chart.json").read_text(encoding="utf-8")))
    return Song(folder.name, chart, folder, origin)


def builtin_songs() -> list[Song]:
    songs = []
    for chart in sorted((ASSETS / "songs").glob("*/chart.json")):
        try:
            songs.append(load_song(chart.parent, "builtin"))
        except (OSError, ValueError):
            continue
    return songs


def library_songs() -> list[Song]:
    songs = []
    for chart in sorted(library_dir().glob("*/chart.json"), key=lambda p: p.stat().st_mtime, reverse=True):
        try:
            songs.append(load_song(chart.parent, "library"))
        except (OSError, ValueError):
            continue
    return songs
