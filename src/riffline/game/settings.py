"""Player settings, saved as JSON next to the library."""

from __future__ import annotations

import json
from dataclasses import asdict, dataclass, field, fields

from .instruments import DEFAULT_DRUM_MAP
from .song import user_dir


@dataclass
class Settings:
    play_as: str = "guitar"
    difficulty: int = 2  # 1 easy .. 4 expert
    mode: str = "names"  # "names" | "diagram"
    perspective: bool = True
    speed: float = 1.0
    wait_mode: bool = False
    octave_lenient: bool = False
    part_volume: float = 0.25  # your own part in the backing track
    scroll: float = 1.0  # highway speed multiplier
    latency_ms: float = 0.0  # positive = your playing arrives later than the game thinks
    # Input
    midi_port: str = "all"
    audio_input: int | None = None
    audio_channel: int = 0
    audio_output: int | None = None
    input_gate: float = 0.008
    keyboard_instrument: bool = False  # play keys/drums on the computer keyboard
    keyboard_size: int = 61  # keys on the player's keyboard (25, 32, 37, 49, 61, 76, 88)
    keyboard_low: int = 36  # MIDI note of its lowest key (C2 on a 61-key GO:KEYS)
    # Drums: "kit" (tracks run to each piece of a kit drawn like yours), "lanes"
    # (straight lanes, kick in the middle) or "lanes-bar" (kick as a bar across lanes)
    drum_style: str = "kit"
    launchpad_lights: bool = False
    drum_map: dict[str, list[int]] = field(default_factory=lambda: {k: list(v) for k, v in DEFAULT_DRUM_MAP.items()})
    fullscreen: bool = False

    @classmethod
    def load(cls) -> "Settings":
        path = user_dir() / "settings.json"
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return cls()
        known = {f.name for f in fields(cls)}
        settings = cls(**{k: v for k, v in data.items() if k in known})
        for lane, notes in DEFAULT_DRUM_MAP.items():
            settings.drum_map.setdefault(lane, list(notes))
        return settings

    def save(self) -> None:
        (user_dir() / "settings.json").write_text(json.dumps(asdict(self), indent=1), encoding="utf-8")
