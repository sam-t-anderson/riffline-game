## Chart editor: fix what the analyser got wrong, note by note.
##
## The highway shows the part at the playhead (the hit line). Below it: transport
## (play, step by beat or bar, scrub, jump to a section, with unsure sections marked),
## and every note, chord or drum hit near the playhead with its own controls. Saving
## keeps the analyser's version as chart.original.json, so it can always come back.
extends Control

const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Songs := preload("res://scripts/songs.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Targets := preload("res://scripts/targets.gd")
const Playfield := preload("res://scripts/playfield.gd")

const WINDOW_BEATS := 2.0  ## items shown: from just before the playhead to this many beats after
const QUALITIES := [["", "maj", [0, 4, 7]], ["m", "min", [0, 3, 7]], ["7", "7", [0, 4, 7, 10]],
	["maj7", "maj7", [0, 4, 7, 11]], ["m7", "m7", [0, 3, 7, 10]], ["sus2", "sus2", [0, 2, 7]],
	["sus4", "sus4", [0, 5, 7]], ["5", "5", [0, 7]], ["dim", "dim", [0, 3, 6]], ["aug", "aug", [0, 4, 8]],
	["6", "6", [0, 4, 7, 9]], ["m6", "m6", [0, 3, 7, 9]], ["add9", "add9", [0, 2, 4, 7]], ["9", "9", [0, 2, 4, 7, 10]]]

var main: Node
var song: Dictionary
var play_as := "guitar"
var start_at := 0.0

var chart: Dictionary  ## the working copy
var playhead := 0.0
var playing := false
var dirty := false
var undo: Array = []
var flats := false
var playfield: Control
var targets: Array = []
var tuning: Dictionary = {}
var _list: VBoxContainer
var _time: Label
var _scrub: HSlider
var _scrubbing := false
var _status: Label
var _shown_key := "-"  ## what the item list shows; "-" = nothing drawn yet
var _last_pitch := 60
var _last_piece := "snare"
const LONGEST_SYLLABLE := 0.35  ## a held note turned into rap gets no longer than this (s)


func _ready() -> void:
	chart = song["chart"].duplicate(true)
	flats = Songs.uses_flats(song)
	playhead = start_at
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	playfield = Playfield.new()
	playfield.size_flags_vertical = Control.SIZE_EXPAND_FILL
	playfield.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(playfield)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(0, 232 if UI.compact() else 330)
	root.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(UI.margin(box, 6 if UI.compact() else 12))
	box.add_child(_transport_row())
	_scrub = HSlider.new()
	_scrub.min_value = 0.0
	_scrub.max_value = Songs.duration(song)
	_scrub.step = 0.01
	_scrub.drag_started.connect(func(): _scrubbing = true)
	_scrub.drag_ended.connect(func(_changed): _scrubbing = false)
	_scrub.value_changed.connect(func(v): if _scrubbing: _seek(v))
	box.add_child(_scrub)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	box.add_child(scroll)
	box.add_child(_bottom_row())
	var files := Songs.audio_files(song)
	main.transport.load_song(files, Songs.duration(song), "", main.song_gain(song))
	main.transport.set_speed(1.0)
	_rebuild()
	_seek(playhead)


# ---- layout --------------------------------------------------------------------------------------

func _transport_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var small := UI.compact()
	if not small:
		row.add_child(UI.heading("Editing", 24, D.ACCENT))
	var what := UI.label("%s  ·  %s" % [Songs.title(song), Instruments.PLAY_AS_LABEL[play_as]], 16, D.TEXT, true)
	what.clip_text = true
	what.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	what.custom_minimum_size = Vector2(60, 0)
	row.add_child(what)
	for spec in [["|◀ bar", -4.0], ["◀ beat", -1.0]]:
		row.add_child(UI.button(spec[0], _step.bind(spec[1]), false, Vector2(62 if small else 74, 40)))
	row.add_child(UI.button("▶ / ❚❚", _toggle_play, true, Vector2(90, 40)))
	for spec in [["beat ▶", 1.0], ["bar ▶|", 4.0]]:
		row.add_child(UI.button(spec[0], _step.bind(spec[1]), false, Vector2(62 if small else 74, 40)))
	var speeds := UI.segmented([[0.5, "50%", true], [1.0, "100%", true]], 1.0, func(v): main.transport.set_speed(v))
	speeds.custom_minimum_size = Vector2(150, 0)
	row.add_child(speeds)
	_time = UI.label("", 15, D.MUTED)
	_time.custom_minimum_size = Vector2(110, 0)
	row.add_child(_time)
	return row


func _sections_menu() -> OptionButton:
	var sections := OptionButton.new()
	sections.add_item("Jump to section…")
	for sec in chart.get("sections", []):
		var unsure: bool = play_as in sec.get("unsure", []) or (play_as == "pads" and "drums" in sec.get("unsure", []))
		sections.add_item(("⚠ " if unsure else "") + "%s  %s" % [sec["name"], _clock(sec["start"])])
	sections.item_selected.connect(func(i):
		if i > 0:
			_seek(float(chart["sections"][i - 1]["start"]))
		sections.select(0))
	return sections


func _bottom_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var tools := HFlowContainer.new()  # wraps onto a second line where there isn't room
	tools.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tools.add_theme_constant_override("h_separation", 12)
	tools.add_theme_constant_override("v_separation", 8)
	tools.add_child(_sections_menu())
	tools.add_child(UI.button("+ Note here", _add_item, false, Vector2(120, 44)))
	if play_as == "vocals":
		tools.add_child(UI.button("+ Rapped here", _add_rapped, false, Vector2(130, 44)))
		tools.add_child(_rap_menu())
	if _track().has("chords") and play_as in ["guitar", "keys"]:
		tools.add_child(UI.button("+ Chord here", _add_chord, false, Vector2(130, 44)))
	if FileAccess.file_exists(String(song["folder"]).path_join("chart.original.json")):
		tools.add_child(UI.button("Restore original", _restore, false, Vector2(150, 44)))
	_status = UI.label("", 14, D.MUTED)
	tools.add_child(_status)
	row.add_child(tools)
	for spec in [["Undo", _undo, false, 90], ["Save", _save, true, 110], ["Done", _leave, false, 100]]:
		var b := UI.button(spec[0], spec[1], spec[2], Vector2(spec[3], 44))
		b.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(b)
	return row


# ---- the model -------------------------------------------------------------------------------------

func _track() -> Dictionary:
	return chart["tracks"].get("drums" if play_as == "pads" else play_as, {})


func _song_copy() -> Dictionary:
	var copy := song.duplicate()
	copy["chart"] = chart
	return copy


func _rebuild() -> void:
	var result := Targets.build(_song_copy(), play_as, 4, main.settings.keyboard())
	targets = result["targets"]
	tuning = result["tuning"]
	playfield.layout = Playfield.make_layout(play_as, main.settings.data["mode"], targets,
		tuning, main.settings.keyboard(), flats, main.settings.data["drum_style"])
	_shown_key = ""


func _beats() -> Array:
	return chart["tempo"]["beats"]


func _beat_length() -> float:
	return 60.0 / maxf(30.0, float(chart["tempo"]["bpm"]))


func _items_near() -> Array:
	## [kind, dict] for notes and chords from just before the playhead to WINDOW_BEATS after.
	var lo := playhead - 0.12
	var hi := playhead + WINDOW_BEATS * _beat_length()
	var out := []
	var track := _track()
	for c in track.get("chords", []):  # chords sounding in the window, including the one at the playhead
		if float(c["t"]) < hi and float(c["t"]) + float(c.get("d", 0.0)) > lo:
			out.append(["chord", c])
	for n in track.get("notes", []):
		if float(n["t"]) >= lo and float(n["t"]) < hi:
			out.append(["note", n])
	for n in track.get("spoken", []) if play_as == "vocals" else []:
		if float(n["t"]) >= lo and float(n["t"]) < hi:
			out.append(["rap", n])
	out.sort_custom(func(a, b): return a[1]["t"] < b[1]["t"])
	return out


func _remember() -> void:
	undo.append(JSON.stringify(chart["tracks"]))
	if undo.size() > 100:
		undo.pop_front()
	dirty = true


func _changed() -> void:
	_rebuild()
	_refresh_list(true)


# ---- transport ---------------------------------------------------------------------------------------

func _seek(t: float) -> void:
	playhead = clampf(t, 0.0, Songs.duration(song))
	main.transport.seek(playhead)
	if playing:
		main.transport.play()
	_refresh_list(false)


func _step(beats: float) -> void:
	if playing:
		_toggle_play()
	var grid: Array = _beats()
	if grid.is_empty():
		_seek(playhead + beats * _beat_length())
		return
	# The beat at or just before the playhead; stepping back from between two beats
	# lands on the earlier one first.
	var i := grid.bsearch(playhead + 0.005) - 1
	var target := i + int(beats)
	if beats < 0 and i >= 0 and playhead - float(grid[i]) > 0.01:
		target += 1
	_seek(float(grid[clampi(target, 0, grid.size() - 1)]))


func _toggle_play() -> void:
	playing = not playing
	if playing:
		main.transport.seek(playhead)
		main.transport.play()
	else:
		main.transport.pause()
		playhead = main.transport.now()
		_refresh_list(false)


func _process(_delta: float) -> void:
	if playing:
		playhead = main.transport.now()
		if playhead >= Songs.duration(song):
			_toggle_play()
	if not _scrubbing:
		_scrub.set_value_no_signal(playhead)
	_time.text = "%s / %s" % [_clock(playhead), _clock(Songs.duration(song))]
	if playing:
		_refresh_list(false)
	var tempo: Dictionary = chart["tempo"]
	var downbeats := {}
	for b in tempo["downbeats"]:
		downbeats[b] = true
	playfield.scene = {
		"now": playhead, "targets": targets, "beats": tempo["beats"], "downbeats": downbeats,
		"sections": chart["sections"], "bursts": [], "waiting": false, "loop": Vector2.ZERO,
		"play_as": play_as, "mode": playfield.layout["mode"], "pressed": {}, "pressed_lanes": {},
		"drum_map": main.settings.data["drum_map"], "perspective": false, "lookahead": 2.4,
		"stats": {"score": 0, "streak": 0, "best_streak": 0}, "multiplier": 1, "accuracy": 0.0,
		"duration": Songs.duration(song), "speed": main.transport.speed,
		"title": "Editing  ·  %s" % Songs.title(song), "key_labels": true, "reserve_right": 0.0, "no_hud": true,
		"lyrics": _track().get("lyrics", []) if play_as == "vocals" else [],
	}
	_status.text = "Unsaved changes" if dirty else "Saved" if not undo.is_empty() else ""


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				_toggle_play()
			KEY_LEFT:
				_step(-1.0)
			KEY_RIGHT:
				_step(1.0)
			KEY_Z:
				if event.ctrl_pressed or event.meta_pressed:
					_undo()
			KEY_S:
				if event.ctrl_pressed or event.meta_pressed:
					_save()
			KEY_ESCAPE:
				_leave()


# ---- the list of items at the playhead -------------------------------------------------------------

func _refresh_list(force: bool) -> void:
	var items := _items_near()
	var key := ""
	for it in items:
		key += "%s:%s;" % [it[0], str(it[1])]
	if key == _shown_key and not force:
		return
	_shown_key = key
	for child in _list.get_children():
		child.queue_free()
	if items.is_empty():
		_list.add_child(UI.label("Nothing here. Step through the song, or add a note at the playhead.", 15, D.MUTED))
	for it in items:
		match it[0]:
			"chord":
				_list.add_child(_chord_row(it[1]))
			"rap":
				_list.add_child(_rap_row(it[1]))
			_:
				_list.add_child(_note_row(it[1]))


func _row(text: String) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("h_separation", 10)
	row.add_theme_constant_override("v_separation", 6)
	var label := UI.label(text, 15, D.TEXT, true)
	label.custom_minimum_size = Vector2(230 if UI.compact() else 330, 0)
	row.add_child(label)
	return row


func _small(text: String, action: Callable) -> Button:
	return UI.button(text, action, false, Vector2(0, 34))


func _note_row(n: Dictionary) -> HFlowContainer:
	var t := float(n["t"])
	var text := _clock(t, true) + "   "
	if play_as in ["drums", "pads"]:
		text += Instruments.drum_lane(Instruments.lane_of_piece(n["piece"]))["label"]
	elif n.has("string") and int(n["string"]) >= 0 and not tuning.is_empty():
		text += "%s string, fret %d  (%s)" % [Instruments.pc_name(int(tuning["strings"][int(n["string"])]), flats),
			int(n["fret"]), Instruments.note_with_octave(int(n["midi"]), flats)]
	else:
		text += Instruments.note_with_octave(int(n["midi"]), flats)
	var row := _row(text)
	if play_as in ["drums", "pads"]:
		var pieces := OptionButton.new()
		for lane in Instruments.DRUM_LANES:
			pieces.add_item(lane["label"])
		pieces.select(Instruments.DRUM_LANES.map(func(l): return l["id"]).find(Instruments.lane_of_piece(n["piece"])))
		pieces.item_selected.connect(func(i): _edit(n, func(): _set_piece(n, Instruments.DRUM_LANES[i]["id"])))
		row.add_child(pieces)
	else:
		if play_as in ["keys", "vocals"]:
			row.add_child(_small("−8va", func(): _edit(n, func(): _set_pitch(n, int(n["midi"]) - 12))))
		row.add_child(_small("− ½", func(): _edit(n, func(): _set_pitch(n, int(n["midi"]) - 1))))
		row.add_child(_small("+ ½", func(): _edit(n, func(): _set_pitch(n, int(n["midi"]) + 1))))
		if play_as == "vocals":
			row.add_child(_small("Make it rapped", func(): _edit(n, func(): to_rapped(_track(), n))))
		if play_as in ["keys", "vocals"]:
			row.add_child(_small("+8va", func(): _edit(n, func(): _set_pitch(n, int(n["midi"]) + 12))))
		if n.has("string") and int(n["string"]) >= 0:
			row.add_child(_small("String ↓", func(): _edit(n, func(): _move_string(n, -1))))
			row.add_child(_small("String ↑", func(): _edit(n, func(): _move_string(n, 1))))
	row.add_child(_small("◀ 10 ms", func(): _edit(n, func(): n["t"] = maxf(0.0, t - 0.01))))
	row.add_child(_small("10 ms ▶", func(): _edit(n, func(): n["t"] = t + 0.01)))
	row.add_child(_small("Snap to beat", func(): _edit(n, func(): n["t"] = _snap(t))))
	row.add_child(_small("Delete", func(): _edit(n, func(): _track()["notes"].erase(n))))
	return row


func _rap_row(n: Dictionary) -> HFlowContainer:
	var t := float(n["t"])
	var row := _row(_clock(t, true) + "   rapped")
	row.add_child(_small("Make it sung", func(): _edit(n, func(): to_sung(_track(), n, _last_pitch))))
	row.add_child(_small("◀ 10 ms", func(): _edit(n, func(): n["t"] = maxf(0.0, t - 0.01))))
	row.add_child(_small("10 ms ▶", func(): _edit(n, func(): n["t"] = t + 0.01)))
	row.add_child(_small("Snap to beat", func(): _edit(n, func(): n["t"] = _snap(t))))
	row.add_child(_small("Delete", func(): _edit(n, func(): _track()["spoken"].erase(n))))
	return row


func _chord_row(c: Dictionary) -> HFlowContainer:
	var row := _row("%s   chord  %s" % [_clock(float(c["t"]), true), c["name"]])
	row.add_child(_small("Root −", func(): _edit(c, func(): _set_chord(c, posmod(_root_pc(c) - 1, 12), _suffix(c)))))
	row.add_child(_small("Root +", func(): _edit(c, func(): _set_chord(c, posmod(_root_pc(c) + 1, 12), _suffix(c)))))
	var kinds := OptionButton.new()
	for q in QUALITIES:
		kinds.add_item(q[1])
	kinds.select(maxi(0, QUALITIES.map(func(q): return q[0]).find(_suffix(c))))
	kinds.item_selected.connect(func(i): _edit(c, func(): _set_chord(c, _root_pc(c), QUALITIES[i][0])))
	row.add_child(kinds)
	row.add_child(_small("Snap to beat", func(): _edit(c, func(): c["t"] = _snap(float(c["t"])))))
	row.add_child(_small("Delete", func(): _edit(c, func(): _track()["chords"].erase(c))))
	return row


# ---- edits ----------------------------------------------------------------------------------------------

func _edit(_item: Dictionary, change: Callable) -> void:
	_remember()
	change.call()
	_track().get("notes", []).sort_custom(func(a, b): return a["t"] < b["t"])
	_track().get("chords", []).sort_custom(func(a, b): return a["t"] < b["t"])
	_track().get("spoken", []).sort_custom(func(a, b): return a["t"] < b["t"])
	_changed()


# Vocals: what the analyser took for singing can be rap, and the other way round.

static func to_rapped(track: Dictionary, n: Dictionary) -> void:
	track["notes"].erase(n)
	track.get_or_add("spoken", []).append({"t": n["t"], "d": minf(float(n["d"]), LONGEST_SYLLABLE), "vel": n.get("vel", 0.8)})


static func to_sung(track: Dictionary, n: Dictionary, otherwise: int) -> void:
	## At the pitch of the nearest sung note, or `otherwise` when there is none: the place to start from.
	var pitch := otherwise
	var nearest := INF
	for other in track.get("notes", []):
		var away := absf(float(other["t"]) - float(n["t"]))
		if away < nearest:
			nearest = away
			pitch = int(other["midi"])
	track["spoken"].erase(n)
	track.get_or_add("notes", []).append({"t": n["t"], "d": n["d"], "midi": pitch, "vel": n.get("vel", 0.8), "diff": 1})


static func rap_between(track: Dictionary, start: float, end: float) -> int:
	## Everything sung from `start` to `end` becomes rapped. Returns how many notes changed.
	var inside: Array = track.get("notes", []).filter(func(n): return float(n["t"]) >= start and float(n["t"]) < end)
	for n in inside:
		to_rapped(track, n)
	track.get("spoken", []).sort_custom(func(a, b): return a["t"] < b["t"])
	return inside.size()


func _rap_menu() -> MenuButton:
	var menu := MenuButton.new()
	menu.text = "This section…"
	menu.flat = false
	menu.custom_minimum_size = Vector2(130, 44)
	for state in ["normal", "hover", "pressed"]:
		menu.add_theme_stylebox_override(state, UI._button_style(state))
	menu.add_theme_font_override("font", D.condensed())
	menu.add_theme_font_size_override("font_size", 19)
	menu.get_popup().add_item("It's all rapped")
	menu.get_popup().add_item("Nothing is rapped (delete the syllables)")
	menu.get_popup().index_pressed.connect(func(i):
		for sec in chart["sections"]:
			if playhead >= float(sec["start"]) and playhead < float(sec["end"]):
				_remember()
				if i == 0:
					rap_between(_track(), float(sec["start"]), float(sec["end"]))
				else:
					_track()["spoken"] = _track().get("spoken", []).filter(func(n): return float(n["t"]) < float(sec["start"]) or float(n["t"]) >= float(sec["end"]))
				_changed()
				return)
	return menu


func _add_rapped() -> void:
	_remember()
	_track().get_or_add("spoken", []).append({"t": _snap(playhead), "d": 0.15, "vel": 0.8})
	_track()["spoken"].sort_custom(func(a, b): return a["t"] < b["t"])
	_changed()


func _snap(t: float) -> float:
	## The nearest sixteenth note on the song's beat grid.
	var grid: Array = _beats()
	if grid.size() < 2:
		return t
	var i := clampi(grid.bsearch(t) - 1, 0, grid.size() - 2)
	var a: float = grid[i]
	var step: float = (float(grid[i + 1]) - a) / 4.0
	return a + roundf((t - a) / step) * step


func _set_piece(n: Dictionary, piece: String) -> void:
	n["piece"] = piece
	n["midi"] = int(main.settings.data["drum_map"].get(piece, [38])[0])
	_last_piece = piece


func _set_pitch(n: Dictionary, midi: int) -> void:
	midi = clampi(midi, 21, 108)
	_last_pitch = midi
	if n.has("string") and int(n["string"]) >= 0 and not tuning.is_empty():
		var fret := midi - int(tuning["strings"][int(n["string"])])
		if fret < 0 or fret > 24:
			_place_on_neck(n, midi)
			return
		n["fret"] = fret
	n["midi"] = midi


func _move_string(n: Dictionary, step: int) -> void:
	var s := int(n["string"]) + step
	if tuning.is_empty() or s < 0 or s >= tuning["strings"].size():
		return
	var fret := int(n["midi"]) - int(tuning["strings"][s])
	if fret >= 0 and fret <= 24:
		n["string"] = s
		n["fret"] = fret


func _place_on_neck(n: Dictionary, midi: int) -> void:
	## The lowest fret that reaches this pitch.
	var best := -1
	for s in tuning["strings"].size():
		var fret := midi - int(tuning["strings"][s])
		if fret >= 0 and fret <= 24 and (best < 0 or fret < midi - int(tuning["strings"][best])):
			best = s
	if best >= 0:
		n["string"] = best
		n["fret"] = midi - int(tuning["strings"][best])
		n["midi"] = midi


func _add_item() -> void:
	_remember()
	var track := _track()
	if not track.has("notes"):
		track["notes"] = []
	var t := _snap(playhead)
	var n := {"t": t, "d": _beat_length() / 2.0, "vel": 0.8, "diff": 1}
	if play_as in ["drums", "pads"]:
		n["piece"] = _last_piece
		n["midi"] = int(main.settings.data["drum_map"].get(_last_piece, [38])[0])
	else:
		n["midi"] = _last_pitch
		if play_as in ["guitar", "bass"] and not tuning.is_empty():
			_place_on_neck(n, clampi(_last_pitch, int(tuning["strings"][0]), int(tuning["strings"][-1]) + 12))
	track["notes"].append(n)
	track["notes"].sort_custom(func(a, b): return a["t"] < b["t"])
	_changed()


func _add_chord() -> void:
	_remember()
	var track := _track()
	var per_bar := int(song["chart"]["tempo"].get("beatsPerBar", 4))
	var c := {"t": _snap(playhead), "d": _beat_length() * per_bar, "diff": 1}  # a bar long
	_set_chord(c, 0, "")
	track["chords"].append(c)
	track["chords"].sort_custom(func(a, b): return a["t"] < b["t"])
	_changed()


func _root_pc(c: Dictionary) -> int:
	var names := ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
	var flat_names := ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]
	var root: String = c.get("root", "C")
	return maxi(names.find(root), flat_names.find(root))


func _suffix(c: Dictionary) -> String:
	var q: String = c.get("quality", "maj")
	return {"maj": "", "min": "m"}.get(q, q)


func _set_chord(c: Dictionary, root_pc: int, suffix: String) -> void:
	var intervals: Array = [0, 4, 7]
	for q in QUALITIES:
		if q[0] == suffix:
			intervals = q[2]
	var root := Instruments.pc_name(root_pc, flats)
	c["root"] = root
	c["quality"] = {"": "maj", "m": "min"}.get(suffix, suffix)
	c["name"] = root + suffix
	if play_as == "guitar" and not tuning.is_empty():
		var frets := guitar_shape(root_pc, intervals, tuning["strings"])
		c["frets"] = frets
		var midi := []
		for s in frets.size():
			if frets[s] != null:
				midi.append(int(tuning["strings"][s]) + int(frets[s]))
		c["midi"] = midi
	else:
		var midi := [48 + root_pc]
		for i in intervals:
			midi.append(60 + root_pc + int(i))
		c["midi"] = midi
	c.erase("alt")


static func guitar_shape(root_pc: int, intervals: Array, strings: Array) -> Array:
	## A barre shape (root on the low E or A string), checked against the actual tuning:
	## if the shape doesn't make the chord there, a root-fifth shape on the two lowest strings.
	const E_SHAPES := {"": [0, 2, 2, 1, 0, 0], "m": [0, 2, 2, 0, 0, 0], "7": [0, 2, 0, 1, 0, 0],
		"maj7": [0, 2, 1, 1, 0, 0], "m7": [0, 2, 0, 0, 0, 0], "sus4": [0, 2, 2, 2, 0, 0], "5": [0, 2, 2, null, null, null]}
	const A_SHAPES := {"": [null, 0, 2, 2, 2, 0], "m": [null, 0, 2, 2, 1, 0], "7": [null, 0, 2, 0, 2, 0],
		"maj7": [null, 0, 2, 1, 2, 0], "m7": [null, 0, 2, 0, 1, 0], "sus4": [null, 0, 2, 2, 3, 0],
		"sus2": [null, 0, 2, 2, 0, 0], "5": [null, 0, 2, 2, null, null], "dim": [null, 0, 1, 2, 1, null]}
	var wanted := {}
	for i in intervals:
		wanted[(root_pc + int(i)) % 12] = true
	var suffix := ""
	for q in QUALITIES:
		if q[2] == intervals:
			suffix = q[0]
	var options := []
	if strings.size() >= 6:
		for spec in [[E_SHAPES, 0], [A_SHAPES, 1]]:
			if spec[0].has(suffix):
				var base := posmod(root_pc - int(strings[spec[1]]), 12)
				var frets := []
				var ok := true
				for s in 6:
					var rel = spec[0][suffix][s]
					if rel == null:
						frets.append(null)
					else:
						frets.append(base + int(rel))
						if not wanted.has((int(strings[s]) + base + int(rel)) % 12):
							ok = false
				if ok:
					options.append([base, frets])
	if not options.is_empty():
		options.sort_custom(func(a, b): return a[0] < b[0])
		return options[0][1]
	var frets := []
	for s in strings.size():
		frets.append(null)
	frets[0] = posmod(root_pc - int(strings[0]), 12)
	if strings.size() > 1:
		frets[1] = posmod(root_pc + 7 - int(strings[1]), 12)
	return frets


func _undo() -> void:
	if undo.is_empty():
		return
	chart["tracks"] = JSON.parse_string(undo.pop_back())
	dirty = true
	_changed()


func _save() -> void:
	var folder: String = song["folder"]
	var original := folder.path_join("chart.original.json")
	if not FileAccess.file_exists(original):
		DirAccess.copy_absolute(folder.path_join("chart.json"), original)
	chart.get_or_add("analysis", {})["edited"] = true
	var f := FileAccess.open(folder.path_join("chart.json"), FileAccess.WRITE)
	if f == null:
		main.notify("Couldn't save the chart.")
		return
	f.store_string(JSON.stringify(chart, " "))
	f.close()
	song["chart"] = chart.duplicate(true)
	dirty = false
	main.notify("Saved your fixes to %s" % Songs.title(song))


func _restore() -> void:
	var text := FileAccess.get_file_as_string(String(song["folder"]).path_join("chart.original.json"))
	var original = JSON.parse_string(text)
	if typeof(original) != TYPE_DICTIONARY:
		return
	_remember()
	chart = original
	_changed()
	main.notify("The analyser's version is back. Save to keep it.")


func _leave() -> void:
	main.transport.pause()
	if not dirty:
		main.show_library(song["id"])
		return
	var dialog := ConfirmationDialog.new()
	dialog.dialog_text = "Save your changes to this chart?"
	dialog.ok_button_text = "Save"
	dialog.add_button("Discard", true, "discard")
	dialog.confirmed.connect(func():
		_save()
		main.show_library(song["id"]))
	dialog.custom_action.connect(func(_a): main.show_library(song["id"]))
	add_child(dialog)
	dialog.popup_centered()


static func _clock(t: float, fine := false) -> String:
	if fine:
		return "%d:%05.2f" % [int(t / 60.0), fmod(t, 60.0)]
	return "%d:%02d" % [int(t / 60.0), int(fmod(t, 60.0))]
