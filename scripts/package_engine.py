"""Make the song analyser a download for the game (godot/scripts/engine_download.gd).

    python scripts/package_engine.py --engine dist/riffline-engine --out downloads/
    python scripts/package_engine.py --engine dist-gpu/riffline-engine --gpu nvidia --out downloads/

Each build becomes `riffline-engine-<version>-<platform>[-<gpu>].zip` (the engine's files at the top of the zip), and
`manifest.json` in the same folder lists every build there, with its size and SHA-256, for the game to choose from.
Put the folder's files where the game's SOURCE points (a release on the web): the game asks for manifest.json, then
for the zip in pieces (it needs a server that answers byte ranges, as GitHub releases do).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import platform as host
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))


def platform_name() -> str:
    """As engine_download.gd platform() says it."""
    return {"win32": "windows-x64", "darwin": "macos"}.get(sys.platform, "linux-x64")


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(8 * 1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def package(engine: Path, out: Path, gpu: str = "", version: str = "") -> dict:
    """Zips `engine` into `out` and adds it to out/manifest.json. Returns its entry."""
    if not version:
        from riffline import __version__ as version  # noqa: N811
    exe = engine / ("riffline-engine.exe" if sys.platform == "win32" else "riffline-engine")
    if not exe.is_file():
        raise SystemExit(f"no {exe.name} in {engine}: build it first (scripts/build_engine.py)")
    out.mkdir(parents=True, exist_ok=True)
    name = f"riffline-engine-{version}-{platform_name()}" + (f"-{gpu}" if gpu else "") + ".zip"
    zipped = out / name
    partial = zipped.with_suffix(".zip.partial")
    with zipfile.ZipFile(partial, "w", zipfile.ZIP_DEFLATED, compresslevel=6, allowZip64=True) as z:
        for f in sorted(p for p in engine.rglob("*") if p.is_file()):
            z.write(f, f.relative_to(engine).as_posix())
    partial.replace(zipped)
    entry = {"platform": platform_name(), "gpu": gpu, "file": name, "size": zipped.stat().st_size, "sha256": sha256(zipped)}
    manifest_path = out / "manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8")) if manifest_path.exists() else {"version": version, "builds": []}
    manifest["version"] = version
    manifest["builds"] = [b for b in manifest["builds"] if not (b["platform"] == entry["platform"] and b.get("gpu", "") == gpu)]
    manifest["builds"].append(entry)
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return entry


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--engine", required=True, help="the built riffline-engine folder")
    parser.add_argument("--out", required=True, help="the folder the downloads go in (manifest.json there is updated)")
    parser.add_argument("--gpu", default="", help="'nvidia' for a build that uses an NVIDIA card (CUDA)")
    args = parser.parse_args()
    entry = package(Path(args.engine), Path(args.out), args.gpu)
    print(f"{entry['file']}: {entry['size'] / 1e9:.2f} GB, sha256 {entry['sha256'][:16]}… ({host.system()})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
