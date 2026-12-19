"""Where the analyser keeps code it has compiled, so that the next song doesn't wait for it again.

numba compiles librosa's slowest functions the first time they're used and saves the result, some of them in
two files: the function, and a wrapper that calls it by a name only that one compilation has. When two
programs save the same function at the same moment, the function of one can end up beside the wrapper of the
other. The wrapper then calls something that isn't there, and every run after that crashes with a memory
fault. So each running analyser has a folder of its own: it takes the first one nobody is using, and holds a
lock on it until it ends, however it ends.

In the analyser shipped with the game numba would also pick the folder by where the program was started
from, and put it in the user's profile, whatever NUMBA_CACHE_DIR says. `Locator` is its own way of asking a
program instead (NUMBA_CACHE_LOCATOR_CLASSES).
"""

from __future__ import annotations

import atexit
import hashlib
import os
import shutil
import sys
import tempfile
from pathlib import Path

PLACES = 16  # analysers at once that keep what they compile; more than this start from nothing
OURS = "RIFFLINE_COMPILED"  # what this module set, so a program it starts doesn't take it for the player's wish
_held = None  # the open lock file


def set_up(root: Path) -> Path | None:
    """Call before anything imports numba. Returns the folder, or None if the player chose one."""
    global _held
    chosen = os.environ.get("NUMBA_CACHE_DIR")
    if _held is not None or chosen and chosen != os.environ.get(OURS):
        return None
    place, _held = claim(root)
    os.environ["NUMBA_CACHE_DIR"] = os.environ[OURS] = str(place)
    if getattr(sys, "frozen", False):
        os.environ["NUMBA_CACHE_LOCATOR_CLASSES"] = f"{__name__}.Locator"
    return place


def claim(root: Path):
    """(a folder no other program has, what to keep open while it's used)"""
    for k in range(PLACES):
        place = root / str(k)
        try:
            place.mkdir(parents=True, exist_ok=True)
            file = open(root / f"{k}.lock", "a+b")
        except OSError:
            break  # nowhere to write
        if _lock(file):
            return place, file
        file.close()
    place = Path(tempfile.mkdtemp(prefix="riffline-"))
    atexit.register(shutil.rmtree, place, ignore_errors=True)
    return place, place


def _lock(file) -> bool:
    try:
        if sys.platform == "win32":
            import msvcrt

            file.seek(0)
            msvcrt.locking(file.fileno(), msvcrt.LK_NBLCK, 1)
        else:
            import fcntl

            fcntl.flock(file.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        return True
    except OSError:
        return False


def folder_name(py_file: str) -> str:
    """One for each folder of source files. In the shipped analyser their paths are relative, and stay so."""
    folder = os.path.dirname(py_file)
    return f"{os.path.basename(folder) or 'top'}_{hashlib.sha1(folder.encode()).hexdigest()[:16]}"


def __getattr__(name: str):
    """numba asks for Locator by its name, when it's there itself: importing it any sooner would be too soon
    for set_up."""
    if name != "Locator":
        raise AttributeError(name)
    from numba.core import caching

    base = getattr(caching, "UserWideCacheLocator", None) or caching._UserWideCacheLocator

    class Locator(base):
        def __init__(self, py_func, py_file):
            super().__init__(py_func, py_file)
            self._cache_path = os.path.join(os.environ["NUMBA_CACHE_DIR"], folder_name(py_file))

    return Locator
