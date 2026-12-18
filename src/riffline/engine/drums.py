"""Drum transcription by band-split onset detection.

Each drum has a characteristic band: kick below 120 Hz, snare body around
150–300 Hz plus wire noise at 1.5–5 kHz, hi-hats and cymbals above 7 kHz.
Peaks in each band's spectral flux become hits. Cymbals are told from hi-hats by
how long the high band rings. Toms are not separated yet (see ROADMAP).
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from .instruments import DRUM_PIECES

HOP = 256


@dataclass
class DrumHit:
    t: float
    piece: str
    vel: float

    @property
    def midi(self) -> int:
        return DRUM_PIECES[self.piece]


def _band_flux(spec: np.ndarray, freqs: np.ndarray, lo: float, hi: float,
               log: bool = True) -> tuple[np.ndarray, np.ndarray]:
    band = spec[(freqs >= lo) & (freqs < hi)]
    # Log energy is loudness-independent; linear energy ignores faint leakage from
    # other drums, which matters for the kick band.
    energy = np.log1p(100.0 * band).sum(axis=0) if log else band.sum(axis=0)
    flux = np.maximum(0.0, np.diff(energy, prepend=energy[:1]))
    scale = np.percentile(flux[flux > 0], 98) if np.any(flux > 0) else 1.0
    return flux / (scale + 1e-9), energy


def _peaks(flux: np.ndarray, sr: int, delta: float) -> np.ndarray:
    import librosa

    wait = max(1, int(0.05 * sr / HOP))
    return librosa.util.peak_pick(flux, pre_max=3, post_max=3, pre_avg=12, post_avg=12,
                                  delta=delta, wait=wait)


WEAK_KICK = 0.65  # kick-band attacks weaker than this get the pitched-note check
KICK_BODY_HZ = 122.0  # a kick's low end settles below this within 30-70 ms


def _pitched_low_note(y: np.ndarray, sr: int, t: float) -> bool:
    """Without separation, a bass note or a low guitar chord also puts an attack in
    the kick band. A kick's sound drops into its low thud within a few tens of
    milliseconds (the beater's pitch falls); a note's stays at its pitch and its
    overtones. So: is the centre of the 25-250 Hz spectrum 30-70 ms after the
    attack (46 ms frames every 3 ms) still above where a kick settles?"""
    n_fft, hop = 1024, 64
    window = np.hanning(n_fft)
    freqs = np.fft.rfftfreq(n_fft, 1.0 / sr)
    band = (freqs >= 25) & (freqs < 250)
    total = np.zeros(int(band.sum()))
    for centre in range(int((t + 0.03) * sr), int((t + 0.07) * sr), hop):
        a = centre - n_fft // 2
        if a < 0 or a + n_fft > len(y):
            return False
        total += np.abs(np.fft.rfft(y[a:a + n_fft] * window))[band]
    if total.sum() <= 0:
        return False
    return float((freqs[band] * total).sum() / total.sum()) >= KICK_BODY_HZ


def transcribe_drums(y: np.ndarray, sr: int) -> list[DrumHit]:
    import librosa

    spec = np.abs(librosa.stft(y, n_fft=2048, hop_length=HOP))
    freqs = librosa.fft_frequencies(sr=sr, n_fft=2048)
    times = librosa.frames_to_time(np.arange(spec.shape[1]), sr=sr, hop_length=HOP)
    nyquist = sr / 2

    kick_flux, _ = _band_flux(spec, freqs, 30, 120, log=False)
    body_flux, _ = _band_flux(spec, freqs, 150, 320)
    wire_flux, _ = _band_flux(spec, freqs, 1500, min(5000, nyquist))
    high_band = (freqs >= min(7000, nyquist * 0.6))
    high_flux, _ = _band_flux(spec, freqs, min(7000, nyquist * 0.6), nyquist)
    high_linear = spec[high_band].sum(axis=0)

    def near_max(x: np.ndarray, f: int, radius: int = 2) -> float:
        return float(x[max(0, f - radius): f + radius + 1].max())

    hits: list[DrumHit] = []
    snare_frames: list[int] = []
    for f in _peaks(kick_flux, sr, 0.25):
        hits.append(DrumHit(float(times[f]), "kick", float(np.clip(kick_flux[f], 0.3, 1.0))))

    wire_linear = spec[(freqs >= 1500) & (freqs < min(5000, nyquist))].sum(axis=0)
    body_linear = spec[(freqs >= 150) & (freqs < 320)].sum(axis=0)
    snare_strength = np.minimum(body_flux, 1.0) * 0.4 + np.minimum(wire_flux, 1.0) * 0.6
    for f in _peaks(snare_strength, sr, 0.25):
        # Snare wires put their noise at 1.5–5 kHz; hi-hats and cymbals sit above
        # 7 kHz. A kick under a cymbal mimics "body + noise", so near a kick the
        # noise must also outweigh the low body.
        wire = near_max(wire_linear, f)
        mid_heavy = wire > 0.7 * near_max(high_linear, f)
        on_kick = near_max(kick_flux, f, 3) > 0.5
        if (wire_flux[f] > 0.25 and near_max(body_flux, f) > 0.2 and mid_heavy
                and (not on_kick or near_max(body_linear, f) < wire)):
            hits.append(DrumHit(float(times[f]), "snare", float(np.clip(snare_strength[f], 0.3, 1.0))))
            snare_frames.append(int(f))

    snare_frames_arr = np.array(snare_frames)
    high_peaks = _peaks(high_flux, sr, 0.2)
    settle = int(0.08 * sr / HOP)
    ring = int(0.3 * sr / HOP)
    for n, f in enumerate(high_peaks):
        near_snare = len(snare_frames_arr) and np.min(np.abs(snare_frames_arr - f)) <= 3
        if near_snare and wire_flux[f] > high_flux[f]:
            continue  # snare wires, not a cymbal (a hi-hat under a snare is masked; see ROADMAP)
        # Hi-hats die away within ~80 ms; crashes ring. Look before the next hit.
        stop = min(f + ring, high_peaks[n + 1] - 1 if n + 1 < len(high_peaks) else len(high_linear))
        peak = near_max(high_linear, f)
        if stop > f + settle:
            sustain = float(high_linear[f + settle: stop].min()) / (peak + 1e-9)
        else:
            sustain = 0.0
        piece = "crash" if sustain > 0.3 else "hihat"
        hits.append(DrumHit(float(times[f]), piece, float(np.clip(high_flux[f], 0.3, 1.0))))

    hits = _refine_times(hits, y, sr)
    # (After timing: the check looks a fixed time after the attack.)
    hits = [h for h in hits if not (h.piece == "kick" and h.vel < WEAK_KICK and _pitched_low_note(y, sr, h.t))]
    hits.sort(key=lambda h: (h.t, h.piece))
    return [DrumHit(round(h.t, 4), h.piece, round(h.vel, 2)) for h in hits]


# Frequency band in which each piece's attack is found precisely.
ATTACK_BAND = {"kick": (40, 150), "snare": (1500, 5000), "hihat": (7000, 10500), "hihat-open": (7000, 10500),
               "hihat-pedal": (7000, 10500), "crash": (5000, 10500), "ride": (4000, 10500),
               "tom1": (150, 1200), "tom2": (100, 900), "tom3": (60, 600)}


def refine_times(hits: list[DrumHit], y: np.ndarray, sr: int) -> list[DrumHit]:
    return _refine_times(hits, y, sr)


def _refine_times(hits: list[DrumHit], y: np.ndarray, sr: int) -> list[DrumHit]:
    """Move each hit to where its attack really starts.

    The detector's 93 ms analysis window notices a hit up to ~30 ms early (noise
    bands) or a little late (kick). Here each piece's band is filtered without
    phase delay, its energy envelope is taken at ~1 ms resolution, and the hit
    is placed where the envelope first reaches 30 % of the attack's peak.
    """
    from scipy.signal import butter, sosfiltfilt

    nyquist = sr / 2
    smooth = max(1, int(0.004 * sr))
    kernel = np.ones(smooth) / smooth
    envelopes: dict[str, np.ndarray] = {}
    refined = []
    for h in hits:
        if h.piece not in ATTACK_BAND:
            refined.append(h)
            continue
        if h.piece not in envelopes:
            lo, hi = ATTACK_BAND[h.piece]
            hi = min(hi, nyquist * 0.95)
            band = sosfiltfilt(butter(4, [lo, hi], btype="bandpass", fs=sr, output="sos"), y)
            envelopes[h.piece] = np.sqrt(np.convolve(band * band, kernel, mode="same"))
        env = envelopes[h.piece]
        a = max(0, int((h.t - 0.05) * sr))
        b = min(len(env), int((h.t + 0.06) * sr))
        if b - a < 4:
            refined.append(h)
            continue
        window = env[a:b]
        peak = int(np.argmax(window))
        floor = float(window[: peak + 1].min())
        threshold = floor + 0.3 * (float(window[peak]) - floor)
        rise = peak
        while rise > 0 and window[rise - 1] >= threshold:
            rise -= 1
        refined.append(DrumHit((a + rise) / sr, h.piece, h.vel))
    return refined
