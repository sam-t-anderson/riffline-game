## Perspective floor for the kit view: depth NEAR at the bottom, FAR at the top.
## Mirrors KitView in src/riffline/game/kit.py.
extends RefCounted

const Instruments := preload("res://scripts/instruments.gd")

const NEAR := -0.24
const FAR := 2.2
const CAMERA := 1.2  ## larger = flatter, more top-down

var rect: Rect2
var cx: float
var a: float
var horizon: float
var width: float
var speed: float  ## depth units per second
static var mirrored := false  ## left-handed kit: the hi-hat on the right


func _init(area: Rect2, lookahead: float) -> void:
	rect = area
	cx = area.get_center().x
	var top := area.position.y + 8.0
	var bottom := area.end.y - 4.0
	var a_near := 1.0 / (NEAR + CAMERA)
	var a_far := 1.0 / (FAR + CAMERA)
	a = (bottom - top) / (a_near - a_far)
	horizon = top - a * a_far
	width = minf(area.size.x * 0.8, (area.size.x - 60.0) / 1.3)
	speed = FAR / lookahead


func y(d: float) -> float:
	return horizon + a / (d + CAMERA)


func x(u: float, d: float) -> float:
	if mirrored:
		u = 1.0 - u
	return cx + (u - 0.5) * width * CAMERA / (d + CAMERA)


func point(u: float, d: float) -> Vector2:
	return Vector2(x(u, d), y(d))


func disc(u: float, d: float, r: float) -> Rect2:
	## Bounding box of a circle lying on the floor, seen in perspective.
	var x0 := x(u - r, d)
	var x1 := x(u + r, d)
	var y0 := y(d + r)
	var y1 := y(d - r)
	return Rect2(minf(x0, x1), y0, maxf(2.0, absf(x1 - x0)), maxf(2.0, y1 - y0))  # (mirrored, x0 is on the right)


func depth_of(piece: String, t: float, now: float) -> float:
	return float(Instruments.kit_map[piece][1]) + (t - now) * speed
