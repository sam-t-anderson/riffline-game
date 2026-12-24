## Circles and smooth lines, many at a time: drums, drum notes, the flash of a hit, the lines across a lane. They look
## exactly like the engine's own (tests/check_shapes.gd compares them pixel by pixel). But for each of those the graphics
## driver makes up to four new shapes every frame, and a drum screen has over a hundred of them: that's what kept
## phones busy. Here there are two shapes, made once, and a shader (assets/shapes.gdshader) that puts them in place, so
## all the circles between two other things are drawn in one go, and so are all the lines. The highway's notes (draw.gd's
## gem: two rounded boxes each) and the tails of the long ones have a shape each, too.
##
## The CanvasItem needs `material()`. In its _draw(): begin(), then as many shapes as wanted, and flush() before anything
## else is drawn over them. Text on them (draw.gd's text() with these `shapes`) waits until something would go over it, so
## that the notes before and after a note's name can still be drawn in one go.
extends RefCounted

const MOST := 96  ## points round a circle, at most
const FLOATS := 16  ## for each one (MultiMesh.buffer)
const CORNER := 8  ## a rounded corner's pieces (StyleBoxFlat.corner_detail)
enum { CIRCLES, LINES, GEMS, TAILS }

static var _meshes := {}
static var _material: ShaderMaterial

var _on: CanvasItem
var _kind := CIRCLES
var _batches := [[], [], [], []]  ## MultiMeshes of each kind
var _used := [0, 0, 0, 0]
var _soft := 1.0  ## how wide a box's soft edge is
var _data := PackedFloat32Array()
var _count := 0
var _words := []  ## for over the shapes so far: [where it is, then what draw_string gets]


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load("res://assets/shapes.gdshader")
	return _material


static func _mesh(kind: int, soft: float) -> ArrayMesh:
	var key := [kind, soft] if kind == GEMS else [kind]
	if not _meshes.has(key):
		match kind:
			CIRCLES: _meshes[key] = _circle()
			LINES: _meshes[key] = _line()
			GEMS: _meshes[key] = _gem(soft)
			TAILS: _meshes[key] = _tail()
	return _meshes[key]


static func _made(points: PackedVector2Array, which: PackedVector2Array, alphas: PackedFloat32Array, indices: PackedInt32Array) -> ArrayMesh:
	var colors := PackedColorArray()
	for a in alphas:
		colors.append(Color(1, 1, 1, a))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = which
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _circle() -> ArrayMesh:
	## Five lines of points: the filled part's edge, then the line's soft outside, its two sides and its soft inside.
	var points := PackedVector2Array()
	var which := PackedVector2Array()
	var alphas := PackedFloat32Array()
	var indices := PackedInt32Array()
	for line in 5:
		for i in MOST + 1:
			points.append(Vector2.from_angle(TAU * i / MOST))
			which.append(Vector2(i, 10 + line))
			alphas.append(0.0 if line in [1, 4] else 1.0)
	for i in range(1, MOST - 1):
		indices.append_array([0, i, i + 1])
	for line in [2, 1, 3]:  # the line itself, then its soft sides
		for i in MOST:
			var a: int = line * (MOST + 1) + i
			var b := a + MOST + 1
			indices.append_array([a, b, a + 1, b, b + 1, a + 1])
	return _made(points, which, alphas, indices)


static func _line() -> ArrayMesh:
	## Thirteen points along it, in three strips: the line itself, then its soft sides; each with a soft end.
	var points := PackedVector2Array()
	var which := PackedVector2Array()
	var alphas := PackedFloat32Array()
	var indices := PackedInt32Array()
	for strip in [[], [1.0], [-1.0]]:
		var from := points.size()
		var row := func(i: int, end: int, soft: float) -> void:
			for k in 2:
				points.append(Vector2(1.0 - 2.0 * k, 0.0) if strip.is_empty() else Vector2(strip[0], k))
				which.append(Vector2(i, 21 + end))
				alphas.append(0.0 if soft == 0.0 or (k == 1 and not strip.is_empty()) else 1.0)
		row.call(0, -1, 0.0)
		for i in 13:
			row.call(i, 0, 1.0)
		if strip.is_empty():
			row.call(12, 1, 0.0)
		else:  # (the corner is cut from the line's own corner)
			for p in [[0.0, 0, 1.0], [1.0, 1, 0.0], [0.0, 1, 0.0]]:
				points.append(Vector2(strip[0], p[0]))
				which.append(Vector2(12, 21 + p[1]))
				alphas.append(p[2])
		for k in range(from, points.size() - 2):
			indices.append_array([k, k + 1, k + 2])
	return _made(points, which, alphas, indices)


static func _gem(soft: float) -> ArrayMesh:
	## The two boxes as StyleBoxFlat makes them, each of lines of points round the note. The gap: 0 where it's solid, 1 its
	## soft outside. The note: 2 the inside's edge, 3 and 4 the rim's inner edge, 5 and 6 its outer one.
	var points := PackedVector2Array()
	var which := PackedVector2Array()
	var alphas := PackedFloat32Array()
	var indices := PackedInt32Array()
	var round := 4 * (CORNER + 1)
	for line in 7:
		for i in round:
			points.append(Vector2.from_angle((i / (CORNER + 1) + (i % (CORNER + 1)) / float(CORNER)) * PI / 2.0 + PI))
			which.append(Vector2(i / (CORNER + 1) * 16.0 + soft, 40 + line))
			alphas.append(1.0)
	var fill := func(line: int) -> void:
		var from := line * round
		for i in round / 2 - 1:
			indices.append_array([from + i, from + round - i - 2, from + i + 1, from + i, from + round - i - 1, from + round - i - 2])
	var ring := func(inner: int, outer: int) -> void:
		var at := func(i: int) -> int: return (outer if i % 2 else inner) * round + i % (round * 2) / 2
		for i in round * 2:
			indices.append_array([at.call(i), at.call(i + 2), at.call(i + 1)])
	fill.call(0)
	ring.call(0, 1)
	fill.call(2)
	for pair in [[3, 5], [4, 3], [5, 6]]:
		ring.call(pair[0], pair[1])
	return _made(points, which, alphas, indices)


static func _tail() -> ArrayMesh:
	## Its light, then the tail itself: four corners each, cut into triangles where draw_polygon cuts them.
	var points := PackedVector2Array()
	var which := PackedVector2Array()
	for part in 2:
		for corner in [Vector2(-1, 0), Vector2(-1, 1), Vector2(1, 1), Vector2(1, 0)]:
			points.append(corner)
			which.append(Vector2(0, 50 + part))
	return _made(points, which, PackedFloat32Array([1, 1, 1, 1, 1, 1, 1, 1]), PackedInt32Array([0, 1, 3, 1, 2, 3, 4, 5, 7, 5, 6, 7]))


func begin(ci: CanvasItem) -> void:
	_on = ci
	_used.fill(0)
	_count = 0
	_words.clear()
	_soft = 1.0 / maxf(0.01, ci.get_viewport().get_oversampling())  # one of the screen's own pixels


func fill(rect: Rect2, color: Color) -> void:
	## An ellipse filling `rect`, with a smooth edge unless it's faint.
	if rect.size.x >= 1.0 and rect.size.y >= 1.0:
		_ellipse(rect, color, 1.0 if color.a > 0.25 else 0.0, 1000.0 + _points(rect))


func stroke(rect: Rect2, color: Color, width := 2.0) -> void:
	## Its outline.
	if rect.size.x >= 1.0 and rect.size.y >= 1.0:
		_ellipse(rect, color, width, _points(rect))


func dot(at: Vector2, r: float, color: Color) -> void:
	## A plain filled circle (what draw_circle draws).
	_ellipse(Rect2(at.x - r, at.y - r, r * 2.0, r * 2.0), color, 0.0, 1064.0)


func disc(at: Vector2, r: float, color: Color) -> void:
	## A filled circle with a smooth edge (what draw_circle draws when it's antialiased).
	r -= 0.3125
	_ellipse(Rect2(at.x - r, at.y - r, r * 2.0, r * 2.0), color, -1.0, 1064.0)


func ring(at: Vector2, r: float, color: Color, width: float, corners: int) -> void:
	## A circle's outline (what draw_arc draws, all the way round, with one point more than `corners`).
	_ellipse(Rect2(at.x - r, at.y - r, r * 2.0, r * 2.0), color, width, corners)


func words(where: Rect2, font: Font, at: Vector2, text: String, size: int, color: Color) -> void:
	## Text for over the shapes so far (draw.gd's text() works out where).
	_words.append([where, font, at, text, size, color])


func line(a: Vector2, b: Vector2, color: Color, width: float, at_a := 1.0, at_b := 1.0) -> void:
	## A straight line, `at_a` and `at_b` times as strong as `color` at its ends.
	var way := b - a
	var long := way.length()
	if long <= 0.0:
		return
	if not _words.is_empty():
		flush()
	var k := _next(LINES)
	_data[k] = way.x
	_data[k + 1] = way.y / long
	_data[k + 3] = a.x
	_data[k + 4] = way.y
	_data[k + 5] = -way.x / long
	_data[k + 7] = a.y
	_tint(k, color)
	_data[k + 12] = long
	_data[k + 13] = at_a
	_data[k + 14] = at_b
	_data[k + 15] = -width


func arc(middle: Vector2, angle: float, half: float, distance: float, color: Color, width: float) -> void:
	## A line of thirteen points across a lane, all `distance` from `middle`, from `half` before `angle` to `half` after it
	## (0 is straight down).
	if not _words.is_empty():
		flush()
	var k := _next(LINES)
	var c := cos(angle) * distance
	var s := sin(angle) * distance
	_data[k] = c
	_data[k + 1] = s
	_data[k + 3] = middle.x
	_data[k + 4] = -s
	_data[k + 5] = c
	_data[k + 7] = middle.y
	_tint(k, color)
	var most := snappedf(half, 0.0078125)
	_data[k + 12] = most
	_data[k + 13] = half - most
	_data[k + 14] = distance
	_data[k + 15] = width


func gem(rect: Rect2, color: Color, radius: float, rim: int, fade: float) -> void:
	## A note on the highway (draw.gd's gem), `radius` round at its corners, `rim` wide at its edge.
	if not _words.is_empty():
		_over_words(rect.grow(3.0))
	var k := _next(GEMS)
	var w := rect.size.x
	var h := rect.size.y
	_data[k] = w
	_data[k + 1] = 0.0
	_data[k + 2] = 1.0  # (the engine has no use for this place and the one four on: the shader gets them exactly as they are)
	_data[k + 3] = rect.position.x + w * 0.5
	_data[k + 4] = 0.0
	_data[k + 5] = h
	_data[k + 6] = 0.0
	_data[k + 7] = rect.position.y + h * 0.5
	_data[k + 8] = color.r
	_data[k + 9] = color.g
	_data[k + 10] = color.b
	_data[k + 11] = fade
	_data[k + 12] = radius
	_data[k + 13] = rim


func tail(near: Vector2, far: Vector2, half: float, half_far: float, color: Color, held: bool) -> void:
	## A long note's tail, `half` and `half_far` wide either side of its middle at its two ends.
	if not _words.is_empty():
		flush()
	var k := _next(TAILS)
	_data[k] = half
	_data[k + 1] = far.x - near.x
	_data[k + 2] = half_far
	_data[k + 3] = near.x
	_data[k + 4] = 0.0
	_data[k + 5] = far.y - near.y
	_data[k + 6] = 0.0
	_data[k + 7] = near.y
	_tint(k, color)
	_data[k + 12] = float(held)


func flush() -> void:
	## Draws what has been added so far.
	_draw_shapes()
	for w in _words:
		_on.draw_string(w[1], w[2], w[3], HORIZONTAL_ALIGNMENT_LEFT, -1, w[4], w[5])
	_words.clear()


func _over_words(rect: Rect2) -> void:
	## Something new comes to `rect`: any words there first.
	for w in _words:
		if rect.intersects(w[0]):
			flush()
			return


func _draw_shapes() -> void:
	if _count == 0:
		return
	var made: Array = _batches[_kind]
	if _used[_kind] == made.size():
		var fresh := MultiMesh.new()
		fresh.transform_format = MultiMesh.TRANSFORM_2D
		fresh.use_colors = true
		fresh.use_custom_data = true
		fresh.custom_aabb = AABB(Vector3(-1e5, -1e5, -1), Vector3(2e5, 2e5, 2))  # (or it would be worked out every time)
		made.append(fresh)
	var batch: MultiMesh = made[_used[_kind]]
	batch.mesh = _mesh(_kind, _soft)  # (the same one again: nothing happens)
	_used[_kind] += 1
	var room := _data.size() / FLOATS
	if batch.instance_count != room:
		batch.instance_count = room
	batch.buffer = _data
	batch.visible_instance_count = _count
	_on.draw_multimesh(batch, null)
	_count = 0


static func _points(rect: Rect2) -> float:
	return snappedi(clampi(int((rect.size.x + rect.size.y) * 0.3), 12, MOST), 4)  # within 0.1 px of round


func _next(kind: int) -> int:
	if kind != _kind:
		_draw_shapes()
		_kind = kind
	var k := _count * FLOATS
	if k >= _data.size():
		_data.resize(maxi(32 * FLOATS, k * 2))
	_count += 1
	return k


func _tint(k: int, color: Color) -> void:
	_data[k + 8] = color.r
	_data[k + 9] = color.g
	_data[k + 10] = color.b
	_data[k + 11] = color.a


func _ellipse(rect: Rect2, color: Color, width: float, points: float) -> void:
	if not _words.is_empty():
		_over_words(rect.grow(absf(width) + 2.0))
	var k := _next(CIRCLES)
	var x := rect.size.x * 0.5
	var y := rect.size.y * 0.5
	_data[k] = x
	_data[k + 1] = 0.0
	_data[k + 3] = rect.position.x + x
	_data[k + 4] = 0.0
	_data[k + 5] = y
	_data[k + 7] = rect.position.y + y
	_tint(k, color)
	_data[k + 12] = x
	_data[k + 13] = y
	_data[k + 14] = width
	_data[k + 15] = points
