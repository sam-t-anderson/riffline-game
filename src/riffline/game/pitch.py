"""Live pitch and chord detection for guitar and bass (numpy, unit tested)."""

from __future__ import annotations

import numpy as np


def decimate(x: np.ndarray, factor: int) -> np.ndarray:
    """Box-filter decimation: cheap anti-aliasing that's enough for pitch tracking."""
    if factor <= 1:
        return x
    n = len(x) // factor
    return x[: n * factor].reshape(n, factor).mean(axis=1)


def yin(x: np.ndarray, sr: float, min_hz: float, max_hz: float, threshold: float = 0.15) -> tuple[float, float]:
    """YIN fundamental frequency (de Cheveigné & Kawahara 2002) -> (hz, clarity).

    The difference function is computed with FFT correlation, so a whole window
    costs a few hundred microseconds. hz is 0 when there is no clear pitch.
    """
    x = np.asarray(x, dtype=np.float64)
    tau_max = min(int(sr / min_hz), len(x) // 2)
    tau_min = max(2, int(sr / max_hz))
    w = len(x) - tau_max
    if tau_max <= tau_min or w <= 0:
        return 0.0, 0.0
    # d(tau) = sum_j (x_j - x_{j+tau})^2 for j < w
    size = 1 << int(np.ceil(np.log2(len(x) + w)))
    fx = np.fft.rfft(x, size)
    fw = np.fft.rfft(x[:w], size)
    cross = np.fft.irfft(fx * np.conj(fw), size)[: tau_max + 1]
    sq = np.concatenate([[0.0], np.cumsum(x * x)])
    energy_head = sq[w]
    energy_tail = sq[np.arange(tau_max + 1) + w] - sq[np.arange(tau_max + 1)]
    d = energy_head + energy_tail - 2 * cross
    d[0] = 0.0
    running = np.cumsum(d[1:])
    cmnd = np.ones(tau_max + 1)
    with np.errstate(divide="ignore", invalid="ignore"):
        cmnd[1:] = np.where(running > 0, d[1:] * np.arange(1, tau_max + 1) / running, 1.0)

    below = np.nonzero(cmnd[tau_min:] < threshold)[0]
    if len(below):
        tau = tau_min + int(below[0])
        while tau + 1 <= tau_max and cmnd[tau + 1] < cmnd[tau]:
            tau += 1
    else:
        tau = tau_min + int(np.argmin(cmnd[tau_min:]))
        if cmnd[tau] > 0.35:
            return 0.0, float(max(0.0, 1 - cmnd[tau]))
    refined = float(tau)
    if 1 < tau < tau_max:
        a, b, c = cmnd[tau - 1], cmnd[tau], cmnd[tau + 1]
        denom = a + c - 2 * b
        if denom != 0:
            refined = tau + (a - c) / (2 * denom)
    return float(sr / refined), float(max(0.0, 1 - cmnd[tau]))


def hz_to_midi(hz: float, a4: float = 440.0) -> float:
    return 69 + 12 * np.log2(hz / a4) if hz > 0 else float("nan")


def chroma(x: np.ndarray, sr: float, a4: float = 440.0, min_hz: float = 60, max_hz: float = 2500) -> list[float]:
    """12-bin pitch-class energy (C = 0), normalised so the strongest is 1."""
    spectrum = np.abs(np.fft.rfft(x * np.hanning(len(x)))) ** 2
    freqs = np.fft.rfftfreq(len(x), 1 / sr)
    band = (freqs >= min_hz) & (freqs <= max_hz)
    pcs = np.round(69 + 12 * np.log2(freqs[band] / a4)).astype(int) % 12
    out = np.bincount(pcs, weights=spectrum[band], minlength=12)
    peak = out.max()
    return (out / peak).tolist() if peak > 0 else out.tolist()


CHORD_FIT = 0.45  # share of a strum's sound on the chord's notes that counts as playing it


def chord_fit(chroma_frame: list[float], pitches: list[int]) -> float:
    """Share of the sound on the chord's pitch classes. A strum's overtones are mostly its
    own chord tones (octaves, fifths, thirds), so the right chord scores ~0.6-0.9 and one a
    semitone off ~0.3 or less, where counting which notes are present can't tell them apart."""
    pcs = {p % 12 for p in pitches}
    total = sum(chroma_frame) if chroma_frame else 0.0
    if not pcs or total <= 0.0:
        return 0.0
    return sum(chroma_frame[pc] for pc in pcs) / total


def chord_presence(chroma_frame: list[float], pitches: list[int], level: float = 0.35) -> float:
    """Fraction of the expected pitch classes clearly present."""
    pcs = {p % 12 for p in pitches}
    if not pcs or not chroma_frame:
        return 0.0
    return sum(1 for pc in pcs if chroma_frame[pc] >= level) / len(pcs)
