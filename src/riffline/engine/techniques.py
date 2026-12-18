"""Playing techniques in a single-note line: hammer-ons, pull-offs, slides and bends.

They're read from the pitch line (pYIN) and the attacks between notes:

* A new note with no pick attack of its own, while the string keeps sounding, is
  played with the fretting hand. If the pitch jumps straight there it's a hammer-on
  (up) or a pull-off (down); if it glides through the pitches in between, a slide.
* A glide up of half a step to two and a half steps from a picked note, slower than a
  slide (bends take a tenth of a second or more), is a bend: the transcription's
  in-between notes are folded back into the picked note, which gets the bend's size
  (rounded to half steps) and lasts until the string is released or picked again.

Chords can't be read this way; only notes that don't overlap another are looked at.
"""

from __future__ import annotations

import numpy as np

from .notes import Note

PICK_JUMP = 1.4  # a pick attack makes the string at least this much louder at once
SLIDE_ALWAYS = 5  # semitones: a legato move this wide is a slide
MAX_GAP = 0.18  # seconds of glide allowed between legato notes (slow slides drop the pitches between)
BEND_RISE = 0.09  # a rise slower than this (seconds) is a bend, not a slide
MAX_BEND = 2.5  # semitones


SR = 11025
HOP = 64  # ~6 ms


class _Signal:
    """The part at 11025 Hz: its loudness everywhere (cheap), and its pitch line only
    where it's needed (pYIN over a whole song at this resolution would be slow)."""

    def __init__(self, y: np.ndarray, sr: int, midi_range: tuple[int, int], offset_cents: float):
        import librosa

        self.y = librosa.resample(y, orig_sr=sr, target_sr=SR) if sr != SR else y
        self.rms = librosa.feature.rms(y=self.y, frame_length=256, hop_length=HOP)[0]
        self.range = midi_range
        self.offset = offset_cents

    def frames(self, t0: float, t1: float) -> slice:
        return slice(max(0, int(np.floor(t0 * SR / HOP))), max(0, int(np.ceil(t1 * SR / HOP))) + 1)

    def attack(self, t: float) -> float:
        """How much louder the string gets at t: a pick attack jumps; a note played with
        the fretting hand only keeps (or loses) what was already ringing."""
        before = self.rms[self.frames(t - 0.05, t - 0.015)]
        after = self.rms[self.frames(t - 0.005, t + 0.03)]
        if not len(before) or not len(after):
            return 10.0
        return float(after.max()) / (float(np.median(before)) + 1e-6)

    def pitch(self, t0: float, t1: float) -> tuple[np.ndarray, np.ndarray]:
        """(times, MIDI pitch or NaN) between t0 and t1, from a short pYIN window so a quick
        hammer-on stays quick."""
        import librosa

        frame_length = 1024
        pad = frame_length / SR
        a, b = max(0, int((t0 - pad) * SR)), min(len(self.y), int((t1 + pad) * SR))
        if b - a < frame_length * 2:
            return np.array([]), np.array([])
        fmin = max(float(librosa.midi_to_hz(self.range[0])), 2.2 * SR / frame_length)
        f0, voiced, prob = librosa.pyin(self.y[a:b], fmin=fmin, fmax=float(librosa.midi_to_hz(self.range[1])),
                                        sr=SR, frame_length=frame_length, hop_length=HOP, fill_na=np.nan)
        with np.errstate(invalid="ignore"):
            midi = librosa.hz_to_midi(f0) - self.offset / 100.0
        midi = np.where(voiced & (prob > 0.2) & np.isfinite(midi), midi, np.nan)
        times = a / SR + librosa.frames_to_time(np.arange(len(midi)), sr=SR, hop_length=HOP)
        keep = (times >= t0) & (times <= t1)
        return times[keep], midi[keep]


def detect(notes: list[Note], y: np.ndarray, sr: int, midi_range: tuple[int, int],
           offset_cents: float = 0.0) -> list[Note]:
    """The notes with `tech` ("hammer", "pull", "slide", "bend") and `bend` (semitones) set;
    a bend's in-between notes are merged into it."""
    if len(notes) < 2:
        return notes
    sig = _Signal(y, sr, midi_range, offset_cents)
    alone = [not any(m is not n and m.t < n.t + n.d - 0.02 and n.t < m.t + m.d - 0.02 for m in notes)
             for n in notes]
    out = [Note(n.t, n.d, n.midi, n.vel) for n in notes]
    legato_kind = [""] * len(notes)
    for i in range(1, len(notes)):
        a, b = notes[i - 1], notes[i]
        if not (alone[i - 1] and alone[i]) or b.midi == a.midi:
            continue
        gap = b.t - (a.t + a.d)
        if gap > MAX_GAP or sig.attack(b.t) >= PICK_JUMP:
            continue  # picked (or after a pause): a new note
        interval = abs(b.midi - a.midi)
        _, line = sig.pitch(a.t + a.d - 0.06, b.t + 0.03)
        voiced = line[np.isfinite(line)]
        lo, hi = min(a.midi, b.midi), max(a.midi, b.midi)
        sweep = int(((voiced > lo + 0.3) & (voiced < hi - 0.3)).sum())  # frames (~6 ms) between the two
        # Wide moves are slides (a hammer-on that wide is rare); close ones are hammer-ons or
        # pull-offs unless the pitch is heard gliding.
        if interval >= SLIDE_ALWAYS or (interval >= 3 and sweep >= 4) or sweep >= 6:
            legato_kind[i] = "slide"
        else:
            legato_kind[i] = "hammer" if b.midi > a.midi else "pull"
    for i, kind in enumerate(legato_kind):
        out[i].tech = kind

    # Bends: from a picked note, a slow glide up (and maybe back) with no new attack.
    merged: list[Note] = []
    i = 0
    while i < len(out):
        n = out[i]
        j = i
        while (j + 1 < len(out) and legato_kind[j + 1] in ("slide", "hammer", "pull")
               and n.midi <= out[j + 1].midi <= n.midi + MAX_BEND):
            j += 1
        if j > i and not legato_kind[i] and any(out[k].midi > n.midi for k in range(i + 1, j + 1)):
            end = out[j].t + out[j].d
            times, line = sig.pitch(n.t, end)
            peak = float(np.nanmax(line)) if np.isfinite(line).any() else float(n.midi)
            rise = _rise_time(times, line, n.midi, peak)
            amount = round((peak - n.midi) * 2) / 2
            if 0.5 <= amount <= MAX_BEND and rise >= BEND_RISE:
                bent = Note(n.t, round(end - n.t, 4), n.midi, n.vel)
                bent.tech = "bend"
                bent.bend = amount
                merged.append(bent)
                i = j + 1
                continue
        merged.append(n)
        i += 1
    return merged


def _rise_time(times: np.ndarray, line: np.ndarray, start: float, peak: float) -> float:
    """Seconds from the pitch leaving `start` to first getting near `peak`."""
    ok = np.isfinite(line)
    left = np.flatnonzero(ok & (line > start + 0.25))
    near = np.flatnonzero(ok & (line >= peak - 0.25))
    if not len(left) or not len(near):
        return 0.0
    return float(times[near[0]] - times[max(0, left[0] - 1)])
