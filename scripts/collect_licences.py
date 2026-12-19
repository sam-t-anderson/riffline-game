"""Gather the licence texts of everything a build of the song analyser contains.

    python scripts/collect_licences.py --full --out THIRD-PARTY.txt

build_engine.py calls this, so the file sits beside the analyser (riffline-engine/THIRD-PARTY.txt)
and the game shows it under Credits. The packages are the ones pyproject.toml asks for and whatever
they need in turn, as installed here; the texts are the ones each package ships. For a package that
leaves its licence out, scripts/licences/<name>.txt has it, from the project's own repository.
"""
from __future__ import annotations

import argparse
import importlib.metadata as metadata
import re
import subprocess
import sys
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GAME_ONLY = {"pygame-ce", "sounddevice"}  # the Python prototype's, not the analyser's
FULL_EXTRAS = ("separation", "transcription", "models", "lyrics")
LICENCE_FILE = re.compile(r"(^|/)(licen[cs]es?|copying|notice|copyright|authors)([^/]*)$|(^|/)licen[cs]es/", re.I)
RULE = "=" * 78

MODELS = """The trained models in the full analyser: Demucs (Meta, MIT), basic-pitch (Spotify, Apache-2.0),
Beat This! (MIT), lv-chordia (MIT), Transkun (MIT) and Whisper "small" (OpenAI, MIT)."""


def canonical(name: str) -> str:
    return re.sub(r"[-_.]+", "-", name).lower()


def roots(full: bool) -> list[str]:
    project = tomllib.loads((ROOT / "pyproject.toml").read_text(encoding="utf-8"))["project"]
    wanted = list(project["dependencies"])
    if full:
        for extra in FULL_EXTRAS:
            wanted += project["optional-dependencies"][extra]
    return [r for r in wanted if canonical(re.split(r"[^\w.-]", r, maxsplit=1)[0]) not in GAME_ONLY]


def installed(requirements: list[str]) -> tuple[dict[str, metadata.Distribution], list[str]]:
    """Every distribution those requirements bring in, by name, and the ones that aren't installed."""
    from packaging.requirements import Requirement

    found: dict[str, metadata.Distribution] = {}
    missing = []
    queue = [(Requirement(r), {""}) for r in requirements]
    seen = set()
    while queue:
        need, extras = queue.pop()
        if need.marker and not any(need.marker.evaluate({"extra": e}) for e in extras):
            continue
        name = canonical(need.name)
        if (name, tuple(sorted(need.extras))) in seen:
            continue
        seen.add((name, tuple(sorted(need.extras))))
        try:
            dist = metadata.distribution(need.name)
        except metadata.PackageNotFoundError:
            missing.append(name)
            continue
        found[name] = dist
        queue += [(Requirement(r), {"", *need.extras}) for r in dist.requires or []]
    return found, sorted(set(missing))


def licence_name(dist: metadata.Distribution) -> str:
    said = dist.metadata.get("License-Expression") or dist.metadata.get("License") or ""
    classified = [c.split("::")[-1].strip() for c in dist.metadata.get_all("Classifier") or [] if c.startswith("License ::")]
    # Some packages put the whole text in that field; a classifier is then the short name.
    return said.strip() if said and "\n" not in said and len(said) < 80 and not (classified and "copyright" in said.lower()) \
        else ", ".join(classified) or "see below"


def licence_texts(dist: metadata.Distribution) -> list[str]:
    out = []
    for file in dist.files or []:
        path = str(file).replace("\\", "/")
        if LICENCE_FILE.search(path) and not path.endswith((".py", ".pyc", ".pyi", ".json", ".h")):
            try:
                text = Path(dist.locate_file(file)).read_text(encoding="utf-8", errors="replace").strip()
            except OSError:
                continue
            if text and text not in out:
                out.append(text)
    if not out and "\n" in (dist.metadata.get("License") or ""):
        out.append(dist.metadata["License"].strip())
    return out


def section(title: str, licence: str, texts: list[str]) -> str:
    return "\n".join([RULE, title, f"Licence: {licence}", RULE, "", "\n\n".join(texts), "", ""])


def python_licence() -> str:
    for place in (Path(sys.base_prefix) / "LICENSE.txt", Path(sys.base_prefix) / "LICENSE",
                  Path(sys.base_prefix) / "lib" / f"python{sys.version_info[0]}.{sys.version_info[1]}" / "LICENSE.txt"):
        if place.exists():
            return place.read_text(encoding="utf-8", errors="replace").strip()
    return "https://docs.python.org/3/license.html"


def ffmpeg_section(ffmpeg: str) -> tuple[str, bool]:
    """What an ffmpeg says about itself, and whether it's a GPL build (those need more care)."""
    version = subprocess.run([ffmpeg, "-version"], capture_output=True, text=True, timeout=60).stdout.strip()
    licence = subprocess.run([ffmpeg, "-hide_banner", "-L"], capture_output=True, text=True, timeout=60).stdout.strip()
    gpl = "--enable-gpl" in version or "--enable-nonfree" in version
    source = "Its source code is at https://ffmpeg.org/download.html"
    return section("ffmpeg", "GPL" if gpl else "LGPL", [version, licence, source]), gpl


def collect(full: bool, ffmpeg: str | None = None) -> tuple[str, list[str]]:
    """The whole file, and notes about anything that needs a look."""
    found, missing = installed(roots(full))
    notes = [f"not installed here, so not listed: {name}" for name in missing]
    parts = [section(f"Python {sys.version.split()[0]}", "Python Software Foundation License", [python_licence()])]
    for name in sorted(found):
        dist = found[name]
        texts = licence_texts(dist)
        by_hand = Path(__file__).resolve().parent / "licences" / f"{name}.txt"
        if not texts and by_hand.exists():
            texts = [by_hand.read_text(encoding="utf-8").strip()]
        if not texts:
            notes.append(f"no licence text in {name}: add it by hand")
            home = dist.metadata.get("Home-page") or ", ".join(dist.metadata.get_all("Project-URL") or [])
            texts = [f"The package has no licence text of its own. {home}".strip()]
        parts.append(section(f"{dist.metadata['Name']} {dist.version}", licence_name(dist), texts))
    if full:
        parts.append(section("Trained models", "MIT and Apache-2.0", [MODELS]))
    if ffmpeg:
        text, gpl = ffmpeg_section(ffmpeg)
        parts.append(text)
        if gpl:
            notes.append("this ffmpeg is a GPL (or non-free) build: ship an LGPL one instead")
    return "\n".join(parts), notes


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--full", action="store_true", help="the full analyser, with its models")
    parser.add_argument("--ffmpeg", help="the ffmpeg that ships beside it")
    parser.add_argument("--out", default="THIRD-PARTY.txt")
    options = parser.parse_args()
    text, notes = collect(options.full, options.ffmpeg)
    Path(options.out).write_text(text, encoding="utf-8", newline="\n")
    print(f"{options.out}: {text.count('Licence: ')} components, {len(text) // 1000} KB")
    for note in notes:
        print("  note:", note)
    return 0


if __name__ == "__main__":
    sys.exit(main())
