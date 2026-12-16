"""Drawing: the note highway, the instrument under it, and the score HUD.

Targets travel from the top of the screen to the hit line, which sits right on
top of a drawing of the instrument. In Names mode the lanes are strings / keys /
drums and everything is labelled in words ("A", "G string, fret 2", "Em chord").
In Diagram mode guitar and bass switch to fret lanes that land on a drawing of
the neck, keys light up on a keyboard, and drums or pads light up on a kit or
an 8x8 grid.
"""

from __future__ import annotations

import time
from dataclasses import dataclass, field
from typing import Callable

import pygame

from ..engine.theory import pc_name
from .instruments import (ALL_DRUM_LANES, DRUM_LANES, KICK, KIT_WIDTHS, keyboard_geometry, launchpad_pad,
                          string_color)
from .targets import Part, Target

BG = (12, 14, 24)
ROAD = (26, 31, 52)
TEXT = (233, 236, 255)
MUTED = (150, 160, 200)
ACCENT = (91, 140, 255)
GOOD = (124, 242, 192)
JUDGEMENT_STYLE = {"perfect": ("Perfect", (124, 242, 192)), "great": ("Great", (143, 211, 255)),
                   "good": ("Good", (255, 211, 107)), "miss": ("Miss", (255, 122, 122))}


def mix(a, b, t: float) -> tuple[int, int, int]:
    """Blend colour a toward b (t = 0 → a, 1 → b). Cheaper than alpha surfaces."""
    t = max(0.0, min(1.0, t))
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


class Fonts:
    def __init__(self):
        self._fonts: dict[tuple[int, bool], pygame.font.Font] = {}
        self._cache: dict[tuple, pygame.Surface] = {}

    def font(self, size: int, bold: bool = False) -> pygame.font.Font:
        key = (size, bold)
        if key not in self._fonts:
            font = pygame.font.SysFont("segoeui,helveticaneue,helvetica,arial,dejavusans,freesans", size, bold=bold)
            self._fonts[key] = font
        return self._fonts[key]

    def render(self, text: str, size: int, color, bold: bool = False) -> pygame.Surface:
        key = (text, size, tuple(color), bold)
        surf = self._cache.get(key)
        if surf is None:
            if len(self._cache) > 3000:
                self._cache.clear()
            surf = self.font(size, bold).render(text, True, color)
            self._cache[key] = surf
        return surf

    def draw(self, target: pygame.Surface, text: str, pos, size: int = 16, color=TEXT, bold: bool = False,
             align: str = "left", valign: str = "top") -> pygame.Rect:
        surf = self.render(text, size, color, bold)
        rect = surf.get_rect()
        setattr(rect, {"left": "left", "center": "centerx", "right": "right"}[align], int(pos[0]))
        setattr(rect, {"top": "top", "middle": "centery", "bottom": "bottom"}[valign], int(pos[1]))
        target.blit(surf, rect)
        return rect


# ---- Layouts ----------------------------------------------------------------------------------

@dataclass
class Lane:
    x: float
    w: float
    label: str
    color: tuple[int, int, int]
    dark: bool = False
    key: str = ""  # drum lane id


@dataclass
class Layout:
    kind: str  # "strings" | "frets" | "keys" | "drums" (straight lanes) | "kit" (laid out like the kit)
    lanes: list[Lane]
    lane_of: Callable[[Part], int]  # -1 = full-width bar (kick), -2 = not shown
    color_of: Callable[[Part], tuple[int, int, int]]
    text_of: Callable[[Target, Part], str]
    allow_perspective: bool = True
    fret_range: tuple[int, int] | None = None
    key_range: tuple[int, int] | None = None
    tuning: dict | None = None
    kick_bar: bool = False
    margin: int = 160  # screen space beside the highway for chord names and section labels


def make_layout(play_as: str, mode: str, targets: list[Target], tuning: dict | None,
                key_range: tuple[int, int], flats: bool, drum_style: str = "kit") -> Layout:
    """key_range: the player's whole keyboard. drum_style: "kit" (tracks run to
    each piece of a kit drawn as seen from above), "lanes" (straight lanes in kit
    order, the kick in the middle) or "lanes-bar" (the kick as a bar across all
    lanes; always used for pads)."""
    if play_as == "drums" and drum_style == "kit":
        index = {lane.id: i for i, lane in enumerate(DRUM_LANES)}
        lanes = [Lane(i / len(DRUM_LANES), 1 / len(DRUM_LANES), l.label, l.color, key=l.id)
                 for i, l in enumerate(DRUM_LANES)]
        return Layout("kit", lanes, lambda p: index.get(p.lane, -2),
                      lambda p: ALL_DRUM_LANES.get(p.lane, KICK).color, lambda t, p: "", allow_perspective=False)
    if play_as in ("drums", "pads"):
        kick_bar = drum_style == "lanes-bar" or play_as == "pads"
        pieces = [lane for lane in DRUM_LANES if not (kick_bar and lane.id == "kick")]
        # Drums: lanes sized like the pieces they lead to. Pads: equal lanes.
        weights = [KIT_WIDTHS[l.id] if play_as == "drums" else 1.0 for l in pieces]
        total, x, lanes = sum(weights), 0.0, []
        for lane, weight in zip(pieces, weights):
            lanes.append(Lane(x, weight / total, lane.label, lane.color, key=lane.id))
            x += weight / total
        index = {lane.key: i for i, lane in enumerate(lanes)}
        return Layout("drums", lanes,
                      lambda p: -1 if kick_bar and p.lane == "kick" else index.get(p.lane, -2),
                      lambda p: ALL_DRUM_LANES.get(p.lane, KICK).color,
                      lambda t, p: "", allow_perspective=play_as == "drums", kick_bar=kick_bar)
    if play_as == "keys":
        keys = keyboard_geometry(*key_range)
        index = {k.midi: i for i, k in enumerate(keys)}
        return Layout("keys", [Lane(k.x, k.w, "" if k.black else pc_name(k.midi, flats), (255, 255, 255), k.black)
                               for k in keys],
                      lambda p: index.get(p.midi, -2),
                      lambda p: (46, 211, 183) if p.midi < 60 else (255, 159, 67),
                      lambda t, p: pc_name(p.midi, flats) if mode == "names" else "",
                      allow_perspective=False, key_range=(keys[0].midi, keys[-1].midi), margin=150)
    n = len(tuning["strings"])
    if mode == "names":
        return Layout("strings", [Lane(i / n, 1 / n, f"{pc_name(m, flats)} string", string_color(i))
                                  for i, m in enumerate(tuning["strings"])],
                      lambda p: p.string if p.string is not None else -2,
                      lambda p: string_color(p.string or 0),
                      lambda t, p: pc_name(p.midi, flats), tuning=tuning)
    frets = [p.fret or 0 for t in targets for p in t.parts]
    hi = max(12, min(24, (max(frets) if frets else 12) + 1))
    count = hi + 1
    return Layout("frets", [Lane(i / count, 1 / count, str(i), (200, 200, 210), i % 2 == 1) for i in range(count)],
                  lambda p: p.fret if p.fret is not None else -2,
                  lambda p: string_color(p.string or 0),
                  lambda t, p: str(n - p.string) if p.string is not None else "",
                  fret_range=(0, hi), tuning=tuning)


# ---- Projection ---------------------------------------------------------------------------------

class Projector:
    def __init__(self, rect: pygame.Rect, perspective: bool, lookahead: float, margin: int = 160):
        self.rect = rect
        self.lookahead = lookahead
        self.hit_y = rect.bottom - 6
        self.top_y = rect.top + 8
        self.cx = rect.centerx
        self.width = min(rect.w - margin, rect.w * 0.6) if perspective else rect.w - margin
        self.p = 2.4 if perspective else 0.0
        self._s1 = 1 / (1 + self.p)

    def depth(self, dt: float) -> float:
        return dt / self.lookahead

    def scale(self, z: float) -> float:
        return 1 / (1 + self.p * max(z, -0.2))

    def y(self, z: float) -> float:
        if self.p == 0:
            return self.hit_y - (self.hit_y - self.top_y) * z
        return self.hit_y - (self.hit_y - self.top_y) * ((1 - self.scale(z)) / (1 - self._s1))

    def x(self, u: float, z: float) -> float:
        return self.cx + (u - 0.5) * self.width * self.scale(z)

    def quad(self, u0: float, u1: float, z0: float, z1: float) -> list[tuple[float, float]]:
        return [(self.x(u0, z0), self.y(z0)), (self.x(u0, z1), self.y(z1)),
                (self.x(u1, z1), self.y(z1)), (self.x(u1, z0), self.y(z0))]


@dataclass
class Burst:
    u: float
    color: tuple[int, int, int]
    judgement: str
    key: str = ""  # drum piece, for the kit view
    born: float = field(default_factory=time.perf_counter)


@dataclass
class Scene:
    now: float
    targets: list[Target]
    layout: Layout
    beats: list[float]
    downbeats: set[float]
    sections: list[dict]
    bursts: list[Burst]
    waiting: bool
    loop: tuple[float, float] | None
    play_as: str
    mode: str
    pressed: dict[int, float]  # midi -> perf time
    pressed_lanes: dict[str, float]
    drum_map: dict[str, list[int]]
    flats: bool


def _visible(targets: list[Target], start: float, end: float) -> list[Target]:
    import bisect

    times = [t.t for t in targets]  # small lists per frame are fine; targets are sorted
    lo = bisect.bisect_left(times, start - 2.0)
    out = []
    for t in targets[lo:]:
        if t.t > end:
            break
        if t.t + t.d >= start:
            out.append(t)
    return out


def draw_highway(surf: pygame.Surface, fonts: Fonts, pr: Projector, s: Scene) -> None:
    layout, now = s.layout, s.now
    pygame.draw.polygon(surf, ROAD, pr.quad(0, 1, 0, 1))
    # Lane tints.
    for lane in layout.lanes:
        if layout.kind == "keys" and lane.dark:
            color = mix(ROAD, (0, 0, 0), 0.45)
        elif layout.kind == "frets" and lane.dark:
            color = mix(ROAD, (255, 255, 255), 0.03)
        elif layout.kind in ("strings", "drums"):
            color = mix(ROAD, lane.color, 0.08)
        else:
            continue
        pygame.draw.polygon(surf, color, pr.quad(lane.x, lane.x + lane.w, 0, 1))
    edge = mix(ROAD, (255, 255, 255), 0.1)
    edges = sorted({e for lane in layout.lanes if not (layout.kind == "keys" and lane.dark)
                    for e in (lane.x, lane.x + lane.w)})
    for u in edges:
        pygame.draw.line(surf, edge, (pr.x(u, 0), pr.y(0)), (pr.x(u, 1), pr.y(1)))

    if s.loop:
        z0, z1 = max(0.0, pr.depth(s.loop[0] - now)), min(1.0, pr.depth(s.loop[1] - now))
        if z1 > 0 and z0 < 1:
            pygame.draw.polygon(surf, mix(ROAD, ACCENT, 0.12), pr.quad(0, 1, z0, z1))

    for b in s.beats:
        z = pr.depth(b - now)
        if 0 <= z <= 1:
            strong = b in s.downbeats
            pygame.draw.line(surf, mix(ROAD, (255, 255, 255), 0.3 if strong else 0.1),
                             (pr.x(0, z), pr.y(z)), (pr.x(1, z), pr.y(z)), 2 if strong else 1)
    for sec in s.sections:
        z = pr.depth(sec["start"] - now)
        if 0 <= z <= 1:
            fonts.draw(surf, sec["name"], (pr.x(1, z) + 12, pr.y(z)), 13, (160, 190, 255), True, valign="middle")

    visible = _visible(s.targets, now - 0.3, now + pr.lookahead)
    # Sustain tails.
    for t in visible:
        if t.d < 0.3 or t.state == "missed":
            continue
        for part in t.parts:
            li = layout.lane_of(part)
            if li < 0:
                continue
            lane = layout.lanes[li]
            u = lane.x + lane.w / 2
            z0, z1 = max(0.0, pr.depth(t.t - now)), min(1.0, pr.depth(t.t + t.d - now))
            if z1 > z0:
                half = lane.w * 0.11
                pygame.draw.polygon(surf, mix(ROAD, layout.color_of(part), 0.55 if t.state == "hit" else 0.35),
                                    pr.quad(u - half, u + half, z0, z1))
    # Gems, far to near.
    for t in reversed(visible):
        if t.state == "hit":
            continue
        z = pr.depth(t.t - now)
        if t.state == "pending":
            z = max(z, 0.0)  # a note being waited for sits on the line
        elif z < -0.05:
            continue
        if z > 1:
            continue
        scale, y = pr.scale(z), pr.y(z)
        fade = 0.25 if t.state == "missed" else min(1.0, (1 - z) * 6)
        min_x = None
        # Parts that share a lane (strings on the same fret in Diagram view) share
        # one gem, striped in each string's colour.
        by_lane: dict[int, list[Part]] = {}
        for part in t.parts:
            by_lane.setdefault(layout.lane_of(part), []).append(part)
        for li, parts in by_lane.items():
            if li == -1:  # kick bar
                x0, x1 = pr.x(0.02, z), pr.x(0.98, z)
                color = mix(ROAD, layout.color_of(parts[0]), fade)
                pygame.draw.rect(surf, color, (x0, y - 4 * scale, x1 - x0, max(3, 8 * scale)), border_radius=4)
                continue
            if li < 0:
                continue
            lane = layout.lanes[li]
            cx = pr.x(lane.x + lane.w / 2, z)
            gw = max(8.0, lane.w * pr.width * scale * (0.9 if layout.kind == "keys" else 0.8))
            gh = max(9.0, 26 * scale)
            rect = pygame.Rect(0, 0, gw, gh)
            rect.center = (int(cx), int(y))
            radius = int(6 * scale) + 2
            parts = sorted(parts, key=lambda p: p.string if p.string is not None else p.midi)
            if len(parts) == 1:
                pygame.draw.rect(surf, mix(ROAD, layout.color_of(parts[0]), fade), rect, border_radius=radius)
            else:
                stripe = rect.w / len(parts)
                for k, part in enumerate(parts):
                    piece = pygame.Rect(rect.x + round(k * stripe), rect.y, round((k + 1) * stripe) - round(k * stripe),
                                        rect.h)
                    pygame.draw.rect(surf, mix(ROAD, layout.color_of(part), fade), piece,
                                     border_top_left_radius=radius if k == 0 else 0,
                                     border_bottom_left_radius=radius if k == 0 else 0,
                                     border_top_right_radius=radius if k == len(parts) - 1 else 0,
                                     border_bottom_right_radius=radius if k == len(parts) - 1 else 0)
            pygame.draw.rect(surf, mix(ROAD, (255, 255, 255), 0.75 * fade), rect, 2, border_radius=radius)
            text = layout.text_of(t, parts[0]) if len(parts) == 1 else ""
            if text and gh > 12:
                fonts.draw(surf, text, rect.center, max(10, int(15 * scale + 4)), (16, 19, 31), True,
                           align="center", valign="middle")
            min_x = rect.left if min_x is None else min(min_x, rect.left)
        if t.kind == "chord" and min_x is not None:
            fonts.draw(surf, t.label, (pr.x(0, z) - 14, y), max(12, int(16 * scale + 8)),
                       mix(ROAD, TEXT, fade), True, align="right", valign="middle")

    # Hit line.
    pulse = 0.6 + 0.4 * abs(((time.perf_counter() * 4) % 2) - 1) if s.waiting else 1.0
    pygame.draw.line(surf, mix(BG, (255, 255, 255), 0.9 * pulse), (pr.x(0, 0), pr.hit_y), (pr.x(1, 0), pr.hit_y), 4)
    if layout.kind in ("strings", "drums"):
        for lane in layout.lanes:
            pygame.draw.circle(surf, lane.color, (pr.x(lane.x + lane.w / 2, 0), pr.hit_y), 7)

    # Hit effects.
    perf = time.perf_counter()
    for b in s.bursts:
        age = perf - b.born
        if age > 0.5:
            continue
        x = pr.x(b.u, 0)
        if b.judgement != "miss":
            pygame.draw.circle(surf, mix(ROAD, b.color, 1 - age * 2), (x, pr.hit_y), 14 + age * 90, 3)
        label, color = JUDGEMENT_STYLE[b.judgement]
        fonts.draw(surf, label, (x, pr.hit_y - 26 - age * 40), 17, mix(BG, color, 1 - age * 1.8), True,
                   align="center", valign="bottom")
    if s.waiting:
        fonts.draw(surf, "Waiting for you: play the highlighted note", (pr.cx, pr.hit_y - 64), 16, TEXT, True,
                   align="center")


# ---- The instrument ------------------------------------------------------------------------------

LOOK = 1.0  # seconds of "coming up" shown on the instrument


def _upcoming(s: Scene) -> list[tuple[Target, float, bool]]:
    out = []
    for t in _visible(s.targets, s.now - 0.15, s.now + LOOK):
        if t.state != "pending" or t.t < s.now - 0.15:
            continue
        dt = t.t - s.now
        out.append((t, max(0.35, 1 - max(0.0, dt) / LOOK), dt < 0.12))
    return out


def draw_instrument(surf: pygame.Surface, fonts: Fonts, pr: Projector, rect: pygame.Rect, s: Scene) -> None:
    if s.mode == "names":
        _names_panel(surf, fonts, pr, rect, s)
    elif s.layout.kind == "frets":
        _neck(surf, fonts, pr, rect, s)
    elif s.layout.kind == "keys":
        _keyboard(surf, fonts, pr, rect, s)
    elif s.play_as == "pads":
        _pad_grid(surf, fonts, rect, s)
    else:
        _kit(surf, fonts, pr, rect, s)


def _group_text(group: list[Target]) -> tuple[str, str]:
    t = group[0]
    if t.kind == "drum":
        names = list(dict.fromkeys(g.label for g in group))
        return " + ".join(names), "together" if len(names) > 1 else "hit"
    if t.kind == "chord":
        return f"{t.label} chord", "  ".join(dict.fromkeys(pc_name(p.midi) for p in t.parts))
    return t.label, t.detail


def _names_panel(surf, fonts: Fonts, pr: Projector, rect: pygame.Rect, s: Scene) -> None:
    if s.layout.kind in ("strings", "drums"):
        for lane in s.layout.lanes:
            fonts.draw(surf, lane.label, (pr.x(lane.x + lane.w / 2, 0), rect.top + 8), 13, lane.color, True,
                       align="center")
        if s.layout.kick_bar:
            fonts.draw(surf, "Kick = the bar across the lanes", (pr.cx, rect.top + 28), 13, KICK.color,
                       align="center")
    groups: list[list[Target]] = []
    for t in _visible(s.targets, s.now - 0.15, s.now + 30):
        if t.state != "pending" or t.t < s.now - 0.15:
            continue
        if groups and abs(groups[-1][0].t - t.t) < 0.03:
            groups[-1].append(t)
        elif len(groups) < 4:
            groups.append([t])
        else:
            break
    cy = rect.top + rect.h * 0.55
    if not groups:
        fonts.draw(surf, "No more notes", (rect.centerx, cy), 20, MUTED, True, align="center", valign="middle")
        return
    big, small = _group_text(groups[0])
    soon = groups[0][0].t - s.now < 0.6
    fonts.draw(surf, f"Next: {big}", (rect.centerx, cy), 32, TEXT if soon else MUTED, True, align="center",
               valign="middle")
    fonts.draw(surf, small, (rect.centerx, cy + 28), 17, (200, 210, 255), align="center", valign="middle")
    later = "    ·    ".join(_group_text(g)[0] for g in groups[1:])
    if later:
        fonts.draw(surf, f"then   {later}", (rect.centerx, cy + 54), 15, (130, 138, 170), align="center",
                   valign="middle")


def _neck(surf, fonts: Fonts, pr: Projector, rect: pygame.Rect, s: Scene) -> None:
    layout, tuning = s.layout, s.layout.tuning
    n = len(tuning["strings"])
    lanes = layout.lanes
    top, bottom = rect.top + 8, rect.bottom - 26
    x0, x1 = pr.x(0, 0), pr.x(1, 0)

    def lane_x(i: int) -> float:
        return pr.x(lanes[i].x, 0) if i < len(lanes) else x1

    def lane_cx(i: int) -> float:
        return pr.x(lanes[i].x + lanes[i].w / 2, 0)

    def string_y(i: int) -> float:  # low string at the bottom, like tab
        return top + ((n - 1 - i) + 0.5) * ((bottom - top) / n)

    pygame.draw.rect(surf, (23, 18, 14), (x0, top, lane_x(1) - x0, bottom - top))
    pygame.draw.rect(surf, (52, 36, 24), (lane_x(1), top, x1 - lane_x(1), bottom - top))
    for i, lane in enumerate(lanes):
        fret = int(lane.label)
        cx, cy = lane_cx(i), (top + bottom) / 2
        if fret in (3, 5, 7, 9, 15, 17, 19, 21):
            pygame.draw.circle(surf, (200, 190, 170), (cx, cy), 5)
        elif fret in (12, 24):
            off = (bottom - top) / 4
            pygame.draw.circle(surf, (200, 190, 170), (cx, cy - off), 5)
            pygame.draw.circle(surf, (200, 190, 170), (cx, cy + off), 5)
    for i in range(1, len(lanes) + 1):
        x = lane_x(i)
        pygame.draw.line(surf, (239, 230, 210) if i == 1 else (154, 160, 168), (x, top), (x, bottom), 5 if i == 1 else 2)
    for i in range(n):
        pygame.draw.line(surf, mix(BG, string_color(i), 0.85), (x0, string_y(i)), (x1, string_y(i)),
                         max(1, int(1 + (n - i) * 0.5)))
        fonts.draw(surf, pc_name(tuning["strings"][i], s.flats), (x0 - 10, string_y(i)), 14, string_color(i), True,
                   align="right", valign="middle")
    for i, lane in enumerate(lanes):
        fonts.draw(surf, lane.label, (lane_cx(i), bottom + 6), 12, MUTED, align="center")

    for target, alpha, current in _upcoming(s):
        for p in target.parts:
            if p.string is None or p.fret is None or p.fret >= len(lanes):
                continue
            cx, cy = lane_cx(p.fret), string_y(p.string)
            color = mix((52, 36, 24), string_color(p.string), alpha)
            radius = 12 if current else 9
            if p.fret == 0:
                pygame.draw.circle(surf, color, (cx, cy), radius, 3)
            else:
                pygame.draw.circle(surf, color, (cx, cy), radius)
                fonts.draw(surf, str(p.fret), (cx, cy), 12, (16, 19, 31), True, align="center", valign="middle")
            if current:
                pygame.draw.circle(surf, (255, 255, 255), (cx, cy), radius + 4, 2)
        if target.kind == "chord" and current:
            fonts.draw(surf, target.label, (x1 + 16, (top + bottom) / 2), 22, TEXT, True, valign="middle")


def _keyboard(surf, fonts: Fonts, pr: Projector, rect: pygame.Rect, s: Scene) -> None:
    keys = keyboard_geometry(*s.layout.key_range)
    top, bottom = rect.top + 4, rect.bottom - 6
    lit: dict[int, tuple[float, tuple[int, int, int]]] = {}
    for target, alpha, _ in _upcoming(s):
        for p in target.parts:
            if p.midi not in lit or lit[p.midi][0] < alpha:
                lit[p.midi] = (alpha, s.layout.color_of(p))
    perf = time.perf_counter()
    for black in (False, True):
        for k in keys:
            if k.black != black:
                continue
            x = pr.x(k.x, 0)
            w = pr.x(k.x + k.w, 0) - x
            h = (bottom - top) * (0.62 if black else 1.0)
            base = (21, 22, 28) if black else (244, 244, 240)
            color = mix(base, lit[k.midi][1], lit[k.midi][0] * 0.9) if k.midi in lit else base
            pygame.draw.rect(surf, color, (x + 1, top, w - 2, h), border_bottom_left_radius=4,
                             border_bottom_right_radius=4)
            if perf - s.pressed.get(k.midi, -10) < 0.25:
                pygame.draw.rect(surf, (80, 140, 255), (x + 1, top + h * 0.62, w - 2, h * 0.38))
            if not black and k.midi % 12 == 0:
                fonts.draw(surf, f"C{k.midi // 12 - 1}", (x + w / 2, bottom - 6), 11, (90, 90, 90), align="center",
                           valign="bottom")
    current = next((t for t, _, c in _upcoming(s) if c and t.kind == "chord"), None)
    if current:
        fonts.draw(surf, current.label, (pr.x(1, 0) + 16, top + 26), 22, TEXT, True, valign="middle")


def _lane_glow(s: Scene) -> dict[str, tuple[float, bool]]:
    glow: dict[str, tuple[float, bool]] = {}
    for target, alpha, current in _upcoming(s):
        lane = target.parts[0].lane
        if lane and (lane not in glow or glow[lane][0] < alpha):
            glow[lane] = (alpha, current)
    return glow


# The kit seen from the throne. Each piece sits straight below its lane; its
# height in the view (fraction from the top), size relative to the lane, and shape.
KIT_STYLE = {
    "crash": (0.20, 1.0, "cymbal"), "ride": (0.22, 1.0, "cymbal"), "hihat": (0.34, 0.92, "hihat"),
    "tom1": (0.36, 0.95, "tom"), "tom2": (0.36, 0.95, "tom"),
    "snare": (0.58, 0.95, "snare"), "tom3": (0.60, 0.95, "floor"), "kick": (0.70, 0.9, "kick"),
}
DRAW_ORDER = {"kick": 0, "floor": 1, "snare": 1, "tom": 1, "hihat": 2, "cymbal": 3}


def _kit(surf, fonts: Fonts, pr: Projector, rect: pygame.Rect, s: Scene) -> None:
    """Draw the kit so every lane runs straight into its own drum or cymbal."""
    glow = _lane_glow(s)
    perf = time.perf_counter()
    lanes = {lane.key: lane for lane in s.layout.lanes}
    if s.layout.kick_bar:  # kick sits centred under the bar
        lanes["kick"] = Lane(0.43, 0.14, KICK.label, KICK.color, key="kick")
    pieces = []
    for key, lane in lanes.items():
        vy, size, kind = KIT_STYLE[key]
        pieces.append((key, lane, kind, pr.x(lane.x + lane.w / 2, 0), rect.top + vy * rect.h,
                       lane.w * pr.width * size))

    # Guides: each lane narrows from the hit line into the top of its piece.
    for key, lane, kind, cx, cy, width in pieces:
        if key == "kick" and s.layout.kick_bar:
            continue
        g = glow.get(key)
        mouth = lane.w * pr.width * 0.92
        end = width * (0.25 if kind in ("cymbal", "hihat") else 0.5)
        top_of_piece = cy - (width * 0.42 if kind == "kick" else width * 0.12)
        color = mix(BG, lane.color, 0.12 + (0.45 * g[0] if g else 0.0))
        pygame.draw.polygon(surf, color, [(cx - mouth / 2, pr.hit_y + 2), (cx + mouth / 2, pr.hit_y + 2),
                                          (cx + end / 2, top_of_piece), (cx - end / 2, top_of_piece)])

    for key, lane, kind, cx, cy, width in sorted(pieces, key=lambda p: DRAW_ORDER[p[2]]):
        g = glow.get(key)
        base = mix((24, 28, 44), lane.color, 0.22)
        fill = mix(base, lane.color, g[0]) if g else base
        hit = perf - s.pressed_lanes.get(key, -10) < 0.2
        edge = (255, 255, 255) if hit else lane.color
        edge_w = 4 if hit else 3 if g and g[1] else 2
        if kind in ("cymbal", "hihat"):
            pygame.draw.line(surf, (110, 116, 140), (cx, cy), (cx, rect.bottom - 4), 3)  # stand
            discs = [cy - width * 0.05, cy + width * 0.05] if kind == "hihat" else [cy]
            for y in discs:
                disc = pygame.Rect(0, 0, width, width * 0.2)
                disc.center = (int(cx), int(y))
                pygame.draw.ellipse(surf, fill, disc)
                pygame.draw.ellipse(surf, edge, disc, edge_w)
            bell = pygame.Rect(0, 0, width * 0.2, width * 0.08)
            bell.center = (int(cx), int(discs[0] - width * 0.03))
            pygame.draw.ellipse(surf, mix(fill, (255, 255, 255), 0.25), bell)
            label_y = max(discs) + width * 0.1 + 8
        elif kind == "kick":
            r = width * 0.42
            pygame.draw.circle(surf, fill, (cx, cy), r)
            pygame.draw.circle(surf, edge, (cx, cy), r, edge_w)
            pygame.draw.circle(surf, mix(fill, (0, 0, 0), 0.25), (cx, cy), r * 0.55, 2)
            label_y = cy
        else:
            shell_h = width * {"tom": 0.22, "snare": 0.16, "floor": 0.34}[kind]
            head = pygame.Rect(0, 0, width * 0.86, width * 0.3)
            head.center = (int(cx), int(cy))
            shell = pygame.Rect(head.x, head.centery, head.w, shell_h)
            pygame.draw.rect(surf, mix(base, (0, 0, 0), 0.3), shell)
            pygame.draw.line(surf, edge, shell.topleft, shell.bottomleft, 2)
            pygame.draw.line(surf, edge, shell.topright, shell.bottomright, 2)
            bottom = pygame.Rect(head.x, shell.bottom - head.h / 2, head.w, head.h)
            pygame.draw.arc(surf, edge, bottom, 3.1416, 6.2832, 2)
            pygame.draw.ellipse(surf, fill, head)
            pygame.draw.ellipse(surf, edge, head, edge_w)
            label_y = cy
        fonts.draw(surf, lane.label, (cx, label_y), 13, (16, 19, 31) if g and kind not in ("cymbal", "hihat") else TEXT,
                   True, align="center", valign="middle")


def _pad_grid(surf, fonts: Fonts, rect: pygame.Rect, s: Scene) -> None:
    size = min(rect.h - 8, rect.w * 0.5)
    cell = size / 8
    ox, oy = rect.left + (rect.w - size) / 2, rect.top + 4
    glow = _lane_glow(s)
    pad_lane: dict[tuple[int, int], str] = {}
    first_pad: dict[str, tuple[int, int]] = {}
    for lane, notes in s.drum_map.items():
        for note in notes:
            pos = launchpad_pad(note)
            if pos is None:
                continue
            pad_lane.setdefault(pos, lane)
            first_pad.setdefault(lane, pos)
    perf = time.perf_counter()
    for row in range(8):
        for col in range(8):
            r = pygame.Rect(ox + col * cell + 2, oy + (7 - row) * cell + 2, cell - 4, cell - 4)
            lane = pad_lane.get((row, col))
            color = ALL_DRUM_LANES[lane].color if lane else (42, 47, 69)
            main = lane is not None and first_pad.get(lane) == (row, col)
            g = glow.get(lane) if main else None
            fill = mix((27, 31, 48), color, 0.3 + 0.7 * g[0]) if g else mix((27, 31, 48), color,
                                                                            (0.35 if main else 0.12) if lane else 0)
            pygame.draw.rect(surf, fill, r, border_radius=4)
            if lane and perf - s.pressed_lanes.get(lane, -10) < 0.2:
                pygame.draw.rect(surf, (255, 255, 255), r, 3, border_radius=4)
            if lane and first_pad.get(lane) == (row, col) and cell > 26:
                fonts.draw(surf, ALL_DRUM_LANES[lane].label, r.center, max(10, int(cell / 4.2)),
                           (16, 19, 31) if g else TEXT, True, align="center", valign="middle")


# ---- HUD -----------------------------------------------------------------------------------------

def draw_hud(surf: pygame.Surface, fonts: Fonts, *, stats, multiplier: int, accuracy: float, now: float,
             duration: float, sections: list[dict], loop, speed: float, title: str) -> None:
    w = surf.get_width()
    bar = pygame.Rect(12, 6, w - 24, 6)
    pygame.draw.rect(surf, (32, 36, 54), bar)
    frac = max(0.0, min(1.0, now / duration)) if duration else 0
    pygame.draw.rect(surf, ACCENT, (bar.x, bar.y, bar.w * frac, bar.h))
    if loop:
        a, b = bar.x + bar.w * loop[0] / duration, bar.x + bar.w * loop[1] / duration
        pygame.draw.rect(surf, mix(BG, GOOD, 0.6), (a, bar.y - 2, b - a, bar.h + 4), 2)
    for sec in sections:
        x = bar.x + bar.w * sec["start"] / duration
        pygame.draw.line(surf, (120, 126, 150), (x, bar.y - 2), (x, bar.bottom + 1))
    fonts.draw(surf, f"{stats.score:,}", (16, 20), 30, TEXT, True)
    fonts.draw(surf, f"x{multiplier}    streak {stats.streak}    best {stats.best_streak}", (18, 56), 14, MUTED)
    fonts.draw(surf, title, (w / 2, 20), 16, MUTED, True, align="center")
    fonts.draw(surf, f"{round(accuracy * 100)}%", (w - 16, 18), 28, TEXT, True, align="right")

    def mmss(t: float) -> str:
        t = max(0.0, t)
        return f"{int(t // 60)}:{int(t % 60):02d}"

    fonts.draw(surf, f"{mmss(now)} / {mmss(duration)}    speed {round(speed * 100)}%", (w - 16, 54), 14, MUTED,
               align="right")
