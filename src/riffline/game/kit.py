"""The drum highway shaped like the kit.

The kit is drawn on a floor seen in perspective from behind the drummer, laid
out like a 5-piece e-kit with three cymbals as seen from above (an Alesis Nitro
Max: hi-hat and module on the left, crash at the back, two rack toms over the
kick, ride on the right, snare and floor tom at the front, pedals at the
bottom). Every piece has its own track running straight back from it into the
distance; notes travel down the track and land on the piece. A ring closing in
on each piece shows exactly when to hit it.
"""

from __future__ import annotations

import math
import time

import pygame

from .instruments import ALL_DRUM_LANES
from .render import BG, JUDGEMENT_STYLE, MUTED, TEXT, Fonts, Scene, _upcoming, _visible, mix
from .targets import Target

# piece: (x across the kit 0..1, depth from the drummer, radius, shape).
# Measured from a top-down photo of the kit: x = left-to-right, depth grows
# toward the back. Radius is in the same units as x.
KIT_MAP = {
    "hihat": (0.20, 0.34, 0.105, "cymbal"),
    "crash": (0.39, 0.53, 0.105, "cymbal"),
    "ride": (0.83, 0.42, 0.105, "cymbal"),
    "tom1": (0.41, 0.25, 0.082, "drum"),
    "tom2": (0.62, 0.25, 0.082, "drum"),
    "snare": (0.31, 0.03, 0.105, "drum"),
    "tom3": (0.80, 0.03, 0.092, "drum"),
    "kick": (0.52, 0.10, 0.048, "kick"),
}

RIM = (20, 22, 28)
HEAD = (214, 218, 228)  # mesh heads are white
CYMBAL = (44, 47, 58)
HARDWARE = (52, 56, 68)


class KitView:
    """Perspective floor: depth NEAR at the bottom of the rect, FAR at the top.

    CAMERA sets how strong the perspective is (larger = flatter, more top-down).
    These values put the kit in the lower ~60 % of the screen, like the photo, and
    leave the top for the tracks.
    """

    NEAR, FAR, CAMERA = -0.24, 2.2, 1.2

    def __init__(self, rect: pygame.Rect, lookahead: float):
        self.rect = rect
        self.cx = rect.centerx
        top, bottom = rect.top + 8, rect.bottom - 4
        a_near, a_far = 1 / (self.NEAR + self.CAMERA), 1 / (self.FAR + self.CAMERA)
        self.a = (bottom - top) / (a_near - a_far)
        self.horizon = top - self.a * a_far
        self.width = min(rect.w * 0.8, (rect.w - 60) / 1.3)
        self.speed = self.FAR / lookahead  # depth per second: front pieces see notes `lookahead` s ahead

    def y(self, d: float) -> float:
        return self.horizon + self.a / (d + self.CAMERA)

    def x(self, u: float, d: float) -> float:
        return self.cx + (u - 0.5) * self.width * self.CAMERA / (d + self.CAMERA)

    def disc(self, u: float, d: float, r: float) -> pygame.Rect:
        """A circle lying on the floor, seen in perspective."""
        x0, x1 = self.x(u - r, d), self.x(u + r, d)
        y0, y1 = self.y(d + r), self.y(d - r)
        return pygame.Rect(round(x0), round(y0), max(2, round(x1 - x0)), max(2, round(y1 - y0)))

    def depth_of(self, piece: str, t: float, now: float) -> float:
        return KIT_MAP[piece][1] + (t - now) * self.speed


def _quad(kv: KitView, u0: float, u1: float, d0: float, d1: float) -> list[tuple[float, float]]:
    return [(kv.x(u0, d0), kv.y(d0)), (kv.x(u0, d1), kv.y(d1)), (kv.x(u1, d1), kv.y(d1)), (kv.x(u1, d0), kv.y(d0))]


def _line(surf, kv: KitView, color, a: tuple[float, float], b: tuple[float, float], width: float) -> None:
    pygame.draw.line(surf, color, (kv.x(a[0], a[1]), kv.y(a[1])), (kv.x(b[0], b[1]), kv.y(b[1])),
                     max(2, int(width * kv.CAMERA / (min(a[1], b[1]) + kv.CAMERA))))


def _hardware(surf, kv: KitView, glow: dict) -> None:
    """Rack, legs, drum module and pedals: scenery that makes the kit recognisable."""
    for a, b in (((0.30, 0.34), (0.72, 0.34)), ((0.30, 0.34), (0.06, 0.04)), ((0.72, 0.34), (0.96, 0.05)),
                 ((0.30, 0.34), (0.30, 0.20)), ((0.72, 0.34), (0.72, 0.20))):
        _line(surf, kv, HARDWARE, a, b, 7)
    for leg in ((0.30, 0.34), (0.72, 0.34), (0.06, 0.04), (0.96, 0.05)):
        pygame.draw.ellipse(surf, (34, 36, 44), kv.disc(leg[0], leg[1], 0.014))
    module = pygame.Rect(0, 0, 0, 0)
    module.update(kv.x(0.015, 0.2), kv.y(0.2), kv.x(0.15, 0.12) - kv.x(0.015, 0.2), kv.y(0.08) - kv.y(0.2))
    pygame.draw.rect(surf, (30, 32, 40), module, border_radius=4)
    pygame.draw.rect(surf, HARDWARE, module, 2, border_radius=4)
    screen = module.inflate(-module.w * 0.5, -module.h * 0.6).move(-module.w * 0.15, -module.h * 0.15)
    pygame.draw.rect(surf, (60, 90, 140), screen, border_radius=2)
    # Pedals: footboards pointing at the drummer.
    for u, piece in ((0.17, "hihat"), (0.52, "kick")):
        g = glow.get(piece)
        board = mix((150, 156, 170), ALL_DRUM_LANES[piece].color, g[0] if g and piece == "kick" else 0.0)
        pygame.draw.polygon(surf, board, _quad(kv, u - 0.026, u + 0.026, -0.22, -0.07))
        pygame.draw.polygon(surf, (40, 42, 50), _quad(kv, u - 0.028, u + 0.028, -0.07, -0.04))
    _line(surf, kv, HARDWARE, (0.52, -0.04), (0.52, 0.06), 6)  # kick pedal to the beater pad


def _piece(surf, fonts: Fonts, kv: KitView, piece: str, glow, pressed: bool, label: bool) -> None:
    u, d, r, shape = KIT_MAP[piece]
    color = ALL_DRUM_LANES[piece].color
    g = glow.get(piece)
    lit = g[0] if g else 0.0
    edge = (255, 255, 255) if pressed else color
    edge_w = 4 if pressed else 3 if g and g[1] else 2
    outer = kv.disc(u, d, r)
    if shape == "cymbal":
        pygame.draw.ellipse(surf, mix(CYMBAL, color, 0.15 + 0.7 * lit), outer)
        pygame.draw.ellipse(surf, edge, outer, edge_w)
        pygame.draw.ellipse(surf, mix(CYMBAL, (255, 255, 255), 0.12 + 0.3 * lit), kv.disc(u, d, r * 0.62), 1)
        pygame.draw.ellipse(surf, mix(CYMBAL, (230, 230, 230), 0.5), kv.disc(u, d, r * 0.16))  # bell
        text_color = TEXT
    else:
        pygame.draw.ellipse(surf, RIM, outer)
        head = kv.disc(u, d, r * (0.84 if shape == "drum" else 0.7))
        pygame.draw.ellipse(surf, mix(HEAD if shape == "drum" else (70, 74, 86), color, 0.12 + 0.75 * lit), head)
        pygame.draw.ellipse(surf, edge, outer, edge_w)
        for k in range(6):  # tuning lugs on the rim
            a = k * math.pi / 3 + 0.5
            lug = kv.disc(u + math.cos(a) * r * 0.92, d + math.sin(a) * r * 0.92, r * 0.07)
            pygame.draw.ellipse(surf, (120, 124, 136), lug)
        text_color = (16, 19, 31) if shape == "drum" else TEXT
    if label:
        name = ALL_DRUM_LANES[piece].label
        fonts.draw(surf, name, outer.center, 13 if outer.w > 70 else 11, text_color, True, align="center",
                   valign="middle")


def _note(surf, kv: KitView, target: Target, piece: str, depth: float, fade: float) -> None:
    u, _, r, shape = KIT_MAP[piece]
    color = mix(BG, ALL_DRUM_LANES[piece].color, fade)
    rim = mix(BG, (255, 255, 255), 0.8 * fade)
    if shape == "kick":
        bar = pygame.Rect(0, 0, 0, 0)
        y = kv.y(depth)
        half_h = max(3.0, (kv.y(depth - 0.018) - kv.y(depth + 0.018)) / 2)
        bar.update(kv.x(u - 0.075, depth), y - half_h, kv.x(u + 0.075, depth) - kv.x(u - 0.075, depth), half_h * 2)
        pygame.draw.rect(surf, color, bar, border_radius=int(half_h))
        pygame.draw.rect(surf, rim, bar, 2, border_radius=int(half_h))
        return
    shape_rect = kv.disc(u, depth, r * (0.62 if shape == "drum" else 0.7))
    if shape == "cymbal":  # a flat, wide disc
        shape_rect = shape_rect.inflate(0, -shape_rect.h * 0.35)
    pygame.draw.ellipse(surf, color, shape_rect)
    pygame.draw.ellipse(surf, rim, shape_rect, 2)
    if shape == "cymbal":
        pygame.draw.ellipse(surf, mix(color, (255, 255, 255), 0.5), shape_rect.inflate(-shape_rect.w * 0.6,
                                                                                       -shape_rect.h * 0.5))


def draw_kit_highway(surf: pygame.Surface, fonts: Fonts, rect: pygame.Rect, s: Scene, lookahead: float,
                     names: bool) -> None:
    kv = KitView(rect, lookahead)
    now = s.now
    perf = time.perf_counter()
    glow: dict[str, tuple[float, bool]] = {}
    nearest: dict[str, float] = {}  # piece -> seconds until its next note
    for target, alpha, current in _upcoming(s):
        piece = target.parts[0].lane
        if piece in KIT_MAP:
            if piece not in glow or glow[piece][0] < alpha:
                glow[piece] = (alpha, current)
            nearest.setdefault(piece, target.t - now)

    # Tracks: one per piece, running straight back from it.
    for piece, (u, d, r, shape) in KIT_MAP.items():
        color = ALL_DRUM_LANES[piece].color
        half = 0.075 if shape == "kick" else r * 0.62
        lit = glow[piece][0] if piece in glow else 0.0
        pygame.draw.polygon(surf, mix(BG, color, 0.09 + 0.12 * lit), _quad(kv, u - half, u + half, d, kv.FAR))
        edge = mix(BG, color, 0.28)
        pygame.draw.line(surf, edge, (kv.x(u - half, d), kv.y(d)), (kv.x(u - half, kv.FAR), kv.y(kv.FAR)))
        pygame.draw.line(surf, edge, (kv.x(u + half, d), kv.y(d)), (kv.x(u + half, kv.FAR), kv.y(kv.FAR)))
        # Beat ticks along the track, so each track shows the rhythm.
        for beat in s.beats:
            depth = d + (beat - now) * kv.speed
            if d < depth < kv.FAR:
                strong = beat in s.downbeats
                y = kv.y(depth)
                pygame.draw.line(surf, mix(BG, color, 0.45 if strong else 0.22), (kv.x(u - half, depth), y),
                                 (kv.x(u + half, depth), y), 2 if strong else 1)

    _hardware(surf, kv, glow)
    for piece in sorted(KIT_MAP, key=lambda p: -KIT_MAP[p][1]):  # back to front
        _piece(surf, fonts, kv, piece, glow, perf - s.pressed_lanes.get(piece, -10) < 0.2, label=True)

    # Notes, far ones first so near ones draw on top.
    notes = []
    for t in _visible(s.targets, now - 0.3, now + lookahead * 1.2):
        piece = t.parts[0].lane
        if t.state == "hit" or piece not in KIT_MAP:
            continue
        home = KIT_MAP[piece][1]
        depth = kv.depth_of(piece, t.t, now)
        if t.state == "pending":
            depth = max(depth, home)  # a note being waited for sits on its piece
        elif depth < home - 0.15:
            continue
        if depth > kv.FAR:
            continue
        fade = 0.3 if t.state == "missed" else min(1.0, (kv.FAR - depth) * 2.5)
        notes.append((depth, t, piece, fade))
    for depth, t, piece, fade in sorted(notes, key=lambda n: -n[0]):
        _note(surf, kv, t, piece, depth, fade)

    # Closing rings: hit when the ring meets the edge of the piece.
    for piece, dt in nearest.items():
        if 0 <= dt <= 0.7:
            u, d, r, shape = KIT_MAP[piece]
            ring = kv.disc(u, d, r * (1.0 + 1.3 * dt / 0.7))
            pygame.draw.ellipse(surf, mix(BG, ALL_DRUM_LANES[piece].color, 1 - dt / 0.9), ring, 3)

    for b in s.bursts:
        age = perf - b.born
        if age > 0.5 or b.key not in KIT_MAP:
            continue
        u, d, r, _ = KIT_MAP[b.key]
        if b.judgement != "miss":
            pygame.draw.ellipse(surf, mix(BG, b.color, 1 - age * 2), kv.disc(u, d, r * (1.1 + age * 1.6)), 3)
        label, color = JUDGEMENT_STYLE[b.judgement]
        top = kv.disc(u, d, r).top
        fonts.draw(surf, label, (kv.x(u, d), top - 6 - age * 40), 16, mix(BG, color, 1 - age * 1.8), True,
                   align="center", valign="bottom")

    if s.waiting:
        fonts.draw(surf, "Waiting for you: hit the glowing drum", (kv.cx, rect.top + 30), 16, TEXT, True,
                   align="center")
    if names:
        groups: list[list[Target]] = []
        for t in _visible(s.targets, now - 0.15, now + 30):
            if t.state != "pending" or t.t < now - 0.15:
                continue
            if groups and abs(groups[-1][0].t - t.t) < 0.03:
                groups[-1].append(t)
            elif len(groups) < 3:
                groups.append([t])
            else:
                break
        if groups:
            text = " + ".join(dict.fromkeys(t.label for t in groups[0]))
            later = "   ·   ".join(" + ".join(dict.fromkeys(t.label for t in g)) for g in groups[1:])
            fonts.draw(surf, f"Next: {text}", (rect.right - 24, rect.bottom - 52), 24, TEXT, True, align="right")
            if later:
                fonts.draw(surf, f"then {later}", (rect.right - 24, rect.bottom - 22), 14, MUTED, align="right")
