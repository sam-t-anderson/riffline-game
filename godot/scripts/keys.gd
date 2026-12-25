## A keyboard's keys, all the white ones in one go and all the black ones in another. Each is several shapes, and there can
## be 88 of them; only a few change from one picture to the next, though: the ones that are about to be played. So here a
## whole key is one shape, made once for its size, and what's sent is where each is and how it's lit
## (assets/shapes.gdshader mixes the colours). It looks exactly like the shapes it's made of (tests/check_shapes.gd).
##
## In a _draw() of a CanvasItem with Shapes.material(): begin(), light() for the keys that are lit, then draw().
extends RefCounted

const Shapes := preload("res://scripts/shapes.gd")
const FLOATS := 16  ## for each key (MultiMesh.buffer)

var _keys := [MultiMesh.new(), MultiMesh.new()]  ## white, black
var _data := [PackedFloat32Array(), PackedFloat32Array()]
var _at := {}  ## midi -> [which of the two, its place there, where it is]
var _lit := []  ## the ones that were lit last time
var _for := []


func _init() -> void:
	for keys: MultiMesh in _keys:
		keys.transform_format = MultiMesh.TRANSFORM_2D
		keys.use_colors = true
		keys.use_custom_data = true
		keys.custom_aabb = AABB(Vector3(-1e5, -1e5, -1), Vector3(2e5, 2e5, 2))


func begin(depends_on: Array, places: Callable) -> void:
	## `places` gives every key ([midi, whether it's black, its Rect2]), and is asked again when `depends_on` changes.
	if depends_on != _for:
		_for = depends_on
		_at.clear()
		_lit.clear()
		var all: Array = places.call()
		for black in 2:
			var these := all.filter(func(k: Array) -> bool: return int(k[1]) == black)
			var data := PackedFloat32Array()
			data.resize(these.size() * FLOATS)
			for i in these.size():
				_at[these[i][0]] = [black, i, these[i][2]]
				data[i * FLOATS] = 1.0
				data[i * FLOATS + 3] = these[i][2].position.x
				data[i * FLOATS + 5] = 1.0
				data[i * FLOATS + 7] = these[i][2].position.y
				data[i * FLOATS + 11] = 1.0
			_data[black] = data
			_keys[black].instance_count = 0
			_keys[black].mesh = _shape(these[0][2].size, black == 1) if not these.is_empty() else null
			_keys[black].instance_count = these.size()
	for midi in _lit:
		var at: Array = _at[midi]
		_data[at[0]][at[1] * FLOATS + 2] = 0.0
	_lit.clear()


func has(midi: int) -> bool:
	return _at.has(midi)


func place(midi: int) -> Rect2:
	return _at[midi][2]


func light(midi: int, color: Color, lit: float) -> void:
	## `lit` (0..1) in `color`.
	if not _at.has(midi):
		return
	var at: Array = _at[midi]
	var data: PackedFloat32Array = _data[at[0]]
	var k: int = at[1] * FLOATS
	data[k + 8] = color.r
	data[k + 9] = color.g
	data[k + 10] = color.b
	data[k + 2] = lit  # (not as the colour's alpha: that's how far the screen has faded in)
	_data[at[0]] = data
	_lit.append(midi)


func draw(ci: CanvasItem, black: bool) -> void:
	var keys: MultiMesh = _keys[int(black)]
	if keys.instance_count > 0:
		keys.buffer = _data[int(black)]
		ci.draw_multimesh(keys, null)


static func _shape(size: Vector2, black: bool) -> ArrayMesh:
	var points := PackedVector2Array()
	var which := PackedVector2Array()
	var triangles := PackedInt32Array()
	var box := func(r: Rect2, top: float, bottom: float) -> void:
		var from := points.size()
		points.append_array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
		which.append_array([Vector2(0, top), Vector2(0, top), Vector2(0, bottom), Vector2(0, bottom)])
		triangles.append_array([from, from + 1, from + 3, from + 1, from + 2, from + 3])  # (cut where draw.gd's shaded() is)
	if black:
		box.call(Rect2(Vector2.ZERO, size), 62.0, 63.0)
		box.call(Rect2(2, 2, size.x - 4, size.y * 0.1), 64.0, 64.0)
	else:
		box.call(Rect2(Vector2.ZERO, size), 60.0, 61.0)
		box.call(Rect2(size.x - 0.5, 0, 1, size.y), 65.0, 65.0)
		box.call(Rect2(0, size.y - 5, size.x, 5), 66.0, 66.0)
	box.call(Rect2(0, 0, size.x, 3), 67.0, 67.0)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = which
	arrays[Mesh.ARRAY_INDEX] = triangles
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
