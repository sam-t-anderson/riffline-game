## Settings: keyboard size, drum highway style and pad mapping, inputs, latency.
extends Control

const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Calibration := preload("res://scripts/calibration.gd")
const Instruments := preload("res://scripts/instruments.gd")
const EngineDownload := preload("res://scripts/engine_download.gd")

var main: Node
var _keyboard_label: Label
var _detect: Button
var _level: ProgressBar
var _learn_buttons := {}
var _map_labels := {}
var _midi_label: Label
var _engine_label: Label
var _fetching: VBoxContainer  ## the song analyser's download
var _bar: ProgressBar  ## ...how far it's got, while it comes
var _bar_label: Label


func _ready() -> void:
	var s: Dictionary = main.settings.data
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	var top := HBoxContainer.new()
	var heading := UI.heading(tr("Settings"), 40)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(heading)
	top.add_child(UI.button(tr("Credits"), func():
		main.settings.save()
		main.show_credits(main.show_settings), false, Vector2(120, 46)))
	top.add_child(UI.button(tr("Back"), _back, false, Vector2(120, 46)))
	root.add_child(top)
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 12 if UI.compact() else 20)
	root.add_child(columns)

	# Left: keyboard and guitar/bass input.
	var left := _column(columns)
	var language := UI.label(tr("Language"), 18, D.TEXT, true)
	if tr("Language") != "Language":  # for somebody who can't read the one it's in
		language.text += "  ·  Language"
	left.add_child(language)
	left.add_child(UI.language_choice(main, main.show_settings))
	left.add_child(UI.label(tr("Keyboard"), 18, D.TEXT, true))
	var sizes := []
	for n in Instruments.KEYBOARD_SIZES:
		sizes.append([n, str(n), true])
	left.add_child(UI.segmented(sizes, s["keyboard_size"], func(v):
		s["keyboard_size"] = v
		s["keyboard_low"] = Instruments.KEYBOARD_SIZES[v]
		_update_keyboard_label()))
	var krow := HBoxContainer.new()
	_keyboard_label = UI.label("", 17, D.TEXT, true)
	UI.shorten(_keyboard_label)
	krow.add_child(_keyboard_label)
	krow.add_child(UI.button(tr("- oct"), _octave.bind(-12), false, Vector2(80, 44)))
	krow.add_child(UI.button(tr("+ oct"), _octave.bind(12), false, Vector2(80, 44)))
	_detect = UI.button(tr("Detect lowest key"), _detect_lowest, false, Vector2(120 if UI.compact() else 200, 44))
	_detect.clip_text = true
	_detect.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_detect.clip_text = true
	_detect.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_detect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	krow.add_child(_detect)
	left.add_child(krow)
	left.add_child(UI.toggle(tr("Show note names on the keys"), s["key_labels"], func(v): s["key_labels"] = v))
	_update_keyboard_label()

	left.add_child(UI.label(tr("Your guitar and bass"), 18, D.TEXT, true))
	left.add_child(UI.label(tr("Songs are re-placed on your instrument: extra low strings, or a ukulele's four."),
		14, D.MUTED, false, true))
	for instrument in ["guitar", "bass"]:
		var kinds := []
		for kind in Instruments.OWN_INSTRUMENTS[instrument]:
			if kind == "buttons" and s["own_instrument"][instrument] != kind \
					and not s["controllers"].values().any(func(c): return c["kind"] == "guitar"):
				continue  # (offered once there's one)
			kinds.append([kind, tr(Instruments.OWN_INSTRUMENTS[instrument][kind]["label"]), true])
		var own_row := HBoxContainer.new()
		var name := UI.label(Instruments.name_of(instrument), 16, D.MUTED, true)
		name.custom_minimum_size = Vector2(64, 0)
		own_row.add_child(name)
		var picker := UI.segmented(kinds, s["own_instrument"][instrument], func(v):
			s["own_instrument"][instrument] = v
			Instruments.own_kind = s["own_instrument"].duplicate())
		picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		own_row.add_child(picker)
		left.add_child(own_row)

	left.add_child(UI.button(tr("Game controllers…"), func():
		main.settings.save()
		main.show_controller_setup(), false, Vector2(0, 40)))
	left.add_child(UI.label(tr("Set up a guitar or drum kit made for music games."), 14, D.MUTED, false, true))
	left.add_child(UI.label(tr("Guitar / bass (audio interface)"), 18, D.TEXT, true, true))
	left.add_child(UI.toggle(tr("Listen to my audio interface"), s["audio_input"], func(v):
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
	left.add_child(devices)
	left.add_child(UI.segmented([[0, tr("Input 1"), true], [1, tr("Input 2"), true]], s["audio_channel"], func(v):
		s["audio_channel"] = v
		main.live_audio.channel = v))
	_level = ProgressBar.new()
	_level.accessibility_name = tr("Input level")
	_level.show_percentage = false
	_level.max_value = 1.0
	_level.custom_minimum_size = Vector2(0, 12)
	left.add_child(_level)
	left.add_child(UI.slider(tr("Noise gate (raise if it hears hum)"), s["input_gate"], 0.001, 0.05, 0.001,
		func(v): return "%.3f" % v, func(v):
			s["input_gate"] = v
			main.live_audio.gate = v))
	left.add_child(UI.label(tr("Input delay"), 18, D.TEXT, true))
	left.add_child(UI.label(tr("If your notes register late (a wireless connection, an audio interface, an e-kit "
		+ "module), set how late here, or press Tune to measure it: you play along to a click and the game "
		+ "times every key, string, drum or pad. A microphone that hears your loudspeakers needs neither: the game finds "
		+ "out while you play."), 14, D.MUTED, false, true))
	var played_on: Array = Instruments.PLAY_AS + (["buttons"] if s["own_instrument"].values().has("buttons") else [])
	for instrument in played_on:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var fine: bool = not s["input_delay_detail"].get(instrument, {}).is_empty()
		var slider := UI.slider(Instruments.name_of(instrument) + (tr("  (tuned per %s)") % Instruments.input_word(instrument)
			if fine else ""),
			float(s["input_delay"][instrument]), -50, 400, 1, func(v): return tr("%d ms") % roundi(v),
			func(v):
				s["input_delay"][instrument] = v
				s["input_delay_found"][instrument] = Calibration.BY_HAND)
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(slider)
		row.add_child(UI.button(tr("Tune"), main.show_calibration.bind(instrument), false, Vector2(96, 46)))
		left.add_child(row)
	left.add_child(UI.label(tr("Playing"), 18, D.TEXT, true))
	left.add_child(UI.toggle(tr("Vocals: any octave counts (sing in your own range)"), s["vocals_any_octave"],
		func(v): s["vocals_any_octave"] = v))
	left.add_child(UI.slider(tr("Note speed (how fast notes travel)"), s["note_speed"], 0.5, 2.5, 0.1,
		func(v): return "%.1f×" % v, func(v): s["note_speed"] = v))
	left.add_child(UI.toggle(tr("Pause when another window is in front"), s["pause_away"], func(v): s["pause_away"] = v))
	left.add_child(UI.toggle(tr("Count-in: a bar of clicks before a song"), s["count_in"], func(v): s["count_in"] = v))
	left.add_child(UI.toggle(tr("Pick what's next by playing (hands-free)"), s["hands_free"], func(v): s["hands_free"] = v))
	left.add_child(UI.toggle(tr("Listen back or save it after a song"), s["listen_back"], func(v): s["listen_back"] = v))
	left.add_child(UI.label(tr("What you play or sing is kept in memory until the next song, unless you save it."), 13, D.MUTED, false, true))
	left.add_child(UI.toggle(tr("Race your best: show if you're ahead"), s["race_best"], func(v): s["race_best"] = v))
	left.add_child(UI.toggle(tr("Metronome while playing"), s["metronome"], func(v): s["metronome"] = v))
	left.add_child(UI.toggle(tr("Colour-blind friendly colours"), s["colour_blind"], func(v):
		s["colour_blind"] = v
		main.apply_look_and_sound()))
	left.add_child(UI.toggle(tr("Left-handed (mirrors neck and kit)"), s["left_handed"],
		func(v): s["left_handed"] = v))
	left.add_child(UI.label(tr("Display"), 18, D.TEXT, true))
	left.add_child(UI.slider(tr("Menu and text size"), s["ui_scale"], 0.75, 1.5, 0.05, func(v): return "%d%%" % roundi(v * 100.0),
		func(v):
			s["ui_scale"] = v
			main.apply_look_and_sound()))
	left.add_child(UI.toggle(tr("Full screen (F11)"), s["fullscreen"], func(v):
		s["fullscreen"] = v
		main.apply_look_and_sound()))
	left.add_child(UI.toggle(tr("V-sync (smooth, saves power; off for the lowest delay)"), s["vsync"], func(v):
		s["vsync"] = v
		main.apply_look_and_sound()))
	left.add_child(UI.label(tr("Volume"), 18, D.TEXT, true))
	for v in [["master", tr("Everything")], ["music", tr("Music")], ["click", tr("Metronome and Tune clicks")],
			["effects", tr("Pads, taps and menu sounds")]]:
		left.add_child(UI.slider(v[1], s["volume"][v[0]], 0.0, 1.0, 0.05, func(x): return "%d%%" % roundi(x * 100.0),
			func(x):
				s["volume"][v[0]] = x
				main.apply_look_and_sound()))
	left.add_child(UI.toggle(tr("Sounds for menus and results"), s["menu_sounds"], func(v): s["menu_sounds"] = v))
	left.add_child(UI.toggle(tr("Sounds for on-screen drums and keys"), s["tap_sounds"], func(v): s["tap_sounds"] = v))
	left.add_child(UI.toggle(tr("Even volume between songs"), s["even_volume"], func(v): s["even_volume"] = v))
	left.add_child(UI.toggle(tr("Song previews in the song list"), s["previews"], func(v): s["previews"] = v))
	left.add_child(UI.toggle(tr("Reduce motion (still background, quick changes)"), main.less_motion(),
		func(v): main.chosen_look("reduce_motion", v)))  # (on while Windows asks, until it's chosen here)
	left.add_child(UI.toggle(tr("High contrast (brighter words and edges)"), main.more_contrast(), func(v):
		main.chosen_look("high_contrast", v)
		main.show_settings()))  # (built again in the new colours)
	left.add_child(UI.toggle(tr("Note cues (hear what's coming)"), s["note_cues"],
		func(v): s["note_cues"] = v))
	var early := UI.label(tr("A sound just before each note, to play without watching the highway. How early it comes:"), 14, D.MUTED, false, true)
	left.add_child(early)
	left.add_child(UI.segmented([[0.25, tr("A quarter beat"), true], [0.5, tr("Half a beat"), true], [1.0, tr("A beat"), true]],
		s["cue_lead"], func(v): s["cue_lead"] = v))
	left.add_child(UI.label(tr("Backgrounds"), 18, D.TEXT, true))
	left.add_child(UI.toggle(tr("Show song backgrounds (pictures and videos)"), s["backgrounds"], func(v): s["backgrounds"] = v))
	left.add_child(UI.slider(tr("Darken backgrounds"), s["background_dim"], 0.0, 0.9, 0.05,
		func(v): return "%d%%" % roundi(v * 100.0), func(v): s["background_dim"] = v))
	if main.importer.supported():
		left.add_child(UI.label(tr("Song analyser"), 18, D.TEXT, true))
		_engine_label = UI.label("", 14, D.MUTED, false, true)
		left.add_child(_engine_label)
		var command := LineEdit.new()
		command.placeholder_text = tr("Found automatically (or e.g.  C:/Python313/python.exe -m riffline)")
		command.text = s["engine_command"]
		command.custom_minimum_size = Vector2(0, 42)
		command.text_submitted.connect(_set_engine_command)
		command.focus_exited.connect(func(): _set_engine_command(command.text))
		left.add_child(command)
		_fetching = VBoxContainer.new()
		left.add_child(_fetching)
		_show_engine(main.importer.engine_info)
		main.importer.engine_checked.connect(_show_engine)
		if main.engine_download.offered():
			main.engine_download.changed.connect(_show_download)
			main.engine_download.terms_ready.connect(_show_terms)
			if main.engine_download.builds.is_empty() and not main.engine_download.busy() and _worth_asking():
				main.engine_download.list()
			_show_download()

	# Right: drums, pads, MIDI.
	var right := _column(columns)
	right.add_child(UI.label(tr("Drums"), 18, D.TEXT, true))
	right.add_child(UI.segmented([["fan", tr("Fan"), true], ["kit", tr("Your kit"), true], ["lanes", tr("Lanes"), true],
		["lanes-bar", tr("Kick bar") if UI.compact() else tr("Lanes, kick bar"), true]], s["drum_style"], func(v): s["drum_style"] = v))
	right.add_child(UI.button(tr("Kit layout…"), func():
		main.settings.save()
		main.show_kit_editor(), false, Vector2(0, 40)))
	right.add_child(UI.label(tr("Pads (finger drumming)"), 18, D.TEXT, true, true))
	right.add_child(UI.toggle(tr("Light up the pads on a Launchpad"), s["pad_lights"], func(v): s["pad_lights"] = v))
	right.add_child(UI.toggle(tr("Light effects when you hit a pad"), s["pad_effects"], func(v): s["pad_effects"] = v))
	var effects := HFlowContainer.new()
	for kind in ["burst", "ripple", "spiral", "drip", "sparkle"]:
		var box := CheckBox.new()
		box.text = tr(kind.capitalize())
		box.button_pressed = kind in s["pad_effect_set"]
		box.toggled.connect(_toggle_effect.bind(kind))
		effects.add_child(box)
	right.add_child(effects)
	var colors := HFlowContainer.new()
	for spec in [["ready_from", tr("Get ready")], ["ready_to", tr("Now")], ["hit", tr("Hit")], ["miss", tr("Missed")]]:
		var row := HBoxContainer.new()
		row.add_child(UI.label(spec[1], 14, D.MUTED))
		var picker := ColorPickerButton.new()
		picker.accessibility_name = spec[1]
		picker.custom_minimum_size = Vector2(54, 34)
		picker.color = Color(s["pad_colors"][spec[0]])
		picker.edit_alpha = false
		picker.color_changed.connect(func(c): s["pad_colors"][spec[0]] = c.to_html(false))
		row.add_child(picker)
		colors.add_child(row)
	right.add_child(colors)
	var midi := "MIDI: " + ", ".join(main.input_hub.devices()) if not main.input_hub.devices().is_empty() \
		else tr("MIDI: nothing connected (plug in a USB MIDI keyboard, kit or pad controller)")
	if not main.input_hub.midi_available():
		midi = tr("USB MIDI on this device needs the Riffline MIDI plugin (see docs/MOBILE.md).")
	_midi_label = UI.label(midi, 14, D.MUTED, false, true)
	right.add_child(_midi_label)
	main.input_hub.devices_changed.connect(_on_devices_changed)
	right.add_child(UI.toggle(tr("Computer keyboard plays keys and drums"), s["computer_keyboard"],
		func(v):
			s["computer_keyboard"] = v
			main.apply_input_settings()))
	right.add_child(UI.toggle(tr("Right note in any octave counts"), s["octave_lenient"], func(v): s["octave_lenient"] = v))
	right.add_child(UI.label(tr("Failing songs"), 18, D.TEXT, true))
	right.add_child(UI.label(tr("With this on, a meter fills as you hit notes and drains when you miss them or play "
		+ "stray notes. If it empties, the song stops. Never in lessons, loops or wait mode."), 14, D.MUTED, false, true))
	right.add_child(UI.segmented([["off", tr("Off"), true], ["forgiving", tr("Forgiving"), true], ["normal", tr("Normal"), true],
		["strict", tr("Strict"), true]], s["fail_mode"], func(v): s["fail_mode"] = v))
	right.add_child(UI.label(tr("Drum and pad mapping: press Learn, then hit the drum or pad"), 14, D.MUTED, true, true))
	for lane in Instruments.DRUM_LANES:
		var row := HBoxContainer.new()
		var name := UI.label(tr(lane["label"]), 16, lane["color"], true)
		name.custom_minimum_size = Vector2(90, 0)
		row.add_child(name)
		var notes := UI.label("", 14, D.MUTED)
		notes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_map_labels[lane["id"]] = notes
		row.add_child(notes)
		var learn := UI.button(tr("Learn"), _learn.bind(lane["id"]), false, Vector2(140, 40))
		_learn_buttons[lane["id"]] = learn
		row.add_child(learn)
		right.add_child(row)
	right.add_child(UI.button(tr("Reset mapping"), func():
		s["drum_map"] = Instruments.DEFAULT_DRUM_MAP.duplicate(true)
		_update_map()))
	_update_map()
	add_child(UI.margin(root, 12 if UI.compact() else 20))


func _set_engine_command(text: String) -> void:
	if text.strip_edges() == main.settings.data["engine_command"]:
		return
	main.settings.data["engine_command"] = text.strip_edges()
	main.importer.custom_command = text.strip_edges()
	_engine_label.text = tr("Looking for the song analyser…")
	main.importer.check_engine()


func _show_download() -> void:
	## The song analyser as a download: what there is for this computer, or how far it's got.
	if not is_instance_valid(_fetching):
		return
	var fetch: Node = main.engine_download
	if _bar and _bar.get_meta("state") == fetch.state:  # it has moved on: the Stop button stays the same one
		_show_got()
		return
	_bar = null
	var chosen := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	for c in _fetching.get_children():
		c.queue_free()
	_offer_download()
	if chosen and _fetching.is_ancestor_of(chosen):  # (else the first control on the screen would be chosen, far up)
		var new := _fetching.get_children().filter(func(c): return not c.is_queued_for_deletion() and (c is Button or c == _bar))
		if not new.is_empty():
			new[-1].focus_mode = Control.FOCUS_ALL
			new[-1].grab_focus()


func _show_got() -> void:
	var fetch: Node = main.engine_download
	_bar.value = float(fetch.got) / maxf(1.0, float(fetch.total)) if fetch.state == "fetching" else 1.0
	_bar.accessibility_name = tr("Downloading the song analyser: %s of %s") % [_size(fetch.got), _size(fetch.total)]
	_bar_label.text = fetch.said if fetch.said != "" else _bar.accessibility_name


func _offer_download() -> void:
	var fetch: Node = main.engine_download
	if fetch.state in ["fetching", "checking"]:
		_bar = ProgressBar.new()
		_bar.set_meta("state", fetch.state)
		_bar.max_value = 1.0
		_bar.step = 0.001
		_bar.custom_minimum_size = Vector2(0, 22)
		_bar_label = UI.label("", 14, D.MUTED, false, true)
		_fetching.add_child(_bar_label)
		_fetching.add_child(_bar)
		_show_got()
		if fetch.state == "fetching":
			_fetching.add_child(UI.button(tr("Stop"), fetch.cancel, false, Vector2(0, 40)))
		return
	if fetch.said != "":
		_fetching.add_child(UI.label(fetch.said, 14, D.MUTED, false, true))
	if fetch.state == "failed" and fetch.builds.is_empty():
		_fetching.add_child(UI.button(tr("Try again"), fetch.list, false, Vector2(0, 40)))
	var engine: Array = main.importer.engine
	for build in fetch.builds:
		var gpu := str(build.get("gpu", "")) != ""
		if _there_already(build) or not (gpu or main.importer.engine_info.is_empty() or EngineDownload.outdated(engine)):
			continue  # (there already, or not better than the one that's there)
		var b := UI.button((tr("Download the song analyser for your graphics card (%s): about twice as fast") if gpu
			else tr("Download the song analyser (%s)")) % _size(EngineDownload.size_of(build)), fetch.start.bind(build), not gpu, Vector2(0, 44))
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.disabled = fetch.busy()
		_fetching.add_child(b)


func _there_already(build: Dictionary) -> bool:
	## That very download is in place, and it answers (one that a virus scanner has taken apart doesn't: it can be had again).
	return str(build["sha256"]) == str(EngineDownload.installed().get("sha256", "")) and (main.importer.searching()
		or (not main.importer.engine_info.is_empty() and (EngineDownload.runs(main.importer.engine) or main.importer.custom_command != "")))


func _worth_asking() -> bool:
	## Whether a download could be of use here: the web isn't asked otherwise.
	var engine: Array = main.importer.engine
	var used: bool = EngineDownload.preferred() and (EngineDownload.runs(engine) or main.importer.custom_command != "")
	return engine.is_empty() or EngineDownload.outdated(engine) or (EngineDownload.graphics_card() != "" and not used)


func _show_terms(build: Dictionary, text: String) -> void:
	## NVIDIA's terms, for the player to accept or not; accepted once, the download goes on by itself.
	var dialog: ConfirmationDialog = load("res://scripts/screens/terms_dialog.gd").new()
	dialog.terms = text
	dialog.packages = build.get("also", []).size()
	dialog.size_text = _size(EngineDownload.size_of(build) - int(build["size"]))
	dialog.confirmed.connect(func():
		main.settings.data["nvidia_terms"] = str(build["terms"]["sha256"])
		main.settings.save()
		main.engine_download.accept(build))
	dialog.visibility_changed.connect(func():
		if not dialog.visible:
			dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered()


static func _size(bytes: int) -> String:
	return "%.1f GB" % (bytes / 1e9) if bytes >= 1e9 else "%d MB" % roundi(bytes / 1e6)


func _show_engine(info: Dictionary) -> void:
	if not is_instance_valid(_engine_label):
		return
	if info.is_empty() and main.importer.searching():
		_engine_label.text = tr("Looking for the song analyser…")
	elif info.is_empty():
		_engine_label.text = tr("Not found. See \"Importing songs\" in the README, or enter the command that runs it.")
	else:
		_engine_label.text = tr("Ready: version %s, stem separation %s, note transcription %s.") % [info.get("version", "?"),
			tr("on") if info.get("demucs") else tr("off"), tr("on") if info.get("basicPitch") else tr("off")]
		if str(info.get("gpu", "")) != "":
			_engine_label.text += " " + tr("It separates songs on your graphics card (%s).") % info["gpu"]
	if main.engine_download.offered():
		_show_download()  # (whether there's still something to offer)


func _on_devices_changed() -> void:
	var devices: PackedStringArray = main.input_hub.devices()
	_midi_label.text = "MIDI: " + (", ".join(devices) if not devices.is_empty() else tr("nothing connected"))


func _toggle_effect(on: bool, kind: String) -> void:
	var chosen: Array = main.settings.data["pad_effect_set"]
	if on and not kind in chosen:
		chosen.append(kind)
	elif not on:
		chosen.erase(kind)


func _exit_tree() -> void:
	if main.engine_download.changed.is_connected(_show_download):
		main.engine_download.changed.disconnect(_show_download)
		main.engine_download.terms_ready.disconnect(_show_terms)
	if main.input_hub.devices_changed.is_connected(_on_devices_changed):
		main.input_hub.devices_changed.disconnect(_on_devices_changed)
	if main.importer.engine_checked.is_connected(_show_engine):
		main.importer.engine_checked.disconnect(_show_engine)


func _column(parent: Control) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true  # (moving through it with keys, a pad or a screen reader shows what's chosen)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 10)
	scroll.add_child(UI.slant_room(box))
	panel.add_child(UI.margin(scroll, 10 if UI.compact() else 16))
	parent.add_child(panel)
	return box


func _process(_delta: float) -> void:
	_level.value = minf(1.0, main.live_audio.level * 12.0) if main.live_audio.active else 0.0


func _update_keyboard_label() -> void:
	var kb: Vector2i = main.settings.keyboard()
	_keyboard_label.text = tr("%s to %s") % [Instruments.note_with_octave(kb.x), Instruments.note_with_octave(kb.y)]


func _octave(delta: int) -> void:
	var s: Dictionary = main.settings.data
	var kb: Vector2i = main.settings.keyboard()
	if kb.x + delta >= 0 and kb.y + delta <= 127:
		s["keyboard_low"] = int(s["keyboard_low"]) + delta
	_update_keyboard_label()


func _detect_lowest() -> void:
	_detect.text = tr("Press your lowest key…")
	main.input_hub.learn_next(func(midi: int, _source: String):
		main.settings.data["keyboard_low"] = midi
		_detect.text = tr("Detect lowest key")
		_update_keyboard_label())


func _learn(lane: String) -> void:
	_learn_buttons[lane].text = tr("Hit it now…")
	main.input_hub.learn_next(func(midi: int, _source: String):
		var drum_map: Dictionary = main.settings.data["drum_map"]
		for key in drum_map:
			drum_map[key].erase(midi)
		drum_map[lane].insert(0, midi)
		_learn_buttons[lane].text = tr("Learn")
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
