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

static var _box: StyleBoxFlat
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


static func ellipse(rect: Rect2, segments := 40) -> PackedVector2Array:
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
	ci.draw_colored_polygon(ellipse(rect), color)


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
