"""Instrument definitions: string tunings, ranges and drum kit pieces."""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True)
class Tuning:
    id: str
    name: str
    strings: tuple[int, ...]  # MIDI pitch of each open string, lowest first
    prior: float  # how unusual this tuning is; 0 = the default
    capo: int = 0  # the fret a tab has one on: `strings` sound that much higher than they're called

    def as_dict(self, confidence: float | None = None) -> dict:
        data = {"id": self.id, "name": self.name, "strings": list(self.strings)}
        if confidence is not None:
            data["confidence"] = round(confidence, 3)
        if self.capo:
            data["capo"], data["named"] = self.capo, [s - self.capo for s in self.strings]
        return data


GUITAR_TUNINGS = [
    Tuning("e-standard", "E Standard", (40, 45, 50, 55, 59, 64), 0.0),
    Tuning("eb-standard", "E♭ Standard (half step down)", (39, 44, 49, 54, 58, 63), 0.25),
    Tuning("drop-d", "Drop D", (38, 45, 50, 55, 59, 64), 0.2),
    Tuning("d-standard", "D Standard (whole step down)", (38, 43, 48, 53, 57, 62), 0.4),
    Tuning("drop-c-sharp", "Drop C♯", (37, 44, 49, 54, 58, 63), 0.45),
    Tuning("drop-c", "Drop C", (36, 43, 48, 53, 57, 62), 0.5),
    Tuning("c-standard", "C Standard", (36, 41, 46, 51, 55, 60), 0.6),
    Tuning("drop-b", "Drop B", (35, 42, 47, 52, 56, 61), 0.7),
    Tuning("dadgad", "DADGAD", (38, 45, 50, 55, 57, 62), 0.6),
    Tuning("open-g", "Open G", (38, 43, 50, 55, 59, 62), 0.6),
    Tuning("open-d", "Open D", (38, 45, 50, 54, 57, 62), 0.6),
    Tuning("open-e", "Open E", (40, 47, 52, 56, 59, 64), 0.7),
]

BASS_TUNINGS = [
    Tuning("e-standard", "E Standard", (28, 33, 38, 43), 0.0),
    Tuning("eb-standard", "E♭ Standard (half step down)", (27, 32, 37, 42), 0.25),
    Tuning("drop-d", "Drop D", (26, 33, 38, 43), 0.2),
    Tuning("d-standard", "D Standard (whole step down)", (26, 31, 36, 41), 0.4),
    Tuning("drop-c-sharp", "Drop C♯", (25, 32, 37, 42), 0.45),
    Tuning("drop-c", "Drop C", (24, 31, 36, 41), 0.5),
    Tuning("c-standard", "C Standard", (24, 29, 34, 39), 0.6),
]

TUNINGS = {"guitar": GUITAR_TUNINGS, "bass": BASS_TUNINGS}
MAX_FRET = {"guitar": 22, "bass": 20}

# Pitch range used when transcribing each instrument (MIDI).
TRANSCRIBE_RANGE = {"guitar": (35, 88), "bass": (23, 67), "keys": (21, 108)}

# Keys charts keep the full piano range (A0-C8); the game moves notes by octaves
# to fit the player's keyboard, from 25 keys up to 88.
KEYS_RANGE = (21, 108)


def tuning_by_id(instrument: str, tuning_id: str) -> Tuning | None:
    return next((t for t in TUNINGS[instrument] if t.id == tuning_id), None)


# Drum kit pieces and their General MIDI notes. E-kits like the Alesis Nitro Max
# and pad controllers like the Launchpad (Drum layout) send these notes by default.
DRUM_PIECES = {
    "kick": 36,
    "snare": 38,
    "hihat": 42,
    "hihat-pedal": 44,
    "hihat-open": 46,
    "tom1": 48,
    "tom2": 45,
    "tom3": 43,
    "crash": 49,
    "ride": 51,
}
