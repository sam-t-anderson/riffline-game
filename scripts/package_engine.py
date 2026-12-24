"""Make the song analyser a download for the game (godot/scripts/engine_download.gd).

    python scripts/package_engine.py --engine dist/riffline-engine --out downloads/
    python scripts/package_engine.py --engine dist-gpu/riffline-engine --gpu nvidia --out downloads/

Each build becomes `riffline-engine-<version>-<platform>[-<gpu>].zip` (the engine's files at the top of the zip), and
`manifest.json` in the same folder lists every build there, with its size and SHA-256, for the game to choose from.
Put the folder's files where the game's SOURCE points (a release on the web): the game asks for manifest.json, then
for the zip in pieces (it needs a server that answers byte ranges, as GitHub releases do).

NVIDIA's libraries stay out of the zip: they're NVIDIA's to give out, on its own terms. For `--gpu nvidia` run this with
the Python the analyser was built with: the manifest then says which packages of NVIDIA's (on pypi.org, by their
SHA-256) hold the libraries left out, and `nvidia-terms.txt` has their licences, as they come in the packages, for the
player to accept before the game fetches them.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import platform as host
import re
import sys
import urllib.request
import zipfile
from importlib import metadata
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))
THEIRS = "_internal/nvidia/"  # NVIDIA's libraries in a build for its cards (build_engine.py)
STRAY = re.compile(r"^(?:lib)?(cudnn|cublas|cudart|cufft|cupti|curand|cusolver|cusparse|nvjitlink|nvrtc|nvtoolsext|nvperf)", re.I)
LARGEST = 2 * 1024**3  # a file in a GitHub release must be under 2 GiB


def platform_name() -> str:
    """As engine_download.gd platform() says it."""
    return {"win32": "windows-x64", "darwin": "macos"}.get(sys.platform, "linux-x64")


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(8 * 1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def on_pypi(name: str, version: str) -> dict:
    """The package's file for this computer on pypi.org: {url, size, sha256}."""
    with urllib.request.urlopen(f"https://pypi.org/pypi/{name}/{version}/json", timeout=60) as answer:
        files = json.load(answer)["urls"]
    ending = {"windows-x64": "win_amd64.whl", "linux-x64": "x86_64.whl"}.get(platform_name(), "")
    fits = [f for f in files if ending and f["filename"].endswith(ending)]
    if len(fits) != 1:
        raise SystemExit(f"{name} {version} on pypi.org: {len(fits)} files for {platform_name()}, not one")
    return {"url": fits[0]["url"], "size": fits[0]["size"], "sha256": fits[0]["digests"]["sha256"]}


def theirs(engine: Path, look_up=on_pypi) -> tuple[list[dict], str]:
    """The packages that hold the build's NVIDIA libraries, and their licences in one text. Every library left out has
    to be in one of them, as it is in the build: else what the game puts together wouldn't be what was tested."""
    wanted = {p.relative_to(engine / "_internal").as_posix(): p for p in (engine / THEIRS).rglob("*") if p.is_file()}
    packages, licences = [], {}
    for dist in sorted(metadata.distributions(), key=lambda d: (d.metadata["Name"] or "").lower()):
        mine = [f for f in dist.files or [] if f.as_posix() in wanted]
        if not mine:
            continue
        name = re.sub(r"[-_.]+", "-", dist.metadata["Name"]).lower()
        for f in mine:
            if sha256(wanted.pop(f.as_posix())) != sha256(Path(dist.locate_file(f))):
                raise SystemExit(f"{f} in the build isn't the one in {name} {dist.version}: build it again")
        packages.append({"name": f"{name} {dist.version}"} | look_up(name, dist.version))
        texts = [f for f in dist.files if "licen" in f.name.lower() and f.suffix.lower() in ("", ".txt", ".md")]
        if not texts:
            raise SystemExit(f"{name} {dist.version} has no licence text to show the player")
        for f in texts:
            licences.setdefault(Path(dist.locate_file(f)).read_text(encoding="utf-8", errors="replace"), []).append(name)
    if wanted:
        raise SystemExit(f"in no package installed here (run this with the build's own Python): {', '.join(sorted(wanted)[:5])}")
    parts = []
    for text, names in licences.items():
        parts.append("=" * 78 + "\n" + "For: " + ", ".join(sorted(set(names))) + "\n" + "=" * 78 + "\n\n" + text.strip() + "\n")
    return packages, "\n\n".join(parts)


def tells_whose(files: list[Path], home: Path) -> list[Path]:
    """The files that name `home`, the user folder of whoever built this: nobody else's business."""
    if home.name.lower() in ("", "root"):  # nobody's name, and in many programs
        return []
    ways = {text.encode(code).lower() for text in (str(home), home.as_posix(), str(home).replace("\\", "\\\\"))
            for code in ("utf-8", "utf-16-le")}
    return [f for f in files if (data := f.read_bytes().lower()) and any(way in data for way in ways)]  # (bytes: only a to z change)


def package(engine: Path, out: Path, gpu: str = "", version: str = "", look_up=on_pypi, home: Path | None = None) -> dict:
    """Zips `engine` into `out` and adds it to out/manifest.json. Returns its entry."""
    if not version:
        from riffline import __version__ as version  # noqa: N811
    exe = engine / ("riffline-engine.exe" if sys.platform == "win32" else "riffline-engine")
    if not exe.is_file():
        raise SystemExit(f"no {exe.name} in {engine}: build it first (scripts/build_engine.py)")
    files = sorted(p for p in engine.rglob("*") if p.is_file())
    ours = [f for f in files if not f.relative_to(engine).as_posix().startswith(THEIRS)]
    strays = [f.relative_to(engine).as_posix() for f in ours if re.search(r"\.(dll|so)(\.[\d.]+)?$", f.name, re.I) and STRAY.match(f.name)]
    if strays:
        raise SystemExit(f"NVIDIA's, and not to be published: {', '.join(strays)} (build_engine.py drop_strays)")
    if len(ours) < len(files) and not gpu:
        raise SystemExit("this build has NVIDIA's libraries: say --gpu nvidia")
    named = [f.relative_to(engine).as_posix() for f in tells_whose(ours, home or Path.home())]
    if named:
        raise SystemExit(f"this computer's user folder is named in: {', '.join(named[:5])} (build_engine.py drop_strays)")
    out.mkdir(parents=True, exist_ok=True)
    name = f"riffline-engine-{version}-{platform_name()}" + (f"-{gpu}" if gpu else "") + ".zip"
    zipped = out / name
    partial = zipped.with_suffix(".zip.partial")
    with zipfile.ZipFile(partial, "w", zipfile.ZIP_DEFLATED, compresslevel=6, allowZip64=True) as z:
        for f in ours:
            z.write(f, f.relative_to(engine).as_posix())
    partial.replace(zipped)
    if zipped.stat().st_size >= LARGEST:
        print(f"note: {name} is 2 GiB or more, too large for a file in a GitHub release")
    entry = {"platform": platform_name(), "gpu": gpu, "file": name, "size": zipped.stat().st_size,
             "unpacked": sum(f.stat().st_size for f in files), "sha256": sha256(zipped)}
    if len(ours) < len(files):
        entry["also"], text = theirs(engine, look_up)
        terms = out / "nvidia-terms.txt"
        terms.write_text(text, encoding="utf-8", newline="\n")
        entry["terms"] = {"file": terms.name, "size": terms.stat().st_size, "sha256": sha256(terms)}
    manifest_path = out / "manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8")) if manifest_path.exists() else {"version": version, "builds": []}
    manifest["version"] = version
    manifest["builds"] = [b for b in manifest["builds"] if not (b["platform"] == entry["platform"] and b.get("gpu", "") == gpu)]
    manifest["builds"].append(entry)
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(f"MANIFEST in godot/scripts/engine_download.gd: {hashlib.sha256(manifest_path.read_bytes()).hexdigest()}")
    return entry


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--engine", required=True, help="the built riffline-engine folder")
    parser.add_argument("--out", required=True, help="the folder the downloads go in (manifest.json there is updated)")
    parser.add_argument("--gpu", default="", help="'nvidia' for a build that uses an NVIDIA card (CUDA)")
    args = parser.parse_args()
    entry = package(Path(args.engine), Path(args.out), args.gpu)
    print(f"{entry['file']}: {entry['size'] / 1e9:.2f} GB, sha256 {entry['sha256'][:16]}… ({host.system()})")
    if entry.get("also"):
        print(f"  and {len(entry['also'])} packages of NVIDIA's, {sum(p['size'] for p in entry['also']) / 1e9:.2f} GB, from pypi.org")
    return 0


if __name__ == "__main__":
    sys.exit(main())
