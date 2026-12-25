## A controller's 64 pads. Their lights ripple, so most of them look different in every picture; and each is five rounded
## boxes, every one of which would be a new shape for the graphics driver. So here a whole pad is one shape, made once
## for its size, and all 64 are drawn in one go: only their colours are sent (assets/shapes.gdshader mixes them). It
## looks exactly like the boxes it's made of (tests/check_shapes.gd). Their names are kept as drawn until one changes.
##
## Every frame: begin(), then light() and label() for each pad (counted row by row), and done(). Shown, it's a control
## in front of or behind what its parent draws; hidden, paint() draws the pads in the middle of it.
extends Control

const Unspoken := preload("res://scripts/unspoken.gd")
const D := preload("res://scripts/draw.gd")
const Shapes := preload("res://scripts/shapes.gd")
const COUNT := 64
const FLOATS := 16  ## for each pad (MultiMesh.buffer)
const CORNER := 8  ## a rounded corner's pieces (StyleBoxFlat.corner_detail)

var _pads := MultiMesh.new()
var _data := PackedFloat32Array()
var _rects: Array[Rect2] = []
var _for := []
var _shape_for := []
var _names: Array[Control] = []
var _named := []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	material = Shapes.material()
	_pads.transform_format = MultiMesh.TRANSFORM_2D
	_pads.use_colors = true
	_pads.use_custom_data = true
	_pads.custom_aabb = AABB(Vector3(-1e5, -1e5, -1), Vector3(2e5, 2e5, 2))
	_pads.instance_count = COUNT
	_data.resize(COUNT * FLOATS)
	_named.resize(COUNT)
	for i in COUNT:
		var name := Control.new()
		name.mouse_filter = Control.MOUSE_FILTER_IGNORE
		name.draw.connect(func(): _draw_name(name, i))
		name.set_script(Unspoken)
		add_child(name)
		_names.append(name)


func _notification(what: int) -> void:
	if what == NOTIFICATION_ACCESSIBILITY_UPDATE:
		Unspoken.hide(self)


func _draw() -> void:
	draw_multimesh(_pads, null)


func begin(depends_on: Array, place: Callable, radius: int) -> void:
	## `place` gives a pad's square (Vector2i(column, row), row 0 at the bottom), and is asked again when `depends_on`
	## changes. `radius`: how round its corners are.
	if depends_on != _for or D.on_text.is_valid():  # (the layout test wants to see every name again)
		_for = depends_on
		_named.fill(null)
		_rects.clear()
		for i in COUNT:
			var r: Rect2 = place.call(Vector2i(i % 8, i / 8))
			_rects.append(r)
			var k := i * FLOATS
			_data[k] = 1.0
			_data[k + 3] = r.position.x
			_data[k + 5] = 1.0
			_data[k + 7] = r.position.y
	var soft := 1.0 / maxf(0.01, get_viewport().get_oversampling())  # a box's soft edge is one of the screen's own pixels wide
	var shape_for := [_rects[0].size, radius, soft]
	if shape_for != _shape_for:
		_shape_for = shape_for
		_pads.mesh = _shape(_rects[0].size, radius, soft)
		queue_redraw()


func light(i: int, color: Color, lit: float, pressed: bool, bar := Color.TRANSPARENT) -> void:
	## `lit` (0..1) in `color`; `bar`: the colour of the line along its bottom, if it has one.
	var k := i * FLOATS
	_data[k + 8] = color.r
	_data[k + 9] = color.g
	_data[k + 10] = color.b
	_data[k + 11] = 1.0
	_data[k + 2] = lit  # (not as the colour's alpha: that's how far the screen has faded in)
	_data[k + 12] = bar.r
	_data[k + 13] = bar.g
	_data[k + 14] = bar.b
	_data[k + 15] = float(pressed) + (2.0 if bar.a > 0.0 else 0.0)


func label(i: int, text: String, px_size: int, color: Color) -> void:
	var what := [text, px_size, color]
	if _named[i] != what:
		_named[i] = what
		_names[i].queue_redraw()


func done() -> void:
	_pads.buffer = _data


func paint(ci: CanvasItem) -> void:
	## Draws them on `ci`, which needs Shapes.material(), as they are now (after done()).
	ci.draw_multimesh(_pads, null)
	for i in COUNT:
		_draw_name(ci, i)


func _draw_name(ci: CanvasItem, i: int) -> void:
	if _named[i] != null and _named[i][0] != "":
		D.text(ci, _rects[i].get_center(), _named[i][0], _named[i][1], _named[i][2], "center", "middle", false, D.condensed())


# ---- the shape: what StyleBoxFlat makes of the same boxes ---------------------------------------

class Parts:
	var points := PackedVector2Array()
	var which := PackedVector2Array()
	var triangles := PackedInt32Array()

	func round_points(r: Rect2, radius: float) -> PackedVector2Array:
		var out := PackedVector2Array()
		var middles := [r.position + Vector2(radius, radius), Vector2(r.end.x - radius, r.position.y + radius),
			r.end - Vector2(radius, radius), Vector2(r.position.x + radius, r.end.y - radius)]
		for corner in 4:
			for i in CORNER + 1:
				var a := (corner + i / float(CORNER)) * PI / 2.0 + PI
				out.append(middles[corner] + Vector2(cos(a), sin(a)) * radius)
		return out

	func fill(part: int, line: PackedVector2Array) -> void:
		var from := points.size()
		var last := line.size() - 1
		points.append_array(line)
		for i in line.size():
			which.append(Vector2(part, 31))
		for i in line.size() / 2 - 1:
			triangles.append_array([from + i, from + last - i - 1, from + i + 1, from + i, from + last - i, from + last - i - 1])

	func ring(part: int, inner: PackedVector2Array, inner_kind: float, outer: PackedVector2Array, outer_kind: float) -> void:
		var from := points.size()
		var n := inner.size() * 2
		for i in inner.size():
			points.append(inner[i])
			points.append(outer[i])
			which.append(Vector2(part, 30 + inner_kind))
			which.append(Vector2(part, 30 + outer_kind))
		for i in n:
			triangles.append_array([from + i, from + (i + 2) % n, from + (i + 1) % n])

	func box(part: int, r: Rect2, radius: float, soft: float) -> void:
		var corner := minf(radius, (minf(r.size.x, r.size.y) - soft * 2.0) / 2.0)
		var inner := round_points(r.grow(-soft / 2.0), maxf(0.0, corner - soft / 2.0))
		fill(part, inner)
		ring(part, inner, 1, round_points(r.grow(soft / 2.0), corner + soft / 2.0), 0)

	func outline(part: int, r: Rect2, radius: float, wide: float, soft: float) -> void:
		var corner := minf(radius, (minf(r.size.x, r.size.y) - soft * 2.0) / 2.0)
		var line := func(shrunk: float) -> PackedVector2Array: return round_points(r.grow(-shrunk), maxf(0.0, corner + soft - shrunk))
		var outside: PackedVector2Array = line.call(soft / 2.0)
		var inside: PackedVector2Array = line.call(wide - soft / 2.0)
		ring(part, inside, 1, outside, 1)
		ring(part, line.call(wide + soft / 2.0), -1, inside, 1)
		ring(part, outside, 1, line.call(-soft / 2.0), 0)


static func _shape(size: Vector2, radius: int, soft: float) -> ArrayMesh:
	var r := Rect2(Vector2.ZERO, size)
	var parts := Parts.new()
	parts.box(0, r.grow(2), radius + 2, soft)
	parts.box(1, r.grow(size.x * 0.14), radius + 8, soft)
	parts.box(2, r, radius, soft)
	parts.box(3, Rect2(Vector2.ZERO, Vector2(size.x, size.y * 0.9)), radius, soft)
	parts.outline(4, r, radius, 1, soft)
	parts.outline(5, r, radius, 3, soft)
	var from := parts.points.size()
	for corner in [Vector2(8, size.y - 8), Vector2(size.x - 8, size.y - 8), Vector2(size.x - 8, size.y - 5), Vector2(8, size.y - 5)]:
		parts.points.append(corner)
		parts.which.append(Vector2(6, 31))
	parts.triangles.append_array([from, from + 1, from + 2, from, from + 2, from + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = parts.points
	arrays[Mesh.ARRAY_TEX_UV] = parts.which
	arrays[Mesh.ARRAY_INDEX] = parts.triangles
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
