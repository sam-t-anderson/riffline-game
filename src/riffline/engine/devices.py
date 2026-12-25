"""Where the trained models run: on the graphics card when PyTorch can use it, otherwise on the processor."""

from __future__ import annotations

import importlib.util
import sys
from typing import Callable, TypeVar

T = TypeVar("T")


def cards(mac: bool = False) -> list[str]:
    """The graphics card's name for PyTorch, if there's one it can use: an NVIDIA card, or (`mac`: this model has been
    tried on it) an Apple processor's own."""
    import torch

    if torch.cuda.is_available():
        # PyTorch lets an NVIDIA card round more coarsely than the processor does, and a borderline beat came out
        # different. Without that a song gets the same beats, chords and hits either way, about as fast.
        torch.backends.cuda.matmul.allow_tf32 = False
        torch.backends.cudnn.allow_tf32 = False
        return ["cuda"]
    return ["mps"] if mac and torch.backends.mps.is_available() else []


def on_best(run: Callable[[str], T], what: str, mac: bool = False) -> T:
    """`run(device)` on the graphics card, or on the processor when there's none or the card can't: too little memory of
    its own, most often, or a driver that's too old. That takes longer, but the song still gets all of its parts."""
    for device in cards(mac):
        try:
            return run(device)
        except Exception as problem:
            print(f"note: {what} doesn't run on the graphics card, so the processor does it: {type(problem).__name__}: {problem}",
                  file=sys.stderr)
        finally:
            free(device)
    return run("cpu")


def before_ctranslate2() -> None:
    """Call this before faster-whisper is looked for, in a program that runs other models too. Its CTranslate2 brings one
    file of NVIDIA's cuDNN along without the others, and Windows hands PyTorch that one if it's loaded first: the first
    model on the card then ends the whole program, without an exception to catch. PyTorch loads its own as it's imported."""
    if importlib.util.find_spec("torch"):
        import torch  # noqa: F401


def free(device: str) -> None:
    """Give back the card's memory that PyTorch keeps for later: the next model, or a game, may want it."""
    import torch

    try:
        if device == "cuda":
            torch.cuda.empty_cache()
        elif device == "mps":
            torch.mps.empty_cache()
    except Exception:
        pass  # (a card that's gone, after its driver started again say, can't even do that: the processor takes over)
