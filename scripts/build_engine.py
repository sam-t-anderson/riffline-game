"""Build `riffline-engine`: the song analyser as a standalone program.

    pip install -e ".[dev]"                      # PyInstaller
    python scripts/build_engine.py               # base build into dist/riffline-engine/
    python scripts/build_engine.py --full        # also Demucs + basic-pitch (needs them installed)
    python scripts/build_engine.py --ffmpeg /path/to/bin/ffmpeg   # ship that ffmpeg with it

The base build charts every song with the built-in methods. The full build adds
stem separation and note transcription (much better drums, bass, guitar and keys)
and bundles the Demucs weights so it never downloads anything; it is far larger
because of PyTorch.

Build on each OS you ship for: PyInstaller does not cross-compile. Afterwards the
script runs the result once (`info --json`, then a short analysis, and an MP3; with an
ffmpeg, the song is an M4A with a title) to prove it works without Python.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
import wave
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


def cuda_torch() -> bool:
    """Whether this Python's PyTorch is built for CUDA (then the build is the GPU one)."""
    try:
        import torch
    except ImportError:
        return False
    return bool(torch.version.cuda)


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
                 "--collect-all", "faster_whisper", "--collect-all", "ctranslate2", "--exclude-module", "av",  # (lyrics.py)
                 # lv-chordia's weights are pip data files under <prefix>/share, not in the package:
                 # inside the bundle, sys.prefix is _internal, so they go to _internal/share/...
                 "--add-data", f"{Path(sys.prefix) / 'share' / 'lv-chordia' / 'cache_data'}{os.pathsep}share/lv-chordia/cache_data",
                 "--exclude-module", "tensorboard", "--exclude-module", "grpc", "--exclude-module", "seaborn",  # for training
                 "--exclude-module", "tensorflow", "--exclude-module", "tflite_runtime",
                 "--exclude-module", "coremltools"]
        if cuda_torch():  # the GPU build: all of NVIDIA's libraries, not only those PyInstaller sees linked (cuDNN's
            args += ["--collect-binaries", "nvidia"]  # sub-libraries and the CUDA runtime are loaded as they're needed)
    else:
        for module in MODEL_PACKAGES:
            args += ["--exclude-module", module]
    return args


def drop_strays(out: Path) -> None:
    """Without the two NVIDIA files other packages bring along: nothing here uses them (CTranslate2 runs on the
    processor; PyTorch finds cuDNN in NVIDIA's own package), and what's published holds nothing of NVIDIA's
    (scripts/package_engine.py). Nor numba's part for Intel's TBB, a library that isn't here: numba does without. Nor
    what numba compiled on this computer and left beside librosa: it says where that was (in whose user folder), and
    the analyser never looks there (src/riffline/engine/compiled.py)."""
    for stray in ("ctranslate2/cudnn64_9.dll", "torch/lib/nvToolsExt64_1.dll", "numba/np/ufunc/tbbpool.*",
                  "**/__pycache__/*.nb[ic]"):
        for path in list((out / "_internal").glob(stray)):
            path.unlink()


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
        # (where links work, "snapshots" has links to the files in "blobs": one real copy is enough)
        shutil.copytree(folder, target / folder.name, dirs_exist_ok=True, symlinks=False, ignore=shutil.ignore_patterns("blobs"))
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


def ship_ffmpeg(ffmpeg: Path, out: Path) -> list[str]:
    """Copy an ffmpeg into out/ffmpeg/ with what it needs: ffprobe (reads titles, artists and
    lyrics) and, for a "shared" build, its libraries. Returns the names. On Linux a shared build
    looks for those in ../lib, so there it's ffmpeg/bin/ and ffmpeg/lib/."""
    target = out / "ffmpeg"
    shutil.rmtree(target, ignore_errors=True)
    target.mkdir(parents=True)
    programs = [ffmpeg, ffmpeg.with_name(ffmpeg.name.replace("ffmpeg", "ffprobe"))]
    beside, in_lib = [], []
    for library in ("avcodec", "avdevice", "avfilter", "avformat", "avutil", "postproc", "swresample", "swscale"):
        beside += sorted(ffmpeg.parent.glob(f"{library}-*.dll"))
        # Each is there as libx.so.63.24.100 and by shorter names that link to it. Programs ask for libx.so.63.
        in_lib += sorted(p for p in (ffmpeg.parent.parent / "lib").glob(f"lib{library}.so.*") if p.name.count(".") == 2)
    found = []
    for paths, folder in ((programs + beside, target / "bin" if in_lib else target), (in_lib, target / "lib")):
        for path in paths:
            if path.exists():
                folder.mkdir(parents=True, exist_ok=True)
                shutil.copy2(path, folder / path.name)
                found.append(path)
    for licence in (ffmpeg.parent / "LICENSE.txt", ffmpeg.parent.parent / "LICENSE.txt"):
        if licence.exists():
            shutil.copy2(licence, target / "LICENSE.txt")
            break
    return [p.name for p in found]


def clean_env() -> dict[str, str]:
    """This machine without its Python, ffmpeg, model caches or settings for any of them."""
    env = {k: v for k, v in os.environ.items()
           if not k.upper().startswith(("PYTHON", "VIRTUAL_ENV", "CONDA", "HF_", "TORCH_", "NUMBA_", "RIFFLINE_"))}
    system = [p for p in env.get("PATH", "").split(os.pathsep)
              if p and not any(s in p.lower() for s in ("python", "venv", "conda", "scripts", "ffmpeg"))]
    env["PATH"] = os.pathsep.join(system)
    return env


def shipped_ffmpeg(out: Path) -> Path | None:
    places = (out / "ffmpeg", out / "ffmpeg" / "bin")
    return next((p for place in places for p in place.glob("ffmpeg*") if p.stem == "ffmpeg" and p.is_file()), None)


def make_m4a(ffmpeg: Path, target: Path) -> Path:
    """The demo as an M4A (which only ffmpeg reads) with a title (which only ffprobe does)."""
    subprocess.run([str(ffmpeg), "-loglevel", "error", "-i", str(ROOT / "godot" / "songs" / "demo" / "mix.ogg"), "-c:a", "aac",
                    "-metadata", "title=Tagged", str(target)], check=True, env=clean_env(), timeout=120)
    return target


def smoke_test(out: Path, full: bool) -> None:
    """Run the built program the way the game does: no Python on the PATH, and no
    model caches or settings from this machine, so the full build must use its
    bundled weights offline."""
    exe = out / exe_name()
    env = clean_env()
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
    if full and cuda_torch() and shutil.which("nvidia-smi") and not caps.get("gpu"):
        sys.exit("The GPU build can't use this computer's NVIDIA card: are all of NVIDIA's libraries bundled?")
    demo = ROOT / "godot" / "songs" / "demo" / "mix.ogg"
    ffmpeg = shipped_ffmpeg(out)
    if ffmpeg and not caps["ffmpeg"]:
        sys.exit("The analyser doesn't find the ffmpeg shipped with it.")
    with tempfile.TemporaryDirectory() as tmp:
        if ffmpeg:
            demo = make_m4a(ffmpeg, Path(tmp) / "track 01.m4a")
        run = subprocess.run([str(exe), "analyze", str(demo), "-o", str(Path(tmp) / "song")],
                             capture_output=True, text=True, env=env, timeout=1800)
        chart = Path(tmp) / "song" / "chart.json"
        if run.returncode != 0 or not chart.exists():
            sys.exit(f"Analysing the demo failed:\n{run.stdout[-2000:]}\n{run.stderr[-4000:]}")
        data = json.loads(chart.read_text(encoding="utf-8"))
        if ffmpeg and data["song"]["title"] != "Tagged":
            sys.exit(f"The song's title wasn't read from its tags: {data['song']['title']}")
        wav, mp3 = Path(tmp) / "take.wav", Path(tmp) / "take.mp3"
        with wave.open(str(wav), "wb") as f:
            f.setparams((2, 2, 44100, 0, "NONE", ""))
            f.writeframes(bytes(44100 * 4))
        done = subprocess.run([str(exe), "mp3", str(wav), str(mp3)], capture_output=True, text=True, env=env, timeout=300)
        if done.returncode != 0 or not mp3.exists():
            sys.exit(f"Making an MP3 failed:\n{done.stderr[-2000:]}")
        chords = sum(len(t.get("chords", [])) for t in data["tracks"].values())
        if data["analysis"].get("failed"):
            sys.exit(f"These models failed: {', '.join(data['analysis']['failed'])}\n{run.stderr[-4000:]}")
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
    drop_strays(out)
    if args.full:
        copy_models(out)
    if args.ffmpeg:
        print("bundled ffmpeg:", ", ".join(ship_ffmpeg(Path(args.ffmpeg), out)))
    write_licences(out, args.full, args.ffmpeg)
    print(f"built {out / exe_name()}  ({folder_size(out):.0f} MB)")
    if not args.no_test:
        smoke_test(out, args.full)
    return 0


if __name__ == "__main__":
    sys.exit(main())
