"""Audio out (the song, at any speed) and audio in (guitar/bass through an interface).

Uses PortAudio through `sounddevice`. Set RIFFLINE_NO_AUDIO=1 to run silently
with a virtual clock (tests, screenshots, machines without a sound device).
"""

from __future__ import annotations

import os
import sys
import threading
import time
from collections import deque
from pathlib import Path

import numpy as np

from .pitch import chroma, decimate, hz_to_midi, yin

SR = 44100


def _sd():
    if os.environ.get("RIFFLINE_NO_AUDIO"):
        return None
    try:
        import sounddevice as sd

        return sd
    except (ImportError, OSError):
        return None


def _preferred_api(sd) -> int | None:
    """On Windows use WASAPI (~10-30 ms) rather than the default MME (~90 ms+)."""
    if sys.platform != "win32":
        return None
    for index, api in enumerate(sd.query_hostapis()):
        if "WASAPI" in api["name"]:
            return index
    return None


def default_device(kind: str) -> int | None:
    sd = _sd()
    if sd is None:
        return None
    api = _preferred_api(sd)
    if api is None:
        return None
    device = sd.query_hostapis(api)["default_input_device" if kind == "input" else "default_output_device"]
    return device if device >= 0 else None


def list_devices(kind: str) -> list[tuple[int, str]]:
    """[(device index, name)] for kind "input" or "output", low-latency API first."""
    sd = _sd()
    if sd is None:
        return []
    apis = sd.query_hostapis()
    key = "max_input_channels" if kind == "input" else "max_output_channels"
    devices = [(i, d) for i, d in enumerate(sd.query_devices()) if d[key] > 0]
    api = _preferred_api(sd)
    preferred = [(i, d) for i, d in devices if d["hostapi"] == api]
    chosen = preferred or devices
    return [(i, d["name"] if preferred else f"{d['name']} ({apis[d['hostapi']]['name']})") for i, d in chosen]


def _read_stereo(path: Path) -> np.ndarray:
    import soundfile as sf

    data, sr = sf.read(str(path), dtype="float32", always_2d=True)
    if data.shape[1] == 1:
        data = np.repeat(data, 2, axis=1)
    data = data[:, :2]
    if sr != SR:
        import librosa

        data = librosa.resample(data.T, orig_sr=sr, target_sr=SR).T.astype(np.float32)
    return np.ascontiguousarray(data)


def _stretch(audio: np.ndarray, speed: float) -> np.ndarray:
    """Change tempo, keep pitch (phase vocoder), so a slowed song stays in tune."""
    import librosa

    channels = [librosa.effects.time_stretch(audio[:, c], rate=speed) for c in range(audio.shape[1])]
    n = min(len(c) for c in channels)
    return np.ascontiguousarray(np.stack([c[:n] for c in channels], axis=1).astype(np.float32))


def click_track(beats: list[float], downbeats: set[float], duration: float, speed: float) -> np.ndarray:
    """A metronome for lessons, rendered directly at the playback speed."""
    n = int((duration / speed + 1.0) * SR)
    out = np.zeros((n, 2), dtype=np.float32)
    t = np.arange(int(0.04 * SR)) / SR
    for beat in beats:
        accent = beat in downbeats
        click = (0.45 if accent else 0.3) * np.sin(2 * np.pi * (1600 if accent else 1000) * t) * np.exp(-t * 90)
        i = int(beat / speed * SR)
        j = min(n, i + len(click))
        if i < n:
            out[i:j] += click[: j - i, None]
    return out


class Player:
    """Plays the backing track plus the player's own part, whose volume can be lowered."""

    def __init__(self, device: int | None = None):
        self._lock = threading.Lock()
        self._sources: tuple[np.ndarray, np.ndarray | None] | None = None  # at speed 1
        self._cache: dict[float, tuple[np.ndarray, np.ndarray | None]] = {}
        self._click: tuple[list[float], set[float], float] | None = None
        self._buffers: tuple[np.ndarray, np.ndarray | None] = (np.zeros((1, 2), np.float32), None)
        self._pos = 0  # frame in the current buffers; negative during the pre-roll
        self._cb_pos = 0
        self._cb_perf = time.perf_counter()
        self._cb_dac = 0.0  # PortAudio stream time when frame _cb_pos reaches the speakers
        self._last_now = 0.0
        self.speed = 1.0
        self.part_volume = 1.0
        self.backing_volume = 1.0
        self.playing = False
        self.preparing = False
        self.ended = False
        self.duration = 0.0
        self.error: str | None = None
        self._paused_at = 0.0
        self.latency = 0.0
        self.stream = None
        sd = _sd()
        if sd is not None:
            self._open(sd, device)

    def _open(self, sd, device: int | None) -> None:
        """Try the chosen device (or the low-latency default), then the system
        default, and finally run silently on a virtual clock."""
        attempts = [device if device is not None else default_device("output"), None]
        error: Exception | None = None
        for dev in dict.fromkeys(attempts):
            extra = None
            if dev is not None and sys.platform == "win32" and "WASAPI" in sd.query_hostapis(
                    sd.query_devices(dev)["hostapi"])["name"]:
                extra = sd.WasapiSettings(auto_convert=True)  # shared mode runs at the device's rate
            try:
                stream = sd.OutputStream(samplerate=SR, channels=2, dtype="float32", blocksize=512, latency="low",
                                         device=dev, extra_settings=extra, callback=self._callback)
                stream.start()
            except Exception as exc:
                error = exc
                continue
            self.stream = stream
            self.latency = float(stream.latency)
            self.error = None
            return
        self.error = f"Audio output unavailable: {error}"

    # ---- loading -------------------------------------------------------------------------
    def load(self, files: dict[str, Path], duration: float, part: str | None) -> None:
        """files: stem name -> file. The stem named `part` is the player's part."""
        backing, mine = None, None
        for name, path in files.items():
            audio = _read_stereo(path)
            if name == part:
                mine = audio
            else:
                backing = audio if backing is None else _mix(backing, audio)
        if backing is None:
            backing = np.zeros_like(mine) if mine is not None else np.zeros((int(duration * SR), 2), np.float32)
        self._install((backing, mine), duration, None)

    def load_click(self, beats: list[float], downbeats: set[float], duration: float) -> None:
        self._install((click_track(beats, downbeats, duration, 1.0), None), duration, (beats, downbeats, duration))

    def _install(self, sources, duration: float, click) -> None:
        with self._lock:
            self.playing = False
            self._sources = sources
            self._click = click
            self._cache = {1.0: sources}
            self._buffers = sources
            self.speed = 1.0
            self.duration = max(duration, len(sources[0]) / SR)
            self._pos = 0
            self._paused_at = 0.0
            self.ended = False

    # ---- transport --------------------------------------------------------------------------
    def now(self) -> float:
        if not self.playing or self.preparing:
            return self._paused_at
        perf = time.perf_counter()
        if self.stream is None or self._cb_dac <= 0:
            # Silent mode, or before the first callback: run on the wall clock.
            t = self._paused_at + (perf - self._cb_perf) * self.speed
        else:
            # Which frame is reaching the speakers right now, from PortAudio's own clock.
            frame = self._cb_pos + (self.stream.time - self._cb_dac) * SR
            t = frame / SR * self.speed
        t = max(t, self._last_now)  # never run backwards between callbacks
        self._last_now = t
        return t

    def play(self) -> None:
        if self.playing:
            return
        with self._lock:
            if self._paused_at >= self.duration:
                self._paused_at = 0.0
            self._pos = int(self._paused_at / self.speed * SR)
            self._cb_pos = self._pos
            self._cb_perf = time.perf_counter()
            self._cb_dac = 0.0
            self._last_now = self._paused_at
            self.ended = False
            self.playing = True

    def pause(self) -> None:
        if not self.playing:
            return
        t = self.now()
        with self._lock:
            self.playing = False
            self._paused_at = t

    def seek(self, t: float) -> None:
        was = self.playing
        with self._lock:
            self.playing = False
            self._paused_at = min(t, self.duration)
            self.ended = False
        if was:
            self.play()

    def set_speed(self, speed: float) -> None:
        speed = round(speed, 2)
        if speed == self.speed or self._sources is None:
            return
        t = self.now()
        was = self.playing
        self.pause()
        if speed in self._cache:
            self._switch(speed, t, was)
            return
        self.preparing = True

        def work() -> None:
            try:
                if self._click:
                    beats, downbeats, duration = self._click
                    rendered = (click_track(beats, downbeats, duration, speed), None)
                else:
                    backing, mine = self._sources
                    rendered = (_stretch(backing, speed), _stretch(mine, speed) if mine is not None else None)
                self._cache[speed] = rendered
                self._switch(speed, t, was)
            except Exception as exc:
                self.error = f"Could not change speed: {exc}"
            finally:
                self.preparing = False

        threading.Thread(target=work, daemon=True).start()

    def _switch(self, speed: float, t: float, resume: bool) -> None:
        with self._lock:
            self._buffers = self._cache[speed]
            self.speed = speed
            self._paused_at = t
        if resume:
            self.play()

    def take_ended(self) -> bool:
        ended, self.ended = self.ended, False
        return ended

    # ---- realtime ------------------------------------------------------------------------------
    def _callback(self, out, frames, time_info, status) -> None:  # PortAudio thread
        out.fill(0)
        dac = time_info.outputBufferDacTime
        if not self.playing or self.preparing or not self._lock.acquire(blocking=False):
            return
        try:
            backing, mine = self._buffers
            pos = self._pos
            n = len(backing)
            a, b = max(pos, 0), min(pos + frames, n)
            if b > a:
                o = a - pos
                out[o:o + b - a] = backing[a:b] * self.backing_volume
                if mine is not None:
                    out[o:o + b - a] += mine[a:b] * self.part_volume
            if dac > 0:  # until the first buffer reaches the speakers, now() holds still
                self._cb_pos, self._cb_dac = pos, dac
            self._pos = pos + frames
            if self._pos >= n:
                self.playing = False
                self.ended = True
                self._paused_at = self.duration
        finally:
            self._lock.release()

    def tick(self) -> None:
        """Silent mode: end the song on the virtual clock."""
        if self.stream is None and self.playing and self.now() >= self.duration:
            self.playing = False
            self.ended = True
            self._paused_at = self.duration

    def close(self) -> None:
        if self.stream is not None:
            self.stream.stop()
            self.stream.close()


def _mix(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    n = max(len(a), len(b))
    out = np.zeros((n, 2), dtype=np.float32)
    out[: len(a)] += a
    out[: len(b)] += b
    return out


# ---- Live instrument input --------------------------------------------------------------------

PROFILES = {
    # Low B on a 5-string bass is 31 Hz; a 24-fret guitar's top E is 1319 Hz.
    "bass": {"min_hz": 28.0, "max_hz": 450.0, "target_rate": 6000},
    "guitar": {"min_hz": 70.0, "max_hz": 1400.0, "target_rate": 12000},
}


class LiveInput:
    """Listens to one channel of an audio interface. Attacks are detected in the
    audio callback (~5 ms resolution); pitch and chroma are computed on demand."""

    RING = 16384

    def __init__(self):
        self.stream = None
        self.sr = 48000.0
        self.channel = 0
        self.profile = "guitar"
        self.gate = 0.008
        self.error: str | None = None
        self._ring = np.zeros(self.RING, dtype=np.float32)
        self._write = 0
        self._levels: deque[tuple[float, float]] = deque()
        self._peaks: deque[float] = deque()  # block peaks spanning one period of the lowest note
        self._written = 0  # samples captured so far
        self._onset_written = -1  # _written when the last attack began
        self.level = 0.0
        self.last_onset = float("-inf")  # perf_counter seconds

    @property
    def active(self) -> bool:
        return self.stream is not None

    def start(self, device: int | None, channel: int = 0) -> None:
        self.stop()
        sd = _sd()
        if sd is None:
            self.error = "Audio input unavailable"
            return
        try:
            info = sd.query_devices(device, "input")
            channels = max(1, min(2, int(info["max_input_channels"])))
            self.channel = min(channel, channels - 1)
            self.sr = float(info["default_samplerate"])
            self.stream = sd.InputStream(device=device, channels=channels, samplerate=self.sr, dtype="float32",
                                         blocksize=256, latency="low", callback=self._callback)
            self.stream.start()
            self.error = None
        except Exception as exc:
            self.stream = None
            self.error = f"Could not open the input: {exc}"

    def stop(self) -> None:
        if self.stream is not None:
            self.stream.stop()
            self.stream.close()
            self.stream = None

    def _callback(self, data, frames, time_info, status) -> None:  # PortAudio thread
        x = data[:, self.channel]
        end = self._write + frames
        if end <= self.RING:
            self._ring[self._write:end] = x
        else:
            split = self.RING - self._write
            self._ring[self._write:] = x[:split]
            self._ring[: frames - split] = x[split:]
        self._write = end % self.RING
        self._written += frames
        # The level is the waveform's peak over at least one period of the lowest note. A block
        # alone is shorter than a low string's period, so its level would rise and fall with the
        # wave and a ringing note would keep looking like new attacks.
        self._peaks.append(float(np.max(np.abs(x))) if len(x) else 0.0)
        span = int(np.ceil(self.sr / PROFILES[self.profile]["min_hz"] / max(1, frames))) + 1
        while len(self._peaks) > span:
            self._peaks.popleft()
        level = max(self._peaks) * 0.7071  # as RMS, for a sine: the gate keeps its scale
        self.level = level
        now = time.perf_counter() - frames / self.sr - (self.stream.latency if self.stream else 0.0)
        levels = self._levels
        levels.append((now, level))
        while levels and now - levels[0][0] > 0.15:
            levels.popleft()
        # The quiet before a new attack: never from before the last attack (that silence would
        # make the note's own ring look like another attack once the 90 ms re-arm has passed),
        # nor its own rising edge (the first 30 ms).
        floor = min((lv for t, lv in levels if now - t > 0.025 and t >= self.last_onset + 0.03), default=level)
        if level > self.gate * 2 and level > floor * 1.8 and now - self.last_onset > 0.09:
            self.last_onset = now
            self._onset_written = self._written - frames

    def latest(self, n: int) -> np.ndarray:
        w = self._write
        if n <= w:
            return self._ring[w - n:w].copy()
        return np.concatenate([self._ring[self.RING - (n - w):], self._ring[:w]])

    def analyse(self, a4: float = 440.0) -> dict:
        """{"level", "hz", "midi", "clarity", "chroma", "last_onset"} for the newest audio.
        Pitch and chroma come only from audio after the latest attack: just after a new note
        the window would still hold the previous one ringing, and a wrong note would read as right."""
        p = PROFILES[self.profile]
        hz, clarity = 0.0, 0.0
        since = self._written - self._onset_written if self._onset_written >= 0 else self.RING
        factor = max(1, int(self.sr // p["target_rate"]))
        rate = self.sr / factor
        n = min(self.RING, int(np.ceil(rate * 3 / p["min_hz"])) * factor)
        if self.level > self.gate and since >= n:
            hz, clarity = yin(decimate(self.latest(n), factor), rate, p["min_hz"], p["max_hz"])
        window = min(8192, max(since, 0))  # chords need ~128 ms after the strum to tell a semitone apart
        frame = chroma(self.latest(window), self.sr, a4) if self.level > self.gate and window >= int(0.128 * self.sr) else [0.0] * 12
        return {"level": self.level, "hz": hz, "midi": hz_to_midi(hz, a4) if hz > 0 else float("nan"),
                "clarity": clarity, "chroma": frame, "last_onset": self.last_onset}
