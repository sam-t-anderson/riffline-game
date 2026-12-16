"""MIDI in: keyboards (Roland GO:KEYS), e-kits (Alesis Nitro Max), pad grids
(Novation Launchpad) and MIDI guitar pickups. All are USB class-compliant, so
they appear without drivers. Devices can be plugged in while the game runs.
"""

from __future__ import annotations

import queue
import re
import time
from dataclasses import dataclass
from typing import Callable

LAUNCHPAD_COLORS = {"off": 0, "red": 5, "orange": 9, "yellow": 13, "green": 21, "cyan": 37, "blue": 45,
                    "purple": 53, "white": 3}


@dataclass
class NoteEvent:
    midi: int
    velocity: float  # 0..1
    on: bool
    channel: int  # 1..16
    time: float  # time.perf_counter()
    source: str


class MidiHub:
    def __init__(self):
        self.available = False
        self.error: str | None = None
        self.selected = "all"  # or a port name
        self._queue: queue.SimpleQueue[NoteEvent] = queue.SimpleQueue()
        self._ports: dict[str, object] = {}
        self._learner: Callable[[NoteEvent], None] | None = None
        self._out = None
        self._out_name: str | None = None
        self._last_refresh = 0.0
        try:
            import rtmidi  # noqa: F401

            self.available = True
            self.refresh(force=True)
        except Exception as exc:  # missing backend (e.g. no ALSA on Linux)
            self.error = f"MIDI unavailable: {exc}"

    @staticmethod
    def _clean(name: str) -> str:
        return re.sub(r"\s+\d+$", "", name)  # Windows appends a port index

    def refresh(self, force: bool = False) -> None:
        """Open newly plugged-in devices, forget unplugged ones (cheap; call often)."""
        if not self.available or (not force and time.perf_counter() - self._last_refresh < 2.0):
            return
        self._last_refresh = time.perf_counter()
        import rtmidi

        try:
            probe = rtmidi.MidiIn()
            names = probe.get_ports()
            probe.delete()
        except Exception as exc:
            self.error = str(exc)
            return
        for name in list(self._ports):
            if name not in names:
                self._ports.pop(name).close_port()
        for index, name in enumerate(names):
            if name in self._ports:
                continue
            port = rtmidi.MidiIn()
            try:
                port.open_port(index)
            except Exception:
                continue
            port.set_callback(self._on_message, name)
            self._ports[name] = port
        self._refresh_output()

    def input_names(self) -> list[str]:
        return list(self._ports)

    def _on_message(self, event, name) -> None:  # rtmidi thread
        message, _delta = event
        if len(message) < 3 or (self.selected != "all" and name != self.selected):
            return
        kind = message[0] & 0xF0
        if kind not in (0x80, 0x90):
            return
        note = NoteEvent(message[1], message[2] / 127.0, kind == 0x90 and message[2] > 0,
                         (message[0] & 0x0F) + 1, time.perf_counter(), self._clean(name))
        self._queue.put(note)

    def inject(self, event: NoteEvent) -> None:
        """Feed an event from another source (the computer keyboard)."""
        self._queue.put(event)

    def learn_next(self, callback: Callable[[NoteEvent], None] | None) -> None:
        """The next note-on goes to `callback` instead of the game (MIDI learn)."""
        self._learner = callback

    def poll(self) -> list[NoteEvent]:
        events = []
        while True:
            try:
                event = self._queue.get_nowait()
            except queue.Empty:
                break
            if event.on and self._learner is not None:
                learner, self._learner = self._learner, None
                learner(event)
                continue
            events.append(event)
        return events

    # ---- Launchpad lights (experimental) ------------------------------------------------
    # In the Drum layout a Launchpad lights a pad when it receives a note-on for that
    # pad; the velocity picks a colour from its palette.
    def _refresh_output(self) -> None:
        import rtmidi

        try:
            probe = rtmidi.MidiOut()
            names = probe.get_ports()
            probe.delete()
        except Exception:
            return
        candidates = [n for n in names if re.search(r"launchpad|lpmini|lpx|lppro", n, re.I)]
        preferred = [n for n in candidates if "daw" not in n.lower()]
        name = (preferred or candidates or [None])[0]
        if name == self._out_name:
            return
        if self._out is not None:
            self._out.close_port()
            self._out = None
        self._out_name = name
        if name is not None:
            self._out = rtmidi.MidiOut()
            self._out.open_port(names.index(name))

    @property
    def has_launchpad(self) -> bool:
        return self._out is not None

    def light_pad(self, note: int, color: int) -> None:
        if self._out is not None:
            self._out.send_message([0x90, note & 0x7F, color & 0x7F])

    def close(self) -> None:
        for port in self._ports.values():
            port.close_port()
        if self._out is not None:
            self._out.close_port()
