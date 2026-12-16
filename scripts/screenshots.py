"""Render every screen without a window or sound and save PNGs.

    python scripts/screenshots.py OUT_DIR

Useful for checking visuals in CI and for store-page / README screenshots.
"""

from __future__ import annotations

import os
import sys
import tempfile
from pathlib import Path

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("RIFFLINE_NO_AUDIO", "1")
os.environ.setdefault("RIFFLINE_HOME", tempfile.mkdtemp(prefix="riffline-shots-"))

import pygame  # noqa: E402

from riffline.game.app import (App, LibraryScreen, MenuScreen, PlayScreen, SettingsScreen,  # noqa: E402
                               TutorialsScreen)
from riffline.game.lessons import learn_song, tutorials  # noqa: E402
from riffline.game.render import BG  # noqa: E402
from riffline.game.song import builtin_songs  # noqa: E402
from riffline.game.targets import build_targets  # noqa: E402


def shot(app: App, screen, path: Path) -> None:
    app.ui.begin([])
    screen.update()
    app.window.fill(BG)
    screen.draw(app.window)
    pygame.image.save(app.window, str(path))
    print("wrote", path.name)


def play_at(app: App, song, play_as: str, mode: str, t: float, difficulty: int = 3, lesson=None,
            perspective: bool = True) -> PlayScreen:
    app.settings.mode, app.settings.difficulty, app.settings.perspective = mode, difficulty, perspective
    screen = PlayScreen(app, song, play_as, lesson)
    app.push(screen)
    while app.player.preparing:  # a lesson step may be rendering a new speed
        pygame.time.wait(20)
    screen.autoplay = True
    app.player.pause()
    app.player.seek(t - 0.02)
    screen.update()  # earlier notes count as played
    screen.autoplay = False
    app.player.seek(t)
    return screen


def main(out: Path) -> None:
    out.mkdir(parents=True, exist_ok=True)
    app = App()
    demo = next(s for s in builtin_songs() if s.id == "demo")
    shot(app, MenuScreen(app), out / "01-menu.png")
    shot(app, LibraryScreen(app), out / "02-library.png")
    shot(app, TutorialsScreen(app), out / "03-tutorials.png")
    shot(app, SettingsScreen(app), out / "04-settings.png")
    n = 5
    for play_as in ("guitar", "bass", "keys", "drums", "pads"):
        for mode in ("names", "diagram"):
            screen = play_at(app, demo, play_as, mode, 12.3)
            shot(app, screen, out / f"{n:02d}-play-{play_as}-{mode}.png")
            app.pop()
            n += 1
    for size in (25, 88):  # keyboards of different lengths
        app.settings.keyboard_size, app.settings.keyboard_low = size, None
        from riffline.game.instruments import KEYBOARD_SIZES

        app.settings.keyboard_low = KEYBOARD_SIZES[size]
        screen = play_at(app, demo, "keys", "diagram", 12.3)
        shot(app, screen, out / f"{n:02d}-play-keys-{size}-keys.png")
        app.pop()
        n += 1
    app.settings.keyboard_size, app.settings.keyboard_low = 61, 36
    for style in ("lanes", "lanes-bar"):
        app.settings.drum_style = style
        screen = play_at(app, demo, "drums", "diagram", 12.3)
        shot(app, screen, out / f"{n:02d}-play-drums-{style}.png")
        app.pop()
        n += 1
    app.settings.drum_style = "kit"
    lesson = tutorials()["guitar"][4]  # Em and G
    screen = play_at(app, lesson.song, "guitar", "diagram", 5.2, lesson=lesson)
    shot(app, screen, out / f"{n:02d}-lesson-guitar-chords.png")
    app.pop()
    n += 1
    probe = build_targets(demo, "bass", 3).targets
    walk = learn_song(demo, "bass", lambda a, b: any(a <= t.t < b for t in probe))
    screen = play_at(app, demo, "bass", "diagram", 4.0, lesson=walk)
    shot(app, screen, out / f"{n:02d}-learn-song-intro.png")
    screen.start_step(2)
    while app.player.preparing:
        pygame.time.wait(20)
    app.player.pause()
    app.player.seek(5.0)
    shot(app, screen, out / f"{n + 1:02d}-learn-song-section.png")
    screen.paused = True
    shot(app, screen, out / f"{n + 2:02d}-pause-practice.png")
    app.pop()
    app.shutdown()


if __name__ == "__main__":
    main(Path(sys.argv[1] if len(sys.argv) > 1 else "screenshots"))
