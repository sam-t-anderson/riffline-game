"""What the player holds: lanes, colours, drum maps, pad grids and keyboard geometry."""

from __future__ import annotations

from dataclasses import dataclass

from ..engine.theory import pc_name

PLAY_AS = ("guitar", "bass", "keys", "drums", "pads")
PLAY_AS_LABEL = {"guitar": "Guitar", "bass": "Bass", "keys": "Keys", "drums": "Drums", "pads": "Pads"}
DIFFICULTIES = ("Easy", "Medium", "Hard", "Expert")

DEFAULT_TUNINGS = {
    "guitar": {"id": "e-standard", "name": "E Standard", "strings": [40, 45, 50, 55, 59, 64]},
    "bass": {"id": "e-standard", "name": "E Standard", "strings": [28, 33, 38, 43]},
}

# Riffline's own palette, lowest string first.
STRING_COLORS = [(255, 93, 93), (255, 178, 56), (123, 211, 79), (63, 193, 255), (180, 124, 255), (255, 111, 181)]


def string_color(index: int) -> tuple[int, int, int]:
    return STRING_COLORS[index % len(STRING_COLORS)]


def ascii_music(text: str) -> str:
    """Fonts differ across systems; spell accidentals with plain characters."""
    return text.replace("♭", "b").replace("♯", "#")


def note_label(midi: int, flats: bool = False) -> str:
    return pc_name(midi, flats)


def note_with_octave(midi: int, flats: bool = False) -> str:
    return f"{pc_name(midi, flats)}{midi // 12 - 1}"


# ---- Drums and pads ------------------------------------------------------------------

@dataclass(frozen=True)
class DrumLane:
    id: str
    label: str
    color: tuple[int, int, int]


KICK = DrumLane("kick", "Kick", (255, 138, 61))

# Left to right as a right-handed drummer sees the kit from the throne: hi-hat
# and crash on the left, snare, the rack toms either side of the kick, then the
# floor tom and ride on the right. Each lane leads to its piece on the kit.
DRUM_LANES = [
    DrumLane("hihat", "Hi-hat", (255, 211, 77)),
    DrumLane("crash", "Crash", (46, 211, 183)),
    DrumLane("snare", "Snare", (255, 93, 93)),
    DrumLane("tom1", "Tom 1", (63, 193, 255)),
    KICK,
    DrumLane("tom2", "Tom 2", (79, 139, 255)),
    DrumLane("tom3", "Floor", (123, 211, 79)),
    DrumLane("ride", "Ride", (180, 124, 255)),
]
ALL_DRUM_LANES = {lane.id: lane for lane in DRUM_LANES}

# Relative lane widths, roughly the size of each piece on a real kit.
KIT_WIDTHS = {"hihat": 1.0, "crash": 1.1, "snare": 1.0, "tom1": 0.85, "kick": 1.3, "tom2": 0.85, "tom3": 1.1,
              "ride": 1.2}


def lane_of_piece(piece: str) -> str:
    return "hihat" if piece.startswith("hihat") else piece


# MIDI notes each kit piece answers to. General MIDI numbers come first: the
# Alesis Nitro Max and a Launchpad in its Drum layout send these by default.
# The others cover rims, cymbal edges and bells. Players can re-learn any pad.
DEFAULT_DRUM_MAP: dict[str, list[int]] = {
    "kick": [36, 35],
    "snare": [38, 40, 37, 39],
    "hihat": [42, 46, 44, 22, 26],
    "tom1": [48, 50],
    "tom2": [45, 47],
    "tom3": [43, 41, 58],
    "crash": [49, 55, 57, 52],
    "ride": [51, 59, 53],
}


def lane_for_note(drum_map: dict[str, list[int]], midi: int) -> str | None:
    for lane, notes in drum_map.items():
        if midi in notes:
            return lane
    return None


def launchpad_pad(midi: int) -> tuple[int, int] | None:
    """(row from the bottom, column) of a note in the Launchpad Drum layout.

    The 8x8 grid is two 4-column halves counting up from the bottom-left four
    notes per row: 36-67 on the left, 68-99 on the right.
    """
    if 36 <= midi <= 67:
        return (midi - 36) // 4, (midi - 36) % 4
    if 68 <= midi <= 99:
        return (midi - 68) // 4, 4 + (midi - 68) % 4
    return None


# ---- Keys --------------------------------------------------------------------------------

def is_black(midi: int) -> bool:
    return midi % 12 in (1, 3, 6, 8, 10)


@dataclass(frozen=True)
class Key:
    midi: int
    x: float  # 0..1 across the keyboard
    w: float
    black: bool


def keyboard_geometry(low: int, high: int) -> list[Key]:
    while is_black(low):
        low -= 1
    while is_black(high):
        high += 1
    whites = sum(1 for m in range(low, high + 1) if not is_black(m))
    ww = 1.0 / whites
    keys, wi = [], 0
    for m in range(low, high + 1):
        if is_black(m):
            keys.append(Key(m, wi * ww - ww * 0.3, ww * 0.6, True))
        else:
            keys.append(Key(m, wi * ww, ww, False))
            wi += 1
    return keys


# Common keyboard sizes and the MIDI note their lowest key sends by default
# (octave buttons move it; Settings can detect it). Highest = lowest + size - 1.
KEYBOARD_SIZES = {
    25: 48,  # C3-C5, mini controllers
    32: 53,  # F3-C6
    37: 48,  # C3-C6
    49: 36,  # C2-C6
    61: 36,  # C2-C7, e.g. Roland GO:KEYS
    76: 28,  # E1-G7
    88: 21,  # A0-C8, full piano
}


def keyboard_range(size: int, lowest: int | None = None) -> tuple[int, int]:
    low = KEYBOARD_SIZES.get(size, 36) if lowest is None else lowest
    return low, low + size - 1


def best_octave_shift(pitches: list[int], low: int, high: int) -> int:
    """Octave transposition that fits the most notes on the keyboard (smallest wins ties)."""
    if not pitches:
        return 0
    return min(range(-5, 6), key=lambda k: (sum(1 for p in pitches if not low <= p + 12 * k <= high), abs(k)))


def _fold(pitches: list[int], shift: int, low: int, high: int) -> list[int]:
    fitted = []
    for p in pitches:
        p += shift
        while p < low:
            p += 12
        while p > high:
            p -= 12
        if p not in fitted:
            fitted.append(p)
    return fitted


def fit_to_keyboard(pitches: list[int], low: int, high: int) -> list[int]:
    """Move notes by octaves onto a keyboard: the whole group first (keeps chord
    shapes intact), then any note still off the ends on its own. Prefers shifts
    that lose no notes (two notes folding onto one key), then the fewest notes
    off the ends, then the smallest move."""
    def cost(k: int) -> tuple[int, int, int]:
        lost = len(set(pitches)) - len(_fold(pitches, 12 * k, low, high))
        outside = sum(1 for p in pitches if not low <= p + 12 * k <= high)
        return lost, outside, abs(k)

    return _fold(pitches, 12 * min(range(-5, 6), key=cost), low, high)
