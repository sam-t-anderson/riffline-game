"""Will this Mac build run on other people's Macs? Run it on a Mac, on a folder with a finished build:

    python scripts/check_mac_build.py build/macos [--macos 14.0]

Every program and library in the folder has to be there for Apple's processors, ask for no newer macOS than the game says
it needs, and use only libraries that are in the folder or part of macOS (not Homebrew's, say, which only the computer it
was built on has).
"""
from __future__ import annotations

import argparse
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

MAGIC = {b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf"}  # one processor's; several in one file
OF_MACOS = ("/usr/lib/", "/System/")


def number(version: str) -> tuple[int, ...]:
    parts = tuple(int(n) for n in version.split("."))
    return parts + (0,) * (3 - len(parts))


def read_macho(commands: str) -> dict:
    """{"macos": the version it asks for, "needs": [libraries]} from what `otool -l` says of a file (or of its part for
    one processor)."""
    asked = re.findall(r"cmd LC_BUILD_VERSION\n(?:.*\n){2,3}?\s*minos (\S+)|cmd LC_VERSION_MIN_MACOSX\n\s*cmdsize \d+\n\s*version (\S+)", commands)
    needs = re.findall(r"cmd LC_(?:LOAD|LOAD_WEAK|REEXPORT)_DYLIB\n\s*cmdsize \d+\n\s*name (.+) \(offset \d+\)", commands)
    return {"macos": max((a or b for a, b in asked), key=number, default=""), "needs": needs}


def look(path: Path) -> dict:
    archs = subprocess.run(["lipo", "-archs", str(path)], capture_output=True, text=True).stdout.split()
    said = subprocess.run(["otool", "-arch", "arm64", "-l", str(path)], capture_output=True, text=True, errors="replace")
    return {**read_macho(said.stdout), "arm64": any(a.startswith("arm64") for a in archs)}


def programs(folder: Path) -> list[Path]:
    found = []
    for path in sorted(folder.rglob("*")):
        if path.is_file() and not path.is_symlink():
            with path.open("rb") as f:
                if f.read(4) in MAGIC:
                    found.append(path)
    return found


def problems(seen: dict[Path, dict], here: set[str], macos: str) -> list[str]:
    wrong = [f"{p} isn't for Apple's processors" for p, s in seen.items() if not s["arm64"]]
    wrong += [f"{p} needs macOS {s['macos']}" for p, s in seen.items() if s["macos"] and number(s["macos"]) > number(macos)]
    missing: dict[str, list[str]] = {}
    for path, s in seen.items():
        for name in s["needs"]:
            inside = name.startswith("@") and name.rsplit("/", 1)[-1] in here
            if not inside and not name.startswith(OF_MACOS):
                missing.setdefault(name, []).append(path.name)
    return wrong + [f"{name} isn't in the build, nor part of macOS (for {', '.join(users[:3])})" for name, users in missing.items()]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("folder", type=Path)
    parser.add_argument("--macos", default="14.0", help="the oldest macOS it has to run on (default: 14.0)")
    args = parser.parse_args()
    files = programs(args.folder)
    if not files:
        sys.exit(f"No Mac programs in {args.folder}.")
    with ThreadPoolExecutor() as pool:
        seen = dict(zip((p.relative_to(args.folder) for p in files), pool.map(look, files)))
    newest = max((s["macos"] for s in seen.values() if s["macos"]), key=number, default="0")
    print(f"{len(files)} programs and libraries; the newest macOS any of them asks for is {newest}")
    wrong = problems(seen, {p.name for p in args.folder.rglob("*")}, args.macos)
    for line in wrong:
        print("  " + line)
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
