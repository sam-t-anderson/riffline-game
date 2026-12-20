"""Writing a song's files so that a crash, a kill or a full disk can't leave half of one."""

from __future__ import annotations

import json
import os
import time
from pathlib import Path


def write_json(path: Path | str, data, indent: int = 1) -> None:
    """The new file is written beside the old one, and takes its place only when it's all there."""
    path = Path(path)
    fresh = path.with_name(f"{path.name}.{os.getpid()}.new")
    try:
        with open(fresh, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=indent)
            f.flush()
            os.fsync(f.fileno())
        for attempt in range(8):
            try:
                os.replace(fresh, path)
                return
            except PermissionError:  # the game, a virus scanner or a cloud folder is looking at it just now
                if attempt == 7:
                    raise
                time.sleep(0.05 * (attempt + 1))
    finally:
        fresh.unlink(missing_ok=True)
