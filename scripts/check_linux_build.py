"""Will this Linux build run on other people's Linux? Run it on Linux, on a folder with a finished build:

    python scripts/check_linux_build.py build/linux [--glibc 2.34]

A program runs only on systems with the glibc it was linked against, or a newer one: everything in the folder has to do
with an old one (2.34 is what Godot 4.8's own program asks for: Ubuntu 22.04 and Debian 12 have it, Debian 11 hasn't). Libraries that are
neither in the folder nor on every Linux are listed, and nothing of NVIDIA's may be there (docs/PACKAGING.md).
"""
from __future__ import annotations

import argparse
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from package_engine import STRAY  # noqa: E402

EVERYWHERE = re.compile(r"^(ld-linux-x86-64|libc|libm|libmvec|libpthread|libdl|librt|libutil|libresolv|libstdc\+\+|libgcc_s)\.so")
SYSTEM = {"libasound.so.2"}  # the sound system's own: the analyser does without where it's missing (lights on pad controllers)


def number(version: str) -> tuple[int, ...]:
    return tuple(int(n) for n in version.split("."))


def read_elf(text: str) -> dict:
    """{"glibc": newest version asked for ("" if none), "needs": [libraries]} from what `objdump -p` says of a file."""
    versions = re.findall(r"\bGLIBC_(\d[\d.]*)", text)
    return {"glibc": max(versions, key=number, default=""), "needs": re.findall(r"^\s*NEEDED\s+(\S+)", text, re.M)}


def look(path: Path) -> dict:
    said = subprocess.run(["objdump", "-p", str(path)], capture_output=True, text=True, errors="replace")
    return read_elf(said.stdout)


def programs(folder: Path) -> list[Path]:
    found = []
    for path in sorted(folder.rglob("*")):
        if path.is_file() and not path.is_symlink():
            with path.open("rb") as f:
                if f.read(4) == b"\x7fELF":
                    found.append(path)
    return found


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("folder", type=Path)
    parser.add_argument("--glibc", default="2.34", help="the oldest glibc it has to run with (default: 2.34)")
    args = parser.parse_args()
    files = programs(args.folder)
    if not files:
        sys.exit(f"No Linux programs in {args.folder}.")
    with ThreadPoolExecutor() as pool:
        seen = dict(zip(files, pool.map(look, files)))
    here = {p.name for p in args.folder.rglob("*")}
    newest = max((s["glibc"] for s in seen.values() if s["glibc"]), key=number, default="0")
    print(f"{len(files)} programs and libraries; the newest glibc any of them asks for is {newest}")
    wrong = [f"{p.relative_to(args.folder)} needs glibc {s['glibc']}" for p, s in seen.items() if s["glibc"] and number(s["glibc"]) > number(args.glibc)]
    missing: dict[str, list[str]] = {}
    for path, s in seen.items():
        for name in s["needs"]:
            if name not in here and name not in SYSTEM and not EVERYWHERE.match(name):
                missing.setdefault(name, []).append(path.name)
    wrong += [f"{name} isn't in the build, nor on every Linux (for {', '.join(users[:3])})" for name, users in missing.items()]
    wrong += [f"{p.relative_to(args.folder)} is NVIDIA's" for p in files if STRAY.match(p.name)]
    for line in wrong:
        print("  " + line)
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
