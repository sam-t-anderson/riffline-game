"""Turn a chart track into the things the player must hit."""

from __future__ import annotations

from dataclasses import dataclass, field

from ..engine.theory import pc_name
from .instruments import (ALL_DRUM_LANES, DEFAULT_TUNINGS, ascii_music, best_octave_shift, fit_to_keyboard,
                          lane_of_piece, note_with_octave)
from .song import Song

GROUP_WINDOW = 0.035  # notes closer than this are played together


@dataclass
class Part:
    midi: int
    string: int | None = None
    fret: int | None = None
    lane: str | None = None  # drum lane


@dataclass
class Target:
    id: int
    t: float
    d: float
    kind: str  # "note" | "chord" | "drum"
    parts: list[Part]
    label: str  # "A", "Em", "Snare"
    detail: str  # "G string, fret 2", "Em chord"
    state: str = "pending"  # "pending" | "hit" | "missed"
    judgement: str | None = None
    hit_time: float | None = None
    pressed: set[int] = field(default_factory=set)
    first_press: float = float("inf")  # a chord is timed by its first note


@dataclass
class TargetSet:
    targets: list[Target]
    tuning: dict | None
    pitches: list[int]
    flats: bool


def _string_word(tuning: dict, s: int, flats: bool) -> str:
    return f"{pc_name(tuning['strings'][s], flats)} string"


def _strum_times(chord: dict, beats: list[float], difficulty: int) -> list[float]:
    """Easy strums once per chord, medium every other beat, harder every beat."""
    if difficulty <= 1 or not beats:
        return [chord["t"]]
    inside = [b for b in beats if chord["t"] + 0.05 < b < chord["t"] + chord["d"] - 0.05]
    every = 2 if difficulty == 2 else 1
    return [chord["t"], *[b for i, b in enumerate(inside) if (i + 1) % every == 0]]


def _bass_position(midi: int, tuning: dict) -> Part:
    for fret in range(0, 13):
        for s, open_pitch in enumerate(tuning["strings"]):
            if (open_pitch + fret - midi) % 12 == 0:
                return Part(open_pitch + fret, s, fret)
    return Part(midi)


def build_targets(song: Song, play_as: str, difficulty: int,
                  keyboard: tuple[int, int] | None = None) -> TargetSet:
    """difficulty: 1 (easy) .. 4 (expert). keyboard: (lowest, highest) MIDI note of
    the player's keyboard; keys parts are moved by octaves to fit on it."""
    track = song.track(play_as)
    flats = song.flats
    out: list[Target] = []

    def add(**kw) -> None:
        out.append(Target(id=len(out), **kw))

    if not track:
        return TargetSet([], None, [], flats)

    if track["instrument"] == "drums":
        seen: set[tuple[int, str]] = set()
        for n in sorted(track["notes"], key=lambda n: n["t"]):
            if n.get("diff", 1) > difficulty:
                continue
            lane = lane_of_piece(n["piece"])
            key = (round(n["t"] * 50), lane)
            if key in seen:
                continue
            seen.add(key)
            label = ALL_DRUM_LANES[lane].label
            add(t=n["t"], d=0.0, kind="drum", parts=[Part(n["midi"], lane=lane)], label=label, detail=label)
        return TargetSet(out, None, [], flats)

    instrument = track["instrument"]
    fretted = instrument in ("guitar", "bass")
    tuning = (track.get("tuning") or DEFAULT_TUNINGS[instrument]) if fretted else None
    chords = track.get("chords") or []

    def chord_at(t: float) -> dict | None:
        return next((c for c in chords if c["t"] <= t + 0.05 < c["t"] + c["d"]), None)

    notes = [n for n in track["notes"] if n.get("diff", 1) <= difficulty]
    if notes:
        notes.sort(key=lambda n: (n["t"], n["midi"]))
        i = 0
        while i < len(notes):
            group = [notes[i]]
            while i + len(group) < len(notes) and notes[i + len(group)]["t"] - notes[i]["t"] <= GROUP_WINDOW:
                group.append(notes[i + len(group)])
            i += len(group)
            if not fretted:
                for n in group:
                    add(t=n["t"], d=n["d"], kind="note", parts=[Part(n["midi"])], label=pc_name(n["midi"], flats),
                        detail=f"{pc_name(n['midi'], flats)}{n['midi'] // 12 - 1}")
                continue
            parts = [Part(n["midi"], n.get("string"), n.get("fret")) for n in group]
            first = group[0]
            if len(group) == 1:
                detail = (f"{_string_word(tuning, first['string'], flats)}, fret {first['fret']}"
                          if first.get("string") is not None else pc_name(first["midi"], flats))
                add(t=first["t"], d=first["d"], kind="note", parts=parts, label=pc_name(first["midi"], flats),
                    detail=detail)
            else:
                chord = chord_at(first["t"])
                name = chord["name"] if chord else "+".join(pc_name(n["midi"], flats) for n in group)
                add(t=first["t"], d=max(n["d"] for n in group), kind="chord", parts=parts,
                    label=ascii_music(name), detail=f"{ascii_music(name)} chord")
    if any("strum" in c for c in chords):  # a chart somebody edited: each chord says whether it's played
        strummed = [c for c in chords if c.get("strum")]
    else:
        strummed = [] if notes else chords
    if strummed:
        # Strum the shape (guitar), play the root (bass), press the triad (keys).
        beats = song.chart["tempo"]["beats"]
        for chord in strummed:
            if chord.get("diff", 1) > difficulty:
                continue
            if instrument == "guitar" and chord.get("frets"):
                parts = [Part(tuning["strings"][s] + f, s, f) for s, f in enumerate(chord["frets"]) if f is not None]
            elif instrument == "bass":
                parts = [_bass_position(chord["midi"][0] if chord.get("midi") else 40, tuning)]
            else:
                midi = chord.get("midi") or []
                parts = [Part(m) for m in (midi[1:] if difficulty <= 1 else midi)]  # easy: right hand only
            if not parts:
                continue
            name = ascii_music(chord["name"])
            for t in _strum_times(chord, beats, difficulty):
                if len(parts) > 1:
                    add(t=t, d=min(chord["d"], 0.5), kind="chord", parts=parts, label=name, detail=f"{name} chord")
                else:
                    p = parts[0]
                    detail = f"{_string_word(tuning, p.string, flats)}, fret {p.fret}" if p.string is not None else name
                    add(t=t, d=min(chord["d"], 0.5), kind="note", parts=parts, label=name, detail=detail)

    out.sort(key=lambda t: t.t)
    for i, t in enumerate(out):
        t.id = i
    if instrument == "keys" and keyboard:
        _fit_keys(out, keyboard, flats)
    pitches = [p.midi for t in out for p in t.parts]
    return TargetSet(out, tuning, pitches, flats)


def _fit_keys(targets: list[Target], keyboard: tuple[int, int], flats: bool) -> None:
    """Shift the whole part by the octave that suits this keyboard best, then fit
    each chord or note that still runs off either end."""
    low, high = keyboard
    shift = 12 * best_octave_shift([p.midi for t in targets for p in t.parts], low, high)
    for t in targets:
        fitted = fit_to_keyboard([p.midi + shift for p in t.parts], low, high)
        t.parts = [Part(m) for m in fitted]
        if t.kind == "note":
            t.detail = note_with_octave(fitted[0], flats)
