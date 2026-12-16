"""Import a song in the background: the analysis runs in a child process so the
game keeps drawing while it works."""

from __future__ import annotations

import multiprocessing as mp
import queue
import shutil
import uuid
from pathlib import Path

from ..cli import slugify
from .song import library_dir


def _worker(path: str, out: str, messages) -> None:
    try:
        from ..engine.pipeline import analyze

        analyze(path, out, progress=lambda stage, fraction: messages.put(("progress", stage, fraction)))
        messages.put(("done",))
    except Exception as exc:  # every failure is reported to the player
        messages.put(("error", str(exc) or exc.__class__.__name__))


class ImportJob:
    def __init__(self, path: Path):
        self.source = Path(path)
        self.folder = library_dir() / f"{slugify(self.source.stem)}-{uuid.uuid4().hex[:6]}"
        self.stage = "Starting the analysis engine"
        self.progress = 0.0
        self.done = False
        self.error: str | None = None
        ctx = mp.get_context("spawn")
        self._messages = ctx.Queue()
        self._process = ctx.Process(target=_worker, args=(str(self.source), str(self.folder), self._messages),
                                    daemon=True)
        self._process.start()

    def poll(self) -> None:
        while True:
            try:
                message = self._messages.get_nowait()
            except queue.Empty:
                break
            if message[0] == "progress":
                self.stage, self.progress = message[1], message[2]
            elif message[0] == "done":
                self.done = True
            elif message[0] == "error":
                self.error = message[1]
        if not self.done and self.error is None and not self._process.is_alive():
            self.error = "The analysis stopped unexpectedly"
        if self.error:
            shutil.rmtree(self.folder, ignore_errors=True)

    def cancel(self) -> None:
        if self._process.is_alive():
            self._process.terminate()
        shutil.rmtree(self.folder, ignore_errors=True)
