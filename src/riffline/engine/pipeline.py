"""Turn an audio file into a playable song folder (chart.json + audio)."""

from __future__ import annotations

import json
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Callable

import numpy as np

from .. import __version__
from .analysis import (detect_key, difficulty_levels, find_downbeats, make_sections,
                       reference_pitch, refine_relative_key, track_beats)
from .chords import ChordSegment, bass_per_beat, choose_guitar_tuning, recognise_chords, voice_guitar, voice_keys
from .decode import load_audio, read_tags, write_ogg
from .drums import transcribe_drums
from .fretting import assign_frets, infer_tuning
from .instruments import KEYS_RANGE, MAX_FRET, TRANSCRIBE_RANGE, TUNINGS
from .notes import Note, basic_pitch_available, transcribe_basic_pitch, transcribe_pyin
from .separate import DEMUCS_MODEL, demucs_available, hpss_split, separate_demucs
from .theory import key_uses_flats, name_to_pc

INSTRUMENTS = ("guitar", "bass", "keys", "drums")
ANALYSIS_SR = 22050
OUTPUT_SR = 44100
CYMBALS = {"hihat", "hihat-open", "hihat-pedal", "ride"}

Progress = Callable[[str, float], None]


@dataclass
class Options:
    separation: str = "auto"  # auto | demucs | none
    transcription: str = "auto"  # auto | basic-pitch | builtin
    instruments: tuple[str, ...] = INSTRUMENTS
    stems: dict[str, str] = field(default_factory=dict)  # instrument id -> stem file you already have
    title: str | None = None  # override the file's tags
    artist: str | None = None


def analyze(path: str | Path, out_dir: str | Path, options: Options | None = None,
            progress: Progress | None = None) -> dict:
    import librosa

    options = options or Options()
    report = progress or (lambda stage, fraction: None)
    path, out_dir = Path(path), Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    report("Decoding audio", 0.02)
    tags = read_tags(path)
    stereo = load_audio(path, OUTPUT_SR, 2)
    duration = stereo.shape[1] / OUTPUT_SR
    y = librosa.resample(stereo.mean(axis=0), orig_sr=OUTPUT_SR, target_sr=ANALYSIS_SR)

    report("Measuring reference pitch", 0.08)
    reference = reference_pitch(y, ANALYSIS_SR)
    offset_cents = reference["offsetCents"]

    # --- Stems -----------------------------------------------------------------
    report("Separating instruments", 0.12)
    stems: dict[str, np.ndarray] = {}
    if options.stems:
        for name, stem_path in options.stems.items():
            stems[name] = load_audio(stem_path, OUTPUT_SR, 2)
        separation = "provided"
    elif options.separation != "none" and demucs_available():
        stems = separate_demucs(stereo, OUTPUT_SR)
        separation = f"demucs:{DEMUCS_MODEL}"
    elif options.separation == "demucs":
        raise RuntimeError("Demucs is not installed. Install it with: pip install riffline[separation]")
    else:
        separation = "hpss"

    mono_cache: dict[str, np.ndarray] = {}

    def stem(name: str) -> np.ndarray | None:
        if name not in stems:
            return None
        if name not in mono_cache:
            mono_cache[name] = librosa.resample(stems[name].mean(axis=0), orig_sr=OUTPUT_SR,
                                                target_sr=ANALYSIS_SR)
        return mono_cache[name]

    hpss: dict[str, np.ndarray] = {}

    def fallback(part: str) -> np.ndarray:
        if not hpss:
            report("Splitting harmonic and percussive sound", 0.3)
            hpss.update(hpss_split(y, ANALYSIS_SR))
        return hpss[part]

    drums_signal = stem("drums") if stem("drums") is not None else fallback("percussive")
    bass_signal = stem("bass") if stem("bass") is not None else fallback("bass")
    pitched = [s for s in (stem("guitar"), stem("keys"), stem("other"), stem("bass")) if s is not None]
    harmonic_signal = np.sum(pitched, axis=0) if len(pitched) >= 2 else fallback("harmonic")

    # --- Beats ---------------------------------------------------------------------
    report("Finding the beat", 0.5)
    bpm, beats = track_beats(y, ANALYSIS_SR, drums=drums_signal)

    use_basic_pitch = options.transcription != "builtin" and basic_pitch_available()
    if options.transcription == "basic-pitch" and not basic_pitch_available():
        raise RuntimeError("basic-pitch is not installed. Install it with: pip install riffline[transcription]")
    sources: dict[str, str] = {}

    # --- Bass line (also evidence for the chords) ---------------------------------------
    report("Transcribing bass", 0.54)
    bass_notes = None
    if use_basic_pitch and stem("bass") is not None:
        bass_notes = transcribe_basic_pitch(bass_signal, ANALYSIS_SR, TRANSCRIBE_RANGE["bass"])
        sources["bass"] = "basic-pitch"
    if bass_notes is None:
        bass_notes = transcribe_pyin(bass_signal, ANALYSIS_SR, TRANSCRIBE_RANGE["bass"], offset_cents)
        sources["bass"] = "pyin"

    # --- Key and chords -----------------------------------------------------------
    report("Detecting key and chords", 0.6)
    hop = 512
    # From C2 up: below that, bass notes smear into neighbouring pitch classes.
    chroma = librosa.feature.chroma_cqt(y=harmonic_signal, sr=ANALYSIS_SR, hop_length=hop,
                                        tuning=offset_cents / 100.0, fmin=librosa.note_to_hz("C2"),
                                        n_octaves=6)
    key = detect_key(chroma)
    flats = key_uses_flats(name_to_pc(key["tonic"]), key["mode"])
    beat_frames = librosa.time_to_frames(beats, sr=ANALYSIS_SR, hop_length=hop)
    beat_frames = beat_frames[(beat_frames > 0) & (beat_frames < chroma.shape[1])]
    chroma_sync = librosa.util.sync(chroma, beat_frames, aggregate=np.median)
    rms = librosa.feature.rms(y=harmonic_signal, hop_length=hop)[0][: chroma.shape[1]]
    rms_sync = librosa.util.sync(rms[None, :], beat_frames, aggregate=np.mean)[0]
    segment_starts = np.concatenate([[0.0], librosa.frames_to_time(beat_frames, sr=ANALYSIS_SR, hop_length=hop)])
    starts = segment_starts[: chroma_sync.shape[1]]
    bass_pcs = bass_per_beat(bass_notes, np.append(starts, duration))
    chord_segments = recognise_chords(chroma_sync, starts, rms_sync, duration, bass=bass_pcs,
                                      key=(name_to_pc(key["tonic"]), key["mode"]))

    # --- Bars and sections ------------------------------------------------------------
    # Column i+1 of chroma_sync starts at beat i; chords change on downbeats.
    unit = chroma_sync / (np.linalg.norm(chroma_sync, axis=0, keepdims=True) + 1e-9)
    change = 1.0 - np.sum(unit[:, 1:] * unit[:, :-1], axis=0)
    harmonic_change = change[: len(beats)] if len(change) >= len(beats) else None
    downbeats = find_downbeats(beats, drums_signal, ANALYSIS_SR, harmonic_change=harmonic_change)
    sections = make_sections(downbeats, duration)
    key = refine_relative_key(key, chord_segments, downbeats)
    flats = key_uses_flats(name_to_pc(key["tonic"]), key["mode"])

    tracks: dict[str, dict] = {}

    # --- Bass ---------------------------------------------------------------------
    bass_tuning_id = None
    if "bass" in options.instruments:
        report("Placing bass notes on the neck", 0.68)
        track = _fretted_track("bass", bass_notes, chord_segments, beats, flats)
        bass_tuning_id = track["tuning"]["id"]
        tracks["bass"] = track
    else:
        sources.pop("bass", None)

    # --- Guitar -------------------------------------------------------------------
    if "guitar" in options.instruments:
        report("Transcribing guitar", 0.75)
        notes = None
        if use_basic_pitch and stem("guitar") is not None:
            notes = transcribe_basic_pitch(stem("guitar"), ANALYSIS_SR, TRANSCRIBE_RANGE["guitar"])
            sources["guitar"] = "basic-pitch"
        if notes:
            tracks["guitar"] = _fretted_track("guitar", notes, chord_segments, beats, flats)
        else:
            # Chords only: the tuning that makes these chords easiest to play.
            ranked = choose_guitar_tuning(chord_segments, bass_tuning_id)
            tuning, _, confidence = ranked[0]
            tuning_info = tuning.as_dict(confidence)
            # The runner-up, and plain E standard for players who'd rather not retune.
            alts = [(t, c) for t, _, c in ranked[1:2]]
            if tuning.id != "e-standard" and all(t.id != "e-standard" for t, _ in alts):
                alts += [(t, c) for t, _, c in ranked if t.id == "e-standard"]
            tuning_info["alternatives"] = [t.as_dict(c) for t, c in alts]
            tracks["guitar"] = {
                "instrument": "guitar",
                "source": "chords",
                "tuning": tuning_info,
                "notes": [],
                "chords": _guitar_chords(chord_segments, tuning.strings, beats, flats,
                                         [t for t, _ in alts]),
            }
            sources["guitar"] = "chords"

    # --- Keys ---------------------------------------------------------------------
    if "keys" in options.instruments:
        report("Transcribing keys", 0.82)
        notes = None
        if use_basic_pitch and stem("keys") is not None:
            notes = transcribe_basic_pitch(stem("keys"), ANALYSIS_SR, TRANSCRIBE_RANGE["keys"])
        # Pitches stay as played; the game fits them to the player's keyboard size.
        low, high = KEYS_RANGE
        key_notes = []
        if notes:
            sources["keys"] = "basic-pitch"
            notes.sort(key=lambda n: (n.t, n.midi))
            levels = difficulty_levels([n.t for n in notes], beats)
            for n, level in zip(notes, levels):
                key_notes.append({"t": round(n.t, 4), "d": round(n.d, 4), "midi": n.midi,
                                  "vel": round(n.vel, 2), "diff": level})
        else:
            sources["keys"] = "chords"
        levels = difficulty_levels([c.t for c in chord_segments], beats)
        tracks["keys"] = {
            "instrument": "keys",
            "source": sources["keys"],
            "range": [low, high],
            "notes": key_notes,
            "chords": [_chord_dict(c, flats, level, midi=list(voice_keys(c.chord, low, high)))
                       for c, level in zip(chord_segments, levels)],
        }

    # --- Drums --------------------------------------------------------------------
    if "drums" in options.instruments:
        report("Transcribing drums", 0.88)
        hits = transcribe_drums(drums_signal, ANALYSIS_SR)
        levels = difficulty_levels([h.t for h in hits], beats)
        tracks["drums"] = {
            "instrument": "drums",
            "source": "band-onsets",
            "notes": [{"t": h.t, "piece": h.piece, "midi": h.midi, "vel": h.vel,
                       "diff": max(level, 2) if h.piece in CYMBALS else level}
                      for h, level in zip(hits, levels)],
        }
        sources["drums"] = "band-onsets"

    # --- Audio + chart --------------------------------------------------------------
    report("Writing audio", 0.93)
    write_ogg(out_dir / "mix.ogg", stereo, OUTPUT_SR)
    stem_files = {}
    for name, data in stems.items():
        write_ogg(out_dir / "stems" / f"{name}.ogg", data, OUTPUT_SR)
        stem_files[name] = f"stems/{name}.ogg"

    chart = {
        "format": "riffline-chart",
        "version": 1,
        "song": {
            "title": options.title or tags["title"],
            "artist": options.artist if options.artist is not None else tags["artist"],
            "album": tags["album"],
            "durationSec": round(duration, 3),
            "sourceFile": path.name,
        },
        "analysis": {
            "engineVersion": __version__,
            "createdAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "separation": separation,
            "transcription": sources,
        },
        "audio": {"mix": "mix.ogg", "stems": stem_files},
        "tempo": {
            "bpm": round(bpm, 2),
            "beats": [round(float(b), 4) for b in beats],
            "downbeats": [round(float(b), 4) for b in downbeats],
            "beatsPerBar": 4,
        },
        "sections": sections,
        "key": key,
        "reference": reference,
        "tracks": tracks,
    }
    with open(out_dir / "chart.json", "w", encoding="utf-8") as f:
        json.dump(chart, f, ensure_ascii=False, indent=1)
    report("Done", 1.0)
    return chart


def _chord_dict(segment: ChordSegment, flats: bool, level: int, **extra) -> dict:
    chord = segment.chord
    from .theory import pc_name

    return {"t": round(segment.t, 4), "d": round(segment.d, 4), "name": chord.name(flats),
            "root": pc_name(chord.root, flats), "quality": chord.quality, "diff": level, **extra}


def _guitar_chords(segments: list[ChordSegment], strings: tuple[int, ...], beats: np.ndarray,
                   flats: bool, alternatives: list | None = None) -> list[dict]:
    """Chord shapes in the chosen tuning, plus `alt` shapes for other tunings
    ({tuning id: {"frets", "midi"}}) so the game can switch without re-analysis."""
    levels = difficulty_levels([s.t for s in segments], beats)
    chords = []
    for segment, level in zip(segments, levels):
        shape = voice_guitar(segment.chord, strings)
        if shape is None:
            continue
        frets, midi = shape
        chord = _chord_dict(segment, flats, level, midi=list(midi), frets=list(frets))
        alt = {}
        for tuning in alternatives or []:
            other = voice_guitar(segment.chord, tuning.strings)
            if other:
                alt[tuning.id] = {"frets": list(other[0]), "midi": list(other[1])}
        if alt:
            chord["alt"] = alt
        chords.append(chord)
    return chords


STANDARD_FAMILY = ("e-standard", "eb-standard", "d-standard")


def _fretted_track(instrument: str, notes: list[Note], chord_segments: list[ChordSegment],
                   beats: np.ndarray, flats: bool) -> dict:
    """Notes placed on the neck in the most likely tuning, plus up to two other
    tunings the player can switch to: the runner-up, and the closest standard
    tuning (players often prefer not to retune). In those, notes the tuning
    can't reach are moved by an octave, like a tab arranged for that tuning."""
    notes = sorted(notes, key=lambda n: (n.t, n.midi))
    times = [n.t for n in notes]
    pitches = [n.midi for n in notes]
    if notes:
        guesses = infer_tuning(instrument, times, pitches)
    else:
        guesses = []
    tuning, confidence = (guesses[0].tuning, guesses[0].confidence) if guesses else (TUNINGS[instrument][0], 0.0)
    result = assign_frets(times, pitches, tuning.strings, MAX_FRET[instrument])

    alternatives = []
    if guesses:
        others = [g for g in guesses[1:] if g.confidence >= 0.05][:1]
        if tuning.id not in STANDARD_FAMILY:
            standard = next((g for g in guesses if g.tuning.id in STANDARD_FAMILY), None)
            if standard and standard not in others:
                others.append(standard)
        for guess in others:
            alt = assign_frets(times, pitches, guess.tuning.strings, MAX_FRET[instrument])
            alternatives.append((guess, alt))

    levels = difficulty_levels(times, beats)
    out_notes = []
    for i, (n, pitch, pos, level) in enumerate(zip(notes, result.pitches, result.positions, levels)):
        if pos is None:
            continue
        note = {"t": round(n.t, 4), "d": round(n.d, 4), "midi": pitch, "vel": round(n.vel, 2),
                "string": pos[0], "fret": pos[1], "diff": level}
        alts = {}
        for guess, alt in alternatives:
            if alt.positions[i] is not None:
                alts[guess.tuning.id] = [alt.positions[i][0], alt.positions[i][1], alt.pitches[i]]
        if alts:
            note["alt"] = alts
        out_notes.append(note)
    tuning_info = tuning.as_dict(confidence)
    if alternatives:
        tuning_info["alternatives"] = []
        for guess, alt in alternatives:
            info = guess.tuning.as_dict(guess.confidence)
            info["octaveShifted"] = guess.unplayable  # notes moved an octave to fit this tuning
            tuning_info["alternatives"].append(info)
    if instrument == "guitar":
        chords = _guitar_chords(chord_segments, tuning.strings, beats, flats)
    else:
        chords = []
    return {
        "instrument": instrument,
        "source": "notes",
        "tuning": tuning_info,
        "notes": out_notes,
        "chords": chords,
    }
