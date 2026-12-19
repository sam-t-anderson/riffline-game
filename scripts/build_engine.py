"""Build `riffline-engine`: the song analyser as a standalone program.

    pip install -e ".[dev]"                      # PyInstaller
    python scripts/build_engine.py               # base build into dist/riffline-engine/
    python scripts/build_engine.py --full        # also Demucs + basic-pitch (needs them installed)
    python scripts/build_engine.py --ffmpeg /path/to/ffmpeg   # ship an ffmpeg beside it

The base build charts every song with the built-in methods. The full build adds
stem separation and note transcription (much better drums, bass, guitar and keys)
and bundles the Demucs weights so it never downloads anything; it is far larger
because of PyTorch.

Build on each OS you ship for: PyInstaller does not cross-compile. Afterwards the
script runs the result once (`info --json`, then a short analysis) to prove it
works without Python.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
NAME = "riffline-engine"

# Never needed by the analyser.
ALWAYS_EXCLUDE = [
    "riffline.game", "pygame", "sounddevice", "_sounddevice_data", "tkinter", "matplotlib",
    "IPython", "jupyter_client", "pytest", "PyInstaller", "setuptools._distutils.tests",
    "PIL.ImageQt", "PyQt5", "PyQt6", "PySide2", "PySide6", "notebook",
]
# Only in the full build.
MODEL_PACKAGES = ["torch", "torchaudio", "demucs", "basic_pitch", "onnxruntime", "dora", "julius", "openunmix",
                  "beat_this", "lv_chordia", "transkun", "moduleconf", "rotary_embedding_torch", "h5py",
                  "lameenc", "treetable", "einops", "safetensors", "huggingface_hub", "resampy", "mir_eval",
                  "pretty_midi", "sklearn", "tensorflow", "tflite_runtime", "coremltools",
                  "faster_whisper", "ctranslate2", "av", "tokenizers"]


def exe_name() -> str:
    return NAME + (".exe" if sys.platform == "win32" else "")


def pyinstaller_args(full: bool, work: Path, dist: Path) -> list[str]:
    args = [
        str(ROOT / "src" / "riffline" / "engine_main.py"),
        "--name", NAME, "--console", "--noconfirm", "--clean",
        "--workpath", str(work), "--distpath", str(dist), "--specpath", str(work),
        "--paths", str(ROOT / "src"),
        "--collect-submodules", "riffline.engine",
        "--hidden-import", "riffline.cli",
        "--hidden-import", "riffline.midi_out",
        "--hidden-import", "rtmidi",
        "--collect-data", "librosa",          # lazy_loader stubs and example registry
        "--collect-data", "riffline.engine",  # the drum detector's weights (drums.pt)
    ]
    for module in ALWAYS_EXCLUDE:
        args += ["--exclude-module", module]
    if full:
        args += ["--collect-data", "demucs", "--collect-data", "basic_pitch",
                 "--collect-submodules", "demucs", "--hidden-import", "pkg_resources",
                 "--collect-all", "beat_this", "--collect-all", "lv_chordia", "--collect-all", "transkun",
                 "--hidden-import", "moduleconf", "--hidden-import", "rotary_embedding_torch", "--hidden-import", "einops",
                 "--collect-all", "faster_whisper", "--collect-all", "ctranslate2", "--collect-binaries", "av",
                 # lv-chordia's weights are pip data files under <prefix>/share, not in the package:
                 # inside the bundle, sys.prefix is _internal, so they go to _internal/share/...
                 "--add-data", f"{Path(sys.prefix) / 'share' / 'lv-chordia' / 'cache_data'}{os.pathsep}share/lv-chordia/cache_data",
                 "--exclude-module", "tensorflow", "--exclude-module", "tflite_runtime",
                 "--exclude-module", "coremltools"]
    else:
        for module in MODEL_PACKAGES:
            args += ["--exclude-module", module]
    return args


def copy_models(out: Path) -> None:
    """Bundle the Demucs weights from the local Hugging Face cache."""
    from huggingface_hub import constants

    cache = Path(constants.HF_HUB_CACHE)
    found = [p for p in cache.glob("models--adefossez--HTDemucs*") if p.is_dir()]
    # Lyrics heard in the vocals (faster-whisper), when its model has been downloaded once.
    found += [p for p in cache.glob("models--Systran--faster-whisper-small") if p.is_dir()]
    if not found:
        sys.exit("No Demucs weights in the Hugging Face cache. Analyse one song with Demucs first, "
                 "so they are downloaded, then build again.")
    target = out / "models" / "hf" / "hub"
    target.mkdir(parents=True, exist_ok=True)
    for folder in found:
        shutil.copytree(folder, target / folder.name, dirs_exist_ok=True, symlinks=False)
    print("bundled models:", ", ".join(p.name for p in found))
    # Beat This! downloads its checkpoint into torch's hub cache on first use.
    import torch

    checkpoints = Path(torch.hub.get_dir()) / "checkpoints"
    beat = sorted(checkpoints.glob("beat_this-*.ckpt"))
    if beat:
        dest = out / "models" / "torch" / "hub" / "checkpoints"
        dest.mkdir(parents=True, exist_ok=True)
        for ckpt in beat:
            shutil.copy2(ckpt, dest / ckpt.name)
        print("bundled beat model:", ", ".join(c.name for c in beat))


def smoke_test(out: Path, full: bool) -> None:
    """Run the built program the way the game does: no Python on the PATH, and no
    model caches or settings from this machine, so the full build must use its
    bundled weights offline."""
    exe = out / exe_name()
    env = {k: v for k, v in os.environ.items()
           if not k.upper().startswith(("PYTHON", "VIRTUAL_ENV", "CONDA", "HF_", "TORCH_", "NUMBA_", "RIFFLINE_"))}
    system = [p for p in env.get("PATH", "").split(os.pathsep)
              if p and not any(s in p.lower() for s in ("python", "venv", "conda", "scripts"))]
    env["PATH"] = os.pathsep.join(system)
    info = subprocess.run([str(exe), "info", "--json"], capture_output=True, text=True, env=env, timeout=300)
    line = next((l for l in info.stdout.splitlines() if l.startswith("{")), "")
    if info.returncode != 0 or not line:
        sys.exit(f"`info --json` failed:\n{info.stdout}\n{info.stderr}")
    caps = json.loads(line)
    print("info:", caps)
    if full and not (caps["demucs"] and caps["basicPitch"]):
        sys.exit("The full build can't load Demucs or basic-pitch.")
    if full and not caps.get("lyricsTranscription"):
        print("note: lyrics transcription (faster-whisper) isn't in this build")
    demo = ROOT / "godot" / "songs" / "demo" / "mix.ogg"
    with tempfile.TemporaryDirectory() as tmp:
        run = subprocess.run([str(exe), "analyze", str(demo), "-o", str(Path(tmp) / "song")],
                             capture_output=True, text=True, env=env, timeout=1800)
        chart = Path(tmp) / "song" / "chart.json"
        if run.returncode != 0 or not chart.exists():
            sys.exit(f"Analysing the demo failed:\n{run.stdout[-2000:]}\n{run.stderr[-4000:]}")
        data = json.loads(chart.read_text(encoding="utf-8"))
        chords = sum(len(t.get("chords", [])) for t in data["tracks"].values())
        if full and chords == 0:
            sys.exit("The full build found no chords in the demo: is the chord model's data bundled?")
        print("demo:", data["key"]["name"], round(data["tempo"]["bpm"]), "BPM,", chords, "chords,",
              {k: len(t.get("notes", [])) for k, t in data["tracks"].items()}, "notes,",
              "separation:", data["analysis"]["separation"])
        if full and not data["analysis"]["separation"].startswith("demucs"):
            sys.exit("The full build didn't separate stems with Demucs.")


def write_licences(out: Path, full: bool, ffmpeg: str | None) -> None:
    """THIRD-PARTY.txt beside the analyser: the game shows it under Credits."""
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from collect_licences import collect

    text, notes = collect(full, ffmpeg)
    (out / "THIRD-PARTY.txt").write_text(text, encoding="utf-8", newline="\n")
    print(f"licences: {len(text) // 1000} KB in THIRD-PARTY.txt")
    for note in notes:
        print("  note:", note)


def folder_size(path: Path) -> float:
    return sum(f.stat().st_size for f in path.rglob("*") if f.is_file()) / 1e6


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--full", action="store_true", help="include Demucs and basic-pitch")
    parser.add_argument("--ffmpeg", help="an ffmpeg binary to ship beside the engine (use an LGPL build)")
    parser.add_argument("--dist", default=str(ROOT / "dist"), help="output folder (default: dist/)")
    parser.add_argument("--work", default=str(ROOT / "build"), help="PyInstaller's work folder (default: build/)")
    parser.add_argument("--no-test", action="store_true", help="skip the smoke test")
    args = parser.parse_args()

    try:
        import PyInstaller.__main__ as pyinstaller
    except ImportError:
        sys.exit('PyInstaller is missing: pip install -e ".[dev]"')
    if args.full:
        from riffline.engine.notes import basic_pitch_available
        from riffline.engine.separate import demucs_available

        if not (demucs_available() and basic_pitch_available()):
            sys.exit('The full build needs Demucs and basic-pitch: pip install -e ".[separation,transcription]"')

    dist = Path(args.dist)
    work = Path(args.work) / ("engine-full" if args.full else "engine")
    pyinstaller.run(pyinstaller_args(args.full, work, dist))
    out = dist / NAME
    if args.full:
        copy_models(out)
    if args.ffmpeg:
        source = Path(args.ffmpeg)
        shutil.copy2(source, out / ("ffmpeg.exe" if sys.platform == "win32" else "ffmpeg"))
        print("bundled ffmpeg from", source)
    write_licences(out, args.full, args.ffmpeg)
    print(f"built {out / exe_name()}  ({folder_size(out):.0f} MB)")
    if not args.no_test:
        smoke_test(out, args.full)
    return 0


if __name__ == "__main__":
    sys.exit(main())
