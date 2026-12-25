"""Source separation.

* Demucs (Meta, MIT, optional): `htdemucs_6s` splits drums, bass, guitar, piano,
  vocals and other. Needs PyTorch; a GPU makes it fast but isn't required.
* Built-in fallback: harmonic/percussive separation. Drums come from the
  percussive part, the bass line from the low-passed harmonic part, chords from
  the harmonic part. Guitar and piano can't be told apart this way.
"""

from __future__ import annotations

import importlib.util

import numpy as np

from .devices import on_best

DEMUCS_MODEL = "htdemucs_6s"

# Demucs source name -> Riffline instrument id.
DEMUCS_TO_INSTRUMENT = {"drums": "drums", "bass": "bass", "guitar": "guitar", "piano": "keys",
                        "vocals": "vocals", "other": "other"}


def demucs_available() -> bool:
    """Installed *and* importable (a broken install means: use the built-in path)."""
    if importlib.util.find_spec("demucs") is None or importlib.util.find_spec("torch") is None:
        return False
    try:
        import demucs.apply  # noqa: F401
        import demucs.pretrained  # noqa: F401
        return True
    except Exception:
        return False


def separate_demucs(stereo: np.ndarray, sr: int, model_name: str = DEMUCS_MODEL) -> dict[str, np.ndarray]:
    """Return {instrument id: (2, samples) float32 at `sr`}, the same every time for the same song."""
    import random

    import librosa
    import torch
    from demucs.apply import apply_model
    from demucs.pretrained import get_model

    def separate(device: str) -> tuple:
        # The model anew for each try: one that ran out of the card's memory halfway there goes back to the card.
        model = get_model(model_name).eval()
        audio = stereo if sr == model.samplerate else librosa.resample(stereo, orig_sr=sr, target_sr=model.samplerate)
        wav = torch.tensor(audio, dtype=torch.float32)
        ref = wav.mean(0)
        mean, std = ref.mean(), ref.std() + 1e-8
        random.seed(0)  # Demucs starts at a random moment, so a song imported twice had slightly different notes
        with torch.no_grad():
            sources = apply_model(model, ((wav - mean) / std)[None], device=device, split=True,
                                  overlap=0.25, progress=False)[0].cpu()
        return model, sources * std  # (the offset belongs to the mix: added to each part, silence wouldn't be silent)
    chance = random.getstate()
    try:
        model, sources = on_best(separate, "separating the instruments", mac=True)
    finally:
        random.setstate(chance)
    stems = {}
    for name, source in zip(model.sources, sources):
        data = source.numpy()
        if model.samplerate != sr:
            data = librosa.resample(data, orig_sr=model.samplerate, target_sr=sr)
        stems[DEMUCS_TO_INSTRUMENT.get(name, name)] = data.astype(np.float32)
    return stems


def hpss_split(y: np.ndarray, sr: int) -> dict[str, np.ndarray]:
    """Mono fallback: {"harmonic", "percussive", "bass"}."""
    import librosa
    from scipy.signal import butter, sosfiltfilt

    harmonic, percussive = librosa.effects.hpss(y, margin=(1.0, 2.0))
    sos = butter(4, 220, btype="lowpass", fs=sr, output="sos")
    bass = sosfiltfilt(sos, harmonic).astype(np.float32)
    return {"harmonic": harmonic, "percussive": percussive, "bass": bass}
