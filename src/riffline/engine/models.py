"""Optional pre-trained models, each used only when installed (and only where the
measurement tool shows it beats the built-in method):

* Beat This! (CPJKU, ISMIR 2024): beats and downbeats. Code and weights MIT.
* lv-chordia (Jiang et al., ISMIR 2019): large-vocabulary chords. MIT, weights bundled.
* Transkun V2 (Yan): piano notes. MIT, weights bundled.

None of them needs torchaudio or pydub at run time: the few pieces they import
from those are provided here (torchaudio is being retired upstream, and pydub
needs a module Python 3.13 removed).
"""

from __future__ import annotations

import contextlib
import functools
import importlib.util
import math
import sys
import tempfile
import types
from pathlib import Path

import numpy as np

from .devices import on_best


# ---- stand-ins for torchaudio and pydub ---------------------------------------------------------

def _install_torchaudio_shim() -> None:
    """Exactly what the models use from torchaudio, computed as torchaudio does:
    functional.melscale_fbanks (Transkun), transforms.MelSpectrogram (Beat This!: magnitude
    STFT, periodic Hann window, frame-length normalisation, then the filterbank) and load
    (Beat This! falls back to soundfile when it fails)."""
    if "torchaudio" in sys.modules or importlib.util.find_spec("torchaudio") is not None:
        return
    import torch

    def hz_to_mel(f: float, scale: str) -> float:
        if scale == "htk":
            return 2595.0 * math.log10(1.0 + f / 700.0)
        f_sp, min_log_hz = 200.0 / 3, 1000.0
        if f < min_log_hz:
            return f / f_sp
        return min_log_hz / f_sp + math.log(f / min_log_hz) / (math.log(6.4) / 27.0)

    def mel_to_hz(m: torch.Tensor, scale: str) -> torch.Tensor:
        if scale == "htk":
            return 700.0 * (10.0 ** (m / 2595.0) - 1.0)
        f_sp, min_log_hz = 200.0 / 3, 1000.0
        min_log_mel, logstep = min_log_hz / f_sp, math.log(6.4) / 27.0
        return torch.where(m >= min_log_mel, min_log_hz * torch.exp(logstep * (m - min_log_mel)), f_sp * m)

    def melscale_fbanks(n_freqs, f_min, f_max, n_mels, sample_rate, norm=None, mel_scale="htk"):
        all_freqs = torch.linspace(0, sample_rate // 2, n_freqs)
        m_pts = torch.linspace(hz_to_mel(f_min, mel_scale), hz_to_mel(f_max, mel_scale), n_mels + 2)
        f_pts = mel_to_hz(m_pts, mel_scale)
        f_diff = f_pts[1:] - f_pts[:-1]
        slopes = f_pts.unsqueeze(0) - all_freqs.unsqueeze(1)
        down = -slopes[:, :-2] / f_diff[:-1]
        up = slopes[:, 2:] / f_diff[1:]
        fb = torch.clamp(torch.minimum(down, up), min=0.0)
        if norm == "slaney":
            fb = fb * (2.0 / (f_pts[2:n_mels + 2] - f_pts[:n_mels]))
        return fb

    class MelSpectrogram(torch.nn.Module):
        def __init__(self, sample_rate=16000, n_fft=400, hop_length=None, f_min=0.0, f_max=None, n_mels=128,
                     mel_scale="htk", normalized=False, power=2.0, norm=None, **_):
            super().__init__()
            self.n_fft, self.hop = n_fft, hop_length or n_fft // 2
            self.power, self.normalized = power, normalized
            self.register_buffer("window", torch.hann_window(n_fft))
            self.register_buffer("fb", melscale_fbanks(n_fft // 2 + 1, f_min, f_max or sample_rate / 2, n_mels,
                                                       sample_rate, norm, mel_scale))

        def forward(self, x):
            spec = torch.stft(x, n_fft=self.n_fft, hop_length=self.hop, window=self.window, center=True,
                              pad_mode="reflect", normalized=self.normalized in ("frame_length", True),
                              onesided=True, return_complex=True).abs()
            if self.power != 1:
                spec = spec.pow(self.power)
            return (spec.transpose(-1, -2) @ self.fb).transpose(-1, -2)

    def load(*_, **__):
        raise RuntimeError("audio loading is done by soundfile")

    shim = types.ModuleType("torchaudio")
    shim.transforms = types.SimpleNamespace(MelSpectrogram=MelSpectrogram)
    shim.functional = types.SimpleNamespace(melscale_fbanks=melscale_fbanks)
    shim.load = load
    sys.modules["torchaudio"] = shim


def _install_pydub_shim() -> None:
    """lv-chordia imports pydub only to inspect file paths, which it never needs here."""
    try:
        import pydub  # noqa: F401
        return
    except Exception:
        pass
    pydub = types.ModuleType("pydub")
    utils = types.ModuleType("pydub.utils")

    def mediainfo(*_, **__):
        raise RuntimeError("pydub is not available")

    utils.mediainfo = mediainfo
    pydub.utils = utils
    pydub.AudioSegment = None
    sys.modules["pydub"], sys.modules["pydub.utils"] = pydub, utils


def _install_jit_shim() -> None:
    """Transkun marks a few functions to be compiled by TorchScript, which PyTorch has dropped. They
    are ordinary Python as well."""
    import torch

    if not hasattr(torch.jit, "script"):
        torch.jit.script = lambda function, *_, **__: function


# ---- beats -------------------------------------------------------------------------------------

@functools.lru_cache(maxsize=1)
def beat_this_available() -> bool:
    if importlib.util.find_spec("beat_this") is None:
        return False
    try:
        _install_torchaudio_shim()
        import beat_this.inference  # noqa: F401
        return True
    except Exception:
        return False


@functools.lru_cache(maxsize=2)
def _beat_model(device: str = "cpu"):
    from beat_this.inference import Audio2Beats

    return Audio2Beats(checkpoint_path="final0", device=device, dbn=False)


def track_beats_neural(y: np.ndarray, sr: int) -> tuple[np.ndarray, np.ndarray]:
    """Beat and downbeat times from Beat This! (mono audio)."""
    beats, downbeats = on_best(lambda device: _beat_model(device)(y.astype(np.float64), sr), "finding the beat")
    return np.asarray(beats, dtype=float), np.asarray(downbeats, dtype=float)


# ---- chords ------------------------------------------------------------------------------------

@functools.lru_cache(maxsize=1)
def chordia_available() -> bool:
    if importlib.util.find_spec("lv_chordia") is None:
        return False
    try:
        _install_pydub_shim()
        from lv_chordia.mir.common import CACHE_DATA_PATH
    except Exception:
        return False
    # Its weights are pip "data files" (<prefix>/share/lv-chordia/cache_data), not package files.
    # Without them it still runs, on untrained networks, and finds no chords: say it isn't there.
    return bool(CACHE_DATA_PATH) and any(Path(CACHE_DATA_PATH).glob("*.sdict"))


@contextlib.contextmanager
def _own_weights():
    """PyTorch no longer reads lv-chordia's older weight files unless told they're trusted. They come
    in the same package as the code that asks for them: those files, and no others, are."""
    import torch
    from lv_chordia.mir.common import CACHE_DATA_PATH

    home, load = Path(CACHE_DATA_PATH).resolve(), torch.load

    def trusting(file, *args, **kwargs):
        if isinstance(file, (str, Path)) and Path(file).resolve().parent == home:
            kwargs.setdefault("weights_only", False)
        return load(file, *args, **kwargs)

    torch.load = trusting
    try:
        yield
    finally:
        torch.load = load


@contextlib.contextmanager
def _chords_on(device: str):
    """lv-chordia takes the graphics card whenever PyTorch counts one. For the processor it's told there's none: a card
    can't take more than about 25 minutes of music at once, and one with little memory not even an ordinary song."""
    import torch

    count = torch.cuda.device_count
    if device == "cpu":
        torch.cuda.device_count = lambda: 0
    try:
        yield
    finally:
        torch.cuda.device_count = count


def recognise_chords_neural(y: np.ndarray, sr: int, vocabulary: str = "submission") -> list[tuple[float, float, str]]:
    """(start, end, mir_eval label) from lv-chordia. It reads a file, so the audio goes through one."""
    import io

    import soundfile as sf
    from lv_chordia import chord_recognition

    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "harmony.wav"
        sf.write(str(path), y.astype(np.float32), sr)

        def listen(device: str) -> list:
            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()), \
                    _own_weights(), _chords_on(device):  # (it says a line per model)
                return chord_recognition(str(path), vocabulary)
        rows = on_best(listen, "recognising the chords")
    return [(float(r["start_time"]), float(r["end_time"]), str(r["chord"])) for r in rows]


# ---- piano -------------------------------------------------------------------------------------

@functools.lru_cache(maxsize=1)
def transkun_available() -> bool:
    if importlib.util.find_spec("transkun") is None or importlib.util.find_spec("moduleconf") is None:
        return False
    _install_torchaudio_shim()
    return True


@functools.lru_cache(maxsize=1)
def _piano_model():
    import moduleconf
    import torch
    from importlib.resources import files

    _install_jit_shim()
    root = files("transkun") / "pretrained"
    conf_manager = moduleconf.parseFromFile(str(root / "2.0.conf"))
    model = conf_manager["Model"].module.TransKun(conf=conf_manager["Model"].config)
    checkpoint = torch.load(str(root / "2.0.pt"), map_location="cpu")
    model.load_state_dict(checkpoint.get("best_state_dict", checkpoint.get("state_dict")), strict=False)
    model.eval()
    return model


def transcribe_piano(y: np.ndarray, sr: int, midi_range: tuple[int, int] = (21, 108)) -> list:
    """Piano notes with Transkun V2 (expects 44.1 kHz). Returns engine Notes."""
    import soxr
    import torch

    from .notes import Note

    _install_torchaudio_shim()
    rate = _piano_model().fs
    audio = y if sr == rate else soxr.resample(y, sr, rate)
    audio = np.asarray(audio, dtype=np.float32).reshape(-1, 1)

    def listen(device: str) -> list:
        model = _piano_model()
        try:
            with torch.no_grad():
                events = model.to(device).transcribe(torch.from_numpy(audio).to(device), discardSecondHalf=False)
            model.to("cpu")
        except Exception:
            _piano_model.cache_clear()  # (it may be stuck on a card that's gone: the next try reads it anew)
            raise
        return events
    events = on_best(listen, "hearing the piano")
    notes = [Note(float(e.start), float(e.end - e.start), int(e.pitch), float(min(1.0, e.velocity / 127.0)))
             for e in events if e.pitch > 0 and midi_range[0] <= e.pitch <= midi_range[1]]
    notes.sort(key=lambda n: (n.t, n.midi))
    return notes
