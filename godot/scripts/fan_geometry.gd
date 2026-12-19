## The fan drum view: every drum and cymbal sits at the end of its own wedge-shaped
## lane, and the lanes spread out like a fan from a point above the screen.
##
## Pieces keep the kit's left-to-right order (Instruments.kit_map u) and depth:
## cymbals at the back sit higher (shorter lanes), drums at the front lower; the
## kick is dead centre at the bottom. Each piece owns an angular sector sized by
## KIT_WIDTHS, and both the piece and its lane stay inside that sector, so no lane
## ever passes over another piece.
extends RefCounted

const Instruments := preload("res://scripts/instruments.gd")

const HALF_SPAN := deg_to_rad(60.0)  ## the fan opens 60° to each side of straight down
const SQUASH := 0.8  ## pieces and notes are drawn as ellipses: a slightly tilted floor
const NEAR_REACH := 0.95  ## lane length (share of the fan's radius) for the front pieces
const FAR_REACH := 0.62  ## ... and for the back ones
const KICK_DEPTH := 0.45  ## the bass drum's shell, front to back, as a share of its width
const FIT := 0.9  ## a piece fills this share of its sector's width

var rect: Rect2
var apex: Vector2
var radius := 0.0  ## the fan's full radius in pixels
var lookahead := 2.4
var angle := {}  ## piece -> direction of its lane (0 = straight down, negative = left)
var half_sector := {}  ## piece -> half the angular width it owns
var reach := {}  ## piece -> distance from the apex to the piece's centre
var size := {}  ## piece -> the piece's radius in pixels
var spawn := {}  ## piece -> distance from the apex where its notes appear (the top edge)
static var mirrored := false  ## left-handed kit: the hi-hat on the right


func _init(area: Rect2, look := 2.4) -> void:
	rect = area
	lookahead = look
	apex = Vector2(area.get_center().x, area.position.y - area.size.y * 0.12)
	var order: Array = Instruments.kit_map.keys()
	order.sort_custom(func(a, b): return Instruments.kit_map[a][0] < Instruments.kit_map[b][0])
	# The kick points straight down; each side shares its 60° by the pieces' widths.
	var k := order.find("kick")
	var left := order.slice(0, k)
	var right := order.slice(k + 1)
	var kick_w: float = Instruments.KIT_WIDTHS["kick"] / 2.0
	_spread(left, kick_w, -1.0)
	_spread(right, kick_w, 1.0)
	if mirrored:
		for piece in angle:
			angle[piece] = -angle[piece]
	angle["kick"] = 0.0
	half_sector["kick"] = minf(_unit(left, kick_w), _unit(right, kick_w)) * kick_w
	# Distances as shares of the radius, then the largest radius that fits the area.
	var share := {}
	var size_share := {}
	for piece in order:
		var depth: float = Instruments.kit_map[piece][1]
		share[piece] = lerpf(NEAR_REACH, FAR_REACH, clampf((depth - 0.03) / 0.5, 0.0, 1.0))
		size_share[piece] = share[piece] * sin(half_sector[piece]) * FIT
		if piece == "kick":
			size_share[piece] = minf(size_share[piece], 0.11)
	var limit := INF
	for piece in order:
		var a: float = angle[piece]
		var down: float = share[piece] * cos(a) + size_share[piece] * SQUASH
		limit = minf(limit, (area.end.y - 6.0 - apex.y) / down)
		var side: float = share[piece] * absf(sin(a)) + size_share[piece]
		limit = minf(limit, (area.size.x / 2.0 - 12.0) / side)
	radius = limit
	for piece in order:
		reach[piece] = share[piece] * radius
		size[piece] = size_share[piece] * radius
		spawn[piece] = clampf((area.position.y - apex.y) / maxf(0.2, cos(angle[piece])), 0.0, reach[piece] * 0.5)


func _unit(pieces: Array, kick_w: float) -> float:
	var total := kick_w
	for p in pieces:
		total += Instruments.KIT_WIDTHS[p]
	return HALF_SPAN / total


func _spread(pieces: Array, kick_w: float, side: float) -> void:
	## Pieces listed from the kick outwards get sectors in order, after half the kick's.
	var unit := _unit(pieces, kick_w)
	var at := kick_w
	var outward := pieces.duplicate()
	if side < 0.0:
		outward.reverse()
	for p in outward:
		var w: float = Instruments.KIT_WIDTHS[p]
		angle[p] = side * (at + w / 2.0) * unit
		half_sector[p] = w / 2.0 * unit
		at += w


func along(piece: String, distance: float) -> Vector2:
	## The point `distance` pixels from the apex along the piece's lane.
	var a: float = angle[piece]
	return apex + Vector2(sin(a), cos(a)) * distance


func centre(piece: String) -> Vector2:
	return along(piece, reach[piece])


func disc(piece: String, scale := 1.0) -> Rect2:
	## The piece's ellipse (scale 1 = the piece itself).
	var r: float = size[piece] * scale
	var c := centre(piece)
	return Rect2(c.x - r, c.y - r * SQUASH, r * 2.0, r * 2.0 * SQUASH)


func lane_half_angle(piece: String) -> float:
	return asin(clampf(size[piece] * 0.95 / reach[piece], 0.0, 0.99))


func gate(piece: String) -> float:
	## Where the lane meets the piece: its near rim, as a distance from the apex. Notes land here.
	var r: float = size[piece]
	if piece == "kick":
		return reach[piece] - r * KICK_DEPTH
	var a: float = angle[piece]
	return reach[piece] - 1.0 / sqrt((sin(a) / r) ** 2 + (cos(a) / (r * SQUASH)) ** 2)


func distance_at(piece: String, dt: float) -> float:
	## Where a note `dt` seconds away sits on its lane: its front edge meets the rim at 0.
	var progress := 1.0 - dt / lookahead
	return lerpf(spawn[piece], gate(piece), progress)


func across(piece: String, u: float, distance: float) -> Vector2:
	## The point `u` of the way from the middle of the lane to its edge (-1..1), on an arc round the apex.
	var a: float = angle[piece] + u * lane_half_angle(piece)
	return apex + Vector2(sin(a), cos(a)) * distance


func arc(piece: String, distance: float, width := 1.0) -> PackedVector2Array:
	## A line across the lane, curved so every point is `distance` from the apex.
	var pts := PackedVector2Array()
	for i in 13:
		pts.append(across(piece, (i - 6) / 6.0 * width, distance))
	return pts


func piece_at(point: Vector2) -> String:
	## The piece under a touch, or "".
	for piece in size:
		var c := centre(piece)
		var r: float = size[piece] * 1.1
		var d := point - c
		if (d.x / r) ** 2 + (d.y / (r * SQUASH)) ** 2 <= 1.0:
			return piece
	return ""
