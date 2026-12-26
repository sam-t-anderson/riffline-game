## Setting up a guitar or a drum kit that's a game controller: the game asks for one part after another, and remembers
## what the controller sends for it (controllers.gd). So it doesn't matter which make it is.
extends Control

const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Controllers := preload("res://scripts/controllers.gd")
const Words := preload("res://scripts/words.gd")

const PARTS := {"guitar": Controllers.FRETS + Controllers.STRUMS + ["pause"], "drums": Controllers.DRUMS + ["pause"]}
const NAMES := {"green": "Green", "red": "Red", "yellow": "Yellow", "blue": "Blue", "orange": "Orange", "up": "Strum up", "down": "Strum down",
	"pause": "Pause", "snare": "Snare", "kick": "Kick", "hihat": "Hi-hat", "tom1": "Tom 1", "tom2": "Tom 2", "tom3": "Floor", "crash": "Crash",
	"ride": "Ride", "kick2": "Second pedal"}
const ASK := {"green": "Press the green fret", "red": "Press the red fret", "yellow": "Press the yellow fret", "blue": "Press the blue fret",
	"orange": "Press the orange fret", "up": "Strum up", "down": "Strum down", "pause": "Press the button that should pause",
	"snare": "Hit the snare", "kick": "Press the kick pedal", "hihat": "Hit the hi-hat", "tom1": "Hit the first tom", "tom2": "Hit the second tom",
	"tom3": "Hit the floor tom", "crash": "Hit the crash cymbal", "ride": "Hit the ride cymbal", "kick2": "Press the second kick pedal"}
const MOSTLY := {"snare": "Mostly the red pad.", "hihat": "Mostly the yellow cymbal. No cymbals? Skip this.", "tom1": "Mostly the yellow pad.",
	"tom2": "Mostly the blue pad.", "tom3": "Mostly the green pad.", "crash": "Mostly the green cymbal. No cymbals? Skip this.",
	"ride": "Mostly the blue cymbal. No cymbals? Skip this.", "kick2": "Only one pedal? Skip this.", "pause": "Mostly Start or +. You can skip this.",
	"orange": "Only four frets? Skip this."}
const LIT := 0.25  ## seconds a part stays lit after it was hit

var main: Node
var state := "choose"  ## "choose" | "learn" | "try"
var kind := ""
var step := 0
var _device := -1
var _id := ""
var _name := ""
var _map := {}
var _for_songs := true  ## guitar and bass songs come on five buttons from now on
var _body: VBoxContainer
var _status: Label
var _tiles := {}  ## part -> its tile while trying it out
var _lit := {}  ## part -> until when (msec), or INF while it's held


func _ready() -> void:
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	var top := HBoxContainer.new()
	var title := UI.heading(tr("Game controllers"), 32 if UI.compact() else 40)
	UI.shorten(title)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	top.add_child(UI.button(tr("Back"), go_back, false, Vector2(120, 46)))
	root.add_child(top)
	var panel := PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 14)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(UI.slant_room(_body))
	panel.add_child(UI.margin(scroll, 14 if UI.compact() else 24))
	root.add_child(panel)
	add_child(UI.margin(root, 16 if UI.compact() else 24))
	main.controllers.connected_changed.connect(_on_connected)
	main.controllers.button.connect(_on_button)
	main.input_hub.note.connect(_on_note)
	_build()


func _exit_tree() -> void:
	main.controllers.learn(Callable())
	main.controllers.connected_changed.disconnect(_on_connected)
	main.controllers.button.disconnect(_on_button)
	main.input_hub.note.disconnect(_on_note)


func takes_controller() -> bool:
	## What's pressed on a controller is for this screen, not for getting around in it.
	return state != "choose"


func go_back() -> void:
	if state == "choose":
		main.settings.save()
		main.show_settings()
	else:
		_choose()


func _choose() -> void:
	main.settings.save()
	main.controllers.learn(Callable())
	state = "choose"
	_build()


func _on_connected() -> void:
	main.settings.save()
	if state == "choose":
		_build()
	elif not main.controllers.connected().any(func(c): return c["id"] == _id):
		main.notify(tr("The controller was disconnected."))
		_choose()


func _build() -> void:
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	_tiles.clear()
	_status = null
	match state:
		"choose":
			_build_choice()
		"learn":
			_build_step()
		"try":
			_build_try()


# ---- 1. which one, and what it is --------------------------------------------------------------

func _build_choice() -> void:
	_body.add_child(UI.label(tr("For guitars and drum kits made for music games, over USB, a dongle or an adapter. Songs' real guitar and bass parts are "
		+ "put on five buttons; a drum kit plays the drum part."), 16, D.MUTED, false, true))
	var found: Array = main.controllers.connected()
	if found.is_empty():
		_body.add_child(UI.label(tr("No game controller found"), 22, D.TEXT, true))
		_body.add_child(UI.label(tr("Plug it in, or switch it on, and it shows up here."), 16, D.MUTED, false, true))
		return
	for c in found:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var words := VBoxContainer.new()
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var name := UI.label(c["name"] if c["name"] != "" else c["id"], 18, D.TEXT, true)
		UI.shorten(name)
		words.add_child(name)
		words.add_child(UI.label({"guitar": tr("Set up as a guitar"), "drums": tr("Set up as a drum kit")}.get(c["kind"], tr("Not set up as an instrument")), 14,
			D.GOOD if c["kind"] != "" else D.MUTED))
		row.add_child(words)
		var likely: String = "" if c["kind"] != "" else ("drums" if "drum" in c["name"].to_lower() else "guitar")
		row.add_child(UI.button(tr("It's a guitar"), begin.bind(c["device"], "guitar"), likely == "guitar", Vector2(140, 48)))
		row.add_child(UI.button(tr("It's a drum kit"), begin.bind(c["device"], "drums"), likely == "drums", Vector2(150, 48)))
		if c["kind"] != "":
			row.add_child(UI.button(tr("Forget"), forget.bind(c["id"]), false, Vector2(100, 48)))
		_body.add_child(row)


func forget(id: String) -> void:
	var known: Dictionary = main.settings.data["controllers"]
	known.erase(id)
	if not _any_guitar():
		_songs_on_buttons(false)
	main.settings.save()
	_build()


func _any_guitar() -> bool:
	return main.settings.data["controllers"].values().any(func(c): return c["kind"] == "guitar")


func _songs_on_buttons(on: bool) -> void:
	for instrument in Instruments.OWN_DEFAULT:
		main.settings.own(instrument, "buttons" if on else "strings")


# ---- 2. one part after another -----------------------------------------------------------------

func begin(device: int, what: String) -> void:
	_device = device
	_id = Controllers.id_of(device)
	_name = Controllers.name_of(device)
	kind = what
	# One that's shown again: songs stay the way they were.
	_for_songs = not _any_guitar() or main.settings.data["own_instrument"].values().has("buttons")
	step = 0
	_map = {}
	state = "learn"
	_ask()


func _ask() -> void:
	if step >= PARTS[kind].size():
		_done()
		return
	_build()
	main.controllers.learn(_learned)


func _build_step() -> void:
	var part: String = PARTS[kind][step]
	_body.add_child(UI.label(tr("Step %d of %d") % [step + 1, PARTS[kind].size()], 14, D.MUTED, true))
	_body.add_child(UI.heading(tr(ASK[part]), 34 if UI.compact() else 44, _color_of(part)))
	_status = UI.label(tr(MOSTLY[part]) if MOSTLY.has(part) else " ", 17, D.MUTED, false, true)
	_status.accessibility_live = AccessibilityServer.LIVE_POLITE
	_body.add_child(_status)
	_body.add_child(_all_parts(func(p): return D.GOOD if _map.has(p) else (D.TEXT if p == part else D.MUTED)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.add_child(UI.button(tr("Skip"), skip, false, Vector2(150, 52)))
	if step > 0:
		row.add_child(UI.button(tr("One step back"), step_back, false, Vector2(190, 52)))
	_body.add_child(row)


func _all_parts(color: Callable) -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 22)
	for p in PARTS[kind]:
		flow.add_child(UI.label(tr(NAMES[p]), 17, color.call(p), true))
	return flow


static func _color_of(part: String) -> Color:
	if part in Controllers.FRETS:
		return Instruments.button_lane(part)["color"]
	return Instruments.drum_lane(part)["color"] if part in Controllers.DRUMS and part != "kick2" else D.TEXT


func _learned(device: int, code: String) -> void:
	if state != "learn":
		return
	if device != _device:  # somebody else's
		main.controllers.learn(_learned)
		return
	for p in _map:
		if _map[p] == code:
			_status.text = tr("That's %s already. Try another one, or skip this.") % Words.in_sentence(tr(NAMES[p]))
			_status.add_theme_color_override("font_color", D.judgement_color("good"))
			main.controllers.learn(_learned)
			return
	_map[PARTS[kind][step]] = code
	step += 1
	_ask()


func skip() -> void:
	step += 1
	_ask()


func step_back() -> void:
	step = maxi(0, step - 1)
	_map.erase(PARTS[kind][step])
	_ask()


func enough() -> bool:
	## Whether something can be played with what was shown: a fret and a strum, or a drum.
	if kind == "guitar":
		return Controllers.FRETS.any(func(p): return _map.has(p)) and Controllers.STRUMS.any(func(p): return _map.has(p))
	return Controllers.DRUMS.any(func(p): return _map.has(p))


func _done() -> void:
	main.controllers.learn(Callable())
	if not enough():
		main.notify(tr("Not enough was set up to play with: a fret and a strum at least.") if kind == "guitar" else tr("No drum was set up."))
		_choose()
		return
	main.settings.data["controllers"][_id] = {"name": _name, "kind": kind, "map": _map.duplicate()}
	if kind == "guitar":
		_songs_on_buttons(_for_songs)
	elif not _any_guitar():  # (it was one until now)
		_songs_on_buttons(false)
	main.settings.save()
	state = "try"
	_build()


# ---- 3. trying it out --------------------------------------------------------------------------

func _build_try() -> void:
	_body.add_child(UI.heading(tr("Try it"), 34 if UI.compact() else 44))
	_body.add_child(UI.label(tr("Whatever you press lights up here."), 17, D.MUTED, false, true))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 10)
	flow.add_theme_constant_override("v_separation", 10)
	for p in PARTS[kind]:
		if not _map.has(p) or p == "kick2":
			continue
		var tile := PanelContainer.new()
		tile.add_child(UI.margin(UI.label(tr(NAMES[p]), 20, D.TEXT, true), 14))
		flow.add_child(tile)
		_tiles[p] = tile
		_show_lit(p, false)
	_body.add_child(flow)
	if kind == "guitar":
		_body.add_child(UI.toggle(tr("Guitar and bass songs on five buttons"), _for_songs, func(v):
			_for_songs = v
			_songs_on_buttons(v)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.add_child(UI.button(tr("Done"), finish, true, Vector2(180, 56)))
	row.add_child(UI.button(tr("Show it again"), begin.bind(_device, kind), false, Vector2(190, 56)))
	_body.add_child(row)


func finish() -> void:
	main.settings.save()
	main.show_settings()


func _show_lit(part: String, on: bool) -> void:
	if not _tiles.has(part):
		return
	var style := StyleBoxFlat.new()
	style.set_corner_radius_all(8)
	style.bg_color = Color(_color_of(part), 0.85) if on else D.SURFACE
	style.border_color = _color_of(part)
	style.set_border_width_all(2)
	_tiles[part].add_theme_stylebox_override("panel", style)


func _on_button(part: String, down: bool, _usec: int, _from: int) -> void:
	if state != "try":
		return
	if part in Controllers.FRETS:
		_show_lit(part, down)
	elif down:
		_flash(part)


func _on_note(midi: int, _velocity: float, on: bool, _usec: int, source: String) -> void:
	if state == "try" and on and source == Controllers.SOURCE:
		_flash(Instruments.lane_for_note(main.settings.data["drum_map"], midi))


func _flash(part: String) -> void:
	_show_lit(part, true)
	_lit[part] = Time.get_ticks_msec() + int(LIT * 1000.0)


func _process(_delta: float) -> void:
	for part in _lit.keys():
		if Time.get_ticks_msec() >= _lit[part]:
			_lit.erase(part)
			_show_lit(part, false)
