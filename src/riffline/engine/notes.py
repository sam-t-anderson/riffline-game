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
    vib: float = 0.0  # vocals: vibrato, semitones either way
    slide_in: float = 0.0  # vocals: where the voice slides into the note from, in semitones from it...
    slide_out: float = 0.0  # ...and where it falls (or rises) to at the end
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


BASS_SURE = 0.05  # pYIN's own confidence, for a bass note to count (it's seldom sure of real ones: docs/EVALUATION.md)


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
    pitch = np.where(voiced & (prob > BASS_SURE) & np.isfinite(midi_float), np.round(midi_float), -1).astype(int)
    pitch = median_filter(pitch, size=5, mode="nearest")

    rms = librosa.feature.rms(y=y, frame_length=frame_length, hop_length=hop)[0]
    rms = rms[: len(pitch)] if len(rms) >= len(pitch) else np.pad(rms, (0, len(pitch) - len(rms)))
    loud = np.percentile(rms, 95) + 1e-9
    onset_frames = np.sort(librosa.onset.onset_detect(y=y, sr=sr, hop_length=hop, units="frames", backtrack=True))
    onsets = set(int(f) for f in onset_frames)
    # pYIN only becomes confident once its window holds a few periods of the new
    # note, so detected starts lag the attack. Snap each start back to the attack.
    max_lag = int(0.15 * sr / hop)

    def slid(a: int, b: int) -> bool:
        """The pitch went all the way from a to b: the attack was the slide setting off, not this note."""
        line = midi_float[a:b + 1]
        line = line[np.isfinite(line)]
        return len(line) > 1 and int(np.sum((line > min(line[0], line[-1]) + 0.5) & (line < max(line[0], line[-1]) - 0.5))) >= 4

    def attack_before(frame: int, floor: int) -> int:
        i = int(np.searchsorted(onset_frames, frame + 2, side="right")) - 1
        if i >= 0 and frame - onset_frames[i] <= max_lag and onset_frames[i] > floor and not slid(onset_frames[i], frame):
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


VOICE_SR, VOICE_HOP = 22050, 256  # how a voice is followed: a pitch every 11.6 ms


def follow_voice(y: np.ndarray, sr: int) -> tuple[np.ndarray, np.ndarray]:
    """The pitch of a single voice (MIDI, NaN where there's none) and its loudness, frame by frame."""
    import librosa

    if sr != VOICE_SR:
        y = librosa.resample(y, orig_sr=sr, target_sr=VOICE_SR)
    f0, voiced, _ = librosa.pyin(y, fmin=float(librosa.midi_to_hz(VOCAL_RANGE[0])),
                                 fmax=float(librosa.midi_to_hz(VOCAL_RANGE[1])), sr=VOICE_SR,
                                 frame_length=2048, hop_length=VOICE_HOP, fill_na=np.nan)
    with np.errstate(invalid="ignore"):
        pitch = librosa.hz_to_midi(f0)
    rms = librosa.feature.rms(y=y, frame_length=2048, hop_length=VOICE_HOP)[0]
    rms = rms[: len(pitch)] if len(rms) >= len(pitch) else np.pad(rms, (0, len(pitch) - len(rms)))
    # How sure pYIN is doesn't matter: of a real voice (breath, reverb, doubled takes) it seldom is, and it's
    # right 9 times in 10 all the same. Leave out only what's too quiet to be singing.
    quiet = rms < 0.06 * (np.percentile(rms, 95) if len(rms) else 0.0)
    return np.where(voiced & ~quiet, pitch, np.nan), rms


def sung_notes(pitches: np.ndarray, rms: np.ndarray, min_duration: float = 0.08) -> list[Note]:
    """Notes from a followed voice, steadied over vibrato and slides (a pitch has to hold ~70 ms
    to count as a new note), then the same note across a breath merged."""
    from scipy.ndimage import median_filter

    # Vibrato swings about half a semitone either way: take the median over ~0.15 s of sung frames.
    k = 6
    steady = np.full(len(pitches), np.nan)
    for i in np.flatnonzero(np.isfinite(pitches)):
        steady[i] = np.nanmedian(pitches[max(0, i - k):i + k + 1])
    pitch = np.where(np.isfinite(steady), np.round(steady), -1).astype(int)
    pitch = median_filter(pitch, size=7, mode="nearest")  # a pitch must hold ~70 ms
    loud = np.percentile(rms, 95) + 1e-9
    frame = VOICE_HOP / VOICE_SR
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
                                      glide=_glide(pitches[start:i])))
            start = None
        if start is None and current >= 0:
            start = i
    notes = [n for n in notes if n.d >= min_duration]
    _shape(notes, pitches)
    return notes


def _shape(notes: list[Note], pitches: np.ndarray) -> None:
    """Vibrato, and slides into and out of notes: how it's sung, for the game to draw."""
    fps = VOICE_SR / VOICE_HOP
    sounding = np.isfinite(pitches)
    for k, n in enumerate(notes):
        a, b = int(round(n.t * fps)), min(len(pitches), int(round((n.t + n.d) * fps)))
        n.vib = _vibrato(pitches[a + int(0.12 * fps):b], fps)
        # In: back along the unbroken sound before the note, to where it began or left the last one.
        before = notes[k - 1] if k and n.t - (notes[k - 1].t + notes[k - 1].d) < 0.03 else None
        start = a
        while start > 0 and a - start < 0.15 * fps and sounding[start - 1]:
            start -= 1
        way = pitches[start:min(b, a + int(0.2 * fps))] - n.midi
        arrived = np.flatnonzero(np.abs(way) < 0.45)
        arrived = int(arrived[0]) if len(arrived) else len(way)
        if before is None:
            if arrived >= 0.035 * fps and abs(way[0]) >= 0.8:
                n.slide_in = _halves(float(np.clip(np.median(way[:2]), -6, 6)))
        else:
            step = before.midi - n.midi
            between = np.flatnonzero((np.abs(way - step) > 0.4) & (np.abs(way) > 0.4) & (np.sign(way) == np.sign(step)))
            if len(between) >= 0.07 * fps and abs(step) >= 2:
                n.slide_in = float(np.clip(step, -12, 12))
        # Out: only where nothing follows.
        if k + 1 < len(notes) and notes[k + 1].t - (n.t + n.d) < 0.03:
            continue
        end = b
        while end < len(pitches) and end - b < 0.25 * fps and sounding[end]:
            end += 1
        tail = pitches[max(a, b - int(0.12 * fps)):end] - n.midi
        tail = tail[np.isfinite(tail)]
        if len(tail) >= 4 and abs(np.median(tail[-2:])) >= 1.3 and np.sum(np.abs(tail) > 0.6) >= 0.05 * fps:
            n.slide_out = _halves(float(np.clip(np.median(tail[-2:]), -8, 8)))


PASSING = 0.17  # seconds: a shorter note that never holds still is the voice on its way somewhere


def join_slides(notes: list[Note]) -> list[Note]:
    """A scoop up to a note, or a fall off it, is followed as a string of tiny notes: make them
    part of the note they belong to, which keeps the slide (`slide_in`, `slide_out`)."""
    def touching(a: Note, b: Note) -> bool:
        return b.t - (a.t + a.d) < 0.035

    on_the_way = {id(n) for n in notes if n.d < PASSING and n.glide >= 0.3}
    for a, b in zip(notes[-2::-1], notes[:0:-1]):  # and what's too short to tell, leading into one
        if id(b) in on_the_way and a.d < 0.1 and touching(a, b):
            on_the_way.add(id(a))

    def passing(n: Note) -> bool:
        return id(n) in on_the_way

    out: list[Note] = []
    i = 0
    while i < len(notes):
        j = i
        while j < len(notes) and passing(notes[j]) and (j == i or touching(notes[j - 1], notes[j])):
            j += 1
        if j == i:
            out.append(notes[i])
            i += 1
            continue
        run = notes[i:j]
        after = notes[j] if j < len(notes) and touching(run[-1], notes[j]) else None
        # (The steps of a quick fall can be too short to be notes at all, which leaves a little gap.)
        near = out and (touching(out[-1], run[0]) or (after is None and run[0].t - (out[-1].t + out[-1].d) < 0.12))
        before = out[-1] if near and not passing(out[-1]) else None
        ways = np.sign(np.diff([n.midi for n in ([before] if before else []) + run + ([after] if after else [])]))
        one_way = len(ways) > 0 and (np.all(ways >= 0) or np.all(ways <= 0))
        if after and one_way:
            end = after.t + after.d
            after.slide_in = float(np.clip((before or run[0]).midi - after.midi, -12, 12))
            if before is None:  # it starts where the voice does
                after.t = run[0].t
                after.d = round(end - after.t, 4)
        elif before and one_way:
            before.slide_out = float(np.clip(run[-1].midi - before.midi, -8, 8))
            before.d = round(run[-1].t + run[-1].d - before.t, 4)
        elif after:  # down from one note and up into the next: a scoop between them
            after.slide_in = float(max((n.midi - after.midi for n in run), key=abs))
        else:
            out += run
        i = j
    # What's left where a fall comes to rest.
    kept: list[Note] = []
    for k, n in enumerate(out):
        last = kept[-1] if kept else None
        if last and last.slide_out and n.t - (last.t + last.d) < 0.12 and n.d < 0.26 and (n.midi - last.midi) * last.slide_out > 0 \
                and not (k + 1 < len(out) and touching(n, out[k + 1])):
            last.slide_out = float(np.clip(n.midi - last.midi, -8, 8))
            continue
        kept.append(n)
    return kept


def _halves(x: float) -> float:
    return round(x * 2) / 2 if np.isfinite(x) else 0.0


def _vibrato(pitch: np.ndarray, fps: float) -> float:
    """How far a held note swings either way (semitones), if it does so 4 to 8 times a second; else 0."""
    from scipy.ndimage import uniform_filter1d

    if len(pitch) < 0.4 * fps:
        return 0.0
    at = np.arange(len(pitch))
    ok = np.isfinite(pitch)
    if ok.mean() < 0.8:
        return 0.0
    swing = np.interp(at, at[ok], pitch[ok])
    swing = swing - uniform_filter1d(swing, max(3, int(0.22 * fps)), mode="nearest")
    size = max(256, len(swing))
    power = np.abs(np.fft.rfft(swing * np.hanning(len(swing)), size)) ** 2
    hz = np.fft.rfftfreq(size, 1 / fps)
    band = (hz >= 3.8) & (hz <= 8.5)
    depth = float(np.percentile(np.abs(swing), 92))
    return round(depth, 2) if power[band].sum() > 0.6 * power[hz > 1.0].sum() and 0.15 <= depth <= 1.5 else 0.0


def transcribe_vocals(y: np.ndarray, sr: int, offset_cents: float = 0.0, min_duration: float = 0.08) -> list[Note]:
    """A sung melody from a vocals stem with one voice in it (voices.py finds two)."""
    pitches, rms = follow_voice(y, sr)
    return sung_notes(pitches - offset_cents / 100.0, rms, min_duration)


def _glide(pitch: np.ndarray) -> float:
    """How far the pitch moves from a note's first third to its last."""
    third = max(1, len(pitch) // 3)
    first, last = pitch[:third], pitch[-third:]
    if not np.isfinite(first).any() or not np.isfinite(last).any():
        return 0.0
    return round(float(abs(np.nanmedian(last) - np.nanmedian(first))), 2)
