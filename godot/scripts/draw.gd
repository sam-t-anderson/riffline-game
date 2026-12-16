## Small drawing helpers for CanvasItem._draw(): text, ellipses, rounded boxes.
extends RefCounted

const BG := Color8(12, 14, 24)
const ROAD := Color8(26, 31, 52)
const TEXT := Color8(233, 236, 255)
const MUTED := Color8(150, 160, 200)
const ACCENT := Color8(91, 140, 255)
const GOOD := Color8(124, 242, 192)
const JUDGEMENT := {"perfect": ["Perfect", Color8(124, 242, 192)], "great": ["Great", Color8(143, 211, 255)],
	"good": ["Good", Color8(255, 211, 107)], "miss": ["Miss", Color8(255, 122, 122)]}

## Colour-blind friendly colours (the Okabe-Ito palette): blue, yellow and orange instead of
## green, amber and red, so no judgement or lane depends on telling red from green.
const JUDGEMENT_SAFE := {"perfect": Color8(86, 180, 233), "great": Color8(240, 228, 66),
	"good": Color8(230, 159, 0), "miss": Color8(213, 94, 0)}

static var colour_blind := false
static var _box: StyleBoxFlat


static func judgement_color(judgement: String) -> Color:
	if colour_blind:
		return JUDGEMENT_SAFE.get(judgement, MUTED)
	return JUDGEMENT[judgement][1] if JUDGEMENT.has(judgement) else MUTED
static var _bold: FontVariation


static func mix(a: Color, b: Color, t: float) -> Color:
	return a.lerp(b, clampf(t, 0.0, 1.0))


static func font(bold := false) -> Font:
	if not bold:
		return ThemeDB.fallback_font
	if _bold == null:
		_bold = FontVariation.new()
		_bold.base_font = ThemeDB.fallback_font
		_bold.variation_embolden = 0.9
	return _bold


static func text(ci: CanvasItem, pos: Vector2, s: String, size: int, color: Color, align := "left",
		valign := "top", bold := false) -> void:
	var f := font(bold)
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
	## The one word for the latest hit ("Perfect", "Miss"...): pops in, then fades.
	if age < 0.0 or age > 0.7:
		return
	var style: Array = JUDGEMENT[judgement]
	var pop := 1.0 + 0.3 * maxf(0.0, 1.0 - age / 0.12)
	var alpha := 1.0 - clampf((age - 0.35) / 0.35, 0.0, 1.0)
	outlined(ci, pos - Vector2(0, age * 24.0), style[0], int(base_size * pop), Color(judgement_color(judgement), alpha))


static func early_late_label(ci: CanvasItem, pos: Vector2, offset: float, age: float) -> void:
	## "Early" or "Late" under the judgement word, for hits outside the Perfect window.
	if age < 0.0 or age > 0.7:
		return
	var alpha := 1.0 - clampf((age - 0.35) / 0.35, 0.0, 1.0)
	outlined(ci, pos + Vector2(0, 30) - Vector2(0, age * 24.0), "EARLY" if offset < 0.0 else "LATE", 15,
		Color(TEXT, 0.85 * alpha))
