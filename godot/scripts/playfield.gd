## The play area: note highway, the instrument under it, the kit view and the HUD.
## Mirrors src/riffline/game/render.py and kit.py.
extends Control

const Unspoken := preload("res://scripts/unspoken.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Lyrics := preload("res://scripts/lyrics.gd")
const D := preload("res://scripts/draw.gd")
const KitGeometry := preload("res://scripts/kit_geometry.gd")
const FanGeometry := preload("res://scripts/fan_geometry.gd")
const Songs := preload("res://scripts/songs.gd")
const StageFx := preload("res://scripts/stage_fx.gd")
const Words := preload("res://scripts/words.gd")
const Shapes := preload("res://scripts/shapes.gd")
const Pads := preload("res://scripts/pads.gd")
const Keys := preload("res://scripts/keys.gd")
const Layer := preload("res://scripts/layer.gd")

## Set by the play screen every frame.
var scene := {}
var layout := {}

# Projector state (lanes highway).
var _hit_y := 0.0
var _top_y := 0.0
var _cx := 0.0
var _width := 0.0
var _p := 0.0
var _lookahead := 2.4

# The score display's animation.
var _score_shown := 0.0
var _level_shown := 1
var _level_since := 9.0

var _shapes := Shapes.new()  ## circles and lines, many at a time
# What's drawn on controls of its own, back to front. The highway itself is drawn between the first two.
var _road := Layer.new()  ## the straight road (behind the rest)
var _still := Layer.new()  ## the instrument under it: what doesn't change
var _lit := Layer.new()  ## the next notes on it
var _names := Layer.new()  ## what's written on its keys
var _hud := Layer.new()  ## the score and the rest along the top
var _top := Layer.new()  ## what comes over everything
var _keys := Keys.new()
var _pads: Pads  ## the 64 pads, where there are any
var _pads_shown := false
var _fan: FanGeometry  ## as long as nothing it depends on changes
var _fan_for := []
var _fan_bands := {}  ## the lanes' faint light: points, triangles, colours, and what the colours are for


func _init() -> void:
	material = Shapes.material()
	_road.show_behind_parent = true
	for layer: Layer in [_road, _still, _lit, _names, _hud, _top]:
		add_child(layer)


# ---- layouts ------------------------------------------------------------------------------


func _notification(what: int) -> void:
	if what == NOTIFICATION_ACCESSIBILITY_UPDATE:
		Unspoken.picture(self)  # (for a screen reader)

static func make_layout(play_as: String, mode: String, targets: Array, tuning: Dictionary, keyboard: Vector2i,
		flats: bool, drum_style: String, lefty := false, other := []) -> Dictionary:
	## `other`: vocals, the notes of the voice beside yours, which need room too.
	var l := _layout(play_as, mode, targets, tuning, keyboard, flats, drum_style, other)
	# Left-handed: strings, frets and drum lanes mirror (the fan and kit views mirror as they're drawn).
	# Keyboards never do: a piano is the same for everyone.
	if lefty and l["kind"] in ["strings", "frets", "drums", "buttons"]:
		for lane in l["lanes"]:
			lane["x"] = 1.0 - lane["x"] - lane["w"]
	l["lefty"] = lefty and play_as != "keys"
	return l


static func keys_shown(targets: Array, keyboard: Vector2i) -> Vector2i:
	## The part of the player's keyboard that these notes need, with a whole tone to spare on each side and at least two
	## octaves: all 61 or 88 keys side by side make lanes too thin to tell apart. C's keep their octave numbers.
	var low := 999
	var high := -1
	for t in targets:
		for p in t["parts"]:
			low = mini(low, p["midi"])
			high = maxi(high, p["midi"])
	if high < 0:
		return keyboard
	low -= 2
	high += 2
	var spare := maxi(0, 24 - (high - low))
	low -= spare / 2
	high += spare - spare / 2
	low += maxi(0, keyboard.x - low)
	high -= maxi(0, high - keyboard.y)
	if high - low < 24:  # at an end of the keyboard: the rest on the other side
		low = maxi(keyboard.x, high - 24)
		high = mini(keyboard.y, low + 24)
	return Vector2i(low, high)


static func _layout(play_as: String, mode: String, targets: Array, tuning: Dictionary, keyboard: Vector2i,
		flats: bool, drum_style: String, other: Array) -> Dictionary:
	var l := {"kind": "", "lanes": [], "allow_perspective": true, "kick_bar": false, "margin": 160, "mode": mode,
		"flats": flats, "tuning": tuning, "index": {}}
	if play_as == "vocals":
		# A pitch track: the song's range with a little room, at least an octave.
		var lo := 128
		var hi := 0
		for m in targets.map(func(t): return int(t["parts"][0]["midi"])) + other.map(func(n): return int(n["midi"])):
			lo = mini(lo, m)
			hi = maxi(hi, m)
		if lo > hi:
			lo = 57
			hi = 69
		lo -= 2
		hi += 2
		while hi - lo < 12:
			lo -= 1
			hi += 1
		l["kind"] = "vocals"
		l["allow_perspective"] = false
		l["pitched"] = targets.is_empty() or targets.any(func(t): return t["kind"] != "spoken")  # or all rap
		l["low"] = lo
		l["high"] = hi
		return l
	if play_as == "drums" and (drum_style == "kit" or drum_style == "fan"):
		l["kind"] = drum_style
		for lane in Instruments.DRUM_LANES:
			l["index"][lane["id"]] = l["lanes"].size()
			l["lanes"].append({"x": 0.0, "w": 0.0, "label": Words.t(lane["label"]),
				"color": Instruments.drum_lane(lane["id"])["color"], "key": lane["id"]})
		return l
	if play_as == "drums" or play_as == "pads":
		var kick_bar := drum_style == "lanes-bar" or play_as == "pads"
		var pieces := []
		for lane in Instruments.DRUM_LANES:
			if not (kick_bar and lane["id"] == "kick"):
				pieces.append(lane)
		var total := 0.0
		for lane in pieces:
			total += Instruments.KIT_WIDTHS[lane["id"]] if play_as == "drums" else 1.0
		var x := 0.0
		for lane in pieces:
			var w: float = (Instruments.KIT_WIDTHS[lane["id"]] if play_as == "drums" else 1.0) / total
			l["index"][lane["id"]] = l["lanes"].size()
			l["lanes"].append({"x": x, "w": w, "label": Words.t(lane["label"]),
				"color": Instruments.drum_lane(lane["id"])["color"], "key": lane["id"]})
			x += w
		l["kind"] = "drums"
		l["kick_bar"] = kick_bar
		l["allow_perspective"] = play_as == "drums"
		return l
	if play_as == "keys":
		var keys := Instruments.keyboard_geometry(keyboard.x, keyboard.y)
		for k in keys:
			l["index"][k["midi"]] = l["lanes"].size()
			l["lanes"].append({"x": k["x"], "w": k["w"], "label": "" if k["black"] else Instruments.pc_name(k["midi"], flats),
				"color": Color.WHITE, "dark": k["black"], "midi": k["midi"]})
		l["kind"] = "keys"
		l["allow_perspective"] = false
		l["margin"] = 150
		l["key_range"] = Vector2i(keys[0]["midi"], keys[-1]["midi"])
		return l
	if tuning.get("buttons", false):  # a game controller's frets: always all five, so that they stay where they are
		l["kind"] = "buttons"
		for i in Instruments.BUTTON_LANES.size():
			var button: Dictionary = Instruments.BUTTON_LANES[i]
			l["index"][button["id"]] = i
			l["lanes"].append({"x": i / 5.0, "w": 1.0 / 5.0, "label": Words.t(button["label"]), "color": button["color"], "key": button["id"],
				"mark": button["mark"]})
		return l
	var strings: Array = tuning["strings"]
	if mode == "names":
		l["kind"] = "strings"
		for i in strings.size():
			l["lanes"].append({"x": float(i) / strings.size(), "w": 1.0 / strings.size(),
				"label": Words.t("%s string") % Instruments.string_name(tuning, i, flats),
				"short": Instruments.string_name(tuning, i, flats), "color": Instruments.string_color(i, int(tuning.get("low_extra", 0)))})
		return l
	var highest := 12
	for t in targets:
		for p in t["parts"]:
			highest = maxi(highest, p["fret"] + 1)
	var count := mini(24, highest) + 1
	l["kind"] = "frets"
	l["fret_hi"] = count - 1
	for i in count:
		l["lanes"].append({"x": float(i) / count, "w": 1.0 / count, "label": str(i), "color": Color8(200, 200, 210),
			"dark": i % 2 == 1})
	return l


func lane_of(part: Dictionary) -> int:
	match layout["kind"]:
		"padkit":
			return layout["index"].get(part["lane"], -2)
		"buttons":
			return layout["index"].get(part["lane"], -2)
		"kit", "fan", "drums":
			if layout["kick_bar"] and part["lane"] == "kick":
				return -1
			return layout["index"].get(part["lane"], -2)
		"keys":
			return layout["index"].get(part["midi"], -2)
		"strings":
			return part["string"] if part["string"] >= 0 else -2
		"frets":
			return part["fret"] if part["fret"] >= 0 and part["fret"] < layout["lanes"].size() else -2
	return -2


func color_of(part: Dictionary) -> Color:
	match layout["kind"]:
		"padkit":
			var i: int = layout["index"].get(part["lane"], -1)
			return layout["lanes"][i]["color"] if i >= 0 else D.ACCENT
		"kit", "fan", "drums":
			return Instruments.drum_lane(part["lane"])["color"]
		"buttons":
			return Instruments.button_lane(part["lane"])["color"]
		"keys":  # by hand: left teal, right orange
			return Color8(46, 211, 183) if part.get("hand", "L" if part["midi"] < 60 else "R") == "L" else Color8(255, 159, 67)
		"vocals":
			return D.judgement_color("perfect")
	return Instruments.string_color(maxi(0, part["string"]), int(layout.get("tuning", {}).get("low_extra", 0)))


func text_of(part: Dictionary) -> String:
	match layout["kind"]:
		"strings":
			return Instruments.pc_name(part["midi"], layout["flats"])
		"frets":
			return str(layout["tuning"]["strings"].size() - part["string"]) if part["string"] >= 0 else ""
		"keys":
			return Instruments.pc_name(part["midi"], layout["flats"]) if layout["mode"] == "names" else ""
	return ""


# ---- projection -----------------------------------------------------------------------------

func _setup_projector(rect: Rect2, perspective: bool, lookahead: float, margin: float) -> void:
	_lookahead = lookahead
	_hit_y = rect.end.y - 6.0
	_top_y = rect.position.y + 8.0
	_cx = rect.get_center().x
	_width = minf(rect.size.x - margin, rect.size.x * 0.6) if perspective else rect.size.x - margin
	_p = 2.4 if perspective else 0.0


func depth(dt: float) -> float:
	return dt / _lookahead


func scale_at(z: float) -> float:
	return 1.0 / (1.0 + _p * maxf(z, -0.2))


func py(z: float) -> float:
	if _p == 0.0:
		return _hit_y - (_hit_y - _top_y) * z
	return _hit_y - (_hit_y - _top_y) * ((1.0 - scale_at(z)) / (1.0 - 1.0 / (1.0 + _p)))


func px(u: float, z: float) -> float:
	return _cx + (u - 0.5) * _width * scale_at(z)


func pquad(u0: float, u1: float, z0: float, z1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(px(u0, z0), py(z0)), Vector2(px(u0, z1), py(z1)),
		Vector2(px(u1, z1), py(z1)), Vector2(px(u1, z0), py(z0))])


# ---- drawing -----------------------------------------------------------------------------------

func _process(delta: float) -> void:
	_animate_hud(delta)
	queue_redraw()


func _draw() -> void:
	if scene.is_empty() or layout.is_empty():
		return
	_shapes.begin(self)
	_pads_shown = false
	if layout["kind"] == "kit":
		_draw_kit(drum_area())
	elif layout["kind"] == "fan":
		_draw_fan(drum_area())
	elif layout["kind"] == "padkit":
		_draw_padkit(drum_area())
	elif layout["kind"] == "vocals":
		_draw_vocals()
	else:
		_project()
		var drums_first: bool = layout["kind"] == "drums"  # notes land on the line: over the drums below it
		if drums_first:
			_draw_instrument(instrument_rect())
		_draw_highway()
		if not drums_first:
			_layer_instrument()
	if not scene.get("no_hud", false):
		if not layered():
			_draw_progress(self, _shapes)
			_shapes.flush()
		_hud.keep(_hud_says(), _draw_hud)
		if scene.get("meter", -1.0) >= 0.0 or not scene.get("callout", {}).is_empty():
			_top.always(_draw_top)
	for layer: Layer in [_road, _still, _lit, _names, _hud, _top]:
		layer.done()
	if _pads and _pads.visible != _pads_shown:
		_pads.visible = _pads_shown


func layered() -> bool:
	## Whether the instrument is on layers over the highway (the drums are under it, or are the highway).
	return layout["kind"] in ["strings", "frets", "keys", "buttons"]


func hud_height() -> float:
	## What the score display needs along the top (nothing where there isn't one).
	return 16.0 if scene.get("no_hud", false) else 76.0


func _project() -> void:
	## The highway's projection for the current size and scene (also what places the keys).
	var top := hud_height()
	var hw_rect := Rect2(0, top, size.x, instrument_rect().position.y - 6 - top)
	_setup_projector(hw_rect, scene.get("perspective", false) and layout.get("allow_perspective", false),
		scene.get("lookahead", 2.4), layout.get("margin", 0.0))
	if layout["kind"] == "buttons":  # five lanes right across a wide screen would be too far apart to read together
		_width = minf(_width, 640.0)


func instrument_rect() -> Rect2:
	## Where the instrument (keyboard, neck, drum lanes' targets) is drawn under the highway.
	var big: bool = scene.get("mode", "") == "diagram" and scene.get("play_as", "") in ["drums", "pads"]
	var inst_h := size.y * (0.34 if big else 0.24)
	return Rect2(0, size.y - inst_h - 34 + 6, size.x, inst_h)


func key_rects() -> Dictionary:
	## midi -> the drawn key's rectangle, for tapping (empty when no keyboard is drawn).
	if layout.get("kind", "") != "keys" or scene.get("mode", "") == "names":
		return {}
	_project()
	var rect := instrument_rect()
	var top := rect.position.y + 4
	var bottom := rect.end.y - 6
	var kr: Vector2i = layout["key_range"]
	var out := {}
	for k in Instruments.keyboard_geometry(kr.x, kr.y):
		var x := px(k["x"], 0)
		out[k["midi"]] = Rect2(x, top, px(k["x"] + k["w"], 0) - x, (bottom - top) * (0.62 if k["black"] else 1.0))
	return out


func key_at(point: Vector2) -> int:
	## The key under a point (black keys first: they sit on top of the white ones), or -1.
	var rects := key_rects()
	for black in [true, false]:
		for midi in rects:
			if Instruments.is_black(midi) == black and rects[midi].has_point(point):
				return midi
	return -1


func key_spot(midi: int) -> Vector2:
	## Where to tap a key: a black key's middle, a white key's lower part (clear of the black keys).
	var r: Rect2 = key_rects().get(midi, Rect2())
	if r.size == Vector2.ZERO:
		return Vector2(-1, -1)
	return Vector2(r.get_center().x, r.position.y + r.size.y * (0.5 if Instruments.is_black(midi) else 0.82))


func _visible(start: float, end: float) -> Array:
	## The notes sounding between two times. Only looks near them: songs have thousands of notes.
	var targets: Array = scene["targets"]
	var out := []
	var i := targets.bsearch_custom(start - _longest(targets), func(t, time) -> bool: return t["t"] < time)
	while i < targets.size() and targets[i]["t"] <= end:
		if targets[i]["t"] + targets[i]["d"] >= start:
			out.append(targets[i])
		i += 1
	return out


var _measured := []  ## the targets _longest was worked out for
var _longest_note := 0.0


func _longest(targets: Array) -> float:
	## The longest note's length: how far back a note still sounding now can have started.
	if not is_same(_measured, targets):
		_measured = targets
		_longest_note = 0.0
		for t in targets:
			_longest_note = maxf(_longest_note, t["d"])
	return _longest_note


func _beats_between(start: float, end: float) -> Array:
	var beats: Array = scene["beats"]
	return beats.slice(beats.bsearch(start, true), beats.bsearch(end, false))


func _draw_road(on: CanvasItem, shapes: Shapes) -> void:
	# The road fades into the dark towards the far end.
	D.gradient_quad(on, pquad(0, 1, 0, 1), Color(D.ROAD, 0.96), Color(D.ROAD, 0.35))
	var kind: String = layout["kind"]
	for lane in layout["lanes"]:
		var near: Color
		var far: Color
		if kind == "keys" and lane.get("dark", false):
			near = Color(0, 0, 0, 0.4)
			far = Color(0, 0, 0, 0.15)
		elif kind == "frets" and lane.get("dark", false):
			near = Color(1, 1, 1, 0.035)
			far = Color(1, 1, 1, 0.0)
		elif kind == "strings" or kind == "drums":
			near = Color(lane["color"], 0.14)
			far = Color(lane["color"], 0.02)
		else:
			continue
		D.gradient_quad(on, pquad(lane["x"], lane["x"] + lane["w"], 0, 1), near, far)
	var edges := {}
	for lane in layout["lanes"]:
		if not (kind == "keys" and lane.get("dark", false)):
			edges[lane["x"]] = true
			edges[lane["x"] + lane["w"]] = true
	for u in edges:
		if u <= 0.001 or u >= 0.999:
			continue
		shapes.line(Vector2(px(u, 0), py(0)), Vector2(px(u, 1), py(1)), Color(1, 1, 1, 0.16), 1.0, 1.0, 0.125)
	# Rails along both sides, lit in the accent colour.
	for u in [0.0, 1.0]:
		var near := Vector2(px(u, 0), py(0))
		var far := Vector2(px(u, 1), py(1))
		shapes.line(near, far, Color(D.ACCENT, 0.22), 9.0, 1.0, 0.0)
		shapes.line(near, far, Color(D.ACCENT, 0.9), 2.0, 1.0, 0.05 / 0.9)
	shapes.flush()


func _draw_highway() -> void:
	var now: float = scene["now"]
	var kind: String = layout["kind"]
	if layered():
		_road.keep([layout, _cx, _width, _p, _hit_y, _top_y], _draw_road)
	else:
		_draw_road(self, _shapes)
	if scene["loop"] != Vector2.ZERO:
		var z0 := maxf(0.0, depth(scene["loop"].x - now))
		var z1 := minf(1.0, depth(scene["loop"].y - now))
		if z1 > 0.0 and z0 < 1.0:
			D.gradient_quad(self, pquad(0, 1, z0, z1), Color(D.GOOD, 0.06), Color(D.GOOD, 0.06))
	for b in _beats_between(now, now + _lookahead):
		var z := depth(b - now)
		if z >= 0.0 and z <= 1.0:
			var strong: bool = scene["downbeats"].has(b)
			var a := (0.34 if strong else 0.11) * (1.0 - z * 0.75)
			draw_line(Vector2(px(0, z), py(z)), Vector2(px(1, z), py(z)), Color(1, 1, 1, a), 2.0 if strong else 1.0, true)
	for sec in scene["sections"]:
		var z := depth(sec["start"] - now)
		if z >= 0.0 and z <= 1.0:
			var named := Words.section(str(sec["name"])).to_upper()
			D.text(self, Vector2(minf(px(1, z) + 14, size.x - 6.0 - D.condensed().get_string_size(named, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x), py(z)), named, 15, Color(D.ACCENT2, 1.0 - z * 0.5),
				"left", "middle", false, D.condensed())

	var visible := _visible(now - 0.3, now + _lookahead)
	for t in visible:  # sustain tails
		if t["d"] < 0.3 or t["state"] == "missed":
			continue
		for part in t["parts"]:
			var li := lane_of(part)
			if li < 0:
				continue
			var lane: Dictionary = layout["lanes"][li]
			var u: float = lane["x"] + lane["w"] / 2.0
			var z0 := maxf(0.0, depth(t["t"] - now))
			var z1 := minf(1.0, depth(t["t"] + t["d"] - now))
			if z1 > z0 and py(z0) - py(z1) >= 1.0:  # under a pixel tall: nothing to draw (and no valid polygon)
				var half: float = lane["w"] * 0.11 * _width
				_shapes.tail(Vector2(px(u, z0), py(z0)), Vector2(px(u, z1), py(z1)), half * scale_at(z0), half * scale_at(z1),
					color_of(part), t["state"] == "hit")
	var order := range(visible.size() - 1, -1, -1)  # gems, far to near
	if layout["kick_bar"]:  # full-width kick bars go under everything else
		var kick_first := func(i: int) -> bool: return lane_of(visible[i]["parts"][0]) == -1
		order = order.filter(kick_first) + order.filter(func(i: int) -> bool: return not kick_first.call(i))
	for i in order:
		var t: Dictionary = visible[i]
		if t["state"] == "hit":
			continue
		var z := depth(t["t"] - now)
		if t["state"] == "pending":
			z = maxf(z, 0.0)
		elif z < -0.05:
			continue
		if z > 1.0:
			continue
		var sc := scale_at(z)
		var y := py(z)
		var fade := 0.25 if t["state"] == "missed" else minf(1.0, (1.0 - z) * 6.0)
		var by_lane := {}
		if t["parts"].size() == 1:
			by_lane[lane_of(t["parts"][0])] = t["parts"]
		else:
			for part in t["parts"]:
				var li := lane_of(part)
				if not by_lane.has(li):
					by_lane[li] = []
				by_lane[li].append(part)
		var min_x := INF
		for li in by_lane:
			var parts: Array = by_lane[li]
			if li == -1:  # kick bar: flat too, right across the road
				_shapes.flush()
				var bar_h := maxf(4.0, 12.0 * sc)
				var bar := Rect2(px(0.02, z), y - bar_h / 2.0, px(0.98, z) - px(0.02, z), bar_h)
				D.box(self, bar, Color(D.mix(color_of(parts[0]), D.BG, 0.06), fade), int(bar_h / 2.0),
					Color(D.mix(color_of(parts[0]), D.BG, 0.45), fade), 2 if bar_h > 7.0 else 1)
				continue
			if li < 0:
				continue
			var lane: Dictionary = layout["lanes"][li]
			if kind == "drums":
				D.note_disc(_shapes, _lane_disc(lane, z), color_of(parts[0]), fade, t.has("open"))
				continue
			if kind == "buttons":
				var disc := _lane_disc(lane, z)
				D.note_disc(_shapes, disc, color_of(parts[0]), fade, t.has("tap"))
				if D.colour_blind and disc.size.y > 14.0:
					D.text(self, disc.get_center(), lane["mark"], maxi(10, int(disc.size.y * 0.5)), D.TEXT if t.has("tap") else D.BG, "center", "middle",
						true, null, _shapes)
				min_x = minf(min_x, disc.position.x)
				continue
			var cx := px(lane["x"] + lane["w"] / 2.0, z)
			var gw := maxf(8.0, lane["w"] * _width * sc * (0.9 if kind == "keys" else 0.8))
			var gh := maxf(9.0, 26.0 * sc)
			var rect := Rect2(cx - gw / 2.0, y - gh / 2.0, gw, gh)
			var radius := int(6 * sc) + 2
			if parts.size() == 1:
				D.gem(_shapes, rect, color_of(parts[0]), radius, fade)
			else:  # strings sharing a fret: one gem striped in each string's colour
				parts.sort_custom(func(a, b): return a["string"] < b["string"] if a["string"] >= 0 else a["midi"] < b["midi"])
				_shapes.flush()
				D.box(self, rect.grow(1.5), Color(D.BG, 0.9 * fade), radius + 1)
				var stripe := rect.size.x / parts.size()
				for k in parts.size():
					draw_rect(Rect2(rect.position.x + k * stripe + 1, rect.position.y + 2, stripe - 2, rect.size.y - 4),
						D.mix(D.ROAD, color_of(parts[k]), fade * 0.94))
				D.box(self, rect, Color(0, 0, 0, 0), radius, Color(D.mix(color_of(parts[0]), D.BG, 0.45), fade), 2)
			var label := text_of(parts[0]) if parts.size() == 1 else ""
			if label != "" and gh > 12.0:
				D.text(self, rect.get_center(), label, maxi(10, int(15 * sc + 4)), Color8(16, 19, 31), "center", "middle", true,
					null, _shapes)
			if t.has("tech") and parts.size() == 1:  # h, p, / \, b½...: how the note is played
				_shapes.flush()
				D.glow_text(self, Vector2(rect.get_center().x, rect.position.y - 1), str(t.get("mark", "")),
					maxi(11, int(16 * sc + 6)), Color(D.GOLD, fade), "center", "bottom", D.display(), 0.6)
			min_x = minf(min_x, rect.position.x)
		if (t["kind"] == "chord" or (kind == "buttons" and t["parts"].size() > 1)) and min_x < INF:
			D.text(self, Vector2(px(0, z) - 14, y), t["label"], maxi(12, int(16 * sc + 8)), D.mix(D.ROAD, D.TEXT, fade),
				"right", "middle", true, null, _shapes)

	_shapes.flush()
	var pulse := 1.0
	if scene["waiting"]:
		pulse = 0.6 + 0.4 * absf(fmod(Time.get_ticks_msec() / 250.0, 2.0) - 1.0)
	D.glow_line(self, Vector2(px(0, 0), _hit_y), Vector2(px(1, 0), _hit_y), Color(1, 1, 1, 0.95 * pulse), 3.0, 1.3)
	if kind == "drums":
		for lane in layout["lanes"]:
			_shapes.fill(_lane_disc(lane, 0.0), Color(D.BG, 0.85))
			D.note_target(_shapes, _lane_disc(lane, 0.0), lane["color"], 0.6)
		_shapes.flush()
	elif kind == "buttons":  # a fret that's held is filled
		for lane in layout["lanes"]:
			var disc := _lane_disc(lane, 0.0)
			var held: bool = lane["key"] in scene.get("held", [])
			_shapes.fill(disc, Color(D.mix(lane["color"], D.BG, 0.45), 0.95) if held else Color(D.BG, 0.85))
			D.note_target(_shapes, disc, lane["color"], 1.0 if held else 0.6)
		_shapes.flush()
	elif kind == "strings":
		for lane in layout["lanes"]:
			var at := Vector2(px(lane["x"] + lane["w"] / 2.0, 0), _hit_y)
			_shapes.dot(at, 22.0, Color(lane["color"], 0.10))
			_shapes.ring(at, 13.0, Color(lane["color"], 0.95), 3.0, 35)
			_shapes.disc(at, 5.0, Color(lane["color"], 0.9))
		_shapes.flush()
	_draw_bursts_on_line()
	if scene["waiting"]:
		D.text(self, Vector2(_cx, _hit_y - 64), tr("Waiting for you: play the highlighted note"), 16, D.TEXT, "center", "top", true)


func _lane_disc(lane: Dictionary, z: float) -> Rect2:
	## A drum note on the straight highway: a circle lying on the road (upright when it's flat).
	var flat_view: bool = not scene.get("perspective", false) or not layout.get("allow_perspective", false)
	var wide := minf(lane["w"] * _width * 0.72, 76.0) * scale_at(z)
	var tall := wide * (0.9 if flat_view else 0.56)
	var at := Vector2(px(lane["x"] + lane["w"] / 2.0, z), py(z))
	return Rect2(at - Vector2(wide, tall) / 2.0, Vector2(wide, tall))


func _draw_bursts_on_line() -> void:
	var now_usec := Time.get_ticks_usec()
	for b in scene["bursts"]:
		var age: float = (now_usec - b["born"]) / 1e6
		for spot in b.get("lanes", [[b["u"], 0.06]]):
			var r := clampf(spot[1] * _width * 0.45, 12.0, 30.0)
			if b["judgement"] != "miss" and age < 0.3:  # a column of light up the lane
				var k := 1.0 - age / 0.3
				var half := maxf(r * 0.9, spot[1] * _width * 0.42)
				var x := px(spot[0], 0)
				var top := _hit_y - 190.0 * (0.6 + 0.4 * k)
				D.gradient_quad(self, PackedVector2Array([Vector2(x - half, _hit_y), Vector2(x - half * 0.55, top),
					Vector2(x + half * 0.55, top), Vector2(x + half, _hit_y)]), Color(b["color"], 0.38 * k), Color(b["color"], 0.0))
			D.hit_effect(self, _shapes, Rect2(px(spot[0], 0) - r, _hit_y - r * 0.75, r * 2.0, r * 1.5), b["color"],
				b["judgement"], age)
	_draw_judgement(Vector2(_cx, _hit_y - 110))


# ---- the instrument under the highway ------------------------------------------------------------

const LOOK := 1.0


func _upcoming() -> Array:
	## [[target, alpha, current]] for pending targets in the next second.
	var now: float = scene["now"]
	var out := []
	for t in _visible(now - 0.15, now + LOOK):
		if t["state"] != "pending" or t["t"] < now - 0.15:
			continue
		var dt: float = t["t"] - now
		out.append([t, maxf(0.35, 1.0 - maxf(0.0, dt) / LOOK), dt < 0.12])
	return out


func _lane_glow() -> Dictionary:
	var glow := {}
	for entry in _upcoming():
		var lane: String = entry[0]["parts"][0]["lane"]
		if lane != "" and (not glow.has(lane) or glow[lane][0] < entry[1]):
			glow[lane] = [entry[1], entry[2]]
	return glow


func _pressed_recently(lane: String) -> bool:
	return Time.get_ticks_usec() - scene["pressed_lanes"].get(lane, -10000000) < 200000


func _draw_instrument(rect: Rect2) -> void:
	## The drums, under the highway's end.
	if scene["mode"] == "names":
		_names_panel(self, _shapes, _coming())
	elif scene["play_as"] == "pads":
		_pad_grid(rect)
	else:
		_lanes_kit(rect)


func _layer_instrument() -> void:
	## The others, over it: what stays the same is drawn once, and only what's lit every time.
	var lit := Callable()
	var place := [layout, instrument_rect(), _cx, _width]
	if scene["mode"] == "names" or layout["kind"] == "buttons":
		var coming := _coming()
		_still.keep(place + [coming], _names_panel.bind(coming))
	elif layout["kind"] == "frets":
		_still.keep(place, _neck)
		lit = _neck_lit
	elif layout["kind"] == "keys":
		_still.keep(place, _key_bed)
		_names.keep(place + [scene.get("key_labels", false)], _key_names)
		lit = _keyboard
	var progress: bool = not scene.get("no_hud", false)
	if lit.is_valid() or progress:
		_lit.always(func(on: Layer, shapes: Shapes) -> void:
			if lit.is_valid():
				lit.call(on, shapes)
			if progress:
				_draw_progress(on, shapes))


func _group_text(group: Array) -> Array:
	var t: Dictionary = group[0]
	if t["kind"] == "drum":
		var names := []
		for g in group:
			if not g["label"] in names:
				names.append(g["label"])
		return [" + ".join(names), tr("together") if names.size() > 1 else tr("hit")]
	if t["kind"] == "buttons":
		return [" + ".join(t["parts"].map(func(p): return Words.t(Instruments.button_lane(p["lane"])["label"]))),
			t["label"] + ("   ·   " + tr("no strum needed") if t.has("tap") else "")]
	if t["kind"] == "chord":
		var notes := []
		for p in t["parts"]:
			var n := Instruments.pc_name(p["midi"], layout["flats"])
			if not n in notes:
				notes.append(n)
		return [tr("%s chord") % t["label"], "  ".join(notes)]
	return [t["label"], t["detail"]]


func _next_groups(count: int) -> Array:
	var now: float = scene["now"]
	var groups := []
	var targets: Array = scene["targets"]
	for i in range(targets.bsearch_custom(now - 0.15, func(t, time) -> bool: return t["t"] < time), targets.size()):
		var t: Dictionary = targets[i]
		if t["t"] > now + 30.0:
			break
		if t["state"] != "pending":
			continue
		if not groups.is_empty() and absf(groups[-1][0]["t"] - t["t"]) < 0.03:
			groups[-1].append(t)
		elif groups.size() < count:
			groups.append([t])
		else:
			break
	return groups


func _coming() -> Array:
	## What to play next, in words: [its name, more about it, whether it's soon, the names of the ones after it]; or nothing.
	var groups := _next_groups(4)
	if groups.is_empty():
		return []
	var first := _group_text(groups[0])
	return [first[0], first[1], groups[0][0]["t"] - scene["now"] < 0.6, groups.slice(1).map(func(g: Array) -> String: return _group_text(g)[0])]


static func _fitting(text: String, font_size: int, room: float, font: Font) -> int:
	## The size to write this at: smaller where there isn't room for it.
	var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	return font_size if wide <= room else maxi(10, int(font_size * room / wide))


func _names_panel(on: CanvasItem, _on_shapes: Shapes, coming: Array) -> void:
	var rect := instrument_rect()
	if layout["kind"] in ["strings", "drums", "buttons"]:
		for lane in layout["lanes"]:
			# Narrow lanes (band mode's side-by-side panels) get a shorter name that fits.
			var room: float = px(lane["x"] + lane["w"], 0) - px(lane["x"], 0)
			var label: String = lane["label"]
			if D.font(true).get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > room - 4.0:
				label = lane.get("short", label.left(4))
			D.text(on, Vector2(px(lane["x"] + lane["w"] / 2.0, 0), rect.position.y + 8), label, 13, lane["color"],
				"center", "top", true)
		if layout["kick_bar"]:
			D.text(on, Vector2(_cx, rect.position.y + 28), tr("Kick = the bar across the lanes"), 13,
				Instruments.drum_lane("kick")["color"], "center")
	var cy := rect.position.y + rect.size.y * 0.55
	var cx := rect.get_center().x
	if coming.is_empty():
		D.text(on, Vector2(cx, cy), tr("No more notes"), 20, D.MUTED, "center", "middle", true)
		return
	var soon: bool = coming[2]
	D.text(on, Vector2(cx, cy - 26), tr("NEXT"), 15, Color(D.ACCENT, 0.9), "center", "middle", false, D.condensed())
	var room := size.x - 24.0  # (a player's share of the screen in band mode isn't much)
	D.glow_text(on, Vector2(cx, cy + 4), coming[0], _fitting(coming[0], 40, room, D.display()), D.TEXT if soon else Color(D.TEXT, 0.7), "center", "middle",
		D.display(), 0.9 if soon else 0.3, D.ACCENT)
	D.text(on, Vector2(cx, cy + 36), coming[1], _fitting(coming[1], 17, room, D.font(false)), Color(D.TEXT, 0.8), "center", "middle")
	var later: Array = coming[3]
	if not later.is_empty():
		var then := _then(later, "    ·    ", 16, size.x - 20.0)
		D.text(on, Vector2(cx, cy + 62), then, _fitting(then, 16, room, D.condensed()), D.MUTED, "center", "middle", false,
			D.condensed())


func _neck_top() -> float:
	return instrument_rect().position.y + 8


func _neck_bottom() -> float:
	return instrument_rect().end.y - 26


func _fret_x(i: int) -> float:
	## The middle of a fret on the neck.
	return px(layout["lanes"][i]["x"] + layout["lanes"][i]["w"] / 2.0, 0)


func _string_y(i: int) -> float:
	var n: int = layout["tuning"]["strings"].size()
	return _neck_top() + ((n - 1 - i) + 0.5) * ((_neck_bottom() - _neck_top()) / n)


func _neck(on: CanvasItem, shapes: Shapes) -> void:
	## A fretboard: dark rosewood, an ivory nut, nickel frets, pearl inlays, and strings in their colours.
	var tuning: Dictionary = layout["tuning"]
	var strings: Array = tuning["strings"]
	var n := strings.size()
	var extra := int(tuning.get("low_extra", 0))
	var lanes: Array = layout["lanes"]
	var top := _neck_top()
	var bottom := _neck_bottom()
	var x0 := px(0, 0)
	var x1 := px(1, 0)
	var lane_x := func(i: int) -> float: return px(lanes[i]["x"], 0) if i < lanes.size() else x1
	var wood := Rect2(x0, top, x1 - x0, bottom - top)
	D.box(on, wood.grow(4), Color(0, 0, 0, 0.5), 8)
	D.gradient_rect(on, wood, Color8(58, 38, 30), Color8(28, 18, 16))
	on.draw_rect(Rect2(x0, top, lane_x.call(1) - x0, bottom - top), Color(0, 0, 0, 0.35))  # open strings: off the board
	on.draw_line(Vector2(x0, top), Vector2(x1, top), Color8(214, 196, 160), 2.0)  # binding
	on.draw_line(Vector2(x0, bottom), Vector2(x1, bottom), Color8(214, 196, 160), 2.0)
	for i in lanes.size():
		var fret := int(lanes[i]["label"])
		var cx: float = _fret_x(i)
		var cy := (top + bottom) / 2.0
		var pearl := Color8(236, 230, 214)
		if fret in [3, 5, 7, 9, 15, 17, 19, 21]:
			shapes.dot(Vector2(cx, cy), 9.0, Color(pearl, 0.12))
			shapes.disc(Vector2(cx, cy), 5.5, pearl)
		elif fret == 12 or fret == 24:
			for dy in [-(bottom - top) / 4.0, (bottom - top) / 4.0]:
				shapes.dot(Vector2(cx, cy + dy), 9.0, Color(pearl, 0.12))
				shapes.disc(Vector2(cx, cy + dy), 5.5, pearl)
	shapes.flush()
	for i in range(1, lanes.size() + 1):
		var x: float = lane_x.call(i)
		if i == 1:  # the nut
			D.gradient_rect(on, Rect2(x - 4, top, 7, bottom - top), Color8(250, 244, 226), Color8(196, 186, 160), true)
		else:  # a nickel fret: light, with a dark edge
			on.draw_line(Vector2(x - 1, top), Vector2(x - 1, bottom), Color8(70, 70, 78), 1.0)
			on.draw_line(Vector2(x, top), Vector2(x, bottom), Color8(196, 200, 210), 2.0)
	for i in n:
		var sy: float = _string_y(i)
		var sc := Instruments.string_color(i, extra)
		var thick := maxf(1.2, 1.0 + (n - i) * 0.45)
		on.draw_line(Vector2(x0, sy + 1.5), Vector2(x1, sy + 1.5), Color(0, 0, 0, 0.35), thick)  # its shadow
		on.draw_line(Vector2(x0, sy), Vector2(x1, sy), D.mix(Color8(200, 200, 210), sc, 0.55), thick, true)
		D.text(on, Vector2(x0 - 12, sy), Instruments.string_name(tuning, i, layout["flats"]), 16, sc, "right",
			"middle", false, D.condensed())
	for i in lanes.size():
		D.text(on, Vector2(_fret_x(i), bottom + 6), lanes[i]["label"], 14, D.MUTED, "center", "top", false,
			D.condensed())
	if tuning.has("capo"):  # a capo clamped over the nut: everything counts from here
		var bar := Rect2(lane_x.call(1) - 11, top - 7, 17, bottom - top + 14)
		D.box(on, bar, Color8(58, 54, 74), 7, Color8(150, 144, 176), 2)
		D.text(on, Vector2(x0 - 8, bottom + 6), tr("CAPO %d") % int(tuning["capo"]), 16, D.GOLD, "right", "top", false, D.condensed())


func _neck_lit(on: CanvasItem, shapes: Shapes) -> void:
	## Markers where the next notes are fretted.
	var frets: int = layout["lanes"].size()
	var extra := int(layout["tuning"].get("low_extra", 0))
	for entry in _upcoming():
		var target: Dictionary = entry[0]
		var lit: float = entry[1]
		var radius := 12.0 if entry[2] else 9.0
		for p in target["parts"]:
			if p["string"] < 0 or p["fret"] < 0 or p["fret"] >= frets:
				continue
			var c := Vector2(_fret_x(p["fret"]), _string_y(p["string"]))
			var sc := Instruments.string_color(p["string"], extra)
			if entry[2]:
				shapes.dot(c, radius + 9.0, Color(sc, 0.18 * lit))
			if p["fret"] == 0:
				shapes.ring(c, radius, Color(sc, lit), 3.0, 31)
			else:
				shapes.disc(c, radius, D.mix(Color8(28, 18, 16), sc, lit))
				D.text(on, c, str(p["fret"]), 14, Color8(16, 12, 24), "center", "middle", false, D.display(), shapes)
			if entry[2]:
				shapes.ring(c, radius + 3.5, Color(1, 1, 1, 0.9), 2.0, 31)
		if target["kind"] == "chord" and entry[2]:
			shapes.flush()
			D.glow_text(on, Vector2(px(1, 0) + 18, (_neck_top() + _neck_bottom()) / 2.0), target["label"], 30, D.TEXT, "left", "middle",
				D.display(), 0.7, D.ACCENT)
	shapes.flush()


func _key_top() -> float:
	return instrument_rect().position.y + 4


func _key_length(black: bool) -> float:
	return (instrument_rect().size.y - 10) * (0.62 if black else 1.0)


func _key_places() -> Array:
	## For keys.gd: [midi, black, where] of each.
	var kr: Vector2i = layout["key_range"]
	return Instruments.keyboard_geometry(kr.x, kr.y).map(func(k: Dictionary) -> Array:
		var x := px(k["x"], 0)
		return [k["midi"], k["black"], Rect2(x + 1, _key_top(), px(k["x"] + k["w"], 0) - x - 2, _key_length(k["black"]))])


func _key_bed(on: CanvasItem, _on_shapes: Shapes) -> void:
	## What the keys lie in, and a felt strip.
	var bed := Rect2(px(0, 0) - 6, _key_top() - 8, px(1, 0) - px(0, 0) + 12, _key_length(false) + 14)
	D.box(on, bed, Color8(14, 10, 22), 8, Color(D.LINE, 0.8), 1)
	on.draw_rect(Rect2(bed.position.x + 4, _key_top() - 4, bed.size.x - 8, 4), Color8(150, 24, 52))


func _keyboard(on: CanvasItem, _on_shapes: Shapes) -> void:
	## Keys that look like keys: white ones lit from above, glossy black ones, and the next notes glowing in their
	## hand's colour.
	var upcoming := _upcoming()
	var lit := {}
	for entry in upcoming:
		for p in entry[0]["parts"]:
			if not lit.has(p["midi"]) or lit[p["midi"]][0] < entry[1]:
				lit[p["midi"]] = [entry[1], color_of(p)]
	_keys.begin([layout, instrument_rect(), _cx, _width], _key_places)
	for midi in lit:
		_keys.light(midi, lit[midi][1], lit[midi][0])
	var now_usec := Time.get_ticks_usec()
	var pressed := []
	for midi in scene["pressed"]:
		if now_usec - scene["pressed"][midi] < 250000 and _keys.has(midi):
			pressed.append(midi)
	for black in [false, true]:
		_keys.draw(on, black)
		for midi in pressed:
			if Instruments.is_black(midi) == black:
				var r: Rect2 = _keys.place(midi)
				D.box(on, Rect2(r.position.x + 1, r.position.y + r.size.y * 0.55, r.size.x - 2, r.size.y * 0.42), Color(D.ACCENT2, 0.85), 3)
				on.draw_rect(Rect2(r.position.x - 2, r.position.y - 10, r.size.x + 4, 8), Color(D.ACCENT2, 0.35))
	for entry in upcoming:
		if entry[2] and entry[0]["kind"] == "chord":
			D.glow_text(on, Vector2(px(1, 0) + 18, _key_top() + 26), entry[0]["label"], 30, D.TEXT, "left", "middle",
				D.display(), 0.7, D.ACCENT)
			break


func _key_names(on: CanvasItem, _on_shapes: Shapes) -> void:
	## Every key's note, or just where each octave starts.
	var bottom := _key_top() + _key_length(false)
	for place in _key_places():
		var midi: int = place[0]
		var r: Rect2 = place[2]
		var x := r.get_center().x
		var w := r.size.x + 2.0
		if scene.get("key_labels", false):
			var name := Instruments.pc_name(midi, layout["flats"])
			if place[1]:
				D.text(on, Vector2(x, r.end.y - 5), name, clampi(int(w * 0.5), 7, 11), Color8(225, 228, 240), "center", "bottom", true)
			else:
				if midi % 12 == 0:
					name += str(midi / 12 - 1)
				D.text(on, Vector2(x, bottom - 8), name, clampi(int(w * 0.38), 8, 14), Color8(60, 62, 74), "center", "bottom", true)
		elif not place[1] and midi % 12 == 0:
			D.text(on, Vector2(x, bottom - 8), "C%d" % (midi / 12 - 1), 12, Color8(110, 104, 130), "center", "bottom", false, D.condensed())


func _pad_grid(rect: Rect2) -> void:
	var grid := minf(rect.size.y - 8, rect.size.x * 0.5)
	var cell := grid / 8.0
	var corner := Vector2(rect.position.x + (rect.size.x - grid) / 2.0, rect.position.y + 4)
	var glow := _lane_glow()
	var pad_lane := {}
	var first_pad := {}
	for lane in scene["drum_map"]:
		for note in scene["drum_map"][lane]:
			var pos := Instruments.launchpad_pad(int(note))
			if pos.x < 0:
				continue
			if not pad_lane.has(pos):
				pad_lane[pos] = lane
			if not first_pad.has(lane):
				first_pad[lane] = pos
	var pads := _the_pads()
	pads.begin([rect, TranslationServer.get_locale()], func(at: Vector2i) -> Rect2:
		return Rect2(corner + Vector2(at.x, 7 - at.y) * cell + Vector2(2, 2), Vector2(cell - 4, cell - 4)), 5)
	for i in Pads.COUNT:
		var pos := Vector2i(i % 8, i / 8)
		var lane: String = pad_lane.get(pos, "")
		var main: bool = lane != "" and first_pad.get(lane) == pos
		var amount := (0.35 if main else 0.12) if lane != "" else 0.0
		if main and glow.has(lane):
			amount = 0.3 + 0.7 * glow[lane][0]
		pads.light(i, Instruments.drum_lane(lane)["color"] if lane != "" else D.LINE, amount, lane != "" and _pressed_recently(lane))
		pads.label(i, Instruments.drum_name(lane).to_upper() if main and cell > 26 else "", maxi(11, int(cell / 3.8)),
			Color8(16, 12, 24) if glow.has(lane) else D.TEXT)
	pads.done()
	pads.paint(self)


func _the_pads() -> Pads:
	if _pads == null:
		_pads = Pads.new()
		_pads.show_behind_parent = true
		add_child(_pads)
	return _pads


## Lanes-style drums: each lane funnels into its piece on a kit drawing.
const KIT_STYLE := {"crash": [0.20, 1.0, "cymbal"], "ride": [0.22, 1.0, "cymbal"], "hihat": [0.34, 0.92, "hihat"],
	"tom1": [0.36, 0.95, "tom"], "tom2": [0.36, 0.95, "tom"], "snare": [0.58, 0.95, "snare"],
	"tom3": [0.60, 0.95, "floor"], "kick": [0.70, 0.9, "kick"]}


func _lanes_kit(rect: Rect2) -> void:
	var glow := _lane_glow()
	var pieces := []
	for lane in layout["lanes"]:
		pieces.append([lane, lane["key"]])
	if layout["kick_bar"]:
		pieces.append([{"x": 0.43, "w": 0.14, "label": tr("Kick"), "color": Instruments.drum_lane("kick")["color"],
			"key": "kick"}, "kick"])
	var order := {"kick": 0, "floor": 1, "snare": 1, "tom": 1, "hihat": 2, "cymbal": 3}
	pieces.sort_custom(func(a, b): return order[KIT_STYLE[a[1]][2]] < order[KIT_STYLE[b[1]][2]])
	for entry in pieces:  # guides
		var lane: Dictionary = entry[0]
		var key: String = entry[1]
		if key == "kick" and layout["kick_bar"]:
			continue
		var style: Array = KIT_STYLE[key]
		var cx := px(lane["x"] + lane["w"] / 2.0, 0)
		var cy: float = rect.position.y + style[0] * rect.size.y
		var width: float = lane["w"] * _width * style[1]
		var mouth: float = lane["w"] * _width * 0.92
		var end_w := width * (0.25 if style[2] in ["cymbal", "hihat"] else 0.5)
		var top_of := cy - (width * 0.42 if style[2] == "kick" else width * 0.12)
		var lit: float = glow[key][0] if glow.has(key) else 0.0
		draw_colored_polygon(PackedVector2Array([Vector2(cx - mouth / 2, _hit_y + 2), Vector2(cx + mouth / 2, _hit_y + 2),
			Vector2(cx + end_w / 2, top_of), Vector2(cx - end_w / 2, top_of)]), D.mix(D.BG, lane["color"], 0.12 + 0.45 * lit))
	for entry in pieces:
		var lane: Dictionary = entry[0]
		var key: String = entry[1]
		var style: Array = KIT_STYLE[key]
		var kind: String = style[2]
		var cx := px(lane["x"] + lane["w"] / 2.0, 0)
		var cy: float = rect.position.y + style[0] * rect.size.y
		var width: float = lane["w"] * _width * style[1]
		var lit: float = glow[key][0] if glow.has(key) else 0.0
		var label_y := cy
		if kind == "cymbal" or kind == "hihat":
			draw_line(Vector2(cx, cy), Vector2(cx, rect.end.y - 4), Color8(70, 62, 92), 4.0, true)
			draw_line(Vector2(cx - 1, cy), Vector2(cx - 1, rect.end.y - 4), Color8(150, 144, 176), 1.0, true)
			var ys := [cy - width * 0.05, cy + width * 0.05] if kind == "hihat" else [cy]
			ys.reverse()
			for yy in ys:
				_drum(Rect2(cx - width / 2, yy - width * 0.13, width, width * 0.26), key, glow, 0.0)
			label_y = float(ys.max()) + width * 0.13 + 12
		elif kind == "kick":  # facing you
			_drum(Rect2(cx - width * 0.42, cy - width * 0.42, width * 0.84, width * 0.84), key, glow, 0.0)
		else:
			var shell_h: float = width * {"tom": 0.26, "snare": 0.18, "floor": 0.36}[kind]
			var head := Rect2(cx - width * 0.43, cy - width * 0.17, width * 0.86, width * 0.34)
			var tint := D.mix(RIM, lane["color"], 0.35 + 0.25 * lit)
			_shell(head, shell_h, tint)
			_drum(head, key, glow, 0.0)
		_shapes.flush()
		var dark := kind in ["tom", "snare", "floor"]
		D.text(self, Vector2(cx, label_y), str(lane["label"]).to_upper(), 15, Color8(16, 12, 24) if dark else D.TEXT,
			"center", "middle", false, D.condensed())


func _shell(head: Rect2, height: float, color: Color) -> void:
	## A drum's side below its head: one flat colour.
	var pts := PackedVector2Array()
	var low := PackedVector2Array()
	for i in 25:
		var a := PI - PI * i / 24.0
		var p := head.get_center() + Vector2(cos(a) * head.size.x, sin(a) * head.size.y) / 2.0
		pts.append(p)
		low.append(p + Vector2(0, height))
	D.band(self, pts, low, color, color)


# ---- the kit view ----------------------------------------------------------------------------------

const RIM := Color8(36, 30, 50)  ## drum shells: dark chrome with a violet cast
const HEAD := Color8(214, 218, 228)
const CYMBAL := Color8(112, 88, 50)  ## cymbals: bronze
const HARDWARE := Color8(52, 56, 68)


func _kit_quad(kv, u0: float, u1: float, d0: float, d1: float) -> PackedVector2Array:
	return PackedVector2Array([kv.point(u0, d0), kv.point(u0, d1), kv.point(u1, d1), kv.point(u1, d0)])


func _draw_kit(rect: Rect2) -> void:
	KitGeometry.mirrored = layout.get("lefty", false)
	var kv := KitGeometry.new(rect, scene["lookahead"])
	var now: float = scene["now"]
	var glow := _lane_glow()
	# Tracks running straight back from every piece, with beat ticks.
	var beats := _beats_between(now, now + scene["lookahead"] * 1.2)
	for piece in Instruments.kit_map:
		var m: Array = Instruments.kit_map[piece]
		var color: Color = Instruments.drum_lane(piece)["color"]
		var half := _kit_half(piece)
		var lit: float = glow[piece][0] if glow.has(piece) else 0.0
		draw_colored_polygon(_kit_quad(kv, m[0] - half, m[0] + half, m[1], KitGeometry.FAR), D.mix(D.BG, color, 0.09 + 0.12 * lit))
		var edge := D.mix(D.BG, color, 0.28)
		draw_line(kv.point(m[0] - half, m[1]), kv.point(m[0] - half, KitGeometry.FAR), edge, 1.0)
		draw_line(kv.point(m[0] + half, m[1]), kv.point(m[0] + half, KitGeometry.FAR), edge, 1.0)
		for beat in beats:
			var dd: float = m[1] + (beat - now) * kv.speed
			if dd > m[1] + m[2] and dd < KitGeometry.FAR:
				var strong: bool = scene["downbeats"].has(beat)
				draw_line(kv.point(m[0] - half, dd), kv.point(m[0] + half, dd), D.mix(D.BG, color, 0.45 if strong else 0.22),
					2.0 if strong else 1.0)
	_kit_hardware(kv, glow)
	var order: Array = Instruments.kit_map.keys()
	order.sort_custom(func(a, b): return Instruments.kit_map[a][1] > Instruments.kit_map[b][1])
	for piece in order:
		var m: Array = Instruments.kit_map[piece]
		_drum(kv.disc(m[0], m[1], m[2]), piece, glow, _kit_note_size(piece))
	# Notes on their tracks, far ones first.
	var notes := []
	for t in _visible(now - 0.3, now + scene["lookahead"] * 1.2):
		var piece: String = t["parts"][0]["lane"]
		if t["state"] == "hit" or not Instruments.kit_map.has(piece):
			continue
		var home: float = Instruments.kit_map[piece][1]
		var dd := kv.depth_of(piece, t["t"], now)
		if t["state"] == "pending":
			dd = maxf(dd, home)
		elif dd < home - 0.15:
			continue
		if dd > KitGeometry.FAR:
			continue
		notes.append([dd, piece, 0.3 if t["state"] == "missed" else minf(1.0, (KitGeometry.FAR - dd) * 2.5), t.has("open")])
	notes.sort_custom(func(a, b): return a[0] > b[0])
	for n in notes:
		var m: Array = Instruments.kit_map[n[1]]
		D.note_disc(_shapes, kv.disc(m[0], n[0], m[2] * _kit_note_size(n[1])), Instruments.drum_lane(n[1])["color"], n[2], n[3])
	_shapes.flush()
	for piece in order:
		_drum_name(kv.disc(Instruments.kit_map[piece][0], Instruments.kit_map[piece][1], Instruments.kit_map[piece][2]), piece)
	var now_usec := Time.get_ticks_usec()
	for b in scene["bursts"]:
		if Instruments.kit_map.has(b["key"]):
			var m: Array = Instruments.kit_map[b["key"]]
			var age: float = (now_usec - b["born"]) / 1e6
			var half := _kit_half(b["key"])
			var rim: float = m[1] + m[2]
			_lane_flash(PackedVector2Array([kv.point(m[0] - half, rim), kv.point(m[0] + half, rim)]),
				PackedVector2Array([kv.point(m[0] - half, rim + 0.7), kv.point(m[0] + half, rim + 0.7)]), b, age)
			D.hit_effect(self, _shapes, kv.disc(m[0], m[1], m[2]), b["color"], b["judgement"], age)
	_draw_judgement(Vector2(kv.cx, rect.position.y + rect.size.y * 0.3))
	_drum_footer(rect, kv.cx)


func _kit_line(kv, a: Vector2, b: Vector2, width: float) -> void:
	draw_line(kv.point(a.x, a.y), kv.point(b.x, b.y), HARDWARE, maxf(2.0, width * KitGeometry.CAMERA / (minf(a.y, b.y) + KitGeometry.CAMERA)))


func _kit_hardware(kv, glow: Dictionary) -> void:
	for seg in [[Vector2(0.30, 0.34), Vector2(0.72, 0.34)], [Vector2(0.30, 0.34), Vector2(0.06, 0.04)],
			[Vector2(0.72, 0.34), Vector2(0.96, 0.05)], [Vector2(0.30, 0.34), Vector2(0.30, 0.20)],
			[Vector2(0.72, 0.34), Vector2(0.72, 0.20)]]:
		_kit_line(kv, seg[0], seg[1], 7.0)
	for leg in [Vector2(0.30, 0.34), Vector2(0.72, 0.34), Vector2(0.06, 0.04), Vector2(0.96, 0.05)]:
		_shapes.fill(kv.disc(leg.x, leg.y, 0.014), Color8(34, 36, 44))
	_shapes.flush()
	var module := Rect2(kv.point(0.015, 0.2), kv.point(0.15, 0.08) - kv.point(0.015, 0.2))
	module = module.abs()  # (mirrored, it's measured from the right)
	D.box(self, module, Color8(30, 32, 40), 4, HARDWARE, 2)
	D.box(self, Rect2(module.position + module.size * Vector2(0.1, 0.15), module.size * Vector2(0.5, 0.4)), Color8(60, 90, 140), 2)
	for pedal in [[0.17, "hihat"], [0.52, "kick"]]:  # footboards: ribbed steel, lit when the foot plays
		var u: float = pedal[0]
		var lit: float = glow[pedal[1]][0] if pedal[1] == "kick" and glow.has("kick") else 0.0
		var color: Color = Instruments.drum_lane(pedal[1])["color"]
		var near := PackedVector2Array([kv.point(u - 0.026, -0.22), kv.point(u + 0.026, -0.22)])
		var far := PackedVector2Array([kv.point(u - 0.024, -0.07), kv.point(u + 0.024, -0.07)])
		D.band(self, near, far, D.mix(Color8(96, 92, 116), color, lit), D.mix(Color8(58, 54, 76), color, 0.7 * lit))
		for k in 6:
			var d := -0.205 + k * 0.022
			draw_line(kv.point(u - 0.018, d), kv.point(u + 0.018, d), Color(0, 0, 0, 0.35), 3.0, true)
		draw_polyline(PackedVector2Array([near[0], far[0], far[1], near[1], near[0]]),
			D.mix(Color8(150, 144, 176), color, lit), 1.5, true)
		draw_colored_polygon(_kit_quad(kv, u - 0.028, u + 0.028, -0.07, -0.04), Color8(40, 34, 56))
	_kit_line(kv, Vector2(0.52, -0.04), Vector2(0.52, 0.06), 6.0)


func _kit_note_size(piece: String) -> float:
	return 0.9 if piece == "kick" else NOTE_SIZE  # the kit view's bass drum is small


func _kit_half(piece: String) -> float:
	var m: Array = Instruments.kit_map[piece]
	return 0.075 if m[3] == "kick" else m[2] * 0.62


# ---- fan drum view ---------------------------------------------------------------------------------

func drum_area() -> Rect2:
	## Where the kit and fan views draw; a lesson card on the right gets room of its own.
	var top := hud_height()
	return Rect2(0, top, size.x - scene.get("reserve_right", 0.0), size.y - top - 26)


func _draw_fan(rect: Rect2) -> void:
	var fan := _fan_in(rect, scene["lookahead"])
	var now: float = scene["now"]
	var look: float = scene["lookahead"]
	var glow := _lane_glow()
	# Lanes: wedges that fade in towards their piece, with beat lines across them.
	_draw_bands(glow)
	for piece in Instruments.kit_map:
		var lit: float = glow[piece][0] if glow.has(piece) else 0.0
		for side in [-1.0, 1.0]:
			_shapes.line(fan.across(piece, side, fan.spawn[piece]), fan.across(piece, side, fan.gate(piece)),
				Color(Instruments.drum_lane(piece)["color"], 0.4 + 0.4 * lit), 1.5, 0.0)
	var beats := _beats_between(now, now + look)
	for piece in Instruments.kit_map:
		var color: Color = Instruments.drum_lane(piece)["color"]
		var gate := fan.gate(piece)
		var half := fan.lane_half_angle(piece)
		for beat in beats:
			var dt: float = beat - now
			if dt <= 0.0 or dt >= look:
				continue
			var dist := fan.distance_at(piece, dt)
			if dist > gate:
				continue  # under the drum
			var strong: bool = scene["downbeats"].has(beat)
			_shapes.arc(fan.apex, fan.angle[piece], half, dist, Color(color, (0.3 if strong else 0.13) * minf(1.0, (look - dt) * 2.0)),
				2.0 if strong else 1.0)
	for piece in Instruments.kit_map:
		_fan_piece(fan, piece, glow)
	# Notes, far ones first.
	var notes := []
	for t in _visible(now - 0.3, now + look):
		var piece: String = t["parts"][0]["lane"]
		if t["state"] == "hit" or not Instruments.kit_map.has(piece):
			continue
		var dt: float = t["t"] - now
		if t["state"] == "pending":
			dt = maxf(dt, 0.0)
		elif dt < -0.15:
			continue
		if dt > look:
			continue
		var fade := 0.3 if t["state"] == "missed" else minf(1.0, (look - dt) / look * 5.0)
		notes.append([dt, piece, fan.distance_at(piece, dt), fade, t.has("open")])
	notes.sort_custom(func(a, b): return a[0] > b[0])
	for n in notes:
		var c := fan.along(n[1], n[2])
		var r: float = fan.size[n[1]] * NOTE_SIZE * n[2] / fan.reach[n[1]]  # grows as it comes
		D.note_disc(_shapes, Rect2(c.x - r, c.y - r * FanGeometry.SQUASH, r * 2.0, r * 2.0 * FanGeometry.SQUASH),
			Instruments.drum_lane(n[1])["color"], n[3], n[4])
	_shapes.flush()
	for piece in Instruments.kit_map:
		_drum_name(fan.disc(piece), piece)
	var now_usec := Time.get_ticks_usec()
	for b in scene["bursts"]:
		if Instruments.kit_map.has(b["key"]):
			var age: float = (now_usec - b["born"]) / 1e6
			var gate := fan.gate(b["key"])
			_lane_flash(fan.arc(b["key"], gate), fan.arc(b["key"], lerpf(gate, fan.spawn[b["key"]], 0.45)), b, age)
			D.hit_effect(self, _shapes, fan.disc(b["key"]), b["color"], b["judgement"], age)
	_draw_judgement(Vector2(fan.apex.x, rect.position.y + rect.size.y * 0.36))
	_drum_footer(rect, fan.apex.x)


func _fan_in(rect: Rect2, look: float) -> FanGeometry:
	## Where everything is: worked out again only when the window, the kit or the speed changes.
	FanGeometry.mirrored = layout.get("lefty", false)
	var now_for := [rect, look, FanGeometry.mirrored, Instruments.kit_map.hash()]
	if _fan_for != now_for:
		_fan_for = now_for
		_fan = FanGeometry.new(rect, look)
		_fan_bands = {}
	return _fan


func _draw_bands(glow: Dictionary) -> void:
	## Every lane's road and the light on it, as one shape.
	var lits := []
	for piece in Instruments.kit_map:
		lits.append(glow[piece][0] if glow.has(piece) else 0.0)
		lits.append(Instruments.drum_lane(piece)["color"])
	if _fan_bands.is_empty():
		var points := PackedVector2Array()
		var triangles := PackedInt32Array()
		for piece in Instruments.kit_map:
			for layer in 2:
				var n := points.size()
				points.append_array(_fan.arc(piece, _fan.gate(piece)))
				points.append_array(_fan.arc(piece, _fan.spawn[piece]))
				for i in range(n + 1, n + 13):
					triangles.append_array([i - 1, i + 12, i, i + 12, i + 13, i])
		_fan_bands = {"points": points, "triangles": triangles, "colors": PackedColorArray(), "for": []}
	if _fan_bands["for"] != lits:
		var colors := PackedColorArray()
		var i := 0
		for piece in Instruments.kit_map:
			var color: Color = lits[i + 1]
			for c in [Color(D.ROAD, 0.85), Color(D.ROAD, 0.25), Color(color, 0.13 + 0.15 * lits[i]), Color(color, 0.02)]:
				var end := PackedColorArray()
				end.resize(13)
				end.fill(c)
				colors.append_array(end)
			i += 2
		_fan_bands["colors"] = colors
		_fan_bands["for"] = lits
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _fan_bands["triangles"], _fan_bands["points"], _fan_bands["colors"])


func _fan_piece(fan: FanGeometry, piece: String, glow: Dictionary) -> void:
	_drum(fan.disc(piece), piece, glow)


func _scaled(rect: Rect2, k: float) -> Rect2:
	return Rect2(rect.get_center() - rect.size * k / 2.0, rect.size * k)


const NOTE_SIZE := 0.66  ## a note as it lands, as a share of its drum


func _drum(outer: Rect2, piece: String, glow: Dictionary, note := NOTE_SIZE) -> void:
	## A drum or cymbal filling `outer` (a circle lying on the floor, so an ellipse). Flat, matte
	## colours throughout: a shell and a head that takes on the piece's colour as its note comes, or
	## a bronze cymbal; a halo when it's next. `note`: the size of the outline its notes fill (0: none).
	var shape: String = Instruments.kit_map[piece][3]
	var color: Color = Instruments.drum_lane(piece)["color"]
	var lit: float = glow[piece][0] if glow.has(piece) else 0.0
	var next: bool = glow.has(piece) and glow[piece][1]
	var pressed := _pressed_recently(piece)
	if next or pressed:
		_shapes.fill(_scaled(outer, 1.22), Color(color, 0.16 + (0.2 if pressed else 0.0)))
	_shapes.fill(outer.grow(3), Color(0, 0, 0, 0.45))
	var edge: Color = Color.WHITE if pressed else Color(color, 0.7 + 0.3 * lit)
	if shape == "cymbal":
		_shapes.fill(outer, D.mix(CYMBAL, color, 0.35 * lit))
		_shapes.stroke(_scaled(outer, 0.84), Color(D.BG, 0.22), 1.5)
	else:
		_shapes.fill(outer, RIM)
		# Drum heads are pale; the bass drum's is dark.
		_shapes.fill(_scaled(outer, 0.86), D.mix(HEAD if shape == "drum" else Color8(84, 76, 104), color, 0.10 + 0.3 * lit))
	_shapes.stroke(outer, edge, 4.0 if pressed else (3.0 if next else 2.0))
	if note > 0.0:
		D.note_target(_shapes, _scaled(outer, note), D.mix(color, D.BG, 0.35 if shape == "drum" else 0.0), lit)


func _drum_name(outer: Rect2, piece: String) -> void:
	## Over the notes, so a drum can always be read.
	var dark: bool = Instruments.kit_map[piece][3] == "drum"
	D.glow_text(self, outer.get_center(), Instruments.drum_name(piece).to_upper(), 16 if outer.size.x > 90.0 else 14,
		Color8(16, 12, 24) if dark else D.TEXT, "center", "middle", D.condensed(), 0.0, Color(0, 0, 0, 0), not dark)


func _lane_flash(near: PackedVector2Array, far: PackedVector2Array, burst: Dictionary, age: float) -> void:
	## A hit sends light back up its lane.
	if burst["judgement"] != "miss" and age < 0.3:
		D.band(self, near, far, Color(burst["color"], 0.55 * (1.0 - age / 0.3)), Color(burst["color"], 0.0))


func _drum_footer(rect: Rect2, cx: float) -> void:
	if scene["waiting"]:
		D.outlined(self, Vector2(cx, rect.position.y + 30), tr("Waiting for you: hit the glowing drum"), 17, D.TEXT, "center", "top")
	if scene["mode"] == "names":
		var groups := _next_groups(3)
		if not groups.is_empty():
			var later := []
			for g in groups.slice(1):
				later.append(_group_text(g)[0])
			D.text(self, Vector2(rect.end.x - 24, rect.end.y - 78), tr("NEXT"), 14, D.ACCENT, "right", "top", false, D.condensed())
			D.glow_text(self, Vector2(rect.end.x - 24, rect.end.y - 60), _group_text(groups[0])[0], 30, D.TEXT, "right", "top",
				D.display(), 0.6, D.ACCENT)
			if not later.is_empty():
				D.text(self, Vector2(rect.end.x - 24, rect.end.y - 22), _then(later, "   ·   ", 15, rect.size.x - 30.0), 15, D.MUTED, "right",
					"top", false, D.condensed())


func _draw_judgement(pos: Vector2) -> void:
	## One word for the latest hit, so simultaneous hits never stack up.
	var newest := {}
	for b in scene["bursts"]:
		if newest.is_empty() or b["born"] > newest["born"]:
			newest = b
	if not newest.is_empty():
		var age: float = (Time.get_ticks_usec() - newest["born"]) / 1e6
		D.judgement_label(self, pos, newest["judgement"], age)
		if newest["judgement"] in ["great", "good"] and newest.has("offset") and not newest.get("sung", false):
			D.early_late_label(self, pos, newest["offset"], age)

# ---- vocals ------------------------------------------------------------------------------------------

func _draw_vocals() -> void:
	## Karaoke-style: time runs right to left past a line, each sung note is a bar at its pitch,
	## the singer's voice is the dot (and its trail), and the words below light up as they're sung.
	var w: float = size.x - scene.get("reserve_right", 0.0)  # (a lesson's card is beside it)
	var h := size.y
	var now: float = scene["now"]
	var area := Rect2(80, 100, w - 110, h * 0.52)
	var now_x := area.position.x + area.size.x * 0.24
	var ahead: float = scene["lookahead"] * 1.6
	var px_per_s := (area.end.x - now_x) / ahead
	var behind := (now_x - area.position.x) / px_per_s
	var lo: int = layout["low"]
	var hi: int = layout["high"]
	var row := area.size.y / float(hi - lo + 1)
	var y_of := func(m: float) -> float: return area.end.y - (m - lo + 0.5) * row
	var x_of := func(t: float) -> float: return now_x + (t - now) * px_per_s
	D.box(self, area.grow(2), Color(0, 0, 0, 0.4), 14)
	D.gradient_rect(self, area, Color(D.ROAD, 0.92), Color(D.SURFACE, 0.92))
	D.box(self, area, Color(0, 0, 0, 0), 12, Color(D.LINE, 0.8), 1)
	for m in range(lo, hi + 1) if layout.get("pitched", true) else []:
		var y: float = y_of.call(m)
		var is_c := posmod(m, 12) == 0
		draw_line(Vector2(area.position.x + 4, y), Vector2(area.end.x - 4, y), Color(1, 1, 1, 0.09 if is_c else 0.035), 1.0)
		if scene["mode"] == "diagram" or is_c:
			D.text(self, Vector2(area.position.x - 10, y), Instruments.note_with_octave(m, layout["flats"]), 14,
				D.TEXT if is_c else D.MUTED, "right", "middle", false, D.condensed())
	for n in scene.get("other_voice", []):  # the voice beside yours: thin and pale
		var from: float = maxf(area.position.x + 2, x_of.call(float(n["t"])))
		var to: float = minf(area.end.x - 2, x_of.call(float(n["t"]) + float(n["d"])))
		if to - from >= 2.0:
			var y: float = y_of.call(int(n["midi"]))
			var thick := clampf(row * 0.26, 3.0, 8.0)
			D.box(self, Rect2(from, y - thick / 2.0, to - from, thick), Color(D.TEXT, 0.26), int(thick / 2.0))
	_word_end = [-INF, -INF]
	for t in _visible(now - behind, now + ahead):
		var t0: float = t["t"]
		var t1: float = t0 + float(t["d"])
		if t1 < now - behind or t0 > now + ahead:
			continue
		var m: int = t["parts"][0]["midi"]
		var x0: float = maxf(area.position.x + 2, x_of.call(t0))
		var x1: float = minf(area.end.x - 2, x_of.call(t1))
		if x1 - x0 < 2.0:
			continue
		if t["kind"] == "spoken":
			_shapes.flush()
			_draw_rapped(t, Rect2(x0, area.position.y + area.size.y * 0.22, x1 - x0, area.size.y * 0.56), x_of.call(t0), now)
			continue
		var r := Rect2(x0, y_of.call(m) - row * 0.38, x1 - x0, row * 0.76)
		var base := D.ACCENT2
		if t["state"] == "hit":
			base = D.judgement_color(t["judgement"])
		elif t["state"] == "missed":
			base = D.LINE
		var coming := clampf(1.0 - (t0 - now) / 1.0, 0.0, 1.0) if t["state"] == "pending" else 0.0
		D.gem(_shapes, r, base, int(minf(8.0, r.size.y * 0.5)), 0.65 + 0.35 * coming if t["state"] != "missed" else 0.5)
		var sung: float = t.get("sung", 0.0)
		if sung > 0.0 and t["state"] == "pending":  # how much has been sung in tune so far
			var fill := clampf(sung / maxf(float(t["d"]), 0.01), 0.0, 1.0)
			_shapes.flush()
			D.box(self, Rect2(r.position, Vector2(maxf(r.size.y, r.size.x * fill), r.size.y)), D.judgement_color("perfect"), 6)
		if t.has("vib") or t.has("from") or t.has("to"):
			_shapes.flush()
			_draw_manner(t, area, x_of, y_of, base if t["state"] != "missed" else D.LINE)
		if scene["mode"] == "names" and r.size.x > 40 and row > 14:
			D.text(self, r.position + Vector2(8, r.size.y / 2.0), t["label"], 12, D.BG, "left", "middle", true, null, _shapes)
	_shapes.flush()
	D.glow_line(self, Vector2(now_x, area.position.y + 4), Vector2(now_x, area.end.y - 4), Color(1, 1, 1, 0.9), 2.0, 1.2)
	# The voice: a trail behind the line, the dot on it.
	var trail: Array = scene.get("voice", [])
	var prev := Vector2(-1, -1)
	for v in trail:
		if is_nan(v[1]):
			prev = Vector2(-1, -1)
			continue
		var p := Vector2(x_of.call(v[0]), clampf(y_of.call(v[1]), area.position.y, area.end.y))
		if prev.x >= 0.0 and absf(p.y - prev.y) < row * 2.5 and p.x >= area.position.x:
			draw_line(prev, p, Color(D.ACCENT, 0.22), 7.0, true)
			draw_line(prev, p, Color(D.TEXT, 0.85), 2.0, true)
		prev = p
	if not trail.is_empty() and not is_nan(trail[-1][1]):
		var dot := Vector2(now_x, clampf(y_of.call(trail[-1][1]), area.position.y, area.end.y))
		var on: bool = scene.get("voice_on", false)
		_shapes.dot(dot, 18.0, Color(D.judgement_color("perfect") if on else D.ACCENT, 0.22))
		_shapes.disc(dot, 9.0, D.judgement_color("perfect") if on else D.TEXT)
		_shapes.flush()
	var now_usec := Time.get_ticks_usec()
	for b in scene["bursts"]:
		if b.has("midi"):
			var c := Vector2(now_x, y_of.call(float(b["midi"])))
			D.hit_effect(self, _shapes, Rect2(c - Vector2(row * 1.4, row * 1.4), Vector2(row * 2.8, row * 2.8)), b["color"],
				b["judgement"], (now_usec - b["born"]) / 1e6)
	_draw_judgement(Vector2(now_x + 90, area.position.y + 34))
	_draw_lyrics(Rect2(40, area.end.y + 18, w - 80, h - area.end.y - 60), now)


func _draw_manner(t: Dictionary, area: Rect2, x_of: Callable, y_of: Callable, tint: Color) -> void:
	## How a note is sung in the song: a tail where the voice slides in or falls off, and a wave through
	## the held part for vibrato. A hint, not something that's scored.
	var t0 := float(t["t"])
	var t1 := t0 + float(t["d"])
	var m := float(t["parts"][0]["midi"])
	var inside := func(p: Vector2) -> Vector2: return Vector2(clampf(p.x, area.position.x + 2, area.end.x - 2), clampf(p.y, area.position.y + 2, area.end.y - 2))
	for tail in [["from", t0 - 0.16, t0 + 0.02], ["to", t1 - 0.02, t1 + 0.2]]:
		if not t.has(tail[0]) or x_of.call(tail[1]) < area.position.x or x_of.call(tail[2]) > area.end.x:
			continue
		var away := float(t[tail[0]])
		var line := PackedVector2Array()
		for k in 9:
			var u := k / 8.0
			var bend := (1.0 - u) * (1.0 - u) if tail[0] == "from" else u * u
			line.append(inside.call(Vector2(x_of.call(lerpf(tail[1], tail[2], u)), y_of.call(m + away * bend))))
		draw_polyline(line, Color(tint, 0.75), 3.5, true)
	if not t.has("vib") or float(t["d"]) < 0.35:
		return
	var wave := PackedVector2Array()
	var at := maxf(t0 + 0.2, _time_at(area.position.x + 4, x_of))
	var stop := minf(t1 - 0.04, _time_at(area.end.x - 4, x_of))
	var tall := clampf(float(t["vib"]), 0.25, 0.6) * absf(y_of.call(m + 1.0) - y_of.call(m)) * 0.45
	while at < stop:
		wave.append(Vector2(x_of.call(at), y_of.call(m) + sin((at - t0) * TAU * 5.5) * tall))
		at += 0.018
	if wave.size() > 3:
		draw_polyline(wave, Color(D.BG, 0.55), 2.0, true)


static func _time_at(x: float, x_of: Callable) -> float:
	var zero: float = x_of.call(0.0)
	return (x - zero) / (float(x_of.call(1.0)) - zero)


var _word_end := [-INF, -INF]  ## where the last word on each line above the rapped blocks ends


func _draw_rapped(t: Dictionary, r: Rect2, start_x: float, now: float) -> void:
	## A rapped syllable: a tall block (any pitch will do) with its word on it, lit as it's said.
	var tint := D.ACCENT_WARM
	if t["state"] == "hit":
		tint = D.judgement_color(t["judgement"])
	elif t["state"] == "missed":
		tint = D.LINE
	var coming := clampf(1.0 - (float(t["t"]) - now), 0.0, 1.0) if t["state"] == "pending" else 0.5
	var radius := int(minf(8.0, r.size.x * 0.4))
	D.box(self, r, Color(tint, 0.16 + 0.22 * coming), radius, Color(tint, 0.55 + 0.4 * coming), 2)
	if r.position.x <= start_x + 1.0:  # its front edge, the moment to say it
		D.glow_line(self, Vector2(r.position.x + 2, r.position.y + 6), Vector2(r.position.x + 2, r.end.y - 6),
			Color(D.mix(tint, Color.WHITE, 0.5), 0.5 + 0.5 * coming), 3.0, coming)
	if t["detail"] == "":
		return
	var wide := D.condensed().get_string_size(t["detail"], HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	for line in 2:  # quick words take turns on two lines, so they never run into each other
		if start_x >= _word_end[line]:
			_word_end[line] = start_x + wide + 8.0
			D.text(self, Vector2(start_x + 2, r.position.y - 4 - 18 * line), t["detail"], 16, Color(D.TEXT, 0.6 + 0.4 * coming),
				"left", "bottom", false, D.condensed())
			return


func _draw_lyrics(rect: Rect2, now: float) -> void:
	## The line being sung, word by word as it's reached, and the next line under it.
	var words: Array = scene.get("lyrics", [])
	if words.is_empty():
		D.text(self, rect.get_center(), tr("No lyrics for this song yet: add them in the song list (Lyrics…)"), 16, D.MUTED,
			"center", "middle")
		return
	var current := -1
	for w in words:
		if float(w["t"]) <= now + 0.25:
			current = int(w["line"])
	var first_line: int = int(words[0]["line"])
	if current < 0:
		current = first_line
	# Between lines (the last word of a line has ended and the next starts soon), show the next one.
	var line_words := words.filter(func(w): return int(w["line"]) == current)
	var last: Dictionary = line_words[-1]
	if now > float(last["t"]) + float(last["d"]) + 0.6:
		var later := words.filter(func(w): return int(w["line"]) > current)
		if not later.is_empty():
			current = int(later[0]["line"])
			line_words = words.filter(func(w): return int(w["line"]) == current)
	var size_big := 30
	var font := D.font(true)
	var widths := []
	var total := 0.0
	for i in line_words.size():
		var said := str(line_words[i]["text"])
		var after := str(line_words[i + 1]["text"]) if i + 1 < line_words.size() else ""
		var width := font.get_string_size(said + (" " if after != "" and Lyrics.spaced(said, after) else ""), HORIZONTAL_ALIGNMENT_LEFT, -1, size_big).x
		widths.append(width)
		total += width
	var leftward := Lyrics.right_to_left(Lyrics.line(line_words.map(func(w): return str(w["text"]))))  # Arabic, Hebrew
	var x := rect.get_center().x - total / 2.0
	var y := rect.position.y + 30
	for i in Lyrics.visual_order(line_words.map(func(w): return str(w["text"])), leftward):  # from the left
		var w: Dictionary = line_words[i]
		var t0 := float(w["t"])
		var colour := D.MUTED
		if now >= t0 + float(w["d"]):
			colour = D.judgement_color("perfect")
		elif now >= t0:
			colour = D.TEXT
		D.outlined(self, Vector2(x + widths[i] / 2.0, y), str(w["text"]), size_big, colour)
		x += widths[i]
	var next_words := words.filter(func(w): return int(w["line"]) == current + 1)
	if not next_words.is_empty():
		var text := Lyrics.line(next_words.map(func(w): return str(w["text"])))
		D.text(self, Vector2(rect.get_center().x, y + 46), text, 20, Color8(120, 128, 160), "center", "middle")


# ---- the song's own pad kit ------------------------------------------------------------------------

func _then(later: Array, between: String, px_size: int, room: float) -> String:
	## What comes after the next note: as many as there's room for.
	var words := tr("THEN   %s") % between.join(later)
	while later.size() > 1 and D.condensed().get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, px_size).x > room:
		later = later.slice(0, -1)
		words = tr("THEN   %s") % between.join(later)
	return words


static func make_pad_layout(kit: Dictionary, mode: String, flats: bool) -> Dictionary:
	var l := {"kind": "padkit", "lanes": [], "allow_perspective": false, "kick_bar": false, "margin": 0,
		"mode": mode, "flats": flats, "tuning": {}, "index": {}, "cells": {}, "by_cell": {}}
	for s in kit.get("sounds", []):
		var cell := Vector2i(int(s["pad"][1]), int(s["pad"][0]))
		l["index"][s["id"]] = l["lanes"].size()
		l["lanes"].append({"x": 0.0, "w": 0.0, "label": Songs.pad_label(s), "color": Color(s["color"]), "key": s["id"]})
		l["cells"][s["id"]] = cell
		l["by_cell"][cell] = s
	# Melodic pads: several pads can play the same note; every one of them answers to it.
	var by_id := {}
	for s in kit.get("sounds", []):
		by_id[s["id"]] = s
	for key in kit.get("by_cell", {}):
		var cell := Vector2i(int(key.get_slice(",", 0)), int(key.get_slice(",", 1)))
		if by_id.has(kit["by_cell"][key]):
			l["by_cell"][cell] = by_id[kit["by_cell"][key]]
	l["melodic"] = kit.get("melodic", false)
	return l


func pad_rect(cell: Vector2i, rect: Rect2) -> Rect2:
	## A pad's square on screen (row 0 at the bottom, like the controller).
	var side := minf(rect.size.y - 24.0, rect.size.x * 0.62)
	var origin := Vector2(rect.get_center().x - side / 2.0, rect.position.y + (rect.size.y - side) / 2.0)
	var step := side / 8.0
	return Rect2(origin + Vector2(cell.x * step, (7 - cell.y) * step) + Vector2(3, 3), Vector2(step - 6, step - 6))


func pad_at(rect: Rect2, point: Vector2) -> Vector2i:
	for row in 8:
		for col in 8:
			if pad_rect(Vector2i(col, row), rect).has_point(point):
				return Vector2i(col, row)
	return Vector2i(-1, -1)


func _draw_padkit(rect: Rect2) -> void:
	var grid: Array = scene.get("pad_grid", [])
	var now_usec := Time.get_ticks_usec()
	var by_cell: Dictionary = layout["by_cell"]
	var pads := _the_pads()
	_pads_shown = true  # (behind all the rest)
	pads.begin([rect, TranslationServer.get_locale()], pad_rect.bind(rect), 8)
	var px_size := 15 if pad_rect(Vector2i.ZERO, rect).size.x > 60 else 11
	for i in Pads.COUNT:
		var lit: Color = grid[i] if grid.size() == Pads.COUNT else Color.BLACK
		var sound: Dictionary = by_cell.get(Vector2i(i % 8, i / 8), {})
		var strength := minf(1.0, lit.get_luminance() * 1.8 + 0.3 * float(lit != Color.BLACK))
		var peak := maxf(maxf(lit.r, lit.g), maxf(lit.b, 0.001))
		var hue := Color(lit.r / peak, lit.g / peak, lit.b / peak)  # the light's colour at full brightness
		if sound.is_empty():
			pads.light(i, hue, strength, false)
			pads.label(i, "", px_size, D.TEXT)
		else:
			pads.light(i, hue, strength, now_usec - scene["pressed_lanes"].get(sound["id"], -10000000) < 150000, Color(sound["color"]))
			pads.label(i, Songs.pad_label(sound), px_size, Color8(16, 12, 24) if strength > 0.6 and hue.get_luminance() > 0.45 else D.TEXT)
	pads.done()
	for b in scene["bursts"]:
		var cell: Vector2i = layout["cells"].get(b["key"], Vector2i(-1, -1))
		if cell.x >= 0:
			D.hit_effect(self, _shapes, pad_rect(cell, rect), b["color"], b["judgement"], (now_usec - b["born"]) / 1e6)
	_draw_judgement(Vector2(rect.get_center().x, rect.position.y + 18))
	if scene["mode"] == "names":
		var groups := _next_groups(3)
		if not groups.is_empty():
			D.text(self, Vector2(rect.end.x - 24, rect.end.y - 52), tr("Next: %s") % groups[0][0]["label"], 22, D.TEXT, "right", "top", true)
	if scene["waiting"]:
		D.outlined(self, Vector2(rect.get_center().x, rect.end.y - 12), tr("Waiting for you: press the lit pads"), 17, D.TEXT, "center", "bottom")


# ---- HUD -----------------------------------------------------------------------------------------

func _animate_hud(delta: float) -> void:
	## The score counts up to its new value, and the multiplier badge pops when it changes.
	if not scene.has("stats"):
		return
	var score := float(scene["stats"]["score"])
	if score < _score_shown or score - _score_shown > 3000.0:
		_score_shown = score
	else:
		_score_shown = minf(score, _score_shown + maxf(1.0, (score - _score_shown) * 14.0 * delta))
	var level := int(scene["multiplier"])
	if level != _level_shown:
		_level_shown = level
		_level_since = 0.0
	_level_since += delta


func _draw_progress(on: CanvasItem, shapes: Shapes) -> void:
	## Along the top: magenta to coral, a lit head, the sections as ticks.
	var duration: float = scene["duration"]
	var bar := Rect2(14, 8, size.x - 28, 5)
	D.box(on, bar, Color(D.SURFACE_HI, 0.9), 3)
	var frac := clampf(scene["now"] / duration, 0.0, 1.0) if duration > 0 else 0.0
	if frac > 0.0:
		var done := Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y))
		D.gradient_rect(on, done, D.ACCENT, D.mix(D.ACCENT, D.ACCENT_WARM, frac), true)
		shapes.dot(Vector2(done.end.x, bar.get_center().y), 5.0, Color.WHITE)
		shapes.dot(Vector2(done.end.x, bar.get_center().y), 11.0, Color(D.ACCENT, 0.3))
		shapes.flush()
	if scene["loop"] != Vector2.ZERO:
		var a: float = bar.position.x + bar.size.x * scene["loop"].x / duration
		var b: float = bar.position.x + bar.size.x * scene["loop"].y / duration
		D.box(on, Rect2(a, bar.position.y - 3, b - a, bar.size.y + 6), Color(0, 0, 0, 0), 4, D.GOOD, 2)
	for sec in scene["sections"]:
		var x: float = bar.position.x + bar.size.x * sec["start"] / duration
		on.draw_line(Vector2(x, bar.position.y - 2), Vector2(x, bar.end.y + 2), Color(D.TEXT, 0.45), 1.0)


func _section_now() -> Array:
	## Where in the song: its name, and how bright (brighter as it starts).
	for sec in scene["sections"]:
		if scene["now"] >= sec["start"] and scene["now"] < sec["end"]:
			return [str(sec["name"]), 0.6 + 0.4 * clampf(1.0 - (scene["now"] - float(sec["start"]) - 1.0) / 1.0, 0.0, 1.0)]
	return []


func _hud_says() -> Array:
	## All that _draw_hud goes by: it's drawn again when one of these changes.
	var stats: Dictionary = scene["stats"]
	return [size.x, roundi(_score_shown), scene.get("ahead"), int(scene["multiplier"]), D.ease_out(_level_since / 0.3), stats["streak"],
		stats["best_streak"], scene["title"], _section_now(), roundi(scene["accuracy"] * 100.0), int(maxf(0.0, scene["now"])), scene["duration"],
		roundi(scene["speed"] * 100.0)]


func _draw_hud(on: CanvasItem, _on_shapes: Shapes) -> void:
	var w := size.x
	var stats: Dictionary = scene["stats"]
	var narrow := w < 520.0  # band mode with three or four players: only what fits
	# Left: the score, the multiplier badge (clear of the score's commas), the streak.
	D.glow_text(on, Vector2(20, 18), _thousands(roundi(_score_shown)), 38, D.TEXT, "left", "top", D.display(), 0.6, D.ACCENT)
	if scene.get("ahead") != null:  # against your best run at this moment
		var after := 34.0 + D.display().get_string_size(_thousands(roundi(_score_shown)), HORIZONTAL_ALIGNMENT_LEFT, -1, 38).x
		var ahead := int(scene["ahead"])
		D.text(on, Vector2(after, 24), tr("LEVEL") if ahead == 0 else ("+" if ahead > 0 else "−") + _thousands(absi(ahead)), 19,
			D.GOOD if ahead >= 0 else D.ACCENT_WARM, "left", "top", false, D.display())
		D.text(on, Vector2(after, 45), tr("VS YOUR BEST"), 12, D.MUTED, "left", "top", false, D.condensed())
	var level: int = clampi(int(scene["multiplier"]), 1, 4)
	var badge := Rect2(22, 67, 46, 24)
	var bc: Color = D.MULTIPLIER_COLORS[level]
	badge = badge.grow(7.0 * (1.0 - D.ease_out(_level_since / 0.3)))
	D.box(on, badge, Color(bc, 0.2), 12, bc, 2)
	if level >= 2:
		D.box(on, badge.grow(4), Color(bc, 0.12), 16)
	D.text(on, badge.get_center(), "×%d" % level, 18, D.TEXT, "center", "middle", false, D.display())
	D.text(on, Vector2(badge.end.x + 10, badge.get_center().y), tr("STREAK %d") % stats["streak"] if narrow
		else tr("STREAK %d   ·   BEST %d") % [stats["streak"], stats["best_streak"]],
		15, D.MUTED, "left", "middle", false, D.condensed())
	# Middle: what's playing.
	D.text(on, Vector2(w / 2.0, 22), str(scene["title"]).to_upper(), 17, Color(D.TEXT, 0.85), "center", "top", false,
		D.condensed())
	var section := _section_now()
	if not section.is_empty():
		D.text(on, Vector2(w / 2.0, 45), Words.section(section[0]).to_upper(), 15, Color(D.ACCENT2, section[1]), "center", "top", false,
			D.condensed())
	# Right: accuracy and time.
	D.glow_text(on, Vector2(w - 76, 22), "%d%%" % roundi(scene["accuracy"] * 100.0), 36, D.TEXT, "right", "top",
		D.display(), 0.5, D.ACCENT2)
	var clock := "%s / %s" % [_mmss(scene["now"]), _mmss(scene["duration"])]
	if not narrow:
		clock += tr("   ·   SPEED %d%%") % roundi(scene["speed"] * 100.0)
	D.text(on, Vector2(w - 76, 66), clock,
		15, D.MUTED, "right", "top", false, D.condensed())


func _draw_top(on: CanvasItem, _on_shapes: Shapes) -> void:
	if scene.get("meter", -1.0) >= 0.0:
		_draw_meter(on, Rect2(22, 100, 190, 10), scene["meter"])
	_draw_callout(on)


func _draw_callout(on: CanvasItem) -> void:
	## "50 IN A ROW", "x3", "FULL COMBO": lands big, settles, then fades, under the title.
	var callout: Dictionary = scene.get("callout", {})
	if callout.is_empty():
		return
	var age: float = (Time.get_ticks_usec() - int(callout["born"])) / 1e6
	if age > StageFx.CALLOUT_SECONDS:
		return
	var alpha := clampf(age / 0.08, 0.0, 1.0) * clampf((StageFx.CALLOUT_SECONDS - age) / 0.4, 0.0, 1.0)
	var px_size := int(lerpf(1.5, 1.0, D.ease_out(age / 0.22)) * clampf(size.y * 0.066, 34.0, 52.0))
	var at := Vector2(size.x / 2.0, hud_height() + 40.0)
	var half := D.display().get_string_size(callout["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, px_size).x / 2.0 + 90.0
	var tint: Color = callout["color"]
	# A soft dark strip behind it, so it reads over the notes, fading out to both sides.
	var dark := Color(D.BG, 0.72 * alpha)
	D.gradient_rect(on, Rect2(at.x - half, at.y - 26, half, 52), Color(D.BG, 0.0), dark, true)
	D.gradient_rect(on, Rect2(at.x, at.y - 26, half, 52), dark, Color(D.BG, 0.0), true)
	D.glow_text(on, at, callout["text"], px_size, Color(D.mix(tint, Color.WHITE, 0.35), alpha), "center", "middle",
		D.display(), 1.5, Color(tint, 1.0))


func _draw_meter(on: CanvasItem, r: Rect2, health: float) -> void:
	## The fail meter: red when nearly empty, amber in the middle, green when full.
	var low := health < 0.25
	var red: Color = D.judgement_color("miss")
	var amber: Color = D.judgement_color("good")
	D.box(on, r.grow(2.0), Color(D.SURFACE_HI, 0.9), 6, Color(D.LINE, 0.8), 1)
	var color: Color = red.lerp(amber, clampf(health / 0.5, 0.0, 1.0)) if health <= 0.5 \
		else amber.lerp(D.GOOD, (health - 0.5) / 0.5)
	if health > 0.0:
		D.box(on, Rect2(r.position, Vector2(maxf(r.size.y, r.size.x * health), r.size.y)), color, 5)
	if low:  # a pulsing red edge
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * TAU * 2.0)
		on.draw_rect(r.grow(3.0), Color(red, 0.4 + 0.6 * pulse), false, 2.0)
		D.text(on, Vector2(r.end.x + 10, r.get_center().y), tr("LOW"), 12, red, "left", "middle", true)


static func _mmss(t: float) -> String:
	t = maxf(0.0, t)
	return "%d:%02d" % [int(t / 60.0), int(fmod(t, 60.0))]


static func _thousands(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return s + out
