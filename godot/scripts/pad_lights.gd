## The colour of every pad on an 8x8 grid, frame by frame: the same picture goes to a
## Launchpad's LEDs and to the grid on screen.
##
## Layers, bottom to top: each pad's group colour (dim), presses coming up (the "get ready"
## colour, brighter on those to press next, and the "now" colour exactly while a press
## counts), a flash on a hit, red on a miss, then the
## optional effects: burst, ripple, spiral, drip, sparkle and a rain of light on streak
## milestones. Effects are soft and leave the pads that are coming up alone.
extends RefCounted

const Judge := preload("res://scripts/judge.gd")

const SIZE := 8
const EFFECTS := ["burst", "ripple", "spiral", "drip", "sparkle"]
const LOOKAHEAD := 1.5
const TOGETHER := 0.05  ## presses this close (seconds) light up as one
const EFFECT := 0.35  ## how bright the effects are, next to a pad to press

var colors := {"ready_from": Color8(40, 70, 255), "ready_to": Color8(60, 255, 140), "hit": Color.WHITE,
	"miss": Color8(255, 40, 40)}
var effects_on := true
var effect_set: Array = EFFECTS.duplicate()
var base := {}  ## Vector2i(col, row) -> group colour, for pads that have a sound

var _flashes: Array = []  ## [cell, colour, born seconds, life]
var _effects: Array = []  ## {"kind", "origin": Vector2i, "born", "seed", "color"}
var _next_effect := 0


func reset() -> void:
	_flashes.clear()
	_effects.clear()


func hit(cell: Vector2i, now: float, color := Color.WHITE) -> void:
	_flashes.append([cell, colors["hit"], now, 0.18])
	if effects_on and not effect_set.is_empty():
		var kind: String = effect_set[_next_effect % effect_set.size()]
		_next_effect += 1
		_effects.append({"kind": kind, "origin": cell, "born": now, "seed": randi(), "color": color})


func miss(cell: Vector2i, now: float) -> void:
	_flashes.append([cell, colors["miss"], now, 0.45])


func streak(now: float) -> void:
	## A rain of light across the grid (every 25 hits in a row).
	if effects_on:
		_effects.append({"kind": "rain", "origin": Vector2i(0, SIZE - 1), "born": now, "seed": randi(),
			"color": colors["ready_to"]})


static func counting(speed: float) -> float:
	## How long before and after its moment a press counts, in real seconds (the judge goes by the song's own time).
	return Judge.WINDOWS["good"] / maxf(speed, 0.1)


func frame(now: float, upcoming: Array, counts := counting(1.0)) -> Array:
	## The grid's colours (Array of SIZE*SIZE Colors, index row * SIZE + col; row 0 = bottom).
	## upcoming: [[cell, real seconds until the press], ...]; counts: see counting().
	var grid := []
	grid.resize(SIZE * SIZE)
	for i in grid.size():
		grid[i] = Color.BLACK
	for cell in base:
		_put(grid, cell, Color(base[cell]) * 0.14)
	var due := {}  # each pad's next press (a pad that's played again soon shows the first of them)
	var next := INF
	for entry in upcoming:
		var dt: float = entry[1]
		if dt > LOOKAHEAD or dt < -counts:
			continue
		due[entry[0]] = minf(dt, due.get(entry[0], INF))
		if dt > counts:
			next = minf(next, dt)
	for cell in due:
		var k := clampf(1.0 - due[cell] / LOOKAHEAD, 0.0, 1.0)
		if due[cell] <= counts:
			_put(grid, cell, colors["ready_to"], true)
		elif due[cell] - next <= TOGETHER:
			_put(grid, cell, Color(colors["ready_from"]) * (0.4 + 0.4 * k), true)
		else:
			_put(grid, cell, Color(colors["ready_from"]) * (0.1 + 0.1 * k), true)
	_flashes = _flashes.filter(func(f): return now - f[2] < f[3])
	for f in _flashes:
		var fade: float = 1.0 - (now - float(f[2])) / float(f[3])
		_put(grid, f[0], Color(f[1]) * fade, true)
	if effects_on:
		_effects = _effects.filter(func(e): return now - e["born"] < _life(e["kind"]))
		var glow := []
		glow.resize(grid.size())
		glow.fill(Color.BLACK)
		for e in _effects:
			_draw_effect(glow, e, now - e["born"])
		for i in glow.size():
			var cell := Vector2i(i % SIZE, i / SIZE)
			if not due.has(cell):
				_add(grid, cell, glow[i] * EFFECT)
	return grid


static func _life(kind: String) -> float:
	return {"burst": 0.6, "ripple": 0.9, "spiral": 0.8, "drip": 1.4, "sparkle": 0.7, "rain": 1.6}.get(kind, 0.6)


func _put(grid: Array, cell: Vector2i, c: Color, replace := false) -> void:
	if cell.x < 0 or cell.y < 0 or cell.x >= SIZE or cell.y >= SIZE:
		return
	var i := cell.y * SIZE + cell.x
	grid[i] = c if replace else Color(maxf(grid[i].r, c.r), maxf(grid[i].g, c.g), maxf(grid[i].b, c.b))


func _add(grid: Array, cell: Vector2i, c: Color) -> void:
	if cell.x < 0 or cell.y < 0 or cell.x >= SIZE or cell.y >= SIZE:
		return
	var i := cell.y * SIZE + cell.x
	grid[i] = Color(minf(1.0, grid[i].r + c.r), minf(1.0, grid[i].g + c.g), minf(1.0, grid[i].b + c.b))


func _draw_effect(grid: Array, e: Dictionary, age: float) -> void:
	var o: Vector2i = e["origin"]
	var tint: Color = Color(e["color"]).lerp(Color.WHITE, 0.25)
	var life := _life(e["kind"])
	var fade := 1.0 - age / life
	match e["kind"]:
		"burst":  # a ring that spreads outwards from the pad
			var radius := age * 12.0
			for y in SIZE:
				for x in SIZE:
					var d := Vector2(x - o.x, y - o.y).length()
					var band := 1.0 - absf(d - radius) / 0.9
					if band > 0.0:
						_add(grid, Vector2i(x, y), tint * band * fade)
		"ripple":  # softer rings, one after another
			for ring in 3:
				var radius := age * 8.0 - ring * 1.6
				if radius < 0.0:
					continue
				for y in SIZE:
					for x in SIZE:
						var band := 1.0 - absf(Vector2(x - o.x, y - o.y).length() - radius) / 0.7
						if band > 0.0:
							_add(grid, Vector2i(x, y), tint * band * fade * (0.6 - ring * 0.15))
		"spiral":  # an arm that winds outwards around the pad
			var steps := int(age / life * 28.0)
			for s in steps:
				var a := s * 0.75
				var r := s * 0.16
				var cell := o + Vector2i(roundi(cos(a) * r), roundi(sin(a) * r))
				_add(grid, cell, tint * (float(s) / maxf(1.0, steps)) * fade)
		"drip":  # a drop that runs down the grid, wandering left and right, and off the edge
			var rng := RandomNumberGenerator.new()
			rng.seed = int(e["seed"])
			var x := o.x
			var path := [o]
			for step in SIZE + 2:
				x = clampi(x + rng.randi_range(-1, 1), 0, SIZE - 1)
				path.append(Vector2i(x, o.y - step - 1))
			var head := int(age / life * path.size())
			for i in range(maxi(0, head - 3), mini(head + 1, path.size())):
				var trail := 1.0 - (head - i) / 4.0
				_add(grid, path[i], tint * trail * (0.4 + 0.6 * fade))
		"sparkle":  # twinkles scattered around the pad
			var rng := RandomNumberGenerator.new()
			rng.seed = int(e["seed"]) + int(age * 20.0)
			for i in 6:
				var cell := o + Vector2i(rng.randi_range(-3, 3), rng.randi_range(-3, 3))
				_add(grid, cell, tint * rng.randf_range(0.3, 1.0) * fade)
		"rain":  # streak milestone: columns of light falling across the whole grid
			var rng := RandomNumberGenerator.new()
			rng.seed = int(e["seed"])
			for col in SIZE:
				var offset := rng.randf_range(0.0, 0.6)
				var head := (age - offset) / (life - 0.6) * (SIZE + 3)
				for row in SIZE:
					var d := head - (SIZE - 1 - row)
					if d >= 0.0 and d < 3.0:
						_add(grid, Vector2i(col, row), tint * (1.0 - d / 3.0) * 0.8)
