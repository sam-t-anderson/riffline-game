## Settings: keyboard size, drum highway style and pad mapping, inputs, latency.
extends Control

const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Instruments := preload("res://scripts/instruments.gd")

var main: Node
var _keyboard_label: Label
var _detect: Button
var _level: ProgressBar
var _learn_buttons := {}
var _map_labels := {}
var _midi_label: Label
var _engine_label: Label


func _ready() -> void:
	var s: Dictionary = main.settings.data
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	var top := HBoxContainer.new()
	var heading := UI.label("Settings", 30, D.TEXT, true)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(heading)
	top.add_child(UI.button("Back", _back, false, Vector2(120, 46)))
	root.add_child(top)
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 20)
	root.add_child(columns)

	# Left: keyboard and guitar/bass input.
	var left := _column(columns)
	left.add_child(UI.label("Keyboard", 18, D.TEXT, true))
	var sizes := []
	for n in Instruments.KEYBOARD_SIZES:
		sizes.append([n, str(n), true])
	left.add_child(UI.segmented(sizes, s["keyboard_size"], func(v):
		s["keyboard_size"] = v
		s["keyboard_low"] = Instruments.KEYBOARD_SIZES[v]
		_update_keyboard_label()))
	var krow := HBoxContainer.new()
	_keyboard_label = UI.label("", 17, D.TEXT, true)
	_keyboard_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	krow.add_child(_keyboard_label)
	krow.add_child(UI.button("- oct", _octave.bind(-12), false, Vector2(80, 44)))
	krow.add_child(UI.button("+ oct", _octave.bind(12), false, Vector2(80, 44)))
	_detect = UI.button("Detect lowest key", _detect_lowest, false, Vector2(200, 44))
	krow.add_child(_detect)
	left.add_child(krow)
	_update_keyboard_label()

	left.add_child(UI.label("Guitar / bass (audio interface)", 18, D.TEXT, true))
	left.add_child(UI.toggle("Listen to my audio interface", s["audio_input"], func(v):
		s["audio_input"] = v
		main.apply_input_settings()))
	var devices := OptionButton.new()
	var names := AudioServer.get_input_device_list()
	for i in names.size():
		devices.add_item(names[i])
		if names[i] == s["audio_input_device"]:
			devices.select(i)
	devices.item_selected.connect(func(i):
		s["audio_input_device"] = names[i]
		main.live_audio.stop()
		main.apply_input_settings())
	left.add_child(devices)
	left.add_child(UI.segmented([[0, "Input 1", true], [1, "Input 2", true]], s["audio_channel"], func(v):
		s["audio_channel"] = v
		main.live_audio.channel = v))
	_level = ProgressBar.new()
	_level.show_percentage = false
	_level.max_value = 1.0
	_level.custom_minimum_size = Vector2(0, 12)
	left.add_child(_level)
	left.add_child(UI.slider("Noise gate (raise if it hears hum)", s["input_gate"], 0.001, 0.05, 0.001,
		func(v): return "%.3f" % v, func(v):
			s["input_gate"] = v
			main.live_audio.gate = v))
	left.add_child(UI.slider("Latency offset (raise if hits read as late)", s["latency_ms"], -150, 150, 5,
		func(v): return "%+d ms" % roundi(v), func(v): s["latency_ms"] = v))
	if main.importer.supported():
		left.add_child(UI.label("Song analyser", 18, D.TEXT, true))
		_engine_label = UI.label("", 14, D.MUTED, false, true)
		left.add_child(_engine_label)
		var command := LineEdit.new()
		command.placeholder_text = "Found automatically (or e.g.  C:/Python313/python.exe -m riffline)"
		command.text = s["engine_command"]
		command.custom_minimum_size = Vector2(0, 42)
		command.text_submitted.connect(_set_engine_command)
		command.focus_exited.connect(func(): _set_engine_command(command.text))
		left.add_child(command)
		_show_engine(main.importer.engine_info)
		main.importer.engine_checked.connect(_show_engine)

	# Right: drums, pads, MIDI.
	var right := _column(columns)
	right.add_child(UI.label("Drums", 18, D.TEXT, true))
	right.add_child(UI.segmented([["kit", "Your kit", true], ["lanes", "Lanes", true],
		["lanes-bar", "Lanes, kick bar", true]], s["drum_style"], func(v): s["drum_style"] = v))
	var midi := "MIDI: " + ", ".join(main.input_hub.devices()) if not main.input_hub.devices().is_empty() \
		else "MIDI: nothing connected (plug in a USB MIDI keyboard, kit or pad controller)"
	if not main.input_hub.midi_available():
		midi = "USB MIDI on this device needs the Riffline MIDI plugin (see docs/MOBILE.md)."
	_midi_label = UI.label(midi, 14, D.MUTED, false, true)
	right.add_child(_midi_label)
	main.input_hub.devices_changed.connect(_on_devices_changed)
	right.add_child(UI.toggle("Computer keyboard plays keys/drums (A W S… / Space F J…)", s["computer_keyboard"],
		func(v):
			s["computer_keyboard"] = v
			main.apply_input_settings()))
	right.add_child(UI.toggle("Right note in any octave counts", s["octave_lenient"], func(v): s["octave_lenient"] = v))
	right.add_child(UI.label("Drum and pad mapping: press Learn, then hit the drum or pad", 14, D.MUTED, true, true))
	for lane in Instruments.DRUM_LANES:
		var row := HBoxContainer.new()
		var name := UI.label(lane["label"], 16, lane["color"], true)
		name.custom_minimum_size = Vector2(90, 0)
		row.add_child(name)
		var notes := UI.label("", 14, D.MUTED)
		notes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_map_labels[lane["id"]] = notes
		row.add_child(notes)
		var learn := UI.button("Learn", _learn.bind(lane["id"]), false, Vector2(140, 40))
		_learn_buttons[lane["id"]] = learn
		row.add_child(learn)
		right.add_child(row)
	right.add_child(UI.button("Reset mapping", func():
		s["drum_map"] = Instruments.DEFAULT_DRUM_MAP.duplicate(true)
		_update_map()))
	_update_map()
	add_child(UI.margin(root, 20))


func _set_engine_command(text: String) -> void:
	if text.strip_edges() == main.settings.data["engine_command"]:
		return
	main.settings.data["engine_command"] = text.strip_edges()
	main.importer.custom_command = text.strip_edges()
	_engine_label.text = "Looking for the song analyser…"
	main.importer.check_engine()


func _show_engine(info: Dictionary) -> void:
	if not is_instance_valid(_engine_label):
		return
	if info.is_empty():
		_engine_label.text = "Not found. See \"Importing songs\" in the README, or enter the command that runs it."
	else:
		_engine_label.text = "Ready: version %s, stem separation %s, note transcription %s." % [info.get("version", "?"),
			"on" if info.get("demucs") else "off", "on" if info.get("basicPitch") else "off"]


func _on_devices_changed() -> void:
	var devices: PackedStringArray = main.input_hub.devices()
	_midi_label.text = "MIDI: " + (", ".join(devices) if not devices.is_empty() else "nothing connected")


func _exit_tree() -> void:
	if main.input_hub.devices_changed.is_connected(_on_devices_changed):
		main.input_hub.devices_changed.disconnect(_on_devices_changed)
	if main.importer.engine_checked.is_connected(_show_engine):
		main.importer.engine_checked.disconnect(_show_engine)


func _column(parent: Control) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 10)
	scroll.add_child(box)
	panel.add_child(UI.margin(scroll, 16))
	parent.add_child(panel)
	return box


func _process(_delta: float) -> void:
	_level.value = minf(1.0, main.live_audio.level * 12.0) if main.live_audio.active else 0.0


func _update_keyboard_label() -> void:
	var kb: Vector2i = main.settings.keyboard()
	_keyboard_label.text = "%s to %s" % [Instruments.note_with_octave(kb.x), Instruments.note_with_octave(kb.y)]


func _octave(delta: int) -> void:
	var s: Dictionary = main.settings.data
	var kb: Vector2i = main.settings.keyboard()
	if kb.x + delta >= 0 and kb.y + delta <= 127:
		s["keyboard_low"] = int(s["keyboard_low"]) + delta
	_update_keyboard_label()


func _detect_lowest() -> void:
	_detect.text = "Press your lowest key…"
	main.input_hub.learn_next(func(midi: int, _source: String):
		main.settings.data["keyboard_low"] = midi
		_detect.text = "Detect lowest key"
		_update_keyboard_label())


func _learn(lane: String) -> void:
	_learn_buttons[lane].text = "Hit it now…"
	main.input_hub.learn_next(func(midi: int, _source: String):
		var drum_map: Dictionary = main.settings.data["drum_map"]
		for key in drum_map:
			drum_map[key].erase(midi)
		drum_map[lane].insert(0, midi)
		_learn_buttons[lane].text = "Learn"
		_update_map())


func _update_map() -> void:
	var drum_map: Dictionary = main.settings.data["drum_map"]
	for lane in _map_labels:
		var notes := []
		for n in drum_map.get(lane, []).slice(0, 5):
			notes.append(str(n))
		_map_labels[lane].text = ", ".join(notes)


func _back() -> void:
	main.input_hub.learn_next(Callable())
	main.settings.save()
	main.show_menu()
