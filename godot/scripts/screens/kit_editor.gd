## Kit layout: move and size the drums and cymbals to match your own kit, seen from the throne.
## Start from a preset (the Alesis Nitro Max, an acoustic 5-piece, a compact e-kit), drag a
## piece to where it sits, and make it bigger or smaller. The "Your kit" and fan drum views
## follow it; the preview on the right shows the kit view as it will look while playing.
## Left-handed kits: Settings' left-handed option mirrors whatever layout is here.
extends Control

const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Instruments := preload("res://scripts/instruments.gd")
const PictureArea := preload("res://scripts/picture_area.gd")
const Playfield := preload("res://scripts/playfield.gd")

var main: Node
var working: Dictionary = {}  ## piece -> [across, depth, radius, kind], being edited
var selected := "snare"
var _plan: Control  ## the top-down plan you drag pieces on
var _preview: Control  ## the kit view, as it will look while playing
var _dragging := ""
var _carrying := false  ## keys or a gamepad picked the selected piece up: the arrows move it
var _picked_from := []  ## ...from there
var _was := {}  ## the layout when the screen opened, to tell whether there are changes
var _hint: Label
const SIZE_SCALE := 0.7  ## pieces on the plan, relative to its width (the kit view draws them smaller too)


func _ready() -> void:
	working = Instruments.kit_map.duplicate(true)
	_was = working.duplicate(true)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	var top := HBoxContainer.new()
	var heading := UI.heading(tr("Kit layout"), 40)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(heading)
	top.add_child(UI.button(tr("Save"), _save, true, Vector2(120, 46)))
	top.add_child(UI.button(tr("Back"), _back, false, Vector2(120, 46)))
	root.add_child(top)
	root.add_child(UI.label(tr("Drag each drum and cymbal to where it sits on your kit, seen from the throne (the "
		+ "front is at the bottom). Click one, then make it bigger or smaller. The kit and fan views follow it."),
		15, D.MUTED, false, true))
	var presets := HBoxContainer.new()
	presets.add_theme_constant_override("separation", 8)
	presets.add_child(UI.label(tr("Start from:"), 15, D.MUTED))
	for id in Instruments.KIT_PRESETS:
		presets.add_child(UI.button(tr(Instruments.KIT_PRESETS[id]["label"]), _use_preset.bind(id), false, Vector2(0, 40)))
	root.add_child(presets)
	root.add_child(UI.label(tr("With keys or a gamepad: Enter (A) picks the selected one up and the arrows move it; Page Up and Page "
		+ "Down (the shoulder buttons) choose another; + and − change its size."), 14, D.MUTED, false, true))
	var size_row := HBoxContainer.new()
	size_row.add_theme_constant_override("separation", 8)
	_hint = UI.label("", 15, D.TEXT, true)
	_hint.custom_minimum_size = Vector2(220, 0)
	size_row.add_child(_hint)
	size_row.add_child(UI.button(tr("Smaller"), _resize.bind(0.9), false, Vector2(110, 40)))
	size_row.add_child(UI.button(tr("Bigger"), _resize.bind(1.1), false, Vector2(110, 40)))
	root.add_child(size_row)
	var panes := HBoxContainer.new()
	panes.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panes.add_theme_constant_override("separation", 16)
	root.add_child(panes)
	_plan = PictureArea.new()
	_plan.focus_mode = Control.FOCUS_ALL  # keys and gamepads move pieces too
	_plan.accessibility_name = tr("Your kit, seen from the throne")
	_plan.focus_entered.connect(_plan.queue_redraw)
	_plan.focus_exited.connect(func():
		_carrying = false
		_update())
	_plan.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_plan.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_plan.draw.connect(_draw_plan)
	_plan.gui_input.connect(_plan_input)
	panes.add_child(_plan)
	_preview = Playfield.new()
	_preview.accessibility_name = tr("Kit layout")
	_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview.layout = Playfield.make_layout("drums", "diagram", [], {}, main.settings.keyboard(), false, "kit",
		main.settings.data["left_handed"])
	_preview.scene = _preview_scene()
	panes.add_child(_preview)
	add_child(UI.margin(root, 20))
	_update()


func _preview_scene() -> Dictionary:
	return {"now": 0.0, "targets": [], "beats": [], "downbeats": {}, "sections": [], "bursts": [], "waiting": false,
		"loop": Vector2.ZERO, "play_as": "drums", "mode": "diagram", "pressed": {}, "pressed_lanes": {},
		"drum_map": main.settings.data["drum_map"], "perspective": false,
		"stats": {"score": 0, "streak": 0, "best_streak": 0, "hits": 0, "misses": 0, "perfect": 0, "great": 0,
			"good": 0}, "multiplier": 1, "accuracy": 1.0, "lyrics": [], "voice": [], "voice_on": false, "meter": -1.0,
		"duration": 1.0, "speed": 1.0, "lookahead": 2.4, "key_labels": false, "pad_grid": [], "reserve_right": 0.0,
		"title": "", "no_hud": true}


# ---- the plan: across 0..1 left to right, depth 0 (front, bottom) .. 0.6 (back, top) ------------

func _area() -> Rect2:
	var s := _plan.size
	var side := minf(s.x, s.y * 1.25)
	return Rect2((s.x - side) / 2.0, 8, side, side / 1.25 - 16)


func _inner() -> Rect2:
	## Where the pieces' centres can go: the plan less room for the biggest piece on every side.
	var a := _area()
	var pad: float = Instruments.KIT_LIMITS["r"].y * SIZE_SCALE * a.size.x
	return a.grow(-pad)


func _radius(piece: String) -> float:
	return float(working[piece][2]) * SIZE_SCALE * _area().size.x


func _to_screen(across: float, depth: float) -> Vector2:
	var a := _inner()
	return Vector2(a.position.x + across * a.size.x, a.end.y - depth / Instruments.KIT_LIMITS["depth"].y * a.size.y)


func _from_screen(p: Vector2) -> Vector2:
	var a := _inner()
	return Vector2((p.x - a.position.x) / a.size.x, (a.end.y - p.y) / a.size.y * Instruments.KIT_LIMITS["depth"].y)


func piece_at(p: Vector2) -> String:
	## The piece under a point; smaller pieces first, so a tom on top of the kick can be picked.
	var order: Array = working.keys()
	order.sort_custom(func(a, b): return float(working[a][2]) < float(working[b][2]))
	for piece in order:
		var m: Array = working[piece]
		var r: float = maxf(_radius(piece), 14.0)
		if _to_screen(m[0], m[1]).distance_to(p) <= r:
			return piece
	return ""


func focus_here() -> Control:
	## Keys and gamepads start on the plan (main.focus_first).
	return _plan


func _plan_input(event: InputEvent) -> void:
	if _keys(event):
		_plan.accept_event()
		return
	var down: bool = (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT) or event is InputEventScreenTouch
	if down and event.pressed:
		var piece := piece_at(event.position)
		if piece != "":
			_choose(piece)
			_dragging = piece
			_update()
	elif down and not event.pressed:
		_dragging = ""
	elif (event is InputEventMouseMotion or event is InputEventScreenDrag) and _dragging != "":
		move(_dragging, _from_screen(event.position))
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var piece := piece_at(event.position)
		if piece != "":
			_choose(piece)
			_resize(1.06 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.06)


func _choose(piece: String) -> void:
	if piece != selected:
		_carrying = false  # (the one that was being moved is put down where it is)
	selected = piece


func _keys(event: InputEvent) -> bool:
	## Keys and gamepads on the plan. True when the event was theirs.
	if event.is_action_pressed("ui_accept"):
		_carrying = not _carrying
		_picked_from = working[selected].duplicate() if _carrying else []
		_update()
		return true
	if _carrying and event.is_action_pressed("ui_cancel"):  # put it back where it was
		working[selected] = _picked_from
		_carrying = false
		_update()
		return true
	if _carrying:
		for way in [["ui_left", Vector2.LEFT], ["ui_right", Vector2.RIGHT], ["ui_up", Vector2.UP], ["ui_down", Vector2.DOWN]]:
			if event.is_action_pressed(way[0], true):
				var m: Array = working[selected]
				move(selected, _from_screen(_to_screen(m[0], m[1]) + way[1] * 12.0))
				return true
	var pad: int = event.button_index if event is InputEventJoypadButton and event.pressed else -1
	if event.is_action_pressed("ui_page_up") or event.is_action_pressed("ui_page_down") or pad in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
		var order: Array = working.keys()
		var step := -1 if event.is_action_pressed("ui_page_up") or pad == JOY_BUTTON_LEFT_SHOULDER else 1
		_choose(order[posmod(order.find(selected) + step, order.size())])
		_update()
		return true
	if event is InputEventKey and event.pressed and event.keycode in [KEY_PLUS, KEY_EQUAL, KEY_KP_ADD, KEY_MINUS, KEY_KP_SUBTRACT]:
		_resize(1.06 if event.keycode in [KEY_PLUS, KEY_EQUAL, KEY_KP_ADD] else 1.0 / 1.06)
		return true
	return false


func move(piece: String, to: Vector2) -> void:
	var lim: Dictionary = Instruments.KIT_LIMITS
	working[piece][0] = clampf(to.x, lim["u"].x, lim["u"].y)
	working[piece][1] = clampf(to.y, lim["depth"].x, lim["depth"].y)
	_update()


func _resize(factor: float) -> void:
	var lim: Vector2 = Instruments.KIT_LIMITS["r"]
	working[selected][2] = clampf(float(working[selected][2]) * factor, lim.x, lim.y)
	_update()


func _use_preset(id: String) -> void:
	working = Instruments.KIT_PRESETS[id]["map"].duplicate(true)
	_update()


func _update() -> void:
	## Live: the kit views read Instruments.kit_map, so the preview shows the layout being edited.
	Instruments.kit_map = working.duplicate(true)
	var lane := Instruments.drum_lane(selected)
	_hint.text = tr("Selected: %s") % tr(lane["label"])
	_plan.accessibility_description = _hint.text + "  ·  " + (tr("Moving it: the arrows move it, Enter puts it down.") if _carrying
		else tr("Enter picks it up to move it; Page Up and Page Down choose another."))
	_hint.add_theme_color_override("font_color", lane["color"])
	_plan.queue_redraw()
	_preview.queue_redraw()


func _draw_plan() -> void:
	var a := _area()
	var keys := _plan.has_focus(true)  # chosen with keys or a gamepad
	D.box(_plan, a, Color(D.SURFACE, 0.92), 14, D.ACCENT if keys else Color(D.LINE, 0.9), 2 if keys else 1)
	D.text(_plan, Vector2(a.get_center().x, a.end.y - 8), tr("you sit here"), 13, D.MUTED, "center", "bottom")
	D.text(_plan, Vector2(a.get_center().x, a.position.y + 8), tr("back of the kit"), 13, D.MUTED, "center", "top")
	var order: Array = working.keys()
	order.sort_custom(func(x, y): return float(working[x][2]) > float(working[y][2]))  # big ones underneath
	for piece in order:
		var m: Array = working[piece]
		var c := _to_screen(m[0], m[1])
		var r := _radius(piece)
		var lane := Instruments.drum_lane(piece)
		var color: Color = lane["color"]
		if m[3] == "cymbal":
			_plan.draw_circle(c, r, Color(color, 0.35))
			_plan.draw_arc(c, r, 0, TAU, 48, color, 2.0, true)
			_plan.draw_arc(c, r * 0.18, 0, TAU, 16, color, 2.0, true)
		elif m[3] == "kick":
			_plan.draw_rect(Rect2(c - Vector2(r, r * 1.6), Vector2(r * 2, r * 3.2)), Color(color, 0.6))
		else:
			_plan.draw_circle(c, r, Color(color, 0.55))
			_plan.draw_arc(c, r, 0, TAU, 48, color.lightened(0.3), 3.0, true)
		if piece == selected:
			_plan.draw_arc(c, r + 6, 0, TAU, 48, D.ACCENT if _carrying else Color.WHITE, 4.0 if _carrying else 2.0, true)
		D.text(_plan, c, tr(lane["label"]), 14, D.TEXT, "center", "middle", true)


func _save() -> void:
	var out := {}
	for piece in working:
		out[piece] = [snappedf(working[piece][0], 0.001), snappedf(working[piece][1], 0.001),
			snappedf(working[piece][2], 0.001)]
	main.settings.data["kit_layout"] = out
	main.settings.save()
	Instruments.apply_kit_layout(out)
	main.notify(tr("Saved your kit layout."))
	main.show_settings()


func _back() -> void:
	if working != _was:  # (Esc and a gamepad's B come here too: changes aren't thrown away without asking)
		var ask := ConfirmationDialog.new()
		ask.title = tr("Kit layout")
		ask.dialog_text = tr("Save the changes to your kit layout?")
		ask.dialog_autowrap = true
		ask.min_size = Vector2i(420, 0)
		ask.ok_button_text = tr("Save")
		ask.cancel_button_text = tr("Keep editing")
		ask.add_button(tr("Don't save"), true, "leave")
		ask.confirmed.connect(_save)
		ask.custom_action.connect(func(_what):
			ask.hide()
			_leave())
		ask.visibility_changed.connect(func():
			if not ask.visible:
				ask.queue_free())
		add_child(ask)
		ask.popup_centered()
		return
	_leave()


func _leave() -> void:
	Instruments.apply_kit_layout(main.settings.data["kit_layout"])  # leave without saving
	main.show_settings()


func _exit_tree() -> void:
	Instruments.apply_kit_layout(main.settings.data["kit_layout"])
