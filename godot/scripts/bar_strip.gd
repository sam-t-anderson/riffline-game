## The song bar by bar: one flat block each, coloured by how it went. Click a bar to loop it,
## click another to stretch the loop to it. On the results screen and in the pause menu.
extends Control

const Unspoken := preload("res://scripts/unspoken.gd")
const D := preload("res://scripts/draw.gd")
const Songs := preload("res://scripts/songs.gd")
const Words := preload("res://scripts/words.gd")

signal picked(from: int, to: int)  ## bar numbers (0 is the first)

const CELL := Vector2(17, 20)
const GAP := 4.0

var bars: Array = []  ## from measure()
var from := -1  ## the bars chosen, or -1
var to := -1
var _hover := -1



func _notification(what: int) -> void:
	if what == NOTIFICATION_ACCESSIBILITY_UPDATE:
		Unspoken.picture(self)  # (for a screen reader)

static func measure(song: Dictionary, targets: Array) -> Array:
	## [{"start", "end", "section", "notes", "judged", "hit"}] for every bar of the song.
	var tempo: Dictionary = song["chart"]["tempo"]
	var lines: Array = tempo.get("downbeats", [])
	if lines.size() < 2:
		return []
	var out := []
	var sections: Array = song["chart"].get("sections", [])
	var s := 0
	for i in lines.size():
		var start := float(lines[i])
		var end: float = float(lines[i + 1]) if i + 1 < lines.size() else start + start - float(lines[i - 1])
		while s + 1 < sections.size() and float(sections[s + 1]["start"]) <= start + 0.05:
			s += 1
		out.append({"start": start, "end": minf(end, Songs.duration(song)), "section": str(sections[s]["name"]) if not sections.is_empty() else "",
			"notes": 0, "judged": 0, "hit": 0})
	for t in targets:
		var i := clampi(lines.bsearch(float(t["t"]) + 0.03, false) - 1, 0, out.size() - 1)  # a hair early is still this bar
		out[i]["notes"] += 1
		out[i]["judged"] += int(t["state"] != "pending")
		out[i]["hit"] += int(t["state"] == "hit")
	return out


static func hardest(list: Array, span := 4) -> Vector2i:
	## The `span` bars in a row with the most missed, as (first, last); (-1, -1) when nothing much was.
	var best := Vector2i(-1, -1)
	var most := 1  # one missed note isn't a trouble spot
	for i in maxi(1, list.size() - span + 1):
		var missed := 0
		for k in range(i, mini(i + span, list.size())):
			missed += int(list[k]["judged"]) - int(list[k]["hit"])
		if missed > most:
			most = missed
			best = Vector2i(i, mini(i + span, list.size()) - 1)
	if best.x < 0:
		return best
	while best.x < best.y and list[best.x]["judged"] == list[best.x]["hit"]:  # leave out clean bars at the ends
		best.x += 1
	while best.y > best.x and list[best.y]["judged"] == list[best.y]["hit"]:
		best.y -= 1
	return best


static func name_of(first: int, last: int) -> String:
	return "bar %d" % (first + 1) if first == last else "bars %d–%d" % [first + 1, last + 1]


static func color_of(bar: Dictionary) -> Color:
	if bar["notes"] == 0:
		return D.mix(D.SURFACE_HI, D.BG, 0.45)
	if bar["judged"] == 0:
		return D.LINE
	var share := float(bar["hit"]) / float(bar["judged"])
	return D.mix(D.judgement_color("perfect" if share >= 0.97 else ("great" if share >= 0.85 else ("good" if share >= 0.6 else "miss"))), D.BG, 0.12)


func _ready() -> void:
	accessibility_name = tr("Bar by bar")
	focus_mode = Control.FOCUS_ALL  # (keys and gamepads choose bars too)
	focus_entered.connect(queue_redraw)
	focus_exited.connect(func():
		_hover = -1
		queue_redraw())
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	resized.connect(_fit)
	mouse_exited.connect(func():
		_hover = -1
		queue_redraw())
	_fit()


func columns() -> int:
	## Whole phrases per row: 8, 16, 24... bars.
	return maxi(8, int((size.x + GAP) / (CELL.x + GAP)) / 8 * 8)


func _fit() -> void:
	custom_minimum_size.y = ceilf(bars.size() / float(columns())) * (CELL.y + GAP)
	queue_redraw()


func cell(i: int) -> Rect2:
	var wide := minf(CELL.x * 2.0, (size.x + GAP) / columns() - GAP)
	return Rect2(Vector2(i % columns() * (wide + GAP), i / columns() * (CELL.y + GAP)), Vector2(wide, CELL.y))


func bar_at(point: Vector2) -> int:
	for i in bars.size():
		if cell(i).grow(GAP / 2.0).has_point(point):
			return i
	return -1


func _gui_input(event: InputEvent) -> void:
	## With keys or a gamepad: left and right go through the bars, Enter (A) picks one as a click would.
	if bars.size() > 0 and (event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right")):
		var step := -1 if event.is_action_pressed("ui_left") else 1
		_hover = clampi((_hover if _hover >= 0 else (from if from >= 0 else 0) - step) + step, 0, bars.size() - 1)
		accessibility_description = about(_hover)
		queue_redraw()
		accept_event()
		return
	if _hover >= 0 and event.is_action_pressed("ui_accept"):
		choose(_hover)
		accept_event()
		return
	if event is InputEventMouseMotion:
		var i := bar_at(event.position)
		if i != _hover:
			_hover = i
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var i := bar_at(event.position)
		if i >= 0:
			choose(i)
			accept_event()


func choose(i: int) -> void:
	## The first click picks one bar, the next stretches to another, a third starts again.
	if from < 0 or from != to or i == from:
		from = i
		to = i
	else:
		to = maxi(from, i)
		from = mini(from, i)
	queue_redraw()
	picked.emit(from, to)


func _get_tooltip(at: Vector2) -> String:
	return about(bar_at(at))


func about(i: int) -> String:
	## One bar, in words: for the tooltip and for a screen reader.
	if i < 0 or i >= bars.size():
		return ""
	var bar: Dictionary = bars[i]
	var how := tr("nothing to play") if bar["notes"] == 0 else (tr("not played yet") if bar["judged"] == 0
		else tr("%d of %d notes") % [bar["hit"], bar["judged"]])
	return tr("Bar %d  ·  %s  ·  %s") % [i + 1, Words.section(bar["section"]), how]


func _draw() -> void:
	if has_focus(true):  # chosen with keys or a gamepad (not after a click)
		D.box(self, Rect2(Vector2(-4, -4), size + Vector2(8, 8)), Color(0, 0, 0, 0), 8, D.ACCENT, 2)
	for i in bars.size():
		var r := cell(i)
		var chosen := i >= from and i <= to and from >= 0
		D.box(self, r, color_of(bars[i]), 4, Color.WHITE if chosen or i == _hover else Color(0, 0, 0, 0), 2 if chosen or i == _hover else 0)
