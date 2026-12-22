"""Fetch the trained models the full song analyser ships with, where build_engine.py --full looks for them.

    python scripts/fetch_models.py

They come from each project's own home (Hugging Face; Beat This!'s server) into the usual caches, once. Every file has
to be the one the analyser was tested with: a model that changed there would chart songs differently.
"""
from __future__ import annotations

import hashlib
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))

WHISPER = "Systran/faster-whisper-small"
TESTED = {  # SHA-256
    "5c90dfd2.safetensors": "d2a1745f0744721f6b8ca5bf469b67c651ea5ed1b52998cab033b2158609d411",  # Demucs, six parts
    "model.bin": "3e305921506d8872816023e4c273e75d2419fb89b24da97b4fe7bce14170d671",  # Whisper "small"
    "tokenizer.json": "fb7b63191e9bb045082c79fd742a3106a12c99513ab30df4a0d47fa6cb6fd0ab",
    "beat_this-final0.ckpt": "8c328b45f59d8dd3dff219253ff6a8d6482be57d0133a29140e2febbf8eb8331",
}


def check(places: list[Path], tested: dict[str, str] = TESTED) -> list[str]:
    """What's wrong with the files in `places`: missing, or not the tested ones."""
    wrong = []
    for name, wanted in tested.items():
        found = [p for place in places for p in place.rglob(name) if p.is_file()]
        if not found:
            wrong.append(f"{name} is missing")
        for path in found:
            with path.open("rb") as f:
                if hashlib.file_digest(f, "sha256").hexdigest() != wanted:
                    wrong.append(f"{path} isn't the one the analyser was tested with")
    return wrong


def main() -> int:
    import torch
    from demucs.pretrained import get_model
    from huggingface_hub import constants, snapshot_download

    from riffline.engine.models import _beat_model, beat_this_available
    from riffline.engine.separate import DEMUCS_MODEL

    get_model(DEMUCS_MODEL)
    snapshot_download(WHISPER, allow_patterns=["config.json", "model.bin", "tokenizer.json", "vocabulary.*"])
    if not beat_this_available():
        sys.exit("Beat This! isn't installed: see scripts/full-build.txt")
    _beat_model()
    wrong = check([Path(constants.HF_HUB_CACHE), Path(torch.hub.get_dir()) / "checkpoints"])
    if wrong:
        sys.exit("\n".join(wrong))
    print("the models are here, and the ones tested:", ", ".join(TESTED))
    return 0


if __name__ == "__main__":
    sys.exit(main())
