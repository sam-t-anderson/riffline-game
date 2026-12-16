"""Riffline: the game window and its screens."""

from __future__ import annotations

import math
import os
import subprocess
import sys
import time
from pathlib import Path

import pygame

from .. import __version__
from ..engine.decode import AUDIO_EXTENSIONS
from ..engine.theory import pc_name
from .audio import LiveInput, Player, list_devices
from .importer import ImportJob
from .instruments import (ALL_DRUM_LANES, DIFFICULTIES, DRUM_LANES, KEYBOARD_SIZES, PLAY_AS, PLAY_AS_LABEL,
                          ascii_music, keyboard_range, launchpad_pad, lane_for_note, note_with_octave)
from .judge import AudioObservation, Judge
from .lessons import Lesson, Step, learn_song, tutorials
from .midi import LAUNCHPAD_COLORS, MidiHub, NoteEvent
from .kit import draw_kit_highway
from .render import (ACCENT, BG, GOOD, MUTED, TEXT, Burst, Fonts, Projector, Scene, draw_highway, draw_hud,
                     draw_instrument, make_layout, mix)
from .settings import Settings
from .song import Song, builtin_songs, library_dir, library_songs
from .targets import build_targets
from .ui import UI

STEM_FOR = {"guitar": "guitar", "bass": "bass", "keys": "keys", "drums": "drums", "pads": "drums"}

# Computer keyboard as an instrument (for trying the game without hardware).
PIANO_KEYS = {pygame.K_a: 0, pygame.K_w: 1, pygame.K_s: 2, pygame.K_e: 3, pygame.K_d: 4, pygame.K_f: 5,
              pygame.K_t: 6, pygame.K_g: 7, pygame.K_y: 8, pygame.K_h: 9, pygame.K_u: 10, pygame.K_j: 11,
              pygame.K_k: 12, pygame.K_o: 13, pygame.K_l: 14, pygame.K_p: 15, pygame.K_SEMICOLON: 16}
DRUM_KEYS = {pygame.K_SPACE: 36, pygame.K_f: 38, pygame.K_j: 42, pygame.K_g: 48, pygame.K_h: 45, pygame.K_v: 43,
             pygame.K_k: 49, pygame.K_l: 51}


def mmss(t: float) -> str:
    t = max(0.0, t)
    return f"{int(t // 60)}:{int(t % 60):02d}"


def pick_audio_file() -> Path | None:
    """Native open dialog (Tk). Dragging a file onto the window always works too."""
    try:
        import tkinter as tk
        from tkinter import filedialog

        root = tk.Tk()
        root.withdraw()
        root.attributes("-topmost", True)
        patterns = " ".join(f"*{ext}" for ext in AUDIO_EXTENSIONS)
        path = filedialog.askopenfilename(title="Import a song",
                                          filetypes=[("Audio files", patterns), ("All files", "*.*")])
        root.destroy()
        return Path(path) if path else None
    except Exception:
        return None


def open_folder(path: Path) -> None:
    try:
        if sys.platform == "win32":
            os.startfile(path)  # type: ignore[attr-defined]
        elif sys.platform == "darwin":
            subprocess.Popen(["open", str(path)])
        else:
            subprocess.Popen(["xdg-open", str(path)])
    except OSError:
        pass


class Screen:
    def __init__(self, app: "App"):
        self.app = app

    def handle(self, event: pygame.event.Event) -> None: ...
    def update(self) -> None: ...
    def draw(self, surf: pygame.Surface) -> None: ...
    def leave(self) -> None: ...


class App:
    def __init__(self, fullscreen: bool = False):
        pygame.init()
        pygame.display.set_caption("Riffline")
        self.settings = Settings.load()
        flags = pygame.RESIZABLE | (pygame.FULLSCREEN if fullscreen or self.settings.fullscreen else 0)
        self.window = pygame.display.set_mode((1280, 760), flags)
        pygame.display.set_icon(self._icon())
        self.fonts = Fonts()
        self.ui = UI(self.fonts)
        self.midi = MidiHub()
        self.midi.selected = self.settings.midi_port
        self.player = Player(self.settings.audio_output)
        self.live = LiveInput()
        self.live.gate = self.settings.input_gate
        if self.settings.audio_input is not None:
            self.live.start(self.settings.audio_input, self.settings.audio_channel)
        self.screens: list[Screen] = [MenuScreen(self)]
        self.running = True
        self.toast: tuple[str, float] | None = None
        self.import_job: ImportJob | None = None
        self.clock = pygame.time.Clock()

    @staticmethod
    def _icon() -> pygame.Surface:
        icon = pygame.Surface((32, 32), pygame.SRCALPHA)
        pygame.draw.polygon(icon, (26, 31, 52), [(10, 2), (22, 2), (31, 30), (1, 30)])
        for x, c in ((9, (255, 93, 93)), (16, (255, 178, 56)), (23, (63, 193, 255))):
            pygame.draw.rect(icon, c, (x - 3, 12 + (x % 3) * 4, 7, 5), border_radius=2)
        pygame.draw.line(icon, (255, 255, 255), (2, 27), (30, 27), 2)
        return icon

    @property
    def screen(self) -> Screen:
        return self.screens[-1]

    def push(self, screen: Screen) -> None:
        self.screens.append(screen)

    def pop(self) -> None:
        self.screens.pop().leave()
        if not self.screens:
            self.running = False

    def replace(self, screen: Screen) -> None:
        self.screens.pop().leave()
        self.screens.append(screen)

    def notify(self, text: str, seconds: float = 3.0) -> None:
        self.toast = (text, time.perf_counter() + seconds)

    def loading(self, text: str) -> None:
        """Draw one frame with a message (before slow work on the main thread)."""
        self.window.fill(BG)
        w, h = self.window.get_size()
        self.fonts.draw(self.window, text, (w / 2, h / 2), 22, TEXT, True, align="center", valign="middle")
        pygame.display.flip()

    def start_import(self, path: Path) -> None:
        if self.import_job and not (self.import_job.done or self.import_job.error):
            self.notify("Already importing a song; one at a time.")
            return
        self.import_job = ImportJob(path)
        self.push(ImportScreen(self))

    def run(self) -> int:
        while self.running:
            events = pygame.event.get()
            self.ui.begin(events)
            for e in events:
                if e.type == pygame.QUIT:
                    self.running = False
                elif e.type == pygame.DROPFILE:
                    self.start_import(Path(e.file))
                elif e.type == pygame.KEYDOWN and e.key == pygame.K_F11:
                    pygame.display.toggle_fullscreen()
                else:
                    self.screen.handle(e)
            self.midi.refresh()
            self.player.tick()
            if self.screens:
                self.screen.update()
            if not self.running or not self.screens:
                break
            self.window.fill(BG)
            self.screen.draw(self.window)
            if self.toast and time.perf_counter() < self.toast[1]:
                w, h = self.window.get_size()
                r = self.fonts.render(self.toast[0], 16, TEXT, True).get_rect(center=(w / 2, h - 40))
                pygame.draw.rect(self.window, (40, 46, 72), r.inflate(28, 16), border_radius=10)
                self.fonts.draw(self.window, self.toast[0], r.center, 16, TEXT, True, align="center", valign="middle")
            pygame.display.flip()
            self.clock.tick(120)
        self.shutdown()
        return 0

    def shutdown(self) -> None:
        self.settings.save()
        for s in self.screens:
            s.leave()
        if self.import_job and not (self.import_job.done or self.import_job.error):
            self.import_job.cancel()
        self.player.close()
        self.live.stop()
        self.midi.close()
        pygame.quit()


# ---- Menu --------------------------------------------------------------------------------------

class MenuScreen(Screen):
    def draw(self, surf):
        ui, fonts = self.app.ui, self.app.fonts
        w, h = surf.get_size()
        # A slow highway in the background.
        t = time.perf_counter()
        pr = Projector(pygame.Rect(0, 0, w, h - 40), True, 3.0)
        pygame.draw.polygon(surf, (20, 24, 40), pr.quad(0, 1, 0, 1))
        for i in range(14):
            z = ((i * 0.37 - t * 0.25) % 3.0) / 3.0
            lane = (i * 5) % 6
            color = mix((20, 24, 40), [(255, 93, 93), (255, 178, 56), (123, 211, 79), (63, 193, 255),
                                       (180, 124, 255), (255, 111, 181)][lane], min(1, (1 - z) * 2) * 0.5)
            r = pygame.Rect(0, 0, 70 * pr.scale(z), 18 * pr.scale(z))
            r.center = (int(pr.x((lane + 0.5) / 6, z)), int(pr.y(z)))
            pygame.draw.rect(surf, color, r, border_radius=6)
        fonts.draw(surf, "RIFFLINE", (w / 2, h * 0.16), 84, TEXT, True, align="center")
        fonts.draw(surf, "A rhythm game for your real instruments", (w / 2, h * 0.16 + 96), 20, MUTED, align="center")
        bw, bh = 320, 52
        y = h * 0.42
        for label, action in (("Play", lambda: self.app.push(LibraryScreen(self.app))),
                              ("Tutorials", lambda: self.app.push(TutorialsScreen(self.app))),
                              ("Import a song", self.import_song),
                              ("Settings", lambda: self.app.push(SettingsScreen(self.app))),
                              ("Quit", self.app.pop)):
            if ui.button(surf, pygame.Rect(w / 2 - bw / 2, y, bw, bh), label, primary=label == "Play", size=19):
                action()
            y += bh + 12
        midi = self.app.midi.input_names()
        status = f"MIDI: {', '.join(MidiHub._clean(n) for n in midi)}" if midi else "MIDI: nothing connected"
        status += "     Audio input: " + ("on" if self.app.live.active else "off (Settings)")
        fonts.draw(surf, status, (16, h - 28), 14, MUTED)
        fonts.draw(surf, f"v{__version__}", (w - 16, h - 28), 14, MUTED, align="right")

    def import_song(self):
        path = pick_audio_file()
        if path:
            self.app.start_import(path)

    def handle(self, e):
        if e.type == pygame.KEYDOWN and e.key == pygame.K_RETURN:
            self.app.push(LibraryScreen(self.app))


# ---- Song library ------------------------------------------------------------------------------

class LibraryScreen(Screen):
    def __init__(self, app, select: str | None = None):
        super().__init__(app)
        self.reload(select)

    def reload(self, select: str | None = None) -> None:
        self.songs: list[Song] = builtin_songs() + library_songs()
        ids = [s.id for s in self.songs]
        self.selected = ids.index(select) if select in ids else 0

    def handle(self, e):
        if e.type == pygame.KEYDOWN:
            if e.key == pygame.K_ESCAPE:
                self.app.pop()
            elif e.key == pygame.K_DOWN:
                self.selected = min(len(self.songs) - 1, self.selected + 1)
            elif e.key == pygame.K_UP:
                self.selected = max(0, self.selected - 1)
            elif e.key == pygame.K_RETURN and self.songs:
                self.play()

    def play(self, learn: bool = False) -> None:
        song = self.songs[self.selected]
        s = self.app.settings
        if s.play_as not in song.playable():
            return
        lesson = None
        if learn:
            probe = build_targets(song, s.play_as, s.difficulty).targets
            lesson = learn_song(song, s.play_as, lambda a, b: any(a <= t.t < b for t in probe))
        self.app.loading(f"Loading {song.title}…")
        self.app.push(PlayScreen(self.app, song, s.play_as, lesson))

    def draw(self, surf):
        ui, fonts, s = self.app.ui, self.app.fonts, self.app.settings
        w, h = surf.get_size()
        fonts.draw(surf, "Songs", (24, 18), 30, TEXT, True)
        if ui.button(surf, pygame.Rect(w - 130, 18, 110, 38), "Back"):
            self.app.pop()
            return
        left = pygame.Rect(20, 70, min(460, w * 0.38), h - 90)
        inner = ui.panel(surf, left, f"{len(self.songs)} song{'s' if len(self.songs) != 1 else ''}")
        rows = []
        for song in self.songs:
            key = song.chart.get("key", {}).get("name", "")
            bpm = round(song.chart["tempo"]["bpm"])
            who = f"{song.artist} · " if song.artist else ""
            rows.append((ascii_music(song.title), f"{who}{key} · {bpm} BPM · {mmss(song.duration)}"))
        list_rect = pygame.Rect(inner.x, inner.y, inner.w, inner.h - 96)
        self.selected = ui.list_view(surf, list_rect, rows, self.selected, "songs")
        if ui.button(surf, pygame.Rect(inner.x, inner.bottom - 86, inner.w, 42), "Import a song…", primary=True):
            path = pick_audio_file()
            if path:
                self.app.start_import(path)
        fonts.draw(surf, "or drag an audio file onto this window", (inner.centerx, inner.bottom - 34), 13, MUTED,
                   align="center")
        if not self.songs:
            return
        song = self.songs[self.selected]
        right = pygame.Rect(left.right + 20, 70, w - left.right - 40, h - 90)
        r = ui.panel(surf, right)
        y = r.y
        fonts.draw(surf, ascii_music(song.title), (r.x, y), 28, TEXT, True)
        y += 40
        chart = song.chart
        ref = chart.get("reference", {})
        facts = [f"Key {chart['key']['name']}", f"{round(chart['tempo']['bpm'])} BPM", mmss(song.duration)]
        if abs(ref.get("offsetCents", 0)) >= 10:
            facts.append(f"tuned to A = {ref['a4Hz']} Hz")
        fonts.draw(surf, "   ·   ".join(facts), (r.x, y), 15, MUTED)
        y += 26
        tunings = [f"{PLAY_AS_LABEL[i]}: {ascii_music(chart['tracks'][i]['tuning']['name'])}"
                   for i in ("guitar", "bass") if i in chart["tracks"] and chart["tracks"][i].get("tuning")]
        if tunings:
            fonts.draw(surf, "Tuning   " + "    ".join(tunings), (r.x, y), 15, (200, 210, 255))
            y += 26
        analysis = chart.get("analysis", {})
        if analysis:
            fonts.draw(surf, f"Analysis: separation {analysis.get('separation', '?')}, "
                             f"{len(chart.get('sections', []))} sections", (r.x, y), 13, MUTED)
            y += 30

        playable = song.playable()
        if s.play_as not in playable and playable:
            s.play_as = playable[0]
        fonts.draw(surf, "Instrument", (r.x, y), 14, MUTED)
        if s.play_as == "keys":
            lo, hi = keyboard_range(s.keyboard_size, s.keyboard_low)
            fonts.draw(surf, f"your keyboard: {s.keyboard_size} keys, {note_with_octave(lo)}-{note_with_octave(hi)}"
                             f" (change in Settings)", (r.x + min(r.w, 560), y), 13, MUTED, align="right")
        s.play_as = ui.segmented(surf, pygame.Rect(r.x, y + 20, min(r.w, 560), 40),
                                 [(p, PLAY_AS_LABEL[p], p in playable) for p in PLAY_AS], s.play_as)
        y += 74
        fonts.draw(surf, "Difficulty", (r.x, y), 14, MUTED)
        s.difficulty = ui.segmented(surf, pygame.Rect(r.x, y + 20, min(r.w, 560), 40),
                                    [(i + 1, d, True) for i, d in enumerate(DIFFICULTIES)], s.difficulty)
        y += 74
        fonts.draw(surf, "Show notes as", (r.x, y), 14, MUTED)
        s.mode = ui.segmented(surf, pygame.Rect(r.x, y + 20, min(r.w, 560), 40),
                              [("names", "Names  (G string, G chord)", True),
                               ("diagram", "Diagram  (neck, keyboard, kit)", True)], s.mode)
        y += 78
        col = min(r.w, 560) / 2 - 10
        s.speed = ui.slider(surf, pygame.Rect(r.x, y, col, 40), "Speed", s.speed, 0.25, 1.5, 0.05,
                            lambda v: f"{round(v * 100)}%")
        has_stems = bool(chart["audio"].get("stems")) and STEM_FOR[s.play_as] in chart["audio"]["stems"]
        if has_stems:
            s.part_volume = ui.slider(surf, pygame.Rect(r.x + col + 20, y, col, 40), "Your part in the backing",
                                      s.part_volume, 0.0, 1.0, 0.05, lambda v: f"{round(v * 100)}%")
        else:
            ui.text_block(surf, pygame.Rect(r.x + col + 20, y, col, 40),
                          "This song has no separated stems, so your part can't be turned down.", 13, MUTED)
        y += 54
        s.wait_mode = ui.toggle(surf, pygame.Rect(r.x, y, 300, 30), "Wait mode (song waits for you)", s.wait_mode)
        s.perspective = ui.toggle(surf, pygame.Rect(r.x + col + 20, y, 300, 30), "3D highway", s.perspective)
        y += 50
        bw = (min(r.w, 560) - 20) / 3
        if ui.button(surf, pygame.Rect(r.x, y, bw, 48), "Play", primary=True, size=18):
            self.play()
        if ui.button(surf, pygame.Rect(r.x + bw + 10, y, bw, 48), "Learn this song"):
            self.play(learn=True)
        track = song.track(s.play_as) or {}
        if ui.button(surf, pygame.Rect(r.x + 2 * (bw + 10), y, bw, 48), "Tune up",
                     enabled=bool(track.get("tuning"))):
            self.app.push(TunerScreen(self.app, track["tuning"], ref.get("a4Hz", 440.0)))
        if song.origin == "library":
            if ui.button(surf, pygame.Rect(r.x, r.bottom - 34, 220, 34), "Open library folder", size=14):
                open_folder(library_dir())


# ---- Import ---------------------------------------------------------------------------------------

class ImportScreen(Screen):
    def update(self):
        job = self.app.import_job
        if job:
            job.poll()
            if job.done:
                self.app.notify(f"Imported {job.source.name}")
                self.app.replace(LibraryScreen(self.app, job.folder.name))

    def draw(self, surf):
        ui, fonts = self.app.ui, self.app.fonts
        job = self.app.import_job
        w, h = surf.get_size()
        r = ui.panel(surf, pygame.Rect(w / 2 - 320, h / 2 - 140, 640, 280), "Importing")
        fonts.draw(surf, job.source.name, (r.x, r.y), 20, TEXT, True)
        if job.error:
            ui.text_block(surf, pygame.Rect(r.x, r.y + 40, r.w, 120), f"Could not import: {job.error}", 15,
                          (255, 140, 140))
            if ui.button(surf, pygame.Rect(r.right - 140, r.bottom - 44, 140, 44), "Back"):
                self.app.pop()
            return
        fonts.draw(surf, job.stage, (r.x, r.y + 44), 16, MUTED)
        bar = pygame.Rect(r.x, r.y + 80, r.w, 12)
        pygame.draw.rect(surf, (50, 56, 84), bar, border_radius=6)
        pygame.draw.rect(surf, ACCENT, (bar.x, bar.y, bar.w * job.progress, bar.h), border_radius=6)
        ui.text_block(surf, pygame.Rect(r.x, r.y + 110, r.w, 60),
                      "Finding the key, tempo, chords, notes, drums and tuning. A few minutes per song "
                      "with source separation; under a minute without.", 13, MUTED)
        if ui.button(surf, pygame.Rect(r.right - 140, r.bottom - 44, 140, 44), "Cancel"):
            job.cancel()
            self.app.import_job = None
            self.app.pop()


# ---- Playing ---------------------------------------------------------------------------------------

class PlayScreen(Screen):
    LEAD_IN = 2.0

    def __init__(self, app, song: Song, play_as: str, lesson: Lesson | None = None):
        super().__init__(app)
        s = app.settings
        self.song, self.play_as, self.lesson = song, play_as, lesson
        self.mode, self.perspective = s.mode, s.perspective
        self.difficulty = 4 if lesson and song.origin == "lesson" else s.difficulty
        self.autoplay = False
        self.paused = False
        self.waiting = False
        self.wait_t = 0.0
        self.loop: tuple[float, float] | None = None
        self.trainer = False
        self.bursts: list[Burst] = []
        self.pressed: dict[int, float] = {}
        self.pressed_lanes: dict[str, float] = {}
        self.banner: tuple[str, float] | None = None
        self.heard: dict | None = None
        self.lit_pads: dict[int, int] = {}
        self.keyboard_octave = 4
        self.step_index = 0
        self.step_passed = False
        self.rebuild()

        player = app.player
        if song.folder is not None:
            files = song.audio_files()
            part = STEM_FOR[play_as] if STEM_FOR[play_as] in files else None
            player.load(files, song.duration, part)
        else:
            tempo = song.chart["tempo"]
            player.load_click(tempo["beats"], set(tempo["downbeats"]), song.duration)
        player.part_volume = s.part_volume
        app.live.profile = "bass" if play_as == "bass" else "guitar"
        if lesson:
            self.start_step(0)
        else:
            self.judge.wait_mode = s.wait_mode
            player.set_speed(s.speed)
            self.restart_from(0.0)

    # ---- setup ----------------------------------------------------------------------------
    def rebuild(self) -> None:
        s = self.app.settings
        keyboard = keyboard_range(s.keyboard_size, s.keyboard_low)
        result = build_targets(self.song, self.play_as, self.difficulty, keyboard)
        self.targets = result.targets
        wait = self.judge.wait_mode if hasattr(self, "judge") else s.wait_mode
        self.judge = Judge(self.targets)
        self.judge.wait_mode = wait
        self.judge.octave_lenient = s.octave_lenient
        self.judge.miss_delay = 0.25 if self.play_as in ("guitar", "bass") else 0.0  # pitch needs audio after the attack
        self.judge.reference_cents = self.song.chart.get("reference", {}).get("offsetCents", 0.0)
        self.judge.on_event = self.on_event
        self.key_range = keyboard  # the player's whole keyboard, so every lane ends on a real key
        self.tuning = result.tuning
        self.flats = result.flats
        self.layout = make_layout(self.play_as, self.mode, self.targets, self.tuning, self.key_range, self.flats,
                                  s.drum_style)

    def restart_from(self, t: float) -> None:
        self.waiting = False
        self.judge.reset(t - self.LEAD_IN)
        if t <= 0:
            self.judge.reset_stats()
        self.app.player.seek(t - self.LEAD_IN)
        self.app.player.play()

    def on_event(self, target, judgement: str, when: float) -> None:
        us = []
        for p in target.parts:
            li = self.layout.lane_of(p)
            if li >= 0:
                lane = self.layout.lanes[li]
                us.append(lane.x + lane.w / 2)
            elif li == -1:
                us.append(0.5)
        if us:
            part = target.parts[0]
            self.bursts.append(Burst(sum(us) / len(us), self.layout.color_of(part), judgement, part.lane or ""))
            self.bursts = self.bursts[-24:]

    # ---- lessons ----------------------------------------------------------------------------
    @property
    def step(self) -> Step | None:
        return self.lesson.steps[self.step_index] if self.lesson else None

    def start_step(self, index: int) -> None:
        self.step_index = max(0, min(index, len(self.lesson.steps) - 1))
        self.step_passed = False
        step = self.step
        if step.kind != "play":
            self.app.player.pause()
            self.loop = None
            return
        self.loop = (step.start, step.end) if step.start is not None else None
        self.trainer = step.trainer
        self.judge.wait_mode = step.wait
        self.app.player.set_speed(step.speed)
        self.restart_from(step.start or 0.0)

    def finish_pass(self, start: float, end: float) -> None:
        acc = self.judge.accuracy_in(start, end)
        player = self.app.player
        step = self.step
        need = step.pass_accuracy if step else 0.9
        if acc >= need and (self.trainer or (step and step.trainer)) and player.speed < 0.999:
            new = min(1.0, round(player.speed + 0.05, 2))
            self.say(f"{round(acc * 100)}%: clean pass! Speed up to {round(new * 100)}%")
            player.set_speed(new)
            self.restart_from(start)
        elif step and acc >= need:
            self.step_passed = True
            player.pause()
            self.say(f"Step complete ({round(acc * 100)}%)", 4)
        else:
            if step:
                self.say(f"{round(acc * 100)}%: again! You need {round(need * 100)}% to pass")
            self.restart_from(start)

    def say(self, text: str, seconds: float = 2.5) -> None:
        self.banner = (text, time.perf_counter() + seconds)

    # ---- input --------------------------------------------------------------------------------
    def handle(self, e):
        s = self.app.settings
        if e.type == pygame.KEYDOWN:
            if s.keyboard_instrument and self.keyboard_note(e.key, True):
                return
            if e.key in (pygame.K_ESCAPE, pygame.K_PAUSE):
                self.toggle_pause()
            elif e.key == pygame.K_F2:
                self.set_mode("diagram" if self.mode == "names" else "names")
            elif e.key == pygame.K_F3:
                self.perspective = not self.perspective
            elif e.key == pygame.K_F4:
                self.judge.wait_mode = not self.judge.wait_mode
                self.say(f"Wait mode {'on' if self.judge.wait_mode else 'off'}")
            elif e.key == pygame.K_F5:
                self.autoplay = not self.autoplay
                self.say(f"Autoplay {'on' if self.autoplay else 'off'}")
            elif e.key in (pygame.K_UP, pygame.K_DOWN):
                speed = self.app.player.speed + (0.05 if e.key == pygame.K_UP else -0.05)
                self.app.player.set_speed(max(0.25, min(1.5, speed)))
            elif e.key in (pygame.K_LEFT, pygame.K_RIGHT):
                t = self.app.player.now() + (5 if e.key == pygame.K_RIGHT else -5)
                t = max(-self.LEAD_IN, min(self.song.duration, t))
                self.judge.reset(t)
                self.app.player.seek(t)
        elif e.type == pygame.KEYUP and s.keyboard_instrument:
            self.keyboard_note(e.key, False)

    def keyboard_note(self, key: int, down: bool) -> bool:
        if self.play_as == "keys":
            if key in (pygame.K_z, pygame.K_x):
                if down:
                    self.keyboard_octave = max(1, min(7, self.keyboard_octave + (1 if key == pygame.K_x else -1)))
                return True
            if key not in PIANO_KEYS:
                return False
            midi = 12 * (self.keyboard_octave + 1) + PIANO_KEYS[key]
        elif self.play_as in ("drums", "pads"):
            if key not in DRUM_KEYS:
                return False
            midi = DRUM_KEYS[key]
        else:
            return False
        self.app.midi.inject(NoteEvent(midi, 0.8, down, 1, time.perf_counter(), "Computer keyboard"))
        return True

    def toggle_pause(self) -> None:
        self.paused = not self.paused
        if self.paused:
            self.app.player.pause()
        elif not self.waiting and not self.step_passed and (not self.step or self.step.kind == "play"):
            self.app.player.play()

    def set_mode(self, mode: str) -> None:
        self.mode = mode
        self.layout = make_layout(self.play_as, mode, self.targets, self.tuning, self.key_range, self.flats,
                                  self.app.settings.drum_style)

    # ---- per frame -------------------------------------------------------------------------------
    def update(self):
        app, s, player, judge = self.app, self.app.settings, self.app.player, self.judge
        now = player.now()
        perf = time.perf_counter()
        speed = player.speed
        latency = s.latency_ms / 1000.0

        def song_time(t_perf: float) -> float:
            return now - (perf - t_perf) * speed - latency * speed

        for e in app.midi.poll():
            if not e.on or self.paused:
                continue
            if self.play_as in ("drums", "pads"):
                lane = lane_for_note(s.drum_map, e.midi)
                if lane:
                    self.pressed_lanes[lane] = perf
                    judge.drum(lane, song_time(e.time))
            else:
                self.pressed[e.midi] = perf
                judge.note(e.midi, song_time(e.time))

        if app.live.active and self.play_as in ("guitar", "bass") and not self.paused:
            heard = app.live.analyse(440.0)  # the judge applies the recording's reference offset
            self.heard = heard
            onset = heard["last_onset"]
            # Judged on a clock running as far behind as the input is late (see judge.update below).
            judge.audio(AudioObservation(now - latency * speed, song_time(onset) if math.isfinite(onset) else float("-inf"),
                                         heard["midi"], heard["clarity"], heard["chroma"]))

        if self.autoplay and not self.paused:
            judge.autoplay(now)

        if judge.wait_mode and not self.paused and not self.step_passed:
            nxt = judge.next_pending()
            if self.waiting:
                if not nxt or nxt[0].t > self.wait_t + 0.01:
                    self.waiting = False
                    player.play()
            elif nxt and player.playing and nxt[0].t <= now:
                self.waiting = True
                self.wait_t = nxt[0].t
                player.pause()
        # What's played reaches the game `latency` late: don't give up on a note before it can arrive.
        judge.update(now - latency * speed)

        if not self.paused and not self.waiting and not self.step_passed:
            if self.loop and now >= self.loop[1] + 0.25:
                self.finish_pass(*self.loop)
            elif player.take_ended():
                if self.step and self.step.kind == "play":
                    self.finish_pass(0.0, self.song.duration)
                elif not self.lesson:
                    app.replace(ResultsScreen(app, self.song, self.play_as, judge))
                    return

        if s.launchpad_lights and self.play_as == "pads" and app.midi.has_launchpad:
            self.update_pad_lights(now)

    def update_pad_lights(self, now: float) -> None:
        want: dict[int, int] = {}
        colors = {"kick": "orange", "snare": "red", "hihat": "yellow", "tom1": "cyan", "tom2": "blue",
                  "tom3": "green", "crash": "orange", "ride": "purple"}
        for t in self.targets[self.judge.cursor:self.judge.cursor + 16]:
            if t.state == "pending" and t.t - now < 0.5:
                lane = t.parts[0].lane
                note = next((n for n in self.app.settings.drum_map.get(lane, []) if launchpad_pad(n)), None)
                if note is not None:
                    want[note] = LAUNCHPAD_COLORS[colors.get(lane, "white")]
        for note in set(self.lit_pads) - set(want):
            self.app.midi.light_pad(note, 0)
        for note, color in want.items():
            if self.lit_pads.get(note) != color:
                self.app.midi.light_pad(note, color)
        self.lit_pads = want

    def leave(self):
        self.app.player.pause()
        for note in self.lit_pads:
            self.app.midi.light_pad(note, 0)
        self.app.settings.mode = self.mode
        self.app.settings.perspective = self.perspective

    # ---- drawing -----------------------------------------------------------------------------------
    def draw(self, surf):
        app, fonts, ui = self.app, self.app.fonts, self.app.ui
        w, h = surf.get_size()
        player = app.player
        now = player.now()
        big_view = self.mode == "diagram" and self.play_as in ("drums", "pads")
        inst_h = int(h * (0.34 if big_view else 0.24))
        hw_rect = pygame.Rect(0, 78, w, h - 78 - inst_h - 34)
        inst_rect = pygame.Rect(0, hw_rect.bottom + 6, w, inst_h)
        lookahead = 2.4 / max(0.3, app.settings.scroll)
        tempo = self.song.chart["tempo"]
        scene = Scene(now, self.targets, self.layout, tempo["beats"], set(tempo["downbeats"]),
                      self.song.chart.get("sections", []), self.bursts, self.waiting, self.loop, self.play_as,
                      self.mode, self.pressed, self.pressed_lanes, app.settings.drum_map, self.flats)
        if self.layout.kind == "kit":
            # The whole screen is the kit: tracks run into each drum and cymbal.
            draw_kit_highway(surf, fonts, pygame.Rect(0, 74, w, h - 74 - 26), scene, lookahead,
                             names=self.mode == "names")
        else:
            pr = Projector(hw_rect, self.perspective and self.layout.allow_perspective, lookahead,
                           self.layout.margin)
            draw_highway(surf, fonts, pr, scene)
            draw_instrument(surf, fonts, pr, inst_rect, scene)
        title = f"{ascii_music(self.song.title)}  ·  {PLAY_AS_LABEL[self.play_as]}"
        if self.lesson:
            title = f"{ascii_music(self.lesson.title)}  ·  {PLAY_AS_LABEL[self.play_as]}"
        draw_hud(surf, fonts, stats=self.judge.stats, multiplier=self.judge.multiplier, accuracy=self.judge.accuracy,
                 now=now, duration=self.song.duration, sections=self.song.chart.get("sections", []), loop=self.loop,
                 speed=player.speed, title=title)
        hints = "Esc pause   F2 names/diagram   F3 3D   F4 wait mode   F5 autoplay   Up/Down speed   Left/Right seek"
        fonts.draw(surf, hints, (w / 2, h - 10), 13, (110, 118, 150), align="center", valign="bottom")
        self.draw_status(surf)
        if self.lesson:
            self.draw_lesson(surf)
        if player.preparing:
            self.center_message(surf, "Preparing the new speed…")
        if self.banner and time.perf_counter() < self.banner[1]:
            r = fonts.render(self.banner[0], 20, TEXT, True).get_rect(center=(w / 2, 104))
            pygame.draw.rect(surf, (40, 46, 72), r.inflate(30, 16), border_radius=10)
            fonts.draw(surf, self.banner[0], r.center, 20, TEXT, True, align="center", valign="middle")
        if self.paused:
            self.draw_pause(surf)

    def draw_status(self, surf):
        fonts = self.app.fonts
        h = surf.get_height()
        flags = []
        if self.judge.wait_mode:
            flags.append("WAIT MODE")
        if self.autoplay:
            flags.append("AUTOPLAY")
        if self.trainer:
            flags.append("SPEED TRAINER")
        if flags:
            fonts.draw(surf, "   ".join(flags), (16, 82), 13, GOOD, True)
        if self.play_as in ("guitar", "bass"):
            live = self.app.live
            if not live.active:
                fonts.draw(surf, "No audio input: choose your interface in Settings", (16, h - 30), 13, MUTED)
            else:
                level = min(1.0, live.level * 12)
                pygame.draw.rect(surf, (40, 46, 72), (16, h - 34, 120, 8), border_radius=4)
                pygame.draw.rect(surf, GOOD, (16, h - 34, 120 * level, 8), border_radius=4)
                if self.heard and self.heard["clarity"] > 0.8 and math.isfinite(self.heard["midi"]):
                    m = self.heard["midi"]
                    cents = round((m - round(m)) * 100)
                    fonts.draw(surf, f"hearing {pc_name(round(m))}{round(m) // 12 - 1} {cents:+d}c", (144, h - 40), 13,
                               TEXT)

    def center_message(self, surf, text: str) -> None:
        w, h = surf.get_size()
        r = self.app.fonts.render(text, 22, TEXT, True).get_rect(center=(w / 2, h * 0.4))
        pygame.draw.rect(surf, (30, 34, 56), r.inflate(40, 30), border_radius=12)
        self.app.fonts.draw(surf, text, r.center, 22, TEXT, True, align="center", valign="middle")

    def draw_lesson(self, surf):
        ui, fonts = self.app.ui, self.app.fonts
        w, h = surf.get_size()
        step = self.step
        if step.kind in ("info", "tune"):
            panel = pygame.Rect(w / 2 - 360, h * 0.16, 720, 420 if step.kind == "tune" else 260)
            pygame.draw.rect(surf, BG, panel.inflate(12, 12), border_radius=14)
        else:
            panel = pygame.Rect(w - 380, 100, 360, 210)
        r = ui.panel(surf, panel, f"{self.lesson.title}   ·   step {self.step_index + 1} of {len(self.lesson.steps)}")
        fonts.draw(surf, step.title, (r.x, r.y), 19, TEXT, True)
        used = ui.text_block(surf, pygame.Rect(r.x, r.y + 30, r.w, 100), step.text, 14, (200, 210, 255))
        if step.kind == "tune":
            draw_tuner(surf, fonts, pygame.Rect(r.x, r.y + 40 + used, r.w, 230), self.app.live,
                       (self.song.track(self.play_as) or {}).get("tuning") or self.tuning,
                       self.song.chart.get("reference", {}).get("a4Hz", 440.0))
        bw = 110
        y = r.bottom - 36
        if step.kind == "play" and not self.step_passed:
            speed = round(self.app.player.speed * 100)
            fonts.draw(surf, f"speed {speed}%   need {round(step.pass_accuracy * 100)}% to pass", (r.x, y - 24), 13,
                       MUTED)
        if step.kind != "play" or self.step_passed:
            last = self.step_index == len(self.lesson.steps) - 1
            if ui.button(surf, pygame.Rect(r.right - 150, y, 150, 36), "Finish" if last else "Next step",
                         primary=True):
                if last:
                    self.app.pop()
                    self.app.notify(f"Lesson complete: {self.lesson.title}")
                else:
                    self.start_step(self.step_index + 1)
        elif ui.button(surf, pygame.Rect(r.right - bw, y, bw, 36), "Skip", size=14):
            self.start_step(self.step_index + 1)
        if self.step_index > 0 and ui.button(surf, pygame.Rect(r.right - 260, y, 90, 36), "Back", size=14):
            self.start_step(self.step_index - 1)

    def draw_pause(self, surf):
        ui, fonts, s = self.app.ui, self.app.fonts, self.app.settings
        w, h = surf.get_size()
        shade = pygame.Surface((w, h), pygame.SRCALPHA)
        shade.fill((8, 10, 18, 200))
        surf.blit(shade, (0, 0))
        panel = pygame.Rect(w / 2 - 430, 60, 860, h - 120)
        r = ui.panel(surf, panel, "Paused")
        col = (r.w - 30) / 2
        y = r.y
        for label, action in (("Resume", self.toggle_pause),
                              ("Restart", lambda: (self.toggle_pause(), self.restart_from(0.0))),
                              ("Quit to songs", self.app.pop)):
            if ui.button(surf, pygame.Rect(r.x, y, col, 44), label, primary=label == "Resume"):
                action()
                return
            y += 54
        y += 6
        mode = ui.segmented(surf, pygame.Rect(r.x, y, col, 38),
                            [("names", "Names", True), ("diagram", "Diagram", True)], self.mode)
        if mode != self.mode:
            self.set_mode(mode)
        y += 52
        self.perspective = ui.toggle(surf, pygame.Rect(r.x, y, col, 30), "3D highway", self.perspective)
        y += 38
        self.judge.wait_mode = ui.toggle(surf, pygame.Rect(r.x, y, col, 30), "Wait mode", self.judge.wait_mode)
        y += 38
        self.autoplay = ui.toggle(surf, pygame.Rect(r.x, y, col, 30), "Autoplay (watch the chart)", self.autoplay)
        y += 38
        lenient = ui.toggle(surf, pygame.Rect(r.x, y, col, 30), "Any octave counts", self.judge.octave_lenient)
        self.judge.octave_lenient = s.octave_lenient = lenient
        y += 46
        speed = ui.slider(surf, pygame.Rect(r.x, y, col, 40), "Speed", self.app.player.speed, 0.25, 1.5, 0.05,
                          lambda v: f"{round(v * 100)}%", key="pause-speed")
        if not ui.down and abs(speed - self.app.player.speed) > 1e-6:
            self.app.player.set_speed(speed)
        y += 54
        if self.song.chart["audio"].get("stems"):
            s.part_volume = ui.slider(surf, pygame.Rect(r.x, y, col, 40), "Your part in the backing", s.part_volume,
                                      0.0, 1.0, 0.05, lambda v: f"{round(v * 100)}%")
            self.app.player.part_volume = s.part_volume
            y += 54
        if not self.lesson:
            difficulty = ui.segmented(surf, pygame.Rect(r.x, y, col, 38),
                                      [(i + 1, d, True) for i, d in enumerate(DIFFICULTIES)], self.difficulty, 13)
            if difficulty != self.difficulty:
                self.difficulty = difficulty
                self.rebuild()
                self.judge.reset(self.app.player.now())

        # Practice: loop a section, speed trainer.
        x2 = r.x + col + 30
        fonts.draw(surf, "Practice: click a section to loop it", (x2, r.y), 15, MUTED, True)
        sections = self.song.chart.get("sections", [])
        rows = [(sec["name"], f"{mmss(sec['start'])} - {mmss(sec['end'])}") for sec in sections]
        current = next((i for i, sec in enumerate(sections) if self.loop == (sec["start"], sec["end"])), -1)
        picked = ui.list_view(surf, pygame.Rect(x2, r.y + 28, col, r.h - 150), rows, current, "sections", 50)
        if picked != current and picked >= 0:
            sec = sections[picked]
            self.loop = (sec["start"], sec["end"])
            self.say(f"Looping {sec['name']}")
        yb = r.bottom - 112
        self.trainer = ui.toggle(surf, pygame.Rect(x2, yb, col, 30), "Speed trainer (+5% per clean pass)", self.trainer)
        if ui.button(surf, pygame.Rect(x2, yb + 40, col / 2 - 5, 40), "Stop looping", enabled=self.loop is not None):
            self.loop = None
        if ui.button(surf, pygame.Rect(x2 + col / 2 + 5, yb + 40, col / 2 - 5, 40), "Play loop",
                     enabled=self.loop is not None, primary=self.loop is not None):
            self.paused = False
            self.restart_from(self.loop[0])


def draw_tuner(surf, fonts: Fonts, rect: pygame.Rect, live: LiveInput, tuning: dict | None, a4: float) -> None:
    """Needle tuner against the strings of `tuning` (or chromatic if None)."""
    if not live.active:
        fonts.draw(surf, "Choose your audio input in Settings to use the tuner.", (rect.x, rect.y + 20), 15, MUTED)
        return
    heard = live.analyse(a4)
    strings = tuning["strings"] if tuning else []
    sw = rect.w / max(1, len(strings))
    m = heard["midi"]
    clear = heard["clarity"] > 0.8 and math.isfinite(m)
    target = min(strings, key=lambda s: abs(s - m)) if clear and strings else (round(m) if clear else None)
    for i, s in enumerate(strings):
        r = pygame.Rect(rect.x + i * sw + 4, rect.y, sw - 8, 44)
        active = target == s
        pygame.draw.rect(surf, mix((38, 44, 70), ACCENT, 0.6 if active else 0), r, border_radius=8)
        fonts.draw(surf, f"{pc_name(s)}{s // 12 - 1}", r.center, 18, TEXT, True, align="center", valign="middle")
    cy = rect.y + 140
    pygame.draw.line(surf, (70, 76, 104), (rect.x + 20, cy), (rect.right - 20, cy), 2)
    pygame.draw.line(surf, GOOD, (rect.centerx, cy - 30), (rect.centerx, cy + 30), 3)
    if clear and target is not None:
        cents = max(-50.0, min(50.0, (m - target) * 100))
        x = rect.centerx + cents / 50 * (rect.w / 2 - 30)
        color = GOOD if abs(cents) < 5 else (255, 211, 107) if abs(cents) < 15 else (255, 122, 122)
        pygame.draw.circle(surf, color, (x, cy), 14)
        word = "in tune" if abs(cents) < 5 else ("tune up (flat)" if cents < 0 else "tune down (sharp)")
        fonts.draw(surf, f"{pc_name(round(m))}{round(m) // 12 - 1}   {cents:+.0f} cents   {word}",
                   (rect.centerx, cy + 40), 18, color, True, align="center")
    else:
        fonts.draw(surf, "Play a single open string…", (rect.centerx, cy + 40), 16, MUTED, align="center")


# ---- Results ------------------------------------------------------------------------------------------

class ResultsScreen(Screen):
    def __init__(self, app, song: Song, play_as: str, judge: Judge):
        super().__init__(app)
        self.song, self.play_as, self.stats, self.accuracy = song, play_as, judge.stats, judge.accuracy

    def handle(self, e):
        if e.type == pygame.KEYDOWN and e.key in (pygame.K_ESCAPE, pygame.K_RETURN):
            self.app.pop()

    def draw(self, surf):
        ui, fonts = self.app.ui, self.app.fonts
        w, h = surf.get_size()
        r = ui.panel(surf, pygame.Rect(w / 2 - 300, h / 2 - 230, 600, 460), "Results")
        fonts.draw(surf, ascii_music(self.song.title), (r.centerx, r.y), 24, TEXT, True, align="center")
        fonts.draw(surf, f"{round(self.accuracy * 100)}%", (r.centerx, r.y + 40), 72, GOOD, True, align="center")
        s = self.stats
        lines = [f"Score {s.score:,}", f"Best streak {s.best_streak}",
                 f"Perfect {s.perfect}   Great {s.great}   Good {s.good}   Missed {s.miss}"]
        for i, line in enumerate(lines):
            fonts.draw(surf, line, (r.centerx, r.y + 140 + i * 30), 18, TEXT, align="center")
        if ui.button(surf, pygame.Rect(r.x, r.bottom - 50, r.w / 2 - 8, 50), "Play again", primary=True):
            self.app.loading("Loading…")
            self.app.replace(PlayScreen(self.app, self.song, self.play_as))
        elif ui.button(surf, pygame.Rect(r.centerx + 8, r.bottom - 50, r.w / 2 - 8, 50), "Songs"):
            self.app.pop()


# ---- Tutorials -----------------------------------------------------------------------------------------

class TutorialsScreen(Screen):
    def __init__(self, app):
        super().__init__(app)
        self.lessons = tutorials()
        self.instrument = app.settings.play_as
        self.selected = 0

    def handle(self, e):
        if e.type == pygame.KEYDOWN and e.key == pygame.K_ESCAPE:
            self.app.pop()

    def draw(self, surf):
        ui, fonts = self.app.ui, self.app.fonts
        w, h = surf.get_size()
        fonts.draw(surf, "Tutorials", (24, 18), 30, TEXT, True)
        if ui.button(surf, pygame.Rect(w - 130, 18, 110, 38), "Back"):
            self.app.pop()
            return
        picked = ui.segmented(surf, pygame.Rect(24, 72, min(640, w - 48), 42),
                              [(p, PLAY_AS_LABEL[p], True) for p in PLAY_AS], self.instrument)
        if picked != self.instrument:
            self.instrument, self.selected = picked, 0
        lessons = self.lessons[self.instrument]
        left = pygame.Rect(20, 130, min(480, w * 0.4), h - 150)
        inner = ui.panel(surf, left)
        self.selected = ui.list_view(surf, inner, [(f"{i + 1}. {l.title}", f"{len(l.steps)} steps")
                                                   for i, l in enumerate(lessons)], self.selected, "lessons")
        lesson = lessons[self.selected]
        right = pygame.Rect(left.right + 20, 130, w - left.right - 40, h - 150)
        r = ui.panel(surf, right)
        fonts.draw(surf, lesson.title, (r.x, r.y), 26, TEXT, True)
        used = ui.text_block(surf, pygame.Rect(r.x, r.y + 44, r.w, 80), lesson.description, 16, (200, 210, 255))
        y = r.y + 60 + used
        for i, step in enumerate(lesson.steps):
            fonts.draw(surf, f"{i + 1}. {step.title}", (r.x, y), 15, TEXT, True)
            used = ui.text_block(surf, pygame.Rect(r.x + 18, y + 22, r.w - 18, 60), step.text, 13, MUTED)
            y += 30 + used
        hint = {"guitar": "Plug your guitar into your audio interface and pick it in Settings.",
                "bass": "Plug your bass into your audio interface and pick it in Settings.",
                "keys": "Connect your keyboard by USB (MIDI). No keyboard? Turn on the computer keyboard in Settings.",
                "drums": "Connect your e-kit by USB (MIDI). Re-map pads in Settings if a drum doesn't register.",
                "pads": "Connect your Launchpad by USB and switch it to its Drum layout."}[self.instrument]
        ui.text_block(surf, pygame.Rect(r.x, r.bottom - 100, r.w, 40), hint, 13, MUTED)
        if ui.button(surf, pygame.Rect(r.x, r.bottom - 50, 220, 50), "Start lesson", primary=True):
            self.app.loading(f"Loading {lesson.title}…")
            self.app.push(PlayScreen(self.app, lesson.song, lesson.play_as, lesson))


# ---- Tuner -------------------------------------------------------------------------------------------

class TunerScreen(Screen):
    def __init__(self, app, tuning: dict, a4: float):
        super().__init__(app)
        self.tuning, self.a4 = tuning, a4

    def handle(self, e):
        if e.type == pygame.KEYDOWN and e.key == pygame.K_ESCAPE:
            self.app.pop()

    def draw(self, surf):
        ui, fonts = self.app.ui, self.app.fonts
        w, h = surf.get_size()
        r = ui.panel(surf, pygame.Rect(w / 2 - 380, 80, 760, 420), f"Tune to {ascii_music(self.tuning['name'])}")
        if abs(self.a4 - 440) > 0.5:
            fonts.draw(surf, f"Matches the recording: A = {self.a4} Hz", (r.x, r.y), 14, MUTED)
        draw_tuner(surf, fonts, pygame.Rect(r.x, r.y + 30, r.w, 300), self.app.live, self.tuning, self.a4)
        if ui.button(surf, pygame.Rect(r.right - 120, r.bottom - 40, 120, 40), "Done"):
            self.app.pop()


# ---- Settings ------------------------------------------------------------------------------------------

class SettingsScreen(Screen):
    def __init__(self, app):
        super().__init__(app)
        self.inputs = [(None, "None")] + list_devices("input")
        self.outputs = [(None, "System default")] + list_devices("output")
        self.learning: str | None = None
        self.last_note: NoteEvent | None = None

    def handle(self, e):
        if e.type == pygame.KEYDOWN and e.key == pygame.K_ESCAPE:
            self.app.pop()

    def update(self):
        for e in self.app.midi.poll():
            if e.on:
                self.last_note = e

    def leave(self):
        self.app.midi.learn_next(None)
        self.app.settings.save()

    def draw_keyboard_settings(self, surf, r: pygame.Rect) -> None:
        """Keyboard size and the note its lowest key sends (octave buttons change it)."""
        ui, fonts, s = self.app.ui, self.app.fonts, self.app.settings
        fonts.draw(surf, "Keyboard size (keys)", (r.x, r.y), 14, MUTED, True)
        size = ui.segmented(surf, pygame.Rect(r.x, r.y + 22, r.w, 34),
                            [(n, str(n), True) for n in KEYBOARD_SIZES], s.keyboard_size, 14)
        if size != s.keyboard_size:
            s.keyboard_size, s.keyboard_low = size, KEYBOARD_SIZES[size]
        low, high = keyboard_range(s.keyboard_size, s.keyboard_low)
        y = r.y + 66
        fonts.draw(surf, f"{note_with_octave(low)} to {note_with_octave(high)}", (r.x, y + 16), 16, TEXT, True,
                   valign="middle")
        bx = r.x + 150
        if ui.button(surf, pygame.Rect(bx, y, 64, 32), "- oct", size=13) and low - 12 >= 0:
            s.keyboard_low -= 12
        if ui.button(surf, pygame.Rect(bx + 70, y, 64, 32), "+ oct", size=13) and high + 12 <= 127:
            s.keyboard_low += 12
        waiting = self.learning == "keyboard-low"
        if ui.button(surf, pygame.Rect(bx + 140, y, r.right - bx - 140, 32),
                     "Press your lowest key…" if waiting else "Detect lowest key", size=13, selected=waiting):
            self.learning = "keyboard-low"

            def got(event: NoteEvent) -> None:
                s.keyboard_low = event.midi
                self.learning = None
                lo, hi = keyboard_range(s.keyboard_size, s.keyboard_low)
                self.app.notify(f"Keyboard: {note_with_octave(lo)} to {note_with_octave(hi)}")

            self.app.midi.learn_next(got)

    def learn(self, lane: str) -> None:
        self.learning = lane

        def got(event: NoteEvent) -> None:
            drum_map = self.app.settings.drum_map
            for notes in drum_map.values():
                if event.midi in notes:
                    notes.remove(event.midi)
            drum_map[lane].insert(0, event.midi)
            self.learning = None
            self.app.notify(f"{ALL_DRUM_LANES[lane].label} = note {event.midi} ({event.source})")

        self.app.midi.learn_next(got)

    def draw(self, surf):
        app, ui, fonts, s = self.app, self.app.ui, self.app.fonts, self.app.settings
        w, h = surf.get_size()
        fonts.draw(surf, "Settings", (24, 18), 30, TEXT, True)
        if ui.button(surf, pygame.Rect(w - 130, 18, 110, 38), "Back"):
            self.app.pop()
            return
        col = (w - 60) / 2
        left = ui.panel(surf, pygame.Rect(20, 70, col, h - 90), "Guitar / bass input (audio interface)")
        rows = [(name, "") for _, name in self.inputs]
        current = next((i for i, (idx, _) in enumerate(self.inputs) if idx == s.audio_input), 0)
        picked = ui.list_view(surf, pygame.Rect(left.x, left.y, left.w, 130), rows, current, "inputs", 34)
        if picked != current:
            s.audio_input = self.inputs[picked][0]
            if s.audio_input is None:
                app.live.stop()
            else:
                app.live.start(s.audio_input, s.audio_channel)
                if app.live.error:
                    app.notify(app.live.error, 5)
        y = left.y + 142
        channel = ui.segmented(surf, pygame.Rect(left.x, y, 260, 34), [(0, "Input 1", True), (1, "Input 2", True)],
                               s.audio_channel, 14)
        if channel != s.audio_channel:
            s.audio_channel = channel
            if s.audio_input is not None:
                app.live.start(s.audio_input, channel)
        level = min(1.0, app.live.level * 12) if app.live.active else 0
        pygame.draw.rect(surf, (40, 46, 72), (left.x + 280, y + 12, left.w - 280, 10), border_radius=5)
        pygame.draw.rect(surf, GOOD, (left.x + 280, y + 12, (left.w - 280) * level, 10), border_radius=5)
        y += 48
        s.input_gate = ui.slider(surf, pygame.Rect(left.x, y, left.w, 40), "Noise gate (raise if it hears hum)",
                                 s.input_gate, 0.001, 0.05, 0.001, lambda v: f"{v:.3f}")
        app.live.gate = s.input_gate
        y += 54
        s.latency_ms = ui.slider(surf, pygame.Rect(left.x, y, left.w, 40),
                                 "Latency offset (raise if hits read as late)", s.latency_ms, -150, 150, 5,
                                 lambda v: f"{v:+.0f} ms")
        y += 58
        fonts.draw(surf, "Sound output", (left.x, y), 14, MUTED, True)
        out_rows = [(name, "") for _, name in self.outputs]
        current = next((i for i, (idx, _) in enumerate(self.outputs) if idx == s.audio_output), 0)
        picked = ui.list_view(surf, pygame.Rect(left.x, y + 22, left.w, 104), out_rows, current, "outputs", 34)
        if picked != current:
            s.audio_output = self.outputs[picked][0]
            app.player.close()
            app.player = Player(s.audio_output)
            if app.player.error:
                app.notify(app.player.error, 5)
        y += 140
        self.draw_keyboard_settings(surf, pygame.Rect(left.x, y, left.w, left.bottom - y))

        right = ui.panel(surf, pygame.Rect(40 + col, 70, col, h - 90), "MIDI: keyboards, drum kits, pads")
        names = app.midi.input_names()
        fonts.draw(surf, "Connected: " + (", ".join(MidiHub._clean(n) for n in names) if names else
                                          "nothing (plug in a USB MIDI device)"), (right.x, right.y), 14, TEXT)
        y = right.y + 26
        if self.last_note:
            fonts.draw(surf, f"Last note: {self.last_note.midi} from {self.last_note.source}", (right.x, y), 13, MUTED)
        y += 28
        s.keyboard_instrument = ui.toggle(surf, pygame.Rect(right.x, y, right.w, 30),
                                          "Computer keyboard plays keys/drums (A-W-S… / Space F J…)",
                                          s.keyboard_instrument)
        y += 36
        s.launchpad_lights = ui.toggle(surf, pygame.Rect(right.x, y, right.w, 30),
                                       "Light the next pad on a Launchpad (experimental)", s.launchpad_lights)
        y += 36
        s.octave_lenient = ui.toggle(surf, pygame.Rect(right.x, y, right.w, 30), "Right note in any octave counts",
                                     s.octave_lenient)
        y += 36
        fonts.draw(surf, "Drum highway", (right.x, y + 17), 14, MUTED, True, valign="middle")
        s.drum_style = ui.segmented(surf, pygame.Rect(right.x + 120, y, right.w - 120, 34),
                                    [("kit", "Your kit", True), ("lanes", "Lanes", True),
                                     ("lanes-bar", "Lanes, kick bar", True)], s.drum_style, 13)
        y += 48
        fonts.draw(surf, "Drum and pad mapping: press Learn, then hit the drum or pad", (right.x, y), 14, MUTED, True)
        y += 26
        for lane in DRUM_LANES:
            pygame.draw.circle(surf, lane.color, (right.x + 8, y + 16), 7)
            fonts.draw(surf, lane.label, (right.x + 24, y + 16), 15, TEXT, True, valign="middle")
            notes = s.drum_map.get(lane.id, [])
            fonts.draw(surf, ", ".join(map(str, notes[:5])), (right.x + 120, y + 16), 14, MUTED, valign="middle")
            label = "Hit it now…" if self.learning == lane.id else "Learn"
            if ui.button(surf, pygame.Rect(right.right - 130, y + 2, 130, 30), label, size=13,
                         selected=self.learning == lane.id):
                self.learn(lane.id)
            y += 36
        if ui.button(surf, pygame.Rect(right.x, y + 8, 200, 34), "Reset mapping", size=14):
            from .instruments import DEFAULT_DRUM_MAP

            s.drum_map = {k: list(v) for k, v in DEFAULT_DRUM_MAP.items()}


def run(fullscreen: bool = False) -> int:
    return App(fullscreen=fullscreen).run()


def main() -> None:
    import multiprocessing

    multiprocessing.freeze_support()
    sys.exit(run())
