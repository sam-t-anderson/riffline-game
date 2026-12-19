"""Note transcription.

* basic-pitch (Spotify, Apache-2.0, optional): polyphonic; used for guitar, keys
  and bass when installed.
* pYIN (librosa): monophonic fallback; good for bass lines and single-note riffs.
"""

from __future__ import annotations

import functools
import importlib.util
import logging
import tempfile
from dataclasses import dataclass
from pathlib import Path

import numpy as np


@dataclass
class Note:
    t: float
    d: float
    midi: int
    vel: float = 0.8
    tech: str = ""  # "hammer", "pull", "slide" (played without a new attack) or "bend"
    bend: float = 0.0  # a bend's size in semitones
    glide: float = 0.0  # vocals: how far the pitch moved through the note (semitones); speech never holds still


@functools.lru_cache(maxsize=1)
def basic_pitch_available() -> bool:
    """Installed *and* importable (a broken dependency means: use the built-in path)."""
    if importlib.util.find_spec("basic_pitch") is None:
        return False
    root = logging.getLogger()
    level = root.level
    root.setLevel(logging.ERROR)  # basic-pitch logs a warning per backend it doesn't find
    try:
        import basic_pitch.inference  # noqa: F401
        return True
    except Exception:
        return False
    finally:
        root.setLevel(level)


def drop_octave_ghosts(notes: list[Note], window: float = 0.06, overlap: float = 0.6) -> list[Note]:
    """Remove notes that are only a louder note's overtone: an octave, octave+fifth or two
    octaves above it, starting together (within `window`) and mostly inside it, and not louder."""
    keep = []
    for n in notes:
        ghost = False
        for m in notes:
            if m is n or n.midi - m.midi not in (12, 19, 24) or abs(m.t - n.t) > window:
                continue
            inside = max(0.0, min(n.t + n.d, m.t + m.d) - max(n.t, m.t)) / max(n.d, 1e-6)
            if inside >= overlap and m.vel >= n.vel * 0.9:
                ghost = True
                break
        if not ghost:
            keep.append(n)
    return keep


def transcribe_basic_pitch(y: np.ndarray, sr: int, midi_range: tuple[int, int],
                           onset_threshold: float = 0.5, frame_threshold: float = 0.3,
                           min_note_ms: float = 60, ghosts: bool = False) -> list[Note] | None:
    """Polyphonic transcription with basic-pitch; None if it isn't installed."""
    if not basic_pitch_available():
        return None
    import soundfile as sf
    from basic_pitch import ICASSP_2022_MODEL_PATH
    from basic_pitch.inference import predict

    import librosa

    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "stem.wav"
        sf.write(str(path), y.astype(np.float32), sr)
        _, _, events = predict(
            str(path),
            ICASSP_2022_MODEL_PATH,
            onset_threshold=onset_threshold,
            frame_threshold=frame_threshold,
            minimum_note_length=min_note_ms,
            minimum_frequency=float(librosa.midi_to_hz(midi_range[0])),
            maximum_frequency=float(librosa.midi_to_hz(midi_range[1])),
            melodia_trick=True,
        )
    notes = [Note(float(s), float(e - s), int(p), float(min(1.0, a)))
             for s, e, p, a, *_ in events]
    notes.sort(key=lambda n: (n.t, n.midi))
    if ghosts:
        notes = drop_octave_ghosts(notes)
    return notes


def transcribe_pyin(y: np.ndarray, sr: int, midi_range: tuple[int, int],
                    offset_cents: float = 0.0, min_duration: float = 0.06) -> list[Note]:
    """Monophonic transcription: pYIN pitch track, split at pitch changes and onsets."""
    import librosa
    from scipy.ndimage import median_filter

    fmin = float(librosa.midi_to_hz(midi_range[0]))
    fmax = float(librosa.midi_to_hz(midi_range[1]))
    target_sr = 11025 if midi_range[1] <= 67 else 22050
    if sr != target_sr:
        y = librosa.resample(y, orig_sr=sr, target_sr=target_sr)
        sr = target_sr
    frame_length = 1 << int(np.ceil(np.log2(4 * sr / fmin)))
    hop = 128 if sr <= 11025 else 256

    f0, voiced, prob = librosa.pyin(y, fmin=fmin, fmax=fmax, sr=sr, frame_length=frame_length,
                                    hop_length=hop, fill_na=np.nan)
    with np.errstate(invalid="ignore"):
        midi_float = librosa.hz_to_midi(f0) - offset_cents / 100.0
    pitch = np.where(voiced & (prob > 0.2) & np.isfinite(midi_float), np.round(midi_float), -1).astype(int)
    pitch = median_filter(pitch, size=5, mode="nearest")

    rms = librosa.feature.rms(y=y, frame_length=frame_length, hop_length=hop)[0]
    rms = rms[: len(pitch)] if len(rms) >= len(pitch) else np.pad(rms, (0, len(pitch) - len(rms)))
    loud = np.percentile(rms, 95) + 1e-9
    onset_frames = np.sort(librosa.onset.onset_detect(y=y, sr=sr, hop_length=hop, units="frames", backtrack=True))
    onsets = set(int(f) for f in onset_frames)
    # pYIN only becomes confident once its window holds a few periods of the new
    # note, so detected starts lag the attack. Snap each start back to the attack.
    max_lag = int(0.15 * sr / hop)

    def attack_before(frame: int, floor: int) -> int:
        i = int(np.searchsorted(onset_frames, frame + 2, side="right")) - 1
        if i >= 0 and frame - onset_frames[i] <= max_lag and onset_frames[i] > floor:
            return int(onset_frames[i])
        return frame

    notes: list[Note] = []
    start = None
    previous_start = -1
    for i in range(len(pitch) + 1):
        current = pitch[i] if i < len(pitch) else -1
        boundary = (start is not None and (current != pitch[start] or i in onsets))
        if boundary:
            attack = attack_before(start, previous_start)
            t0 = float(librosa.frames_to_time(attack, sr=sr, hop_length=hop))
            t1 = float(librosa.frames_to_time(i, sr=sr, hop_length=hop))
            if t1 - t0 >= min_duration and pitch[start] >= 0:
                if notes and notes[-1].t + notes[-1].d > t0:  # previous note rang into this attack
                    notes[-1].d = round(max(0.02, t0 - notes[-1].t), 4)
                vel = float(np.clip(rms[start:i].max() / loud, 0.2, 1.0))
                notes.append(Note(round(t0, 4), round(t1 - t0, 4), int(pitch[start]), round(vel, 2)))
                previous_start = attack
            start = None
        if start is None and current >= 0:
            start = i
    return notes


VOCAL_RANGE = (40, 84)  # E2 (low bass voice) to C6 (high soprano)


def transcribe_vocals(y: np.ndarray, sr: int, offset_cents: float = 0.0, min_duration: float = 0.08) -> list[Note]:
    """A sung melody from a vocals stem: pYIN, steadied over vibrato and slides (a pitch has
    to hold ~70 ms to count as a new note), then the same note across a breath merged."""
    import librosa
    from scipy.ndimage import median_filter

    target_sr = 22050
    if sr != target_sr:
        y = librosa.resample(y, orig_sr=sr, target_sr=target_sr)
        sr = target_sr
    hop = 256
    f0, voiced, prob = librosa.pyin(y, fmin=float(librosa.midi_to_hz(VOCAL_RANGE[0])),
                                    fmax=float(librosa.midi_to_hz(VOCAL_RANGE[1])), sr=sr,
                                    frame_length=2048, hop_length=hop, fill_na=np.nan)
    with np.errstate(invalid="ignore"):
        midi_float = librosa.hz_to_midi(f0) - offset_cents / 100.0
    ok = voiced & (prob > 0.3) & np.isfinite(midi_float)
    # Vibrato swings about half a semitone either way: take the median over ~0.15 s of sung frames.
    smooth = np.where(ok, midi_float, np.nan)
    k = 6
    steady = np.full(len(smooth), np.nan)
    for i in np.flatnonzero(ok):
        window = smooth[max(0, i - k):i + k + 1]
        steady[i] = np.nanmedian(window)
    pitch = np.where(np.isfinite(steady), np.round(steady), -1).astype(int)
    pitch = median_filter(pitch, size=7, mode="nearest")  # a pitch must hold ~70 ms
    rms = librosa.feature.rms(y=y, frame_length=2048, hop_length=hop)[0]
    rms = rms[: len(pitch)] if len(rms) >= len(pitch) else np.pad(rms, (0, len(pitch) - len(rms)))
    loud = np.percentile(rms, 95) + 1e-9
    frame = hop / sr
    notes: list[Note] = []
    start = None
    for i in range(len(pitch) + 1):
        current = pitch[i] if i < len(pitch) else -1
        if start is not None and current != pitch[start]:
            t0, t1 = start * frame, i * frame
            if pitch[start] >= 0:
                vel = float(np.clip(rms[start:i].max() / loud, 0.2, 1.0))
                if notes and notes[-1].midi == pitch[start] and t0 - (notes[-1].t + notes[-1].d) < 0.12:
                    notes[-1].d = round(t1 - notes[-1].t, 4)  # the same note across a breath or consonant
                else:
                    notes.append(Note(round(t0, 4), round(t1 - t0, 4), int(pitch[start]), round(vel, 2),
                                      glide=_glide(smooth[start:i])))
            start = None
        if start is None and current >= 0:
            start = i
    return [n for n in notes if n.d >= min_duration]


def _glide(pitch: np.ndarray) -> float:
    """How far the pitch moves from a note's first third to its last."""
    third = max(1, len(pitch) // 3)
    first, last = pitch[:third], pitch[-third:]
    if not np.isfinite(first).any() or not np.isfinite(last).any():
        return 0.0
    return round(float(abs(np.nanmedian(last) - np.nanmedian(first))), 2)
