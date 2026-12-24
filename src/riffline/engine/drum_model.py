"""Riffline's own drum detector: a small convolutional-recurrent network that reads the
drum stem and marks, every 10 ms, where each of nine pieces is hit.

Trained by scripts/train_drums.py on openly licensed data only: the Groove MIDI
Dataset (Magenta, CC BY 4.0; real drummers on a Roland TD-11) and the same
performances played through StemGMD's acoustic-kit single hits (CC BY 4.0). The
weights (drums.pt, ~1 MB) ship with the engine under the project's MIT licence;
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


def build_model():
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

            self.conv = nn.Sequential(block(1, 16), block(16, 32), block(32, 48))
            freq = n_mels // 27
            self.gru = nn.GRU(48 * freq, 64, batch_first=True, bidirectional=True)
            self.out = nn.Linear(128, n_classes)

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
"""The most a hi-hat's probability has to be. The training validation chose 0.7, on drum recordings; in full mixes
the separated drums' hi-hats come out fainter and 0.7 found under a third of BabySlakh's (precision 77, recall 30).
Measured on BabySlakh, tuned on one half and scored on the other (see docs/EVALUATION.md)."""


@functools.lru_cache(maxsize=1)
def _model():
    import torch

    saved = torch.load(str(WEIGHTS), map_location="cpu", weights_only=False)
    model = build_model()
    model.load_state_dict(saved["state_dict"])
    model.eval()
    thresholds = dict(saved.get("thresholds", {c: 0.5 for c in CLASSES}))
    for piece in ("hihat", "hihat-open"):
        thresholds[piece] = min(thresholds.get(piece, 0.5), HIHAT_THRESHOLD)
    return model, thresholds


def activations(y: np.ndarray, sr: int, chunk: int = 3000) -> np.ndarray:
    """Per-frame hit probabilities, shape (frames, classes)."""
    import torch

    model, _ = _model()
    feats = features(y, sr)

    def listen(device: str) -> list[np.ndarray]:
        out = []
        try:
            model.to(device)
            with torch.no_grad():
                for start in range(0, len(feats), chunk):
                    # Overlap chunks by 100 frames so the recurrent layer has context at the joins.
                    lo = max(0, start - 100)
                    seg = torch.from_numpy(feats[lo: start + chunk]).unsqueeze(0).to(device)
                    prob = torch.sigmoid(model(seg))[0].cpu().numpy()
                    out.append(prob[start - lo:])
        finally:
            model.to("cpu")
        return out
    out = on_best(listen, "hearing the drums")
    return np.concatenate(out) if out else np.zeros((0, len(CLASSES)), dtype=np.float32)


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


def detect(y: np.ndarray, sr: int) -> list[tuple[float, str, float]]:
    _, thresholds = _model()
    return pick_hits(activations(y, sr), thresholds)
