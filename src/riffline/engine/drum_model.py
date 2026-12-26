"""Riffline's own drum detector: three small convolutional-recurrent networks that read the
drum stem and mark, every 10 ms, where each of nine pieces is hit. What counts is the mean of
the three: they were trained on different material and are wrong about different hits.

Trained by scripts/train_drums.py on openly licensed data only: the Groove MIDI
Dataset (Magenta, CC BY 4.0; real drummers on a Roland TD-11), the same
performances played through StemGMD's acoustic-kit single hits (CC BY 4.0), and
songs made up from both with GuitarSet's guitars beside them (CC BY 4.0). The
weights (drums.pt, ~2.5 MB) ship with the engine under the project's MIT licence;
see docs/EVALUATION.md for the attributions and how it measures.
"""

from __future__ import annotations

import functools
from pathlib import Path

import numpy as np

from .devices import on_best

SR = 22050
HOP = 220  # ~10 ms
N_FFT = 1024
N_MELS = 96
CLASSES = ("kick", "snare", "hihat", "hihat-open", "tom1", "tom2", "tom3", "crash", "ride")
WEIGHTS = Path(__file__).with_name("drums.pt")


def features(y: np.ndarray, sr: int = SR) -> np.ndarray:
    """Log-mel frames, shape (frames, N_MELS), float32. Mono input at `sr`."""
    import librosa

    if sr != SR:
        y = librosa.resample(y, orig_sr=sr, target_sr=SR)
    mel = librosa.feature.melspectrogram(y=y.astype(np.float32), sr=SR, n_fft=N_FFT, hop_length=HOP,
                                         n_mels=N_MELS, fmin=25.0, fmax=SR / 2, power=1.0)
    return np.log1p(100.0 * mel).T.astype(np.float32)


def build_model(width: float = 1.0):
    import torch
    from torch import nn

    class DrumNet(nn.Module):
        """Conv stack over (time, mel) -> bidirectional GRU over time -> per-class onset activation."""

        def __init__(self, n_mels: int = N_MELS, n_classes: int = len(CLASSES)):
            super().__init__()

            def block(c_in, c_out):
                return nn.Sequential(nn.Conv2d(c_in, c_out, 3, padding=1), nn.BatchNorm2d(c_out), nn.ReLU(),
                                     nn.Conv2d(c_out, c_out, 3, padding=1), nn.BatchNorm2d(c_out), nn.ReLU(),
                                     nn.MaxPool2d((1, 3)), nn.Dropout(0.15))

            a, b, c, d = (round(n * width) for n in (16, 32, 48, 64))
            self.conv = nn.Sequential(block(1, a), block(a, b), block(b, c))
            freq = n_mels // 27
            self.gru = nn.GRU(c * freq, d, batch_first=True, bidirectional=True)
            self.out = nn.Linear(2 * d, n_classes)

        def forward(self, x):  # x: (batch, frames, mels)
            h = self.conv(x.unsqueeze(1))  # (batch, ch, frames, freq)
            b, c, t, f = h.shape
            h = h.permute(0, 2, 1, 3).reshape(b, t, c * f)
            h, _ = self.gru(h)
            return self.out(h)  # logits (batch, frames, classes)

    return DrumNet()


@functools.lru_cache(maxsize=1)
def available() -> bool:
    if not WEIGHTS.exists():
        return False
    try:
        import torch  # noqa: F401
        return True
    except ImportError:
        return False


HIHAT_THRESHOLD = 0.4
"""The most a hi-hat's probability has to be. The training validation chose 0.55 and 0.6, on songs made up for it; in real
mixes the separated drums' hi-hats come out fainter, and 0.4 does best (see docs/EVALUATION.md)."""
RIDE_THRESHOLD = 0.35  # (the same for a ride: 0.6 was chosen)

ALIKE = (("hihat", "hihat-open", "crash", "ride"), ("tom1", "tom2", "tom3"))
"""Pieces that are easily taken for each other: whether one of them was hit is decided first, then which (`together`)."""

RIDE_PASSAGE = 3.0  # seconds
RIDE_LIKELY = -1.8
RIDE_RINGS = -2.3
"""A drummer keeps time on the hi-hat or on the ride for bars on end, and the model often takes the ride for a hi-hat.
So a hi-hat becomes a ride where, over the `RIDE_PASSAGE` around it, the model thinks of a ride at least e^-1.8 (a
sixth) as much as of a hi-hat, and the sound over 7 kHz still has e^-2.3 (a tenth) of its peak when it's quietest
before the next hit: a ride rings on, a hi-hat doesn't. Both, since each alone took hi-hats for rides in real mixes."""


@functools.lru_cache(maxsize=1)
def _model():
    import torch

    saved = torch.load(str(WEIGHTS), map_location="cpu", weights_only=False)
    several = []
    for one in saved["models"]:
        model = build_model(one["width"])
        model.load_state_dict({k: v.float() if v.is_floating_point() else v for k, v in one["state_dict"].items()})
        several.append(model.eval())
    thresholds = dict(saved.get("thresholds", {c: 0.5 for c in CLASSES}))
    for piece, most in (("hihat", HIHAT_THRESHOLD), ("hihat-open", HIHAT_THRESHOLD), ("ride", RIDE_THRESHOLD)):
        thresholds[piece] = min(thresholds.get(piece, 0.5), most)
    return torch.nn.ModuleList(several), thresholds


def activations(y: np.ndarray, sr: int, chunk: int = 3000) -> np.ndarray:
    """Per-frame hit probabilities, shape (frames, classes): the mean of the networks'."""
    import torch

    feats = features(y, sr)

    def listen(device: str) -> list[np.ndarray]:
        out = []
        several, _ = _model()
        try:
            several.to(device)
            with torch.no_grad():
                for start in range(0, len(feats), chunk):
                    # Overlap chunks by 100 frames so the recurrent layer has context at the joins.
                    lo = max(0, start - 100)
                    seg = torch.from_numpy(feats[lo: start + chunk]).unsqueeze(0).to(device)
                    prob = torch.stack([torch.sigmoid(model(seg))[0] for model in several]).mean(0).cpu().numpy()
                    out.append(prob[start - lo:])
            several.to("cpu")
        except Exception:
            _model.cache_clear()  # (it may be stuck on a card that's gone: the next try reads it anew)
            raise
        return out
    out = on_best(listen, "hearing the drums")
    return np.concatenate(out) if out else np.zeros((0, len(CLASSES)), dtype=np.float32)


def together(prob: np.ndarray) -> np.ndarray:
    """In each group of `ALIKE`, the likeliest piece gets the probability that any of them was hit. A cymbal that could
    be a closed hi-hat, an open one or a ride is a hit all the same, though none of the three is likely on its own."""
    if len(prob) < 5:
        return prob
    prob = prob.copy()
    for group in ALIKE:
        at = [CLASSES.index(c) for c in group]
        p = prob[:, at]
        around = np.stack([np.convolve(p[:, k], np.ones(5) / 5, mode="same") for k in range(len(at))], axis=1)
        p[np.arange(len(p)), around.argmax(axis=1)] = 1.0 - np.prod(1.0 - p, axis=1)
        prob[:, at] = p
    return prob


def pick_hits(prob: np.ndarray, thresholds: dict[str, float]) -> list[tuple[float, str, float]]:
    """(time, piece, velocity) at local maxima above each class's threshold, 30 ms apart."""
    hits = []
    for k, piece in enumerate(CLASSES):
        p = prob[:, k]
        thr = thresholds.get(piece, 0.5)
        last = -10
        for f in range(1, len(p) - 1):
            if p[f] >= thr and p[f] >= p[f - 1] and p[f] > p[f + 1] and f - last >= 3:
                hits.append((f * HOP / SR, piece, float(min(1.0, 0.3 + p[f] * 0.7))))
                last = f
    hits.sort()
    return hits


def _over_a_passage(t: np.ndarray, x: np.ndarray) -> np.ndarray:
    """The mean of `x` over the `RIDE_PASSAGE` around each time of `t` (ascending)."""
    total = np.concatenate([[0.0], np.cumsum(x)])
    lo = np.searchsorted(t, t - RIDE_PASSAGE / 2)
    hi = np.searchsorted(t, t + RIDE_PASSAGE / 2, side="right")
    return (total[hi] - total[lo]) / (hi - lo)


def _ringing(y: np.ndarray, frames: np.ndarray) -> np.ndarray:
    """How loud the highs still are before the next hit, as the log of their share of the hit's peak; nan where the next
    hit comes too soon to tell, or the hit has no highs at all: a recording at a low rate. `y` at `SR`, `frames` ascending."""
    from scipy.signal import butter, sosfiltfilt

    highs = sosfiltfilt(butter(4, [7000, 10600], btype="bandpass", fs=SR, output="sos"), y)
    n = int(0.005 * SR)
    loud = np.sqrt(np.convolve(highs * highs, np.ones(n) / n, mode="same")) + 1e-5
    out = np.full(len(frames), np.nan)
    for i, f in enumerate(frames):
        at = int(f) * HOP
        end = at + int(0.16 * SR)
        if i + 1 < len(frames):
            end = min(end, int(frames[i + 1]) * HOP - int(0.02 * SR))
        rest = loud[at + int(0.05 * SR): max(0, end)]
        peak = loud[max(0, at - 600): at + 900].max(initial=0.0)
        if len(rest) > int(0.01 * SR) and peak > 1e-4:
            out[i] = np.log(rest[-int(0.05 * SR):].min() / peak)
    return out


def tell_rides(y: np.ndarray, prob: np.ndarray, hits: list[tuple[float, str, float]]) -> list[tuple[float, str, float]]:
    """`hits`, with the hi-hats that are a ride made one (see `RIDE_RINGS`). `y` at `SR`."""
    hihat, opened, ride = (CLASSES.index(c) for c in ("hihat", "hihat-open", "ride"))
    at = [round(t * SR / HOP) for t, _, _ in hits]
    frames = np.unique([f for f, h in zip(at, hits) if h[1] in ("hihat", "hihat-open")]).astype(int)
    if not len(frames):
        return hits
    times = frames * HOP / SR
    likely = np.log((np.array([prob[max(0, f - 3): f + 4, ride].max() for f in frames]) + 0.01)
                    / (prob[frames][:, [hihat, opened]].max(axis=1) + 0.01))
    rings = _ringing(y, frames)
    heard = np.isfinite(rings)
    share = _over_a_passage(times, heard.astype(float))
    ringing = np.where(share > 0.2, _over_a_passage(times, np.where(heard, rings, 0.0)) / np.maximum(share, 1e-6), -9.0)
    rides = set(frames[(_over_a_passage(times, likely) > RIDE_LIKELY) & (ringing > RIDE_RINGS)].tolist())
    known = np.array([f for f, h in zip(at, hits) if h[1] == "ride"])
    out, last = [], -10
    for f, (t, piece, velocity) in zip(at, hits):
        if piece in ("hihat", "hihat-open") and f in rides:
            if f - last < 3 or (len(known) and np.abs(known - f).min() <= 3):
                continue  # (heard as a ride already)
            piece, last = "ride", f
        out.append((t, piece, velocity))
    return out


def detect(y: np.ndarray, sr: int) -> list[tuple[float, str, float]]:
    if sr != SR:
        import librosa

        y = librosa.resample(y, orig_sr=sr, target_sr=SR)
    _, thresholds = _model()
    prob = activations(y, SR)
    return tell_rides(y, prob, pick_hits(together(prob), thresholds))
