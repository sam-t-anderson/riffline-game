"""Turn an audio file into a playable song folder (chart.json + audio)."""

from __future__ import annotations

import functools
import sys
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field, replace
from datetime import datetime, timezone
from pathlib import Path
from typing import Callable

import numpy as np

from .. import __version__
from .analysis import (detect_key, difficulty_levels, find_bars, make_sections, meter_from_downbeats,
                       reference_pitch, refine_relative_key, track_beats)
from .chords import ChordSegment, bass_per_beat, choose_guitar_tuning, recognise_chords, voice_guitar, voice_keys
from .decode import Writer, load_audio, read_tags, write_ogg
from . import drum_model, padkit
from .devices import before_ctranslate2
from .drums import DrumHit, refine_times, transcribe_drums
from .files import write_json
from .fretting import assign_frets, infer_tuning
from .instruments import KEYS_RANGE, MAX_FRET, TRANSCRIBE_RANGE, TUNINGS, Tuning
from .notes import Note, basic_pitch_available, join_slides, transcribe_basic_pitch, transcribe_pyin
from . import lyrics as lyrics_mod, text as texts
from .cover import save_cover
from .loudness import measure as measure_loudness
from .speech import transcribe_speech
from .voices import LISTENER, listen, note_dict, with_harmony
from .structure import structure_sections
from .techniques import detect as detect_techniques
from .presence import Presence, Struck
from .separate import DEMUCS_MODEL, demucs_available, hpss_split, separate_demucs
from .models import (beat_this_available, chordia_available, recognise_chords_neural, track_beats_neural,
                     transcribe_piano, transkun_available)
from .theory import key_uses_flats, name_to_pc, parse_chord_label

INSTRUMENTS = ("guitar", "bass", "keys", "drums", "vocals")
ANALYSIS_SR = 22050
OUTPUT_SR = 44100
CYMBALS = {"hihat", "hihat-open", "hihat-pedal", "ride"}
SOLO_SHARE = 0.85  # one stem with this share of all the sound: a solo recording
KEYS_PRESENT = 0.03  # the piano stem must carry this share of the sound to run the piano model
# Measured with `riffline evaluate` (GuitarSet + Guitar-TECHS): higher thresholds drop
# the faint false notes that basic-pitch finds in ringing strings.
BASIC_PITCH_SETTINGS = {"guitar": {"onset_threshold": 0.7, "frame_threshold": 0.35},
                        "keys": {"onset_threshold": 0.5, "frame_threshold": 0.3},
                        "bass": {"onset_threshold": 0.5, "frame_threshold": 0.3}}

Progress = Callable[[str, float], None]


@dataclass
class Options:
    separation: str = "auto"  # auto | demucs | none
    transcription: str = "auto"  # auto | basic-pitch | builtin
    instruments: tuple[str, ...] = INSTRUMENTS
    stems: dict[str, str] = field(default_factory=dict)  # instrument id -> stem file you already have
    title: str | None = None  # override the file's tags
    artist: str | None = None
    beats: str = "auto"  # auto | neural (Beat This!) | builtin
    chords: str = "auto"  # auto | neural (lv-chordia) | builtin
    drums: str = "auto"  # auto | neural (Riffline's drum model) | builtin (band onsets) | hybrid (model + band hi-hats)
    write_audio: bool = True  # False: write chart.json only (the measurement tool)
    cache_dir: str | None = None  # keep separated stems here, keyed by the audio, for re-runs
    lyrics: str | None = None  # a lyrics file (.lrc or text) to use instead of looking beside the audio
    transcribe_lyrics: bool = True  # hear the lyrics in the vocals when none are found (needs faster-whisper)


HAT_PIECES = ("hihat", "hihat-open", "hihat-pedal")


def add_missing_hats(model_hits: list, band_hits: list, near: float = 0.04) -> list:
    """The drum model's hits, plus the band-onset detector's hi-hats where the model has no
    hi-hat close by (dense mixes, where the model misses quiet hats)."""
    hats = sorted(h.t for h in model_hits if h.piece in HAT_PIECES)
    extra = []
    for h in band_hits:
        if h.piece in HAT_PIECES:
            i = int(np.searchsorted(hats, h.t))
            if not any(0 <= j < len(hats) and abs(hats[j] - h.t) < near for j in (i - 1, i)):
                extra.append(h)
    return list(model_hits) + extra


DOUBLE_TIME_BPM = 170.0  # faster than this, the beat tracker has almost surely followed eighth notes


def halve_double_time(beats: np.ndarray, downbeats: np.ndarray | None) -> tuple[np.ndarray, np.ndarray | None]:
    """Every other beat when the tempo came out in double time (Clarity: 250 for 125-128),
    keeping the half that lands on most bar starts."""
    beats = np.asarray(beats, dtype=float)
    if len(beats) < 8 or 60.0 / float(np.median(np.diff(beats))) <= DOUBLE_TIME_BPM:
        return beats, downbeats
    if downbeats is None or len(downbeats) == 0:
        return beats[::2], downbeats
    near = lambda b: np.min(np.abs(np.asarray(downbeats)[:, None] - b[None, :]), axis=0) < 0.07
    even, odd = beats[0::2], beats[1::2]
    kept = even if near(even).sum() >= near(odd).sum() else odd
    downs = np.asarray([d for d in downbeats if np.min(np.abs(kept - d)) < 0.07])
    return kept, downs if len(downs) else downbeats


class Helpers:
    """Runs the trained models. One that breaks (a library that changed, too little memory, a damaged
    file) must not cost the player the whole song: its part is done the built-in way instead, unless
    that very model was asked for. `failed` lists them, for the chart."""

    def __init__(self) -> None:
        self.failed: list[str] = []

    def run(self, name: str, asked_for: bool, call, *args, **kwargs):
        try:
            return call(*args, **kwargs)
        except Exception as problem:
            if asked_for:
                raise
            self.failed.append(name)
            print(f"warning: {name} failed, so this part is done without it: {type(problem).__name__}: {problem}", file=sys.stderr)
            return None


@dataclass
class Words:
    """A song's lyrics: the lines, where they came from, and what was heard in the vocals to line them up with."""
    lines: list = field(default_factory=list)
    source: str = ""
    heard: list[list] = field(default_factory=list)

    def said(self) -> int:
        """How many syllables are sung or said in the song, as speech.py counts them."""
        return lyrics_mod.syllables_said(self.heard, [(line.t, line.words) for line in self.lines])


def find_words(audio_path: Path, tags: dict, options: Options, vocal_signal: np.ndarray | None = None,
               helpers: Helpers | None = None) -> Words:
    """The lyrics the player gave or that came with the song. `vocal_signal`: somebody sings or talks in it, so
    without lyrics, or without times for them, the words are listened for."""
    found = None
    if options.lyrics:
        found = (texts.read(options.lyrics), "provided")
    else:
        found = lyrics_mod.find(audio_path, tags)
    lines = lyrics_mod.parse(found[0]) if found else []
    source = found[1] if found else ""
    heard: list[list] = []
    if any(line.t is None for line in lines) or not lines:  # nobody gave any, or only text without times
        if vocal_signal is not None and options.transcribe_lyrics and lyrics_mod.transcriber_available():
            listened = (helpers or Helpers()).run("faster-whisper", False, lyrics_mod.transcribe, vocal_signal, ANALYSIS_SR) or []
            heard = lyrics_mod.words_heard(listened)
            if not lines and listened:  # (else there's nothing to go by, and it's listened for again when somebody gives some)
                lines, source = listened, lyrics_mod.HEARD
    return Words(lines, source, heard)


def vocals_track(vnotes: list[Note], found: Words, duration: float, spoken: list[dict] = (),
                 harmony: list[Note] = ()) -> dict | None:
    """The vocals part: notes to sing (by difficulty), syllables to rap or say in time, and
    lyrics, or None with none of them."""
    lines, source, heard = found.lines, found.source, found.heard
    given = bool(lines) and source != lyrics_mod.HEARD and all(line.t is not None for line in lines)
    # Every sung note is in every difficulty: easier levels forgive pitch instead of dropping notes.
    notes = [note_dict(n) for n in vnotes]
    words = lyrics_mod.align(lines, notes + list(spoken), duration, heard)
    if not notes and not words and not spoken:
        return None
    track = {"instrument": "vocals", "source": "pyin" if notes else ("speech" if spoken else "lyrics only"),
             "notes": notes, "lyrics": words, "lyricsSource": source}
    if words and given:
        track["lyricsTimed"] = True
    if heard:
        track["heard"] = heard
    if spoken:
        track["spoken"] = list(spoken)
    if notes:
        track["harmony"] = [note_dict(n) for n in with_harmony(vnotes, list(harmony))]
        track["voices"] = 2 if track["harmony"] else 1
    if notes or spoken:
        track["listener"] = LISTENER
    return track


def _vocals(path: Path, tags: dict, options: Options, signal: np.ndarray | None, offset_cents: float,
            duration: float, playing: Presence, helpers: Helpers) -> dict | None:
    """The vocals part, from `signal` (None: nobody sings) and the song's lyrics."""
    vnotes, harmony, spoken = [], [], []
    if signal is not None:
        tune, harmony, followed = listen(signal, ANALYSIS_SR, offset_cents)
        harmony = playing.heard("vocals", join_slides(harmony))

        def sung_and_said(said: int = 0) -> tuple[list[Note], list[dict]]:
            fresh = [replace(n) for n in tune]  # (join_slides changes them)
            notes, syllables = transcribe_speech(signal, ANALYSIS_SR, fresh, followed, said)
            return (playing.heard("vocals", join_slides(notes)),
                    playing.heard("vocals", syllables, lambda s: s["t"], lambda s: s["d"]))
        vnotes, spoken = sung_and_said()
    words = find_words(path, tags, options, signal if vnotes or spoken else None, helpers)
    if (vnotes or spoken) and words.said():  # how fast the words come tells rap from singing, too
        vnotes, spoken = sung_and_said(words.said())
    return vocals_track(vnotes, words, duration, spoken, harmony)


def analyze(path: str | Path, out_dir: str | Path, options: Options | None = None,
            progress: Progress | None = None) -> dict:
    with Writer() as files, ThreadPoolExecutor(1, thread_name_prefix="aside") as aside:
        return _analyze(path, out_dir, options, progress, files, aside)


def _analyze(path: str | Path, out_dir: str | Path, options: Options | None, progress: Progress | None,
             files: Writer, aside: ThreadPoolExecutor) -> dict:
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
    helpers = Helpers()
    separation = "hpss"
    if options.stems:
        for name, stem_path in options.stems.items():
            stems[name] = load_audio(stem_path, OUTPUT_SR, 2)
        separation = "provided"
    elif options.separation != "none" and demucs_available():
        stems = helpers.run("demucs", options.separation == "demucs", _separate_cached, stereo, options.cache_dir) or {}
        if stems:
            separation = f"demucs:{DEMUCS_MODEL}"
    elif options.separation == "demucs":
        raise RuntimeError("Demucs is not installed. Install it with: pip install riffline[separation]")

    if options.write_audio:
        files.write(out_dir / "mix.ogg", stereo, OUTPUT_SR)
        for name, data in stems.items():
            files.write(out_dir / "stems" / f"{name}.ogg", data, OUTPUT_SR)

    playing = Presence(stems, stereo, OUTPUT_SR)
    mono_cache: dict[str, np.ndarray] = {}

    def stem(name: str) -> np.ndarray | None:
        """A separated part, if somebody plays it."""
        if name not in stems or playing.absent(name):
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

    # A recording of one instrument (a solo guitar, a piano piece) transcribes better
    # from the original audio: separation only loses a little of it.
    energy = {name: float(np.mean(np.square(data))) for name, data in stems.items()}
    total_energy = sum(energy.values()) or 1.0
    solo = next((name for name, e in energy.items() if e / total_energy >= SOLO_SHARE), None)

    def source_for(name: str) -> np.ndarray | None:
        return y if solo == name else stem(name)

    drums_signal = stem("drums") if stem("drums") is not None else fallback("percussive")
    bass_signal = stem("bass") if stem("bass") is not None else fallback("bass")
    pitched = [s for s in (stem("guitar"), stem("keys"), stem("other"), stem("bass")) if s is not None]
    harmonic_signal = np.sum(pitched, axis=0) if len(pitched) >= 2 else fallback("harmonic")

    # --- Vocals: the sung melody, and the player's lyrics lined up with it --------------------
    # The one part that needs none of the others and none of the graphics card, and it takes nearly as long as all of
    # them: it's done beside them.
    singing = None
    if "vocals" in options.instruments:
        before_ctranslate2()
        lyrics_mod.transcriber_available()  # (loads it here: two threads loading libraries can trip over each other)
        singing = aside.submit(_vocals, path, tags, options, source_for("vocals"), offset_cents, duration, playing, helpers)

    # --- Beats ---------------------------------------------------------------------
    report("Finding the beat", 0.5)
    neural_downbeats = None
    beat_source = "builtin"
    if options.beats != "builtin" and beat_this_available():
        nn_beats, nn_downbeats = helpers.run("beat-this", options.beats == "neural", track_beats_neural, y, ANALYSIS_SR) or ([], [])
        if len(nn_beats) >= 4:
            beats, neural_downbeats, beat_source = nn_beats, nn_downbeats, "beat-this"
            beats, neural_downbeats = halve_double_time(beats, neural_downbeats)
            bpm = 60.0 / float(np.median(np.diff(beats)))
    elif options.beats == "neural":
        raise RuntimeError("Beat This! is not installed. Install it with: pip install beat-this")
    if beat_source == "builtin":
        bpm, beats = track_beats(y, ANALYSIS_SR, drums=drums_signal)

    use_basic_pitch = options.transcription != "builtin" and basic_pitch_available()
    if options.transcription == "basic-pitch" and not basic_pitch_available():
        raise RuntimeError("basic-pitch is not installed. Install it with: pip install riffline[transcription]")
    sources: dict[str, str] = {}

    # --- Bass line (also evidence for the chords) ---------------------------------------
    report("Transcribing bass", 0.54)
    # Bass lines are one note at a time: the pYIN tracker beats basic-pitch on them
    # (measured: demo 84 vs 66, Tiny AAM 57 vs 34, BabySlakh 57 vs 48 octave-free F1).
    bass_notes = None
    if options.transcription == "basic-pitch" and stem("bass") is not None:
        bass_notes = transcribe_basic_pitch(bass_signal, ANALYSIS_SR, TRANSCRIBE_RANGE["bass"])
        sources["bass"] = "basic-pitch"
    if bass_notes is None:
        bass_notes = transcribe_pyin(bass_signal, ANALYSIS_SR, TRANSCRIBE_RANGE["bass"], offset_cents)
        sources["bass"] = "pyin"
    bass_notes = playing.heard("bass", bass_notes)

    @functools.cache
    def struck() -> Struck | None:
        """Tells a part's own notes from the others' leftovers, when the song was separated (a recording of one
        instrument has none, and its notes are heard in the whole of it)."""
        parts = {name: stem(name) for name in stems if name != "drums" and stem(name) is not None}
        return Struck(parts, ANALYSIS_SR) if len(parts) > 1 and solo is None else None

    # Hammer-ons, pull-offs, slides and bends, from the pitch line and the attacks.
    bass_notes = detect_techniques(bass_notes, bass_signal, ANALYSIS_SR, TRANSCRIBE_RANGE["bass"], offset_cents)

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
    chord_source = "templates"
    if options.chords != "builtin" and chordia_available():
        chord_segments = helpers.run("lv-chordia", options.chords == "neural", _neural_chords, y, beats)
        if chord_segments is not None:
            chord_source = "lv-chordia"
    elif options.chords == "neural":
        raise RuntimeError("lv-chordia is not installed. Install it with: pip install lv-chordia")
    template_segments = recognise_chords(chroma_sync, starts, rms_sync, duration, bass=bass_pcs,
                                         key=(name_to_pc(key["tonic"]), key["mode"]))
    if chord_source == "templates":
        chord_segments = template_segments

    # --- Bars and sections ------------------------------------------------------------
    # Column i+1 of chroma_sync starts at beat i; chords change on downbeats.
    unit = chroma_sync / (np.linalg.norm(chroma_sync, axis=0, keepdims=True) + 1e-9)
    change = 1.0 - np.sum(unit[:, 1:] * unit[:, :-1], axis=0)
    harmonic_change = change[: len(beats)] if len(change) >= len(beats) else None
    if neural_downbeats is not None and len(neural_downbeats) >= 2:
        downbeats = neural_downbeats
        beats_per_bar = meter_from_downbeats(beats, downbeats)
    else:
        downbeats, beats_per_bar = find_bars(beats, drums_signal, ANALYSIS_SR, harmonic_change=harmonic_change)
    # Verse / chorus names from what repeats: harmony without the vocals, loudness
    # and tone colour of the whole mix.
    mix_rms = librosa.feature.rms(y=y, hop_length=hop)[0][: chroma.shape[1]]
    loud_db = 20.0 * np.log10(librosa.util.sync(mix_rms[None, :], beat_frames, aggregate=np.mean)[0] + 1e-6)
    mfcc = librosa.feature.mfcc(y=y, sr=ANALYSIS_SR, n_mfcc=13, hop_length=hop)[1:, : chroma.shape[1]]
    tone = librosa.util.sync(mfcc, beat_frames, aggregate=np.mean)
    sections = (structure_sections(np.asarray(downbeats), duration, starts, chroma_sync, loud_db[: len(starts)],
                                   beats_per_bar, timbre=tone[:, : len(starts)])
                or make_sections(downbeats, duration))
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
            notes = helpers.run("basic-pitch", options.transcription == "basic-pitch", transcribe_basic_pitch, source_for("guitar"),
                                ANALYSIS_SR, TRANSCRIBE_RANGE["guitar"], **BASIC_PITCH_SETTINGS["guitar"])
            notes = playing.heard("guitar", notes or [])
            if notes and struck():
                notes = struck().guitar(notes)
            sources["guitar"] = "basic-pitch"
        if notes:
            notes = detect_techniques(notes, source_for("guitar"), ANALYSIS_SR, TRANSCRIBE_RANGE["guitar"], offset_cents)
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
        keys_source = "basic-pitch"
        keys_present = stem("keys") is not None and energy.get("keys", 0.0) / total_energy >= KEYS_PRESENT
        if keys_present and options.transcription != "builtin" and transkun_available():
            # Transkun (piano model): BabySlakh 40 vs 33, Tiny AAM 27 vs 25 onset F1 over basic-pitch.
            notes = helpers.run("transkun", False, transcribe_piano, source_for("keys"), ANALYSIS_SR, TRANSCRIBE_RANGE["keys"])
            keys_source = "transkun"
        others = None
        if use_basic_pitch and stem("keys") is not None and (notes is None or struck()):
            others = helpers.run("basic-pitch", options.transcription == "basic-pitch", transcribe_basic_pitch, source_for("keys"),
                                 ANALYSIS_SR, TRANSCRIBE_RANGE["keys"])
            others = playing.heard("keys", others or [])
        if notes is None:
            keys_source = "basic-pitch"
        notes = playing.heard("keys", notes or [])
        if (notes or others) and struck():
            notes = struck().keys(notes, others or [])
        else:
            notes = notes or others or []
        # Pitches stay as played; the game fits them to the player's keyboard size.
        low, high = KEYS_RANGE
        key_notes = []
        if notes:
            sources["keys"] = keys_source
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
        drum_source, heard = "band-onsets", None
        if options.drums != "builtin" and drum_model.available():
            heard = helpers.run("drum-model", options.drums != "auto", drum_model.detect, drums_signal, ANALYSIS_SR)
        if heard is not None:
            hits = refine_times([DrumHit(t, piece, vel) for t, piece, vel in heard], drums_signal, ANALYSIS_SR)
            if options.drums == "hybrid":
                hits = add_missing_hats(hits, transcribe_drums(drums_signal, ANALYSIS_SR))
            hits = [DrumHit(round(h.t, 4), h.piece, round(h.vel, 2)) for h in sorted(hits, key=lambda h: (h.t, h.piece))]
            drum_source = "drum-model"
        elif options.drums == "neural":
            raise RuntimeError("The drum model (drums.pt) is missing; run scripts/train_drums.py")
        else:
            hits = transcribe_drums(drums_signal, ANALYSIS_SR)
        hits = playing.heard("drums", hits, around=1.0)
        levels = difficulty_levels([h.t for h in hits], beats)
        tracks["drums"] = {
            "instrument": "drums",
            "source": drum_source,
            "notes": [{"t": h.t, "piece": h.piece, "midi": h.midi, "vel": h.vel,
                       "diff": max(level, 2) if h.piece in CYMBALS else level}
                      for h, level in zip(hits, levels)],
        }
        sources["drums"] = drum_source

    if singing:
        report("Following the vocals", 0.88)
        track = singing.result()
        if track:
            tracks["vocals"] = track
            sources["vocals"] = track["source"]

    # --- The song's own pad kit (finger drumming) -------------------------------------------
    pads = None
    if stems:
        report("Cutting pad sounds", 0.9)
        pads = padkit.build(stems, OUTPUT_SR, tracks, chord_segments, flats,
                            out_dir if options.write_audio else None, write_ogg)

    # --- How sure each section is, per part ---------------------------------------------
    mark_unsure(sections, tracks, chord_segments, template_segments if chord_source != "templates" else None)

    # --- Audio + chart --------------------------------------------------------------
    stem_files = {name: f"stems/{name}.ogg" for name in stems}
    loudness = measure_loudness(stereo, OUTPUT_SR)
    if options.write_audio:
        report("Writing audio", 0.93)
        save_cover(path, out_dir)
        files.finish()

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
            "beats": beat_source,
            "chords": chord_source,
            "transcription": sources,
            **({"failed": sorted(set(helpers.failed))} if helpers.failed else {}),
        },
        "audio": {"mix": "mix.ogg", "stems": stem_files, **({"loudness": loudness} if loudness else {})},
        "tempo": {
            "bpm": round(bpm, 2),
            "beats": [round(float(b), 4) for b in beats],
            "downbeats": [round(float(b), 4) for b in downbeats],
            "beatsPerBar": beats_per_bar,
        },
        "sections": sections,
        "key": key,
        "reference": reference,
        "tracks": tracks,
    }
    if pads:
        chart["pads"] = pads
    write_json(out_dir / "chart.json", chart)
    report("Done", 1.0)
    return chart


UNSURE_BELOW = 0.6


def _chord_at(segments: list[ChordSegment], t: float):
    for s in segments:
        if s.t <= t < s.t + s.d:
            return s.chord
    return None


def mark_unsure(sections: list[dict], tracks: dict, chords: list[ChordSegment],
                second_opinion: list[ChordSegment] | None) -> None:
    """Give each section a confidence per part (0-1) and list the parts below UNSURE_BELOW
    under "unsure", so players know where to check the chart. Without ground truth:
    * chords: where two independent chord methods agree on the root;
    * notes: how many fit the chord sounding at the time (real parts mostly do);
    * drums: how many hits are clear rather than just over the detector's threshold."""
    for sec in sections:
        a, b = float(sec["start"]), float(sec["end"])
        confidence: dict[str, float] = {}
        if second_opinion:
            points = np.arange(a, b, 0.25)
            pairs = [(_chord_at(chords, t), _chord_at(second_opinion, t)) for t in points]
            pairs = [(x, y) for x, y in pairs if x is not None and y is not None]
            if pairs:
                confidence["chords"] = sum(x.root == y.root for x, y in pairs) / len(pairs)
        for name in ("guitar", "bass", "keys"):
            notes = [n for n in tracks.get(name, {}).get("notes", []) if a <= n["t"] < b]
            if len(notes) >= 4:
                fits = 0
                for n in notes:
                    chord = _chord_at(chords, n["t"])
                    fits += chord is None or (n["midi"] % 12) in chord.pitch_classes
                confidence[name] = fits / len(notes)
        hits = [h for h in tracks.get("drums", {}).get("notes", []) if a <= h["t"] < b]
        if len(hits) >= 4:
            confidence["drums"] = sum(h.get("vel", 1.0) >= 0.55 for h in hits) / len(hits)
        sec["confidence"] = {k: round(v, 2) for k, v in confidence.items()}
        unsure = sorted(k for k, v in confidence.items() if v < UNSURE_BELOW)
        if "chords" in unsure:
            unsure = sorted(set(unsure) - {"chords"} | {"guitar", "keys"})
        sec["unsure"] = unsure


def _neural_chords(y: np.ndarray, beats: np.ndarray) -> list[ChordSegment]:
    """lv-chordia on the full mix; boundaries within 0.12 s of a beat move onto it."""
    segments: list[ChordSegment] = []
    for start, end, label in recognise_chords_neural(y, ANALYSIS_SR):
        chord = parse_chord_label(label)
        if chord is None or end - start < 0.05:
            continue
        if len(beats):
            i = int(np.argmin(np.abs(beats - start)))
            if abs(beats[i] - start) <= 0.12:
                start = float(beats[i])
        if segments and segments[-1].chord == chord and start - (segments[-1].t + segments[-1].d) < 0.2:
            segments[-1] = ChordSegment(segments[-1].t, end - segments[-1].t, chord)
            continue
        if segments and segments[-1].t + segments[-1].d > start:
            prev = segments[-1]
            segments[-1] = ChordSegment(prev.t, max(0.05, start - prev.t), prev.chord)
        segments.append(ChordSegment(start, end - start, chord))
    return segments


def _separate_cached(stereo: np.ndarray, cache_dir: str | None) -> dict[str, np.ndarray]:
    """Demucs, remembering the result per audio content when cache_dir is set."""
    if not cache_dir:
        return separate_demucs(stereo, OUTPUT_SR)
    import hashlib

    key = hashlib.sha1(np.ascontiguousarray(stereo[:, ::97]).tobytes()).hexdigest()[:16]
    path = Path(cache_dir) / f"{key}-{DEMUCS_MODEL}.npz"
    if path.exists():
        with np.load(path) as saved:
            return {name: saved[name].astype(np.float32) for name in saved.files}
    stems = separate_demucs(stereo, OUTPUT_SR)
    path.parent.mkdir(parents=True, exist_ok=True)
    np.savez(path, **{name: data.astype(np.float16) for name, data in stems.items()})
    return stems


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
                   beats: np.ndarray, flats: bool, known: Tuning | None = None,
                   places: list[tuple[int, int] | None] | None = None) -> dict:
    """Notes placed on the neck in the most likely tuning, plus up to two other
    tunings the player can switch to: the runner-up, and the closest standard
    tuning (players often prefer not to retune). In those, notes the tuning
    can't reach are moved by an octave, like a tab arranged for that tuning.

    A part from a score may come with its tuning (`known`) and, for each note,
    the string and fret it's written on (`places`)."""
    order = sorted(range(len(notes)), key=lambda i: (notes[i].t, notes[i].midi))
    places = [places[i] for i in order] if places else [None] * len(notes)
    notes = [notes[i] for i in order]
    times = [n.t for n in notes]
    pitches = [n.midi for n in notes]
    if notes:
        guesses = infer_tuning(instrument, times, pitches)
    else:
        guesses = []
    tuning, confidence = (guesses[0].tuning, guesses[0].confidence) if guesses else (TUNINGS[instrument][0], 0.0)
    if known:
        tuning, confidence = known, 1.0
    legato = [n.tech in ("hammer", "pull", "slide") for n in notes]
    result = assign_frets(times, pitches, tuning.strings, MAX_FRET[instrument], legato)
    for i, place in enumerate(places):
        if place is not None:
            result.positions[i], result.pitches[i] = place, pitches[i]  # (a harmonic sounds above its fret)

    alternatives = []
    if guesses:
        others = [] if known else [g for g in guesses[1:] if g.confidence >= 0.05][:1]
        if tuning.id not in STANDARD_FAMILY:
            standard = next((g for g in guesses if g.tuning.id in STANDARD_FAMILY), None)
            if standard and standard not in others:
                others.append(standard)
        for guess in others:
            alt = assign_frets(times, pitches, guess.tuning.strings, MAX_FRET[instrument], legato)
            alternatives.append((guess, alt))

    levels = difficulty_levels(times, beats)
    out_notes = []
    for i, (n, pitch, pos, level) in enumerate(zip(notes, result.pitches, result.positions, levels)):
        if pos is None:
            continue
        note = {"t": round(n.t, 4), "d": round(n.d, 4), "midi": pitch, "vel": round(n.vel, 2),
                "string": pos[0], "fret": pos[1], "diff": level}
        if n.tech:
            note["tech"] = n.tech
        if n.bend:
            note["bend"] = n.bend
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
