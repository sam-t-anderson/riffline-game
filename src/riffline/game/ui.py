"""A small immediate-mode UI: call a widget every frame; it draws itself and
returns what the player did with it."""

from __future__ import annotations

from typing import Any, Callable, Sequence

import pygame

from .render import ACCENT, MUTED, TEXT, Fonts, mix

PANEL = (20, 24, 40)
BORDER = (50, 56, 84)
BUTTON = (38, 44, 70)
HOVER = (52, 60, 96)
DISABLED = (30, 33, 48)


class UI:
    def __init__(self, fonts: Fonts):
        self.fonts = fonts
        self.mouse = (0, 0)
        self.clicked = False
        self.down = False
        self.wheel = 0
        self._drag: str | None = None
        self._scroll: dict[str, float] = {}

    def begin(self, events: Sequence[pygame.event.Event]) -> None:
        self.clicked = False
        self.wheel = 0
        self.mouse = pygame.mouse.get_pos()
        for e in events:
            if e.type == pygame.MOUSEBUTTONDOWN and e.button == 1:
                self.clicked = True
                self.down = True
            elif e.type == pygame.MOUSEBUTTONUP and e.button == 1:
                self.down = False
                self._drag = None
            elif e.type == pygame.MOUSEWHEEL:
                self.wheel += e.y

    def hover(self, rect: pygame.Rect) -> bool:
        return rect.collidepoint(self.mouse)

    def panel(self, surf: pygame.Surface, rect: pygame.Rect, title: str | None = None) -> pygame.Rect:
        pygame.draw.rect(surf, PANEL, rect, border_radius=10)
        pygame.draw.rect(surf, BORDER, rect, 1, border_radius=10)
        if title:
            self.fonts.draw(surf, title, (rect.x + 16, rect.y + 12), 15, MUTED, True)
            return pygame.Rect(rect.x + 16, rect.y + 40, rect.w - 32, rect.h - 52)
        return rect.inflate(-32, -32)

    def button(self, surf: pygame.Surface, rect: pygame.Rect, text: str, *, primary: bool = False,
               selected: bool = False, enabled: bool = True, size: int = 16) -> bool:
        hot = enabled and self.hover(rect)
        if not enabled:
            color = DISABLED
        elif primary:
            color = mix(ACCENT, (255, 255, 255), 0.15 if hot else 0.0)
        elif selected:
            color = mix(ACCENT, BUTTON, 0.35)
        else:
            color = HOVER if hot else BUTTON
        pygame.draw.rect(surf, color, rect, border_radius=8)
        if selected and not primary:
            pygame.draw.rect(surf, ACCENT, rect, 2, border_radius=8)
        self.fonts.draw(surf, text, rect.center, size, TEXT if enabled else (100, 106, 130), primary or selected,
                        align="center", valign="middle")
        return hot and self.clicked

    def toggle(self, surf: pygame.Surface, rect: pygame.Rect, text: str, value: bool, enabled: bool = True) -> bool:
        box = pygame.Rect(rect.x, rect.centery - 11, 40, 22)
        hot = enabled and self.hover(rect)
        pygame.draw.rect(surf, ACCENT if value else (60, 66, 92), box, border_radius=11)
        knob = (box.right - 11 if value else box.x + 11, box.centery)
        pygame.draw.circle(surf, (255, 255, 255) if enabled else (140, 140, 150), knob, 8)
        self.fonts.draw(surf, text, (box.right + 12, rect.centery), 15, TEXT if enabled else MUTED, valign="middle")
        if hot and self.clicked:
            return not value
        return value

    def slider(self, surf: pygame.Surface, rect: pygame.Rect, label: str, value: float, lo: float, hi: float,
               step: float = 0.0, fmt: Callable[[float], str] = lambda v: f"{v:g}", key: str | None = None) -> float:
        key = key or label
        self.fonts.draw(surf, label, (rect.x, rect.y), 14, MUTED)
        self.fonts.draw(surf, fmt(value), (rect.right, rect.y), 14, TEXT, True, align="right")
        track = pygame.Rect(rect.x, rect.y + 26, rect.w, 6)
        pygame.draw.rect(surf, (50, 56, 84), track, border_radius=3)
        frac = (value - lo) / (hi - lo) if hi > lo else 0
        pygame.draw.rect(surf, ACCENT, (track.x, track.y, track.w * frac, track.h), border_radius=3)
        pygame.draw.circle(surf, (255, 255, 255), (track.x + track.w * frac, track.centery), 9)
        grab = track.inflate(0, 22)
        if self.clicked and self.hover(grab):
            self._drag = key
        if self._drag == key and self.down:
            frac = max(0.0, min(1.0, (self.mouse[0] - track.x) / track.w))
            value = lo + frac * (hi - lo)
            if step:
                value = round(round((value - lo) / step) * step + lo, 6)
        return value

    def segmented(self, surf: pygame.Surface, rect: pygame.Rect, options: Sequence[tuple[Any, str, bool]],
                  current: Any, size: int = 15) -> Any:
        w = rect.w / max(1, len(options))
        for i, (value, label, enabled) in enumerate(options):
            r = pygame.Rect(rect.x + i * w + 2, rect.y, w - 4, rect.h)
            if self.button(surf, r, label, selected=value == current, enabled=enabled, size=size):
                current = value
        return current

    def list_view(self, surf: pygame.Surface, rect: pygame.Rect, rows: Sequence[tuple[str, str]], selected: int,
                  key: str, row_h: int = 54) -> int:
        """rows: (title, subtitle). Returns the selected index (mouse wheel scrolls)."""
        scroll = self._scroll.get(key, 0.0)
        if self.hover(rect) and self.wheel:
            scroll -= self.wheel * row_h
        scroll = max(0.0, min(scroll, max(0, len(rows) * row_h - rect.h)))
        self._scroll[key] = scroll
        clip = surf.get_clip()
        surf.set_clip(rect)
        for i, (title, subtitle) in enumerate(rows):
            r = pygame.Rect(rect.x, rect.y + i * row_h - scroll, rect.w, row_h - 4)
            if r.bottom < rect.top or r.top > rect.bottom:
                continue
            hot = self.hover(r) and self.hover(rect)
            color = mix(ACCENT, PANEL, 0.55) if i == selected else (HOVER if hot else (28, 32, 52))
            pygame.draw.rect(surf, color, r, border_radius=8)
            self.fonts.draw(surf, title, (r.x + 12, r.y + 8), 16, TEXT, True)
            if subtitle:
                self.fonts.draw(surf, subtitle, (r.x + 12, r.y + 30), 13, MUTED)
            if hot and self.clicked:
                selected = i
        surf.set_clip(clip)
        return selected

    def text_block(self, surf: pygame.Surface, rect: pygame.Rect, text: str, size: int = 15, color=TEXT) -> int:
        """Word-wrapped text; returns the height used."""
        font = self.fonts.font(size)
        y = rect.y
        for paragraph in text.split("\n"):
            line = ""
            for word in paragraph.split(" "):
                trial = f"{line} {word}".strip()
                if font.size(trial)[0] > rect.w and line:
                    self.fonts.draw(surf, line, (rect.x, y), size, color)
                    y += font.get_linesize()
                    line = word
                else:
                    line = trial
            self.fonts.draw(surf, line, (rect.x, y), size, color)
            y += font.get_linesize()
        return y - rect.y
