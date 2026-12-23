## First launch: what do you play, is it connected (with a live test), then a song.
## Also reachable from the menu ("Set up my instrument").
extends Control

const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Songs := preload("res://scripts/songs.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Lessons := preload("res://scripts/lessons.gd")
const Words := preload("res://scripts/words.gd")

const TILES := [
	["guitar", "Guitar", "Electric or acoustic, through an audio interface (or a mic)"],
	["bass", "Bass", "Through an audio interface"],
	["keys", "Keys", "A USB MIDI keyboard, from 25 to 88 keys"],
	["drums", "Drums", "An electronic kit over USB"],
	["pads", "Pads", "A Launchpad or other pad controller"],
	["vocals", "Vocals", "Any microphone: USB, headset or audio interface"],
]

var main: Node
var step := 0
var _body: VBoxContainer
var _nav: HBoxContainer  ## Back and Next, always in reach under the step
var _status: Label
var _devices: Label
var _level: ProgressBar
var _heard_note := -1
var _heard_at := 0


func _ready() -> void:
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 18)
	var top := HBoxContainer.new()
	var title := UI.heading(tr("Welcome to Riffline"), 32 if UI.compact() else 40)
	UI.shorten(title)
	top.add_child(title)
	if Words.available().size() > 1:
		var language := UI.language_choice(main, main.show_welcome)
		language.custom_minimum_size = Vector2(205 if UI.compact() else 240, 46)
		top.add_child(language)
	top.add_child(UI.button(tr("Skip"), _finish_to_menu, false, Vector2(110, 46)))
	root.add_child(top)
	var panel := PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 10 if UI.compact() else 14)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true  # (moving through it with keys, a pad or a screen reader shows what's chosen)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var room := UI.slant_room(_body)
	room.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(room)
	var column := VBoxContainer.new()
	column.add_child(scroll)
	_nav = HBoxContainer.new()
	column.add_child(UI.slant_room(_nav))
	panel.add_child(UI.margin(column, 14 if UI.compact() else 24))
	root.add_child(panel)
	add_child(UI.margin(root, 16 if UI.compact() else 24))
	main.input_hub.note.connect(_on_note)
	_build()


func _exit_tree() -> void:
	if main.input_hub.note.is_connected(_on_note):
		main.input_hub.note.disconnect(_on_note)


func _clear() -> void:
	for child in _body.get_children() + _nav.get_children():
		child.queue_free()
	_status = null
	_devices = null
	_level = null


func _build() -> void:
	_clear()
	match step:
		0:
			_step_instrument()
		1:
			_step_connect()
		2:
			_step_song()


func _dots(text: String) -> void:
	_body.add_child(UI.label(tr("Step %d of 3") % (step + 1), 14, D.MUTED, true))
	_body.add_child(UI.label(text, 26, D.TEXT, true))


# ---- 1. instrument ----------------------------------------------------------------------------

func _step_instrument() -> void:
	_dots(tr("What do you play?"))
	_body.add_child(UI.label(tr("Pick one to start with; you can switch any time on the song screen."), 16, D.MUTED))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for tile in TILES:
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 96 if UI.compact() else 130)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.size_flags_vertical = Control.SIZE_EXPAND_FILL
		b.tooltip_text = tr(tile[2])
		b.accessibility_name = tr(tile[1])
		b.accessibility_description = tr(tile[2])
		var words := VBoxContainer.new()
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		words.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var name := UI.heading(tr(tile[1]), 26 if UI.compact() else 36)
		name.mouse_filter = Control.MOUSE_FILTER_IGNORE
		words.add_child(name)
		var about := UI.label(tr(tile[2]), 15 if UI.compact() else 17, D.MUTED, false, true)
		about.mouse_filter = Control.MOUSE_FILTER_IGNORE
		words.add_child(about)
		b.add_child(UI.margin(words, 12 if UI.compact() else 16))
		words.minimum_size_changed.connect(func():  # (a button doesn't grow with what's on it by itself)
			b.custom_minimum_size.y = maxf(96.0 if UI.compact() else 130.0, words.get_combined_minimum_size().y + 24.0))
		b.get_child(0).mouse_filter = Control.MOUSE_FILTER_IGNORE
		var look := UI.card_style(tile[0] == main.settings.data["play_as"])
		for state in look:
			b.add_theme_stylebox_override(state, look[state])
		b.pressed.connect(_choose.bind(tile[0]))
		grid.add_child(b)
	_body.add_child(grid)


func _choose(play_as: String) -> void:
	main.settings.data["play_as"] = play_as
	step = 1
	_build()


# ---- 2. connect -------------------------------------------------------------------------------

func _uses_audio() -> bool:
	return main.settings.data["play_as"] in ["guitar", "bass", "vocals"]


func _step_connect() -> void:
	var s: Dictionary = main.settings.data
	var play_as: String = s["play_as"]
	_dots(tr("Connect your %s") % Words.in_sentence(Instruments.name_of(play_as)))
	if _uses_audio():
		var how := tr("Plug your %s into your audio interface and turn its volume up. For an acoustic, a microphone works too.") % Words.in_sentence(Instruments.name_of(play_as))
		if play_as == "vocals":
			how = tr("Plug in a microphone: a USB mic, or one through your audio interface (a headset or laptop mic works too). Loudspeakers are fine; headphones are better.")
		_body.add_child(UI.label(how, 17, D.TEXT, false, true))
		_body.add_child(UI.toggle(tr("Listen to my audio interface"), s["audio_input"], func(v):
			s["audio_input"] = v
			main.apply_input_settings()))
		var devices := OptionButton.new()
		devices.fit_to_longest_item = false
		var names := AudioServer.get_input_device_list()
		for i in names.size():
			devices.add_item(names[i])
			if names[i] == s["audio_input_device"]:
				devices.select(i)
		devices.item_selected.connect(func(i):
			s["audio_input_device"] = names[i]
			main.live_audio.stop()
			main.apply_input_settings())
		_body.add_child(devices)
		_level = ProgressBar.new()
		_level.accessibility_name = tr("Input level")
		_level.show_percentage = false
		_level.max_value = 1.0
		_level.custom_minimum_size = Vector2(0, 14)
		_body.add_child(_level)
		_status = UI.label(tr("Sing a note…") if play_as == "vocals" else tr("Play an open string…"), 22, D.MUTED, true)
		_body.add_child(_status)
	else:
		var what: String = {"keys": tr("keyboard"), "drums": tr("drum module"), "pads": tr("pad controller")}[play_as]
		_body.add_child(UI.label(tr("Plug your %s into this device with a USB cable. It needs no drivers.") % what, 17, D.TEXT, false, true))
		_devices = UI.label("", 15, D.MUTED, false, true)
		_body.add_child(_devices)
		if play_as == "keys":
			var sizes := []
			for n in Instruments.KEYBOARD_SIZES:
				sizes.append([n, tr("%d keys") % n, true])
			_body.add_child(UI.label(tr("How many keys does it have?"), 15, D.MUTED))
			_body.add_child(UI.segmented(sizes, s["keyboard_size"], func(v):
				s["keyboard_size"] = v
				s["keyboard_low"] = Instruments.KEYBOARD_SIZES[v]))
		var hit: String = {"keys": tr("Press any key to test…"), "drums": tr("Hit any drum or cymbal to test…"), "pads": tr("Hit any pad to test…")}[play_as]
		_status = UI.label(hit, 22, D.MUTED, true)
		_body.add_child(_status)
		_body.add_child(UI.toggle(tr("No instrument here? Play with the computer keyboard"), s["computer_keyboard"], func(v):
			s["computer_keyboard"] = v
			main.apply_input_settings()
			main.input_hub.keyboard_mode = "keys" if play_as == "keys" else "drums"))
		main.input_hub.keyboard_mode = "keys" if play_as == "keys" else "drums"
	_nav.add_child(UI.button(tr("Back"), _go.bind(0), false, Vector2(140, 50)))
	_nav.add_child(_gap())
	_nav.add_child(UI.button(tr("Next"), _go.bind(2), true, Vector2(200, 50)))


func _gap() -> Control:
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return gap


func _on_note(midi: int, _velocity: float, on: bool, _t: int, _source: String) -> void:
	if on:
		_heard_note = midi
		_heard_at = Time.get_ticks_msec()


func _process(_delta: float) -> void:
	if step != 1:
		return
	var play_as: String = main.settings.data["play_as"]
	if _uses_audio():
		if _level:
			_level.value = minf(1.0, main.live_audio.level * 12.0) if main.live_audio.active else 0.0
		if _status and main.live_audio.active:
			var heard: Dictionary = main.live_audio.analyse(440.0)
			if heard["clarity"] > 0.85 and not is_nan(heard["midi"]):
				_status.text = tr("Hearing %s  ✓") % Instruments.note_with_octave(roundi(heard["midi"]))
				_status.add_theme_color_override("font_color", D.GOOD)
		elif _status:
			_status.text = tr("Turn on listening above, then sing a note…") if play_as == "vocals" else tr("Turn on listening above, then play an open string…")
		return
	if _devices:
		var devices: PackedStringArray = main.input_hub.devices()
		if not main.input_hub.midi_available():
			_devices.text = tr("This device needs the Riffline MIDI plugin for USB instruments (see docs/MOBILE.md).")
		else:
			_devices.text = tr("Connected: %s") % ", ".join(devices) if not devices.is_empty() else tr("Connected: nothing yet")
	if _status and _heard_note >= 0:
		var name := Instruments.note_with_octave(_heard_note)
		if play_as != "keys":
			var lane := Instruments.lane_for_note(main.settings.data["drum_map"], _heard_note)
			name = Instruments.drum_name(lane) if lane != "" else tr("note %d (map it in Settings)") % _heard_note
		_status.text = tr("Got it: %s  ✓") % name
		_status.add_theme_color_override("font_color", D.GOOD)


# ---- 3. a song --------------------------------------------------------------------------------

func _step_song() -> void:
	_dots(tr("Get a song"))
	_body.add_child(UI.label(tr("Start with the built-in demo, or bring your own music: any MP3, FLAC, WAV, AAC, ALAC, DSD or other audio file."), 17, D.TEXT, false, true))
	var first: Dictionary = Lessons.tutorials()[main.settings.data["play_as"]][0]
	_body.add_child(UI.button(tr("Start with a lesson: %s") % tr(first["title"]), _first_lesson.bind(first), true, Vector2(0, 50 if UI.compact() else 60)))
	var demo := Songs.load_song("res://songs/demo", "builtin")
	if not demo.is_empty():
		_body.add_child(UI.button(tr("Play the demo song"), _play_demo.bind(demo), false, Vector2(0, 50 if UI.compact() else 60)))
	if main.importer.supported():
		_body.add_child(UI.button(tr("Import a song from this computer…"), _import, false, Vector2(0, 50 if UI.compact() else 60)))
		_body.add_child(UI.label(tr("Tip: you can drag audio files onto the Riffline window at any time."), 15, D.MUTED, false, true))
	else:
		_body.add_child(UI.label(tr("On phones and tablets, add songs prepared on a computer (see the song screen)."), 15, D.MUTED, false, true))
	_nav.add_child(UI.button(tr("Back"), _go.bind(1), false, Vector2(140, 50)))
	_nav.add_child(_gap())
	_nav.add_child(UI.button(tr("Go to my songs"), _songs, false, Vector2(200, 50)))


func _go(to: int) -> void:
	step = to
	_build()


func _play_demo(demo: Dictionary) -> void:
	_mark_done()
	main.show_play(demo, main.settings.data["play_as"])


func _first_lesson(first: Dictionary) -> void:
	_mark_done()
	main.show_play(first["song"], first["play_as"], first)


func _import() -> void:
	_mark_done()
	main.show_library("", true)


func _songs() -> void:
	_mark_done()
	main.show_library()


func _mark_done() -> void:
	main.settings.data["onboarded"] = true
	main.settings.save()


func _finish_to_menu() -> void:
	_mark_done()
	main.show_menu()
