"""Music-theory helpers: note names, chord templates, chord naming, key profiles."""

from __future__ import annotations

from dataclasses import dataclass

SHARP_NAMES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
FLAT_NAMES = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]

# Keys whose signatures use flats; note names in these keys are spelled with flats.
FLAT_MAJOR_TONICS = {5, 10, 3, 8, 1, 6}  # F Bb Eb Ab Db Gb
FLAT_MINOR_TONICS = {2, 7, 0, 5, 10, 3}  # D G C F Bb Eb


def pc_name(pc: int, flats: bool = False) -> str:
    return (FLAT_NAMES if flats else SHARP_NAMES)[pc % 12]


def midi_name(midi: int, flats: bool = False) -> str:
    """60 -> 'C4'."""
    return f"{pc_name(midi, flats)}{midi // 12 - 1}"


def name_to_pc(name: str) -> int:
    name = name.strip().replace("♯", "#").replace("♭", "b")
    base = "C D EF G A B".index(name[0].upper())
    for accidental in name[1:]:
        if accidental == "#":
            base += 1
        elif accidental == "b":
            base -= 1
    return base % 12


def key_uses_flats(tonic_pc: int, mode: str) -> bool:
    return tonic_pc in (FLAT_MINOR_TONICS if mode == "minor" else FLAT_MAJOR_TONICS)


# Chord qualities: suffix -> intervals above the root. Order matters for ties:
# simpler chords come first.
CHORD_QUALITIES: dict[str, tuple[int, ...]] = {
    "": (0, 4, 7),
    "m": (0, 3, 7),
    "5": (0, 7),
    "7": (0, 4, 7, 10),
    "maj7": (0, 4, 7, 11),
    "m7": (0, 3, 7, 10),
    "sus4": (0, 5, 7),
    "sus2": (0, 2, 7),
    "dim": (0, 3, 6),
    "aug": (0, 4, 8),
    "6": (0, 4, 7, 9),
    "m6": (0, 3, 7, 9),
    "add9": (0, 2, 4, 7),
    "9": (0, 2, 4, 7, 10),
    "m7b5": (0, 3, 6, 10),
    "dim7": (0, 3, 6, 9),
    "7sus4": (0, 5, 7, 10),
    "mmaj7": (0, 3, 7, 11),
}

QUALITY_LABEL = {"": "maj", "m": "min"}


@dataclass(frozen=True)
class ChordName:
    root: int  # pitch class
    suffix: str  # key of CHORD_QUALITIES
    bass: int | None = None  # pitch class of a non-root bass note (slash chord)

    def name(self, flats: bool = False) -> str:
        text = pc_name(self.root, flats) + self.suffix
        if self.bass is not None and self.bass != self.root:
            text += "/" + pc_name(self.bass, flats)
        return text

    @property
    def quality(self) -> str:
        return QUALITY_LABEL.get(self.suffix, self.suffix)

    @property
    def intervals(self) -> tuple[int, ...]:
        return CHORD_QUALITIES[self.suffix]

    @property
    def pitch_classes(self) -> set[int]:
        return {(self.root + i) % 12 for i in self.intervals}


# Chord labels in the common "root:quality/bass" notation (mir_eval, lv-chordia, datasets).
LABEL_QUALITY = {"maj": "", "min": "m", "5": "5", "1": "5", "7": "7", "maj7": "maj7", "min7": "m7",
                 "sus4": "sus4", "sus2": "sus2", "dim": "dim", "aug": "aug", "maj6": "6", "min6": "m6",
                 "9": "9", "maj9": "maj7", "min9": "m7", "hdim7": "m7b5", "dim7": "dim7", "minmaj7": "mmaj7",
                 "sus4(b7)": "7sus4", "7sus4": "7sus4", "maj(9)": "add9", "11": "7", "13": "7", "min11": "m7"}
DEGREE_SEMITONES = {"1": 0, "b2": 1, "2": 2, "b3": 3, "3": 4, "4": 5, "#4": 6, "b5": 6, "5": 7, "#5": 8,
                    "b6": 8, "6": 9, "bb7": 9, "b7": 10, "7": 11, "b9": 1, "9": 2}


def parse_chord_label(label: str) -> ChordName | None:
    """"E:maj/3" -> E with G# in the bass; "N" (no chord) and unknown qualities -> None."""
    label = label.strip()
    if not label or label in ("N", "X"):
        return None
    head, _, bass = label.partition("/")
    root_name, _, quality = head.partition(":")
    try:
        root = name_to_pc(root_name)
    except (KeyError, ValueError):
        return None
    suffix = LABEL_QUALITY.get(quality or "maj")
    if suffix is None:
        base = quality.split("(")[0]
        suffix = LABEL_QUALITY.get(base, "m" if base.startswith("min") else "")
    bass_pc = None
    if bass:
        shift = DEGREE_SEMITONES.get(bass)
        if bass == "3" and suffix in ("m", "m7", "m6", "dim", "m7b5", "dim7", "mmaj7"):
            shift = 3  # a minor chord's third
        if shift is not None and shift != 0:
            bass_pc = (root + shift) % 12
    return ChordName(root, suffix, bass_pc)


def name_chord(pitches: list[int] | set[int]) -> ChordName | None:
    """Name the chord formed by a set of MIDI pitches, or None if it isn't a chord.

    The fifth may be missing from 4+ note chords; extra notes cost points. The
    lowest note becomes the slash bass when it isn't the root.
    """
    pitches = sorted(set(pitches))
    pcs = {p % 12 for p in pitches}
    if len(pcs) < 2:
        return None
    bass_pc = pitches[0] % 12
    best: tuple[float, ChordName] | None = None
    for root in pcs:
        for order, (suffix, intervals) in enumerate(CHORD_QUALITIES.items()):
            template = {(root + i) % 12 for i in intervals}
            fifth = (root + 7) % 12
            missing = template - pcs
            if missing - ({fifth} if len(intervals) >= 3 else set()):
                continue  # only the fifth may be missing
            if len(template) - len(missing) < 2:
                continue
            extra = pcs - template
            score = 2.0 * len(template & pcs) - 1.0 * len(missing) - 2.5 * len(extra)
            score -= 0.05 * order  # prefer simpler qualities on ties
            if root == bass_pc:
                score += 0.75
            if best is None or score > best[0]:
                bass = None if root == bass_pc or bass_pc not in template else bass_pc
                best = (score, ChordName(root, suffix, bass))
    if best is None or best[0] < 2.0:
        return None
    return best[1]


def diatonic_chords(tonic: int, mode: str) -> set[tuple[int, str]]:
    """(root pitch class, suffix) of the major/minor triads that belong to a key.
    Minor keys include the major V borrowed from harmonic minor (very common)."""
    if mode == "minor":
        degrees = [(0, "m"), (3, ""), (5, "m"), (7, "m"), (7, ""), (8, ""), (10, "")]
    else:
        degrees = [(0, ""), (2, "m"), (4, "m"), (5, ""), (7, ""), (9, "m")]
    return {((tonic + interval) % 12, suffix) for interval, suffix in degrees}


# Krumhansl-Kessler key profiles (probe-tone ratings), index 0 = tonic.
KK_MAJOR = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88]
KK_MINOR = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17]
