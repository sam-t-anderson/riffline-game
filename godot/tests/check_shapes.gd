extends SceneTree
## Whether shapes.gd's circles, lines and notes, draw.gd's shaded quads, pads.gd's pads and keys.gd's keys look exactly like
## the engine's own shapes, which take the graphics driver many times the work. Needs a window (headless draws nothing):
##   godot --audio-driver Dummy --path godot --script res://tests/check_shapes.gd
## Prints how many pixels differ by more than 2 of 255, and quits with 1 if it's more than a few: where an edge goes
## right through the middle of a pixel, the last digit decides which side it's on.

const D := preload("res://scripts/draw.gd")
const Shapes := preload("res://scripts/shapes.gd")
const Pads := preload("res://scripts/pads.gd")
const Keys := preload("res://scripts/keys.gd")
const Instruments := preload("res://scripts/instruments.gd")
const SIZE := Vector2i(1200, 900)
const PAGES := 24
const PAD_PAGES := 12  ## after those
const NOTE_PAGES := 16  ## after those
const KEY_PAGES := 8  ## after those
const FEW := 30  ## of 64,800,000 pixels

var things := []  # [what, its values...]
var shapes := Shapes.new()
var pads := []  # [colour, how lit, pressed, its bar's colour, name] for each
var kept := Pads.new()
var pads_at := Rect2()
var pads_round := 8
var keyboard := Keys.new()
var keys := []  # [midi, black, where, its light, how lit] for each


func _initialize() -> void:
	_go.call_deferred()


func _view(paint: Callable) -> SubViewport:
	var view := SubViewport.new()
	view.size = SIZE
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var ground := ColorRect.new()
	ground.color = Color8(60, 90, 120)
	ground.size = SIZE
	view.add_child(ground)
	var item := Node2D.new()
	item.draw.connect(paint.bind(item))
	view.add_child(item)
	root.add_child(view)
	return view


func _pad_rect(at: Vector2i) -> Rect2:
	var cell := pads_at.size / 8.0
	return Rect2(pads_at.position + Vector2(at.x, 7 - at.y) * cell, cell).grow(-cell.x * 0.07)


func _pads_by_engine(item: Node2D) -> void:
	## A silicone pad: a dark well and the pad, matte, lit in a colour.
	for i in pads.size():
		var rect := _pad_rect(Vector2i(i % 8, i / 8))
		var lit: float = pads[i][1]
		D.box(item, rect.grow(2), Color(0, 0, 0, 0.5), pads_round + 2)
		if lit > 0.05:
			D.box(item, rect.grow(rect.size.x * 0.14), Color(pads[i][0], 0.2 * lit), pads_round + 8)
		var body := D.mix(Color8(30, 26, 46), pads[i][0], lit)
		D.box(item, rect, D.mix(body, Color.BLACK, 0.3), pads_round)
		D.box(item, Rect2(rect.position, Vector2(rect.size.x, rect.size.y * 0.9)), body, pads_round)
		D.box(item, rect, Color(0, 0, 0, 0), pads_round, Color.WHITE if pads[i][2] else Color(D.mix(body, Color.WHITE, 0.4), 0.7), 3 if pads[i][2] else 1)
		if pads[i][3].a > 0.0:
			item.draw_rect(Rect2(rect.position.x + 8, rect.end.y - 8, rect.size.x - 16, 3), pads[i][3])
		D.text(item, rect.get_center(), pads[i][4], int(rect.size.x / 3.0), D.TEXT, "center", "middle", false, D.condensed())


func _gem_by_engine(item: Node2D, rect: Rect2, color: Color, radius: int, fade: float) -> void:
	## A note on a highway: flat and matte, inside a darker edge, with a thin dark gap round it.
	D.box(item, rect.grow(1.5), Color(D.BG, 0.9 * fade), radius + 1)
	D.box(item, rect, Color(D.mix(color, D.BG, 0.06), fade), radius, Color(D.mix(color, D.BG, 0.45), fade), roundi(clampf(rect.size.y * 0.13, 1.5, 3.5)))


func _keys_by_engine(item: Node2D) -> void:
	for black in [false, true]:
		for k in keys:
			if k[1] != black:
				continue
			var r: Rect2 = k[2]
			if black:
				_shade(item, r, D.mix(Color8(40, 38, 48), k[3], k[4] * 0.85), D.mix(Color8(10, 10, 14), k[3], k[4] * 0.6))
				item.draw_rect(Rect2(r.position.x + 2, r.position.y + 2, r.size.x - 4, r.size.y * 0.1), Color(1, 1, 1, 0.12))
			else:
				_shade(item, r, D.mix(Color8(252, 252, 250), k[3], k[4] * 0.8), D.mix(Color8(214, 214, 222), k[3], k[4] * 0.9))
				item.draw_line(Vector2(r.end.x, r.position.y), r.end, Color(0, 0, 0, 0.25), 1.0)
				item.draw_rect(Rect2(r.position.x, r.end.y - 5, r.size.x, 5), Color(0, 0, 0, 0.12))
			if k[4] > 0.5:
				item.draw_rect(Rect2(r.position, Vector2(r.size.x, 3)), Color(k[3], k[4]))


func _shade(item: Node2D, r: Rect2, top: Color, bottom: Color) -> void:
	item.draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
		PackedColorArray([top, top, bottom, bottom]))


func _by_engine(item: Node2D) -> void:
	_pads_by_engine(item)
	_keys_by_engine(item)
	for t in things:
		match t[0]:
			"fill", "stroke":
				var rect: Rect2 = t[1]
				var n := snappedi(clampi(int((rect.size.x + rect.size.y) * 0.3), 12, 96), 4)
				var round := PackedVector2Array()
				for i in n + 1:
					round.append(Vector2.from_angle(TAU * (i % n) / n))
				round = Transform2D(Vector2(rect.size.x / 2.0, 0), Vector2(0, rect.size.y / 2.0), rect.get_center()) * round
				if t[0] == "fill":
					var fan := PackedInt32Array()
					for i in range(1, n - 1):
						fan.append_array([0, i, i + 1])
					RenderingServer.canvas_item_add_triangle_array(item.get_canvas_item(), fan, round, PackedColorArray([t[2]]))
				if t[0] == "stroke" or t[2].a > 0.25:
					item.draw_polyline(round, t[2], t[3] if t[0] == "stroke" else 1.0, true)
			"dot":
				item.draw_circle(t[1], t[3], t[2])
			"line":
				item.draw_polyline_colors(PackedVector2Array([t[1], t[3]]), PackedColorArray([Color(t[2], t[2].a * t[5]), t[2]]), t[4], true)
			"arc":
				var line := PackedVector2Array()
				for i in 13:
					var a: float = t[3] + (i - 6) / 6.0 * t[4]
					line.append(t[1] + Vector2(sin(a), cos(a)) * t[5])
				item.draw_polyline(line, t[2], t[6], true)
			"shade":
				item.draw_polygon(t[1], PackedColorArray([t[2], t[3], t[3], t[2]]))
			"gem":
				_gem_by_engine(item, t[1], t[2], t[3], t[4])
				if t[5] != "":
					D.text(item, t[1].get_center(), t[5], 16, Color8(16, 19, 31), "center", "middle", true)
			"tail":
				for wide in [2.2, 1.0]:
					var near := Color(t[2], 0.22 if t[6] else 0.1) if wide > 1.0 else D.mix(D.ROAD, t[2], 0.85 if t[6] else 0.55)
					var far := Color(t[2], 0.02) if wide > 1.0 else D.mix(D.ROAD, t[2], 0.3)
					item.draw_polygon(PackedVector2Array([t[1] - Vector2(t[4] * wide, 0), t[3] - Vector2(t[5] * wide, 0), t[3] + Vector2(t[5] * wide, 0),
						t[1] + Vector2(t[4] * wide, 0)]), PackedColorArray([near, far, far, near]))
			"disc":
				item.draw_circle(t[1], t[3], t[2], true, -1.0, true)
			"ring":
				item.draw_arc(t[1], t[3], 0, TAU, t[5] + 1, t[2], t[4], true)
	_others(item)


func _by_shapes(item: Node2D) -> void:
	item.material = Shapes.material()
	if not pads.is_empty() and not kept.visible:
		kept.paint(item)
	shapes.begin(item)
	for t in things:
		match t[0]:
			"fill": shapes.fill(t[1], t[2])
			"stroke": shapes.stroke(t[1], t[2], t[3])
			"dot": shapes.dot(t[1], t[3], t[2])
			"line": shapes.line(t[1], t[3], t[2], t[4], t[5])
			"arc": shapes.arc(t[1], t[3], t[4], t[5], t[2], t[6])
			"shade":
				shapes.flush()
				D.gradient_quad(item, t[1], t[2], t[3])
			"gem":
				D.gem(shapes, t[1], t[2], t[3], t[4])
				if t[5] != "":
					D.text(item, t[1].get_center(), t[5], 16, Color8(16, 19, 31), "center", "middle", true, null, shapes)
			"tail": shapes.tail(t[1], t[3], t[4], t[5], t[2], t[6])
			"disc": shapes.disc(t[1], t[3], t[2])
			"ring": shapes.ring(t[1], t[3], t[2], t[4], t[5])
	shapes.flush()
	if not keys.is_empty():
		for black in [false, true]:
			keyboard.draw(item, black)
	_others(item)


func _others(item: Node2D) -> void:
	## What else is drawn with the same material: it mustn't change.
	D.text(item, Vector2(20, 20), "SNARE 12,345", 38, Color.WHITE, "left", "top", false, D.display())
	D.glow_text(item, Vector2(600, 30), "PERFECT", 40, Color(D.GOOD, 0.8))
	item.draw_line(Vector2(20, 80), Vector2(500, 130), Color(1, 1, 0, 0.7), 2.0, true)
	D.box(item, Rect2(20, 140, 200, 50), Color(1, 0, 1, 0.5), 12, Color.WHITE, 2)
	item.draw_rect(Rect2(460, 140, 100, 50), Color(0, 1, 1, 0.5))


func _pad_page(page: int, rng: RandomNumberGenerator) -> void:
	things.clear()
	pads.clear()
	kept.visible = page % 3 > 0  # (hidden, it's painted by the other's _draw)
	var side := snappedf(rng.randf_range(200, 680), [1.0, 0.01][page % 2])
	pads_at = Rect2(rng.randi_range(0, 400), 200, side, side)
	pads_round = [5, 8][page / 2 % 2]
	kept.begin([page], _pad_rect, pads_round)
	for i in Pads.COUNT:
		var bar := Color(rng.randf(), rng.randf(), rng.randf()) if rng.randf() < 0.5 else Color.TRANSPARENT
		pads.append([Color(rng.randf(), rng.randf(), rng.randf()), [0.0, rng.randf(), 1.0, 0.04][rng.randi() % 4], rng.randf() < 0.2, bar, ["", "KICK", "HAT 2"][rng.randi() % 3]])  # (names that fit: a longer one isn't cut off by the next pad any more)
		kept.light(i, pads[i][0], pads[i][1], pads[i][2], bar)
		kept.label(i, pads[i][4], int(_pad_rect(Vector2i.ZERO).size.x / 3.0), D.TEXT)
	kept.done()


func _page(page: int, rng: RandomNumberGenerator) -> void:
	things.clear()
	var spot := func() -> Vector2: return Vector2(rng.randf_range(0, SIZE.x), rng.randf_range(200, SIZE.y))
	for i in 60:  # (they overlap: what's over what counts too)
		var color := Color(rng.randf(), rng.randf(), rng.randf(), [1.0, 0.9, rng.randf(), 0.2][i % 4])
		var what: String = [["fill", "stroke"], ["fill", "stroke"], ["line", "arc"], ["dot", "fill", "arc", "shade", "line", "stroke"]][page % 4][i % (6 if page % 4 == 3 else 2)]
		match what:
			"fill", "stroke":
				var wide := rng.randf_range(2.0 if what == "fill" else 20.0, 40.0) if page % 8 == 0 else rng.randf_range(20.0, 420.0)
				var tall := wide * rng.randf_range(0.35, 1.0)
				things.append([what, Rect2(rng.randf_range(0, SIZE.x - wide), rng.randf_range(200, SIZE.y - tall), wide, tall), color, rng.randf_range(1.0, 5.0)])
			"dot":
				things.append([what, spot.call(), color, rng.randf_range(0.5, 12.0)])
			"line":
				things.append([what, spot.call(), color, spot.call(), [1.0, 1.5, 2.0, 9.0][rng.randi() % 4], [0.0, 1.0, 3.0][rng.randi() % 3]])
				if things[-1][5] > 1.0:
					things[-1][2].a *= 0.3
			"arc":
				things.append([what, Vector2(rng.randf_range(300, 900), rng.randf_range(100, 300)), color, rng.randf_range(-1.05, 1.05),
					rng.randf_range(0.04, 0.3), rng.randf_range(60, 600), [1.0, 2.0][rng.randi() % 2]])
			"shade":
				var at: Vector2 = spot.call()
				var up := -rng.randf_range(20, 200)  # (like the game's: the far edge level with the near one)
				things.append([what, PackedVector2Array([at, at + Vector2(rng.randf_range(-40, 40), up),
					at + Vector2(rng.randf_range(60, 200), up), at + Vector2(rng.randf_range(60, 200), 0)]), color, Color(color, 0.1)])


func _note_page(page: int, rng: RandomNumberGenerator) -> void:
	## Notes with their names and tails, many over each other; then the markers on a neck.
	things.clear()
	pads.clear()
	kept.hide()
	for i in 90:
		var color := Color(rng.randf(), rng.randf(), rng.randf())
		var at := Vector2(rng.randf_range(0, SIZE.x), rng.randf_range(250, SIZE.y))
		match [["gem"], ["tail"], ["disc", "ring"], ["gem", "tail", "gem", "disc"]][page % 4][i % [1, 1, 2, 4][page % 4]]:
			"gem":
				var size := Vector2(rng.randf_range(2.0 if i % 5 == 0 else 14.0, 260.0), rng.randf_range(5.0, 34.0))
				if i % 9 == 0:
					size.x = rng.randf_range(2.0, 9.0)
				things.append(["gem", Rect2(at - size / 2.0, size), color, rng.randi_range(2, 11), [1.0, rng.randf()][i % 2], ["", "A#", "12"][i % 3] if size.x > 30.0 else ""])
			"tail":
				var half := rng.randf_range(1.0, 30.0)
				things.append(["tail", at, color, at + Vector2(rng.randf_range(-90, 90), -rng.randf_range(1.0, 300.0)), half, half * rng.randf_range(0.3, 1.0), i % 3 == 0])
			"disc":
				things.append(["disc", at, Color(color, [1.0, rng.randf()][i % 2]), rng.randf_range(2.0, 24.0)])
			"ring":
				things.append(["ring", at, Color(color, [1.0, rng.randf()][i % 2]), rng.randf_range(6.0, 30.0), [2.0, 3.0][i % 2], [31, 35][i / 2 % 2]])


func _key_page(page: int, rng: RandomNumberGenerator) -> void:
	things.clear()
	var low := rng.randi_range(21, 60)
	var where := Rect2(rng.randf_range(0, 200), rng.randf_range(200, 500), rng.randf_range(400, 1000), rng.randf_range(80, 220))
	keys = Instruments.keyboard_geometry(low, low + rng.randi_range(12, 87 - (low - 21))).map(func(k: Dictionary) -> Array:
		return [k["midi"], k["black"], Rect2(where.position + Vector2(k["x"] * where.size.x + 1.0, 0), Vector2(k["w"] * where.size.x - 2.0,
			where.size.y * (0.62 if k["black"] else 1.0))), Color(rng.randf(), rng.randf(), rng.randf()), [0.0, 0.0, rng.randf()][rng.randi() % 3]])
	keyboard.begin([page], func() -> Array: return keys)
	for k in keys:
		if k[4] > 0.0:
			keyboard.light(k[0], k[3], k[4])


func _go() -> void:
	var views := [_view(_by_engine), _view(_by_shapes)]
	views[1].add_child(kept)
	kept.hide()
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var bad := 0
	var most := 0
	for page in PAGES + PAD_PAGES + NOTE_PAGES + KEY_PAGES:
		if page < PAGES:
			_page(page, rng)
		elif page < PAGES + PAD_PAGES:
			_pad_page(page, rng)
		elif page < PAGES + PAD_PAGES + NOTE_PAGES:
			_note_page(page, rng)
		else:
			_key_page(page, rng)
		var fade: float = [1.0, 1.0, 0.4][page % 3]  # (as while a screen fades in)
		for view in views:
			view.get_child(1).queue_redraw()
			view.get_child(1).modulate.a = fade
		kept.modulate.a = fade
		for i in 3:
			await process_frame
		var a: Image = views[0].get_texture().get_image()
		var b: Image = views[1].get_texture().get_image()
		var x := a.get_data()
		var y := b.get_data()
		if x == y:
			continue
		var here := 0
		for k in x.size():
			var off := absi(x[k] - y[k])
			if off > 2:
				here += 1
				most = maxi(most, off)
		bad += here
		if here > 0 and OS.get_cmdline_user_args().has("--save"):
			print("page %d: %d" % [page, here])
			a.save_png("user://engine-%d.png" % page)
			b.save_png("user://shapes-%d.png" % page)
	print("shapes: %d values of %d pixels differ by more than 2 of 255 (at most by %d)" % [bad, SIZE.x * SIZE.y * (PAGES + PAD_PAGES + NOTE_PAGES + KEY_PAGES), most])
	quit(int(bad > FEW))
