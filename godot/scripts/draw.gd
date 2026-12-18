## The look of Riffline: colours, fonts and drawing helpers for CanvasItem._draw().
##
## Direction: a concert stage at night. Near-black with a violet cast, light that moves,
## hot coral-to-magenta for what matters most, cyan and gold as accents, and type in
## Barlow (Barlow Condensed ExtraBold Italic for the logo, headings and scores).
extends RefCounted

const BG := Color8(10, 8, 20)  ## the stage: near-black, violet cast
const BG_TOP := Color8(30, 18, 52)  ## where the backdrop's light comes from
const SURFACE := Color8(24, 19, 42)  ## panels
const SURFACE_HI := Color8(40, 31, 68)  ## buttons, raised things
const LINE := Color8(70, 58, 110)  ## hairlines and borders
const ROAD := Color8(22, 18, 40)  ## the note highway
const TEXT := Color8(246, 242, 255)
const MUTED := Color8(165, 154, 200)
const ACCENT := Color8(255, 64, 129)  ## hot magenta: the main action, selection, focus
const ACCENT_WARM := Color8(255, 122, 69)  ## coral: the other end of the accent gradient
const ACCENT2 := Color8(56, 216, 255)  ## cyan: secondary highlights
const GOLD := Color8(255, 196, 70)  ## scores, streaks, achievements
const GOOD := Color8(124, 242, 192)
const JUDGEMENT := {"perfect": ["Perfect", Color8(124, 242, 192)], "great": ["Great", Color8(110, 205, 255)],
	"good": ["Good", Color8(255, 206, 92)], "miss": ["Miss", Color8(255, 96, 110)]}

## Colour-blind friendly colours (the Okabe-Ito palette): blue, yellow and orange instead of
## green, amber and red, so no judgement or lane depends on telling red from green.
const JUDGEMENT_SAFE := {"perfect": Color8(86, 180, 233), "great": Color8(240, 228, 66),
	"good": Color8(230, 159, 0), "miss": Color8(213, 94, 0)}

const FONT_REGULAR := preload("res://assets/fonts/Barlow-Regular.ttf")
const FONT_SEMIBOLD := preload("res://assets/fonts/Barlow-SemiBold.ttf")
const FONT_BOLD := preload("res://assets/fonts/Barlow-Bold.ttf")
const FONT_CONDENSED := preload("res://assets/fonts/BarlowCondensed-Bold.ttf")
const FONT_DISPLAY := preload("res://assets/fonts/BarlowCondensed-ExtraBoldItalic.ttf")

static var colour_blind := false
static var _box: StyleBoxFlat


static func judgement_color(judgement: String) -> Color:
	if colour_blind:
		return JUDGEMENT_SAFE.get(judgement, MUTED)
	return JUDGEMENT[judgement][1] if JUDGEMENT.has(judgement) else MUTED


static func mix(a: Color, b: Color, t: float) -> Color:
	return a.lerp(b, clampf(t, 0.0, 1.0))


static func font(bold := false) -> Font:
	return FONT_BOLD if bold else FONT_SEMIBOLD


static func display() -> Font:
	## Barlow Condensed ExtraBold Italic: the logo, headings, scores, judgements.
	return FONT_DISPLAY


static func condensed() -> Font:
	return FONT_CONDENSED


static func text(ci: CanvasItem, pos: Vector2, s: String, size: int, color: Color, align := "left",
		valign := "top", bold := false, f: Font = null) -> void:
	if f == null:
		f = font(bold)
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var x := pos.x
	if align == "center":
		x -= w / 2.0
	elif align == "right":
		x -= w
	var ascent := f.get_ascent(size)
	var descent := f.get_descent(size)
	var y := pos.y + ascent
	if valign == "middle":
		y = pos.y + (ascent - descent) / 2.0
	elif valign == "bottom":
		y = pos.y - descent
	ci.draw_string(f, Vector2(x, y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


static func glow_text(ci: CanvasItem, pos: Vector2, s: String, size: int, color: Color, align := "center",
		valign := "middle", f: Font = null, glow := 1.0, halo := Color(0, 0, 0, 0), edge := true) -> void:
	## Text with a soft halo (many wide, very faint outlines under the letters), in `halo`'s
	## colour or the text's own; `edge`: a thin dark rim that keeps it readable over light.
	if f == null:
		f = display()
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var x := pos.x - (w / 2.0 if align == "center" else (w if align == "right" else 0.0))
	var ascent := f.get_ascent(size)
	var descent := f.get_descent(size)
	var y := pos.y + ascent
	if valign == "middle":
		y = pos.y + (ascent - descent) / 2.0
	elif valign == "bottom":
		y = pos.y - descent
	var at := Vector2(x, y)
	var light := halo if halo.a > 0.0 else color
	for k in [[0.62, 0.025], [0.48, 0.035], [0.36, 0.05], [0.26, 0.07], [0.17, 0.09], [0.1, 0.12]]:
		ci.draw_string_outline(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, maxi(2, int(size * k[0])),
			Color(light, color.a * k[1] * glow))
	if edge:
		ci.draw_string_outline(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, maxi(2, int(size * 0.05)),
			Color(BG, 0.55 * color.a))
	ci.draw_string(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


static func gradient_quad(ci: CanvasItem, pts: PackedVector2Array, near: Color, far: Color) -> void:
	## A quad (near edge first: pts[0], pts[3]; far edge: pts[1], pts[2]) shaded from near to far.
	ci.draw_polygon(pts, PackedColorArray([near, far, far, near]))


static func gradient_rect(ci: CanvasItem, rect: Rect2, top: Color, bottom: Color, horizontal := false) -> void:
	var p := PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end,
		Vector2(rect.position.x, rect.end.y)])
	var c := PackedColorArray([top, bottom, bottom, top]) if horizontal else PackedColorArray([top, top, bottom, bottom])
	ci.draw_polygon(p, c)


static func glow_line(ci: CanvasItem, a: Vector2, b: Vector2, color: Color, width := 2.0, glow := 1.0) -> void:
	## A bright line with light spilling either side of it.
	for k in [[width * 7.0, 0.06], [width * 3.5, 0.14], [width * 1.8, 0.3]]:
		ci.draw_line(a, b, Color(color, color.a * k[1] * glow), k[0], true)
	ci.draw_line(a, b, color, width, true)


static func gem(ci: CanvasItem, rect: Rect2, color: Color, radius: int, fade := 1.0, glow := 0.0) -> void:
	## A note: a soft glow under it when it's close, a body darker at the bottom, a bright
	## band across the top and a light rim, so it reads as a lit, raised object.
	var base := mix(ROAD, color, fade)
	if glow > 0.01:
		box(ci, rect.grow(rect.size.y * 0.35), Color(color, 0.16 * glow * fade), radius + int(rect.size.y * 0.35))
	box(ci, Rect2(rect.position + Vector2(0, rect.size.y * 0.14), rect.size), Color(0, 0, 0, 0.35 * fade), radius)
	box(ci, rect, mix(base, Color.BLACK, 0.28), radius)
	var top := Rect2(rect.position, Vector2(rect.size.x, rect.size.y * 0.62))
	box(ci, top, base, radius)
	var shine := Rect2(rect.position + Vector2(rect.size.x * 0.12, rect.size.y * 0.12),
		Vector2(rect.size.x * 0.76, maxf(1.5, rect.size.y * 0.16)))
	box(ci, shine, Color(1, 1, 1, 0.32 * fade), int(shine.size.y))
	box(ci, rect, Color(0, 0, 0, 0), radius, Color(mix(base, Color.WHITE, 0.55), 0.9 * fade), 2)


static func pad(ci: CanvasItem, rect: Rect2, color: Color, lit: float, pressed := false, radius := 8) -> void:
	## A silicone pad: a dark well, the pad lit in `color` by `lit` (0..1), a soft sheen.
	box(ci, rect.grow(2), Color(0, 0, 0, 0.5), radius + 2)
	if lit > 0.05:
		box(ci, rect.grow(rect.size.x * 0.14), Color(color, 0.2 * lit), radius + 8)
	var body := mix(Color8(30, 26, 46), color, lit)
	box(ci, rect, mix(body, Color.BLACK, 0.3), radius)
	box(ci, Rect2(rect.position, Vector2(rect.size.x, rect.size.y * 0.9)), body, radius)
	box(ci, Rect2(rect.position + Vector2(rect.size.x * 0.12, rect.size.y * 0.08), Vector2(rect.size.x * 0.76, rect.size.y * 0.14)),
		Color(1, 1, 1, 0.07 + 0.13 * lit), radius)
	box(ci, rect, Color(0, 0, 0, 0), radius, Color.WHITE if pressed else Color(mix(body, Color.WHITE, 0.4), 0.7), 3 if pressed else 1)


static func ellipse(rect: Rect2, segments := 0) -> PackedVector2Array:
	## Points around an ellipse; enough of them that big ones stay round.
	if segments <= 0:
		segments = clampi(int((rect.size.x + rect.size.y) * 0.45), 28, 160)
	var pts := PackedVector2Array()
	var c := rect.get_center()
	var r := rect.size / 2.0
	for i in segments:
		var a := TAU * i / segments
		pts.append(c + Vector2(cos(a) * r.x, sin(a) * r.y))
	return pts


static func fill_ellipse(ci: CanvasItem, rect: Rect2, color: Color) -> void:
	if rect.size.x < 1.0 or rect.size.y < 1.0:
		return
	var pts := ellipse(rect)
	ci.draw_colored_polygon(pts, color)
	pts.append(pts[0])
	ci.draw_polyline(pts, color, 1.0, true)  # an anti-aliased edge: polygons alone are jagged


static func stroke_ellipse(ci: CanvasItem, rect: Rect2, color: Color, width := 2.0) -> void:
	if rect.size.x < 1.0 or rect.size.y < 1.0:
		return
	var pts := ellipse(rect)
	pts.append(pts[0])
	ci.draw_polyline(pts, color, width, true)


static func box(ci: CanvasItem, rect: Rect2, color: Color, radius := 6, border := Color(0, 0, 0, 0),
		border_width := 0) -> void:
	if _box == null:
		_box = StyleBoxFlat.new()
		_box.anti_aliasing = true
	_box.bg_color = color
	_box.set_corner_radius_all(radius)
	_box.border_color = border
	_box.set_border_width_all(border_width)
	ci.draw_style_box(_box, rect)


static func quad(ci: CanvasItem, pts: PackedVector2Array, color: Color) -> void:
	ci.draw_colored_polygon(pts, color)


static func outlined(ci: CanvasItem, pos: Vector2, s: String, size: int, color: Color, align := "center",
		valign := "middle", outline := 6) -> void:
	## Bold text with a dark outline, readable over the busy highway.
	var f := font(true)
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var x := pos.x - (w / 2.0 if align == "center" else (w if align == "right" else 0.0))
	var ascent := f.get_ascent(size)
	var descent := f.get_descent(size)
	var y := pos.y + ascent
	if valign == "middle":
		y = pos.y + (ascent - descent) / 2.0
	elif valign == "bottom":
		y = pos.y - descent
	var shade := Color(BG, color.a * 0.85)
	ci.draw_string_outline(f, Vector2(x, y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, outline, shade)
	ci.draw_string(f, Vector2(x, y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


static func ease_out(t: float) -> float:
	var c := clampf(t, 0.0, 1.0)
	return 1.0 - (1.0 - c) * (1.0 - c) * (1.0 - c)


static func hit_effect(ci: CanvasItem, shape: Rect2, color: Color, judgement: String, age: float) -> void:
	## What a hit looks like, around `shape` (a note's or a drum's ellipse): a soft
	## flash, a crisp ring that eases outwards and thins, and sparks for the best hits.
	## A miss gets a short red pulse instead. `age` is seconds since the hit.
	const LIFE := 0.45
	if age < 0.0 or age > LIFE:
		return
	var t := age / LIFE
	var c := shape.get_center()
	var r := shape.size / 2.0
	if judgement == "miss":
		var pulse := Color(Color8(255, 110, 110), 0.55 * (1.0 - t))
		stroke_ellipse(ci, Rect2(c - r * 1.05, r * 2.1), pulse, 3.0)
		return
	var best := judgement == "perfect"
	var tint := color.lerp(Color.WHITE, 0.35 if best else 0.1)
	# Flash: two soft layers that fade fast.
	var flash := 1.0 - ease_out(t * 2.2)
	if flash > 0.0:
		fill_ellipse(ci, Rect2(c - r * 1.25, r * 2.5), Color(tint, 0.18 * flash))
		fill_ellipse(ci, Rect2(c - r * 0.85, r * 1.7), Color(tint, 0.3 * flash))
	# Ring.
	var grow := 1.0 + ease_out(t) * (0.9 if best else 0.6)
	var ring := Rect2(c - r * grow, r * 2.0 * grow)
	stroke_ellipse(ci, ring, Color(tint, 1.0 - t), lerpf(5.0 if best else 3.5, 1.0, t))
	# Sparks.
	if judgement != "good":
		var count := 10 if best else 6
		var reach := ease_out(t)
		for i in count:
			var a := TAU * i / count + 0.3
			var dir := Vector2(cos(a), sin(a))
			var from := c + dir * r * (1.05 + 0.5 * reach)
			var to := c + dir * r * (1.25 + 0.9 * reach)
			ci.draw_line(from, to, Color(tint, 0.9 * (1.0 - t)), 2.0, true)


static func judgement_label(ci: CanvasItem, pos: Vector2, judgement: String, age: float, base_size := 30) -> void:
	## The one word for the latest hit ("PERFECT", "MISS"...): pops in, glows, then fades.
	if age < 0.0 or age > 0.7:
		return
	var style: Array = JUDGEMENT[judgement]
	var pop := 1.0 + 0.35 * maxf(0.0, 1.0 - age / 0.12)
	var alpha := 1.0 - clampf((age - 0.35) / 0.35, 0.0, 1.0)
	glow_text(ci, pos - Vector2(0, age * 24.0), str(style[0]).to_upper(), int(base_size * 1.25 * pop),
		Color(judgement_color(judgement), alpha), "center", "middle", display(), 1.2 if judgement == "perfect" else 0.8)


static func early_late_label(ci: CanvasItem, pos: Vector2, offset: float, age: float) -> void:
	## "Early" or "Late" under the judgement word, for hits outside the Perfect window.
	if age < 0.0 or age > 0.7:
		return
	var alpha := 1.0 - clampf((age - 0.35) / 0.35, 0.0, 1.0)
	glow_text(ci, pos + Vector2(0, 34) - Vector2(0, age * 24.0), "EARLY" if offset < 0.0 else "LATE", 17,
		Color(ACCENT2 if offset < 0.0 else ACCENT_WARM, 0.95 * alpha), "center", "middle", condensed(), 0.6)
