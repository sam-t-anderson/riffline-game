## Chart editor: fix what the analyser got wrong, note by note.
##
## The highway shows the part at the playhead (the hit line). Below it: transport
## (play, step by beat or bar, scrub, jump to a section, with unsure sections marked),
## and every note, chord or drum hit near the playhead with its own controls. "Beat and bars"
## swaps that list for the tools that put the song's beat right (beat_fix.gd). Saving
## keeps the analyser's version as chart.original.json, so it can always come back.
extends Control

const Unspoken := preload("res://scripts/unspoken.gd")
const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Songs := preload("res://scripts/songs.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Targets := preload("res://scripts/targets.gd")
const PartSound := preload("res://scripts/part_sound.gd")
const PartPlayer := preload("res://scripts/part_player.gd")
const GuideTone := preload("res://scripts/guide_tone.gd")
const ChordShapes := preload("res://scripts/chord_shapes.gd")
const Playfield := preload("res://scripts/playfield.gd")
const BeatFix := preload("res://scripts/beat_fix.gd")
const BarTools := preload("res://scripts/screens/editor/bar_tools.gd")
const Passage := preload("res://scripts/passage.gd")
const SafeFile := preload("res://scripts/safe_file.gd")
const ChartShape := preload("res://scripts/chart_shape.gd")
const SongMedia := preload("res://scripts/song_media.gd")
const Levels := preload("res://scripts/levels.gd")
const Words := preload("res://scripts/words.gd")

const WINDOW_BEATS := 2.0  ## items shown: from just before the playhead to this many beats after
const QUALITIES := ChordShapes.QUALITIES

var main: Node
var song: Dictionary
var play_as := "guitar"
var start_at := 0.0

var chart: Dictionary  ## the working copy
var playhead := 0.0
var hearing := false  ## the game plays the notes too
var _player: PartPlayer
var playing := false
var dirty := false
var _draft_due := 0  ## when (ms) the fixes so far are put by, in case the game goes down; 0: nothing new
var _drafting := -1  ## the task doing it
const DRAFT_AFTER := 4000  ## ms without another change
const BASE := ".base"  ## beside the draft: which notes it was made from (SongMedia.stamp)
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
var beat_mode := false  ## the list shows the beat tools
var bar_mode := false  ## the list shows the tools for whole bars
var bars := BarTools.new(self)
var _bars_button: Button
var _note_tools: Array = []  ## buttons for single notes, away while the list shows something else
var taps: Array = []  ## song times of someone tapping along
var _tap_button: Button
var _beat_button: Button
var _panel: PanelContainer
var _use_taps: Button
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
	playfield.accessibility_name = tr("Highway: %s") % Instruments.name_of(play_as)
	playfield.size_flags_vertical = Control.SIZE_EXPAND_FILL
	playfield.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(playfield)
	var panel := PanelContainer.new()
	_panel = panel
	panel.custom_minimum_size = Vector2(0, 232 if UI.compact() else 330)
	root.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(UI.margin(box, 6 if UI.compact() else 12))
	box.add_child(_transport_row())
	_scrub = HSlider.new()
	_scrub.accessibility_name = tr("Where you are in the song")
	_scrub.min_value = 0.0
	_scrub.max_value = Songs.duration(song)
	_scrub.step = 0.01
	_scrub.drag_started.connect(func(): _scrubbing = true)
	_scrub.drag_ended.connect(func(_changed): _scrubbing = false)
	_scrub.value_changed.connect(func(v): if _scrubbing: _seek(v))
	box.add_child(_scrub)
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true  # (moving through it with keys, a pad or a screen reader shows what's chosen)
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
	main.input_hub.keyboard_enabled = false  # its keys are the editor's shortcuts here (recorder.gd has them while recording)
	_rebuild()
	_seek(playhead)
	_offer_draft.call_deferred()


# ---- fixes not saved yet ------------------------------------------------------------------------------

func _draft_path() -> String:
	return String(song["folder"]).path_join(SongMedia.DRAFT)


func keep_draft() -> void:
	## The fixes so far, right away: the game is closing.
	_wait_for_draft()
	if dirty and song["origin"] == "library":
		SafeFile.write(_draft_path(), JSON.stringify(chart))
		SafeFile.write(_draft_path().get_basename() + BASE, SongMedia.stamp(song["chart"]))


func _keep_draft_soon() -> void:
	if _drafting >= 0 and not WorkerThreadPool.is_task_completed(_drafting):
		return
	_wait_for_draft()
	_draft_due = 0
	if song["origin"] == "library" and dirty:
		var copy := chart.duplicate(true)
		var path := _draft_path()
		var base: Dictionary = song["chart"]  # (never changed here: a save puts another in its place)
		_drafting = WorkerThreadPool.add_task(func():
			SafeFile.write(path, JSON.stringify(copy))
			SafeFile.write(path.get_basename() + BASE, SongMedia.stamp(base)))


func _wait_for_draft() -> void:
	if _drafting >= 0:
		WorkerThreadPool.wait_for_task_completion(_drafting)
		_drafting = -1


func _forget_draft() -> void:
	_wait_for_draft()
	_draft_due = 0
	if song["origin"] == "library" and FileAccess.file_exists(_draft_path()):
		DirAccess.remove_absolute(_draft_path())
	if song["origin"] == "library" and FileAccess.file_exists(_draft_path().get_basename() + BASE):
		DirAccess.remove_absolute(_draft_path().get_basename() + BASE)


func _offer_draft() -> void:
	## The game went down, or was closed, with fixes that weren't saved.
	if song["origin"] != "library" or not FileAccess.file_exists(_draft_path()):
		return
	var draft: Variant = SafeFile.read_json(_draft_path(), ChartShape.mend, [])
	if draft == null:
		return
	var based_on := FileAccess.get_file_as_string(_draft_path().get_basename() + BASE)
	var dialog := ConfirmationDialog.new()
	dialog.title = "Riffline"
	dialog.dialog_autowrap = true
	dialog.min_size = Vector2i(480, 0)
	dialog.dialog_text = tr("There are fixes to this chart that weren't saved last time. Go on with them?") \
		if based_on == "" or based_on == SongMedia.stamp(song["chart"]) else \
		tr("There are fixes to this chart that weren't saved last time, but its notes were changed after that. Go on with the fixes, without what was changed after them?")
	dialog.ok_button_text = tr("Go on with them")
	dialog.cancel_button_text = tr("Throw them away")
	dialog.confirmed.connect(func():
		_remember(true)
		Levels.apply(draft)
		chart = SongMedia.with_fixes(chart, draft)
		_changed())
	dialog.get_cancel_button().pressed.connect(_forget_draft)  # (closing the question isn't an answer)
	add_child(dialog)
	dialog.popup_centered()


# ---- layout --------------------------------------------------------------------------------------

func _transport_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var small := UI.compact()
	if not small:
		row.add_child(UI.heading(tr("Editing"), 24, D.ACCENT))
	var what := UI.label("%s  ·  %s" % [Songs.title(song), Instruments.name_of(play_as)], 16, D.TEXT, true)
	what.clip_text = true
	what.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	what.custom_minimum_size = Vector2(60, 0)
	row.add_child(what)
	for spec in [[tr("|◀ bar"), -4.0], [tr("◀ beat"), -1.0]]:
		row.add_child(UI.button(spec[0], _step.bind(spec[1]), false, Vector2(62 if small else 74, 40)))
	row.add_child(Unspoken.sign(UI.button("▶ / ❚❚", _toggle_play, true, Vector2(90, 40)), tr("Play or pause")))
	for spec in [[tr("beat ▶"), 1.0], [tr("bar ▶|"), 4.0]]:
		row.add_child(UI.button(spec[0], _step.bind(spec[1]), false, Vector2(62 if small else 74, 40)))
	var speeds := UI.segmented([[0.5, "50%", true], [1.0, "100%", true]], 1.0, func(v): main.transport.set_speed(v))
	speeds.custom_minimum_size = Vector2(150, 0)
	row.add_child(speeds)
	_time = UI.label("", 15, D.MUTED)
	_time.custom_minimum_size = Vector2(84 if small else 110, 0)
	row.add_child(_time)
	return row


func _sections_menu() -> OptionButton:
	var sections := OptionButton.new()
	sections.add_item(tr("Jump to section…"))
	for sec in chart.get("sections", []):
		var unsure: bool = play_as in sec.get("unsure", []) or (play_as == "pads" and "drums" in sec.get("unsure", []))
		sections.add_item(("⚠ " if unsure else "") + "%s  %s" % [Words.section(sec["name"]), _clock(sec["start"])])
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
	if play_as in PartSound.PLAYED or play_as == "vocals":
		var hear := UI.button(tr("Hear the notes"), func(): pass, false, Vector2(140, 44))
		hear.toggle_mode = true
		hear.tooltip_text = tr("The game plays the notes of this chart along with the song, so you can hear whether they're right.")
		hear.toggled.connect(func(on):
			hearing = on
			_sound())
		tools.add_child(hear)
	_note_tools = [UI.button(tr("+ Note here"), _add_item, false, Vector2(120, 44))]
	if play_as == "vocals":
		_note_tools.append(UI.button(tr("+ Rapped here"), _add_rapped, false, Vector2(130, 44)))
		_note_tools.append(_rap_menu())
	if _track().has("chords") and play_as in ["guitar", "keys"]:
		_note_tools.append(UI.button(tr("+ Chord here"), _add_chord, false, Vector2(130, 44)))
	for tool in _note_tools:
		tools.add_child(tool)
	_bars_button = UI.button(tr("Whole bars"), func(): show_bars(not bar_mode), false, Vector2(130, 44))
	_bars_button.tooltip_text = tr("Copy, move or empty bars, or play them in on your instrument.")
	tools.add_child(_bars_button)
	var beat := UI.button(tr("Beat and bars"), func(): show_beat(not beat_mode), false, Vector2(140, 44))
	beat.tooltip_text = tr("Is the metronome off? Put the song's tempo and bar lines right.")
	tools.add_child(beat)
	_beat_button = beat
	if FileAccess.file_exists(String(song["folder"]).path_join("chart.original.json")):
		tools.add_child(UI.button(tr("Restore original"), _restore, false, Vector2(150, 44)))
	_status = UI.label("", 14, D.MUTED)
	tools.add_child(_status)
	row.add_child(tools)
	for spec in [[tr("Undo"), _undo, false, 90], [tr("Save"), _save, true, 110], [tr("Done"), _leave, false, 100]]:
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
	if hearing:
		_sound()


func _sound() -> void:
	## The chart's notes along with the song, as they are now.
	if _player == null:
		_player = PartPlayer.new(main.transport)
	if not hearing:
		_player.stop()
	elif play_as == "vocals":
		var sung := targets.filter(func(t): return t["kind"] == "sung").map(func(t):
			return {"t": t["t"], "d": t["d"], "midi": t["parts"][0]["midi"]})
		_player.play(func(): return [GuideTone.track(sung)] if not sung.is_empty() else [], -9.0)
	else:
		var notes := PartSound.notes_of(targets, play_as)
		var what := play_as
		_player.play(func(): return PartSound.tracks(notes, what), PartSound.LEVEL[what])


func _exit_tree() -> void:
	keep_draft()
	bars.leave()
	main.input_hub.keyboard_enabled = main.settings.data["computer_keyboard"]
	if _player:
		_player.leave()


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


func _remember(everything := false) -> void:
	## Before a change, for Undo: this part, or `everything` the beat and the bars change too. A whole copy of a
	## long song takes a tenth of a second and megabytes.
	var kept := {}
	if everything:
		for key in ["tracks", "tempo", "sections", "pads"]:
			if chart.has(key):
				kept[key] = chart[key].duplicate(true)
	else:
		var part := "drums" if play_as == "pads" else play_as
		kept["part"] = [part, _track().duplicate(true)]
	undo.append(kept)
	if undo.size() > 100:
		undo.pop_front()
	dirty = true


func _changed() -> void:
	if dirty:
		_draft_due = Time.get_ticks_msec() + DRAFT_AFTER
	_rebuild()
	_click()
	_refresh_list(true)


# ---- transport ---------------------------------------------------------------------------------------

func _seek(t: float) -> void:
	if bars.recorder:
		bars.cancel()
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


func pause_away() -> void:
	## The game went behind another window: the song stops where it is. Not while bars are being recorded (somebody may
	## be playing into another program): stopping would throw that take away.
	if playing and not bars.recorder:
		_toggle_play()


func _toggle_play() -> void:
	if playing and bars.recorder:
		bars.cancel()
		return
	playing = not playing
	if playing:
		main.transport.seek(playhead)
		main.transport.play()
	else:
		main.transport.pause()
		playhead = main.transport.now()
		_refresh_list(false)


func _process(_delta: float) -> void:
	if _player:
		_player.tick()
	if _draft_due > 0 and Time.get_ticks_msec() > _draft_due and not playing:
		_keep_draft_soon()
	if playing:
		playhead = main.transport.now()
	if bar_mode:
		bars.tick(playhead)
	if playing:
		if playhead >= Songs.duration(song):
			_toggle_play()
	if not _scrubbing:
		_scrub.set_value_no_signal(playhead)
	_time.text = "%s / %s" % [_clock(maxf(0.0, playhead)), _clock(Songs.duration(song))]
	_scrub.accessibility_description = _time.text
	if playing:
		_refresh_list(false)
	var tempo: Dictionary = chart["tempo"]
	var downbeats := {}
	for b in tempo["downbeats"]:
		downbeats[b] = true
	playfield.scene = {
		"now": playhead, "targets": bars.shown(), "beats": tempo["beats"], "downbeats": downbeats,
		"sections": chart["sections"], "bursts": [], "waiting": false, "loop": Vector2.ZERO,
		"play_as": play_as, "mode": playfield.layout["mode"], "pressed": bars.pressed, "pressed_lanes": bars.pressed,
		"drum_map": main.settings.data["drum_map"], "perspective": false, "lookahead": 2.4,
		"stats": {"score": 0, "streak": 0, "best_streak": 0}, "multiplier": 1, "accuracy": 0.0,
		"duration": Songs.duration(song), "speed": main.transport.speed,
		"title": tr("Editing  ·  %s") % Songs.title(song), "key_labels": true, "reserve_right": 0.0, "no_hud": true,
		"lyrics": _track().get("lyrics", []) if play_as == "vocals" else [],
	}
	_status.text = tr("Unsaved changes") if dirty else tr("Saved") if not undo.is_empty() else ""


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
					get_viewport().set_input_as_handled()
			KEY_S:
				if event.ctrl_pressed or event.meta_pressed:
					_save()
					get_viewport().set_input_as_handled()
			KEY_T:
				if beat_mode:
					_tap()
			KEY_C:
				if bar_mode and (event.ctrl_pressed or event.meta_pressed):
					bars.copy()
			KEY_V:
				if bar_mode and (event.ctrl_pressed or event.meta_pressed):
					bars.paste()
			KEY_DELETE:
				if bar_mode and not bars.recorder:
					bars.empty()
			KEY_ESCAPE:
				go_back()


func go_back() -> void:
	## Esc, a gamepad's B or a phone's Back.
	if bars.recorder:
		bars.cancel()
	else:
		_leave()


# ---- the beat ----------------------------------------------------------------------------------------

func show_beat(on: bool) -> void:
	_show_tools(on, false)


func show_bars(on: bool) -> void:
	_show_tools(false, on)


func _show_tools(beat: bool, whole_bars: bool) -> void:
	if bars.recorder:
		bars.cancel()
	elif bars.busy():  # a moment: it's writing down what was played
		return
	beat_mode = beat
	bar_mode = whole_bars
	taps.clear()
	_beat_button.text = tr("Back to the notes") if beat else tr("Beat and bars")
	_bars_button.text = tr("Back to the notes") if whole_bars else tr("Whole bars")
	for tool in _note_tools:
		tool.visible = not beat and not whole_bars
	# The tools matter more than the highway, which only has to show the bar lines.
	if UI.compact():
		_panel.custom_minimum_size.y = 372 if beat or whole_bars else 232
	else:
		_panel.custom_minimum_size.y = 440 if whole_bars else 330
	_click()
	_refresh_list(true)


func _click() -> void:
	## The metronome on the beat as it is now, while the beat tools are open.
	main.transport.set_tempo(chart["tempo"], false, beat_mode and taps.is_empty())
	main.transport.apply_volumes()


func set_beat(tempo: Dictionary) -> void:
	if tempo.is_empty() or tempo["beats"].size() < 2:
		main.notify(tr("Those taps were too few or too uneven. Tap at least %d beats in a row.") % BeatFix.FEWEST_TAPS)
		return
	_remember(true)
	BeatFix.apply(chart, tempo)
	taps.clear()
	_changed()


func _tap() -> void:
	if not playing:
		taps.clear()
		_toggle_play()
		return
	taps.append(main.transport.now())
	if taps.size() == 1:
		_click()  # quiet: the old clicks would only lead you astray
	_tap_button.text = tr("Tap  (%d)") % taps.size()
	_use_taps.disabled = taps.size() < BeatFix.FEWEST_TAPS


func _beat_tools() -> void:
	var tempo: Dictionary = chart["tempo"]
	var known: bool = tempo["beats"].size() >= 2
	_list.add_theme_constant_override("separation", 8)
	_list.add_child(UI.label(tr("%d BPM. Press play: there should be a click on every beat, and a brighter one where each bar starts.") %
		roundi(float(tempo["bpm"])), 15, D.MUTED, false, true))
	var rows := [[tr("Speed"), [[tr("Half as fast"), func(): set_beat(BeatFix.half(chart["tempo"]))],
			[tr("Twice as fast"), func(): set_beat(BeatFix.twice(chart["tempo"]))]]],
		[tr("Bars"), [[tr("One starts here"), func(): set_beat(BeatFix.bar_at(chart["tempo"], playhead))],
			[tr("One starts here (change only what follows)"), func(): set_beat(BeatFix.bar_at(chart["tempo"], playhead, true))]], "bars"],
		[tr("Clicks come"), [[tr("Late: 10 ms earlier"), func(): set_beat(BeatFix.shifted(chart["tempo"], -0.01))],
			[tr("Early: 10 ms later"), func(): set_beat(BeatFix.shifted(chart["tempo"], 0.01))]]]]
	for r in rows if known else []:
		var row := _row(r[0])
		row.get_child(0).custom_minimum_size.x = 130
		for spec in r[1]:
			row.add_child(_small(spec[0], spec[1]))
		_list.add_child(row)
		if "bars" in r:
			row.add_child(UI.label(tr("Beats in a bar"), 15, D.MUTED))
			for n in range(2, 8):
				var b := _small(str(n), func(): set_beat(BeatFix.meter(chart["tempo"], n)))
				b.disabled = n == BeatFix.per_bar(tempo)
				row.add_child(b)
	var tapping := _row(tr("All wrong?"))
	tapping.get_child(0).custom_minimum_size.x = 130
	_tap_button = _small(tr("Tap"), _tap)
	_tap_button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_tap_button.custom_minimum_size.x = 110
	_use_taps = _small(tr("Use my taps"), func():
		set_beat(BeatFix.from_taps(taps, BeatFix.onsets(chart), Songs.duration(song), BeatFix.per_bar(chart["tempo"]))))
	_use_taps.disabled = true
	tapping.add_child(_tap_button)
	tapping.add_child(_use_taps)
	tapping.add_child(UI.label(tr("Tap along (or press T), the first tap on the first beat of a bar. %d or more; the rest of the song follows.") %
		BeatFix.FEWEST_TAPS, 14, D.MUTED, false, true))
	tapping.get_child(-1).custom_minimum_size.x = 300
	tapping.get_child(-1).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_child(tapping)


# ---- the list of items at the playhead -------------------------------------------------------------

func _refresh_list(force: bool) -> void:
	if beat_mode:
		if force:
			for child in _list.get_children():
				child.queue_free()
			_beat_tools()
			_shown_key = "-"
		return
	if bar_mode:
		if force:
			for child in _list.get_children():
				child.queue_free()
			bars.show(_list)
			_shown_key = "-"
		return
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
		_list.add_child(UI.label(tr("Nothing here. Step through the song, or add a note at the playhead."), 15, D.MUTED))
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
		text += Instruments.drum_name(Instruments.lane_of_piece(n["piece"]))
	elif n.has("string") and int(n["string"]) >= 0 and not tuning.is_empty():
		text += tr("%s string, fret %d  (%s)") % [Instruments.pc_name(int(tuning["strings"][int(n["string"])]), flats),
			int(n["fret"]), Instruments.note_with_octave(int(n["midi"]), flats)]
	else:
		text += Instruments.note_with_octave(int(n["midi"]), flats)
	var row := _row(text)
	if play_as in ["drums", "pads"]:
		var pieces := OptionButton.new()
		for lane in Instruments.DRUM_LANES:
			pieces.add_item(tr(lane["label"]))
		pieces.select(Instruments.DRUM_LANES.map(func(l): return l["id"]).find(Instruments.lane_of_piece(n["piece"])))
		pieces.item_selected.connect(func(i): _edit(n, func(): _set_piece(n, Instruments.DRUM_LANES[i]["id"])))
		row.add_child(pieces)
	else:
		if play_as in ["keys", "vocals"]:
			row.add_child(_small("−8va", func(): _edit(n, func(): _set_pitch(n, int(n["midi"]) - 12))))
		row.add_child(Unspoken.sign(_small("− ½", func(): _edit(n, func(): _set_pitch(n, int(n["midi"]) - 1))), tr("A semitone lower")))
		row.add_child(Unspoken.sign(_small("+ ½", func(): _edit(n, func(): _set_pitch(n, int(n["midi"]) + 1))), tr("A semitone higher")))
		if play_as == "vocals":
			row.add_child(_small(tr("Make it rapped"), func(): _edit(n, func(): to_rapped(_track(), n))))
		if play_as in ["keys", "vocals"]:
			row.add_child(_small("+8va", func(): _edit(n, func(): _set_pitch(n, int(n["midi"]) + 12))))
		if n.has("string") and int(n["string"]) >= 0:
			row.add_child(_small(tr("String ↓"), func(): _edit(n, func(): _move_string(n, -1))))
			row.add_child(_small(tr("String ↑"), func(): _edit(n, func(): _move_string(n, 1))))
	row.add_child(_small(tr("◀ 10 ms"), func(): _edit(n, func(): n["t"] = maxf(0.0, t - 0.01))))
	row.add_child(_small(tr("10 ms ▶"), func(): _edit(n, func(): n["t"] = t + 0.01)))
	row.add_child(_small(tr("Snap to beat"), func(): _edit(n, func(): n["t"] = _snap(t))))
	if play_as != "vocals":  # (every sung note is in every difficulty)
		row.add_child(_from_level(n))
	row.add_child(_small(tr("Delete"), func(): _edit(n, func():
		Passage.keep_strumming(_track())
		_track()["notes"].erase(n))))
	return row


func _from_level(n: Dictionary) -> OptionButton:
	## The easiest difficulty with this note or chord in it, or none: what the game chose, until you do.
	var pick := OptionButton.new()
	for level in Instruments.DIFFICULTIES.size():
		pick.add_item(tr("From %s") % Instruments.level_name(level))
	pick.add_item(tr("Not played"))
	pick.select(clampi(int(n.get("diff", 1)), 1, Levels.NEVER) - 1)
	pick.item_selected.connect(func(i): _edit(n, func(): choose_level(n, i + 1)))
	return pick


static func choose_level(n: Dictionary, level: int) -> void:
	n["diff"] = level
	n["own"] = true  # a new beat doesn't change it (levels.gd)


func _rap_row(n: Dictionary) -> HFlowContainer:
	var t := float(n["t"])
	var row := _row(_clock(t, true) + "   " + tr("rapped"))
	row.add_child(_small(tr("Make it sung"), func(): _edit(n, func(): to_sung(_track(), n, _last_pitch))))
	row.add_child(_small(tr("◀ 10 ms"), func(): _edit(n, func(): n["t"] = maxf(0.0, t - 0.01))))
	row.add_child(_small(tr("10 ms ▶"), func(): _edit(n, func(): n["t"] = t + 0.01)))
	row.add_child(_small(tr("Snap to beat"), func(): _edit(n, func(): n["t"] = _snap(t))))
	row.add_child(_small(tr("Delete"), func(): _edit(n, func(): _track()["spoken"].erase(n))))
	return row


func _chord_row(c: Dictionary) -> HFlowContainer:
	var row := _row(tr("%s   chord  %s") % [_clock(float(c["t"]), true), c["name"]])
	row.add_child(_small(tr("Root −"), func(): _edit(c, func(): _set_chord(c, posmod(_root_pc(c) - 1, 12), _suffix(c)))))
	row.add_child(_small(tr("Root +"), func(): _edit(c, func(): _set_chord(c, posmod(_root_pc(c) + 1, 12), _suffix(c)))))
	var kinds := OptionButton.new()
	for q in QUALITIES:
		kinds.add_item(q[1])
	kinds.select(maxi(0, QUALITIES.map(func(q): return q[0]).find(_suffix(c))))
	kinds.item_selected.connect(func(i): _edit(c, func(): _set_chord(c, _root_pc(c), QUALITIES[i][0])))
	row.add_child(kinds)
	row.add_child(_small(tr("Snap to beat"), func(): _edit(c, func(): c["t"] = _snap(float(c["t"])))))
	if not _track().get("notes", []).is_empty():
		var strummed: bool = Songs.strummed(_track()).has(c)
		var strum := _small(tr("Don't strum it") if strummed else tr("Strum it"), func(): _edit(c, func(): c["strum"] = not strummed))
		strum.tooltip_text = tr("A chord in a part with notes only names what they make, unless it's strummed.")
		row.add_child(strum)
	row.add_child(_from_level(c))
	row.add_child(_small(tr("Delete"), func(): _edit(c, func(): _track()["chords"].erase(c))))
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
	menu.focus_mode = Control.FOCUS_ALL  # (Godot leaves a MenuButton out of Tab and the gamepad)
	menu.text = tr("This section…")
	menu.flat = false
	menu.custom_minimum_size = Vector2(130, 44)
	for state in ["normal", "hover", "pressed"]:
		menu.add_theme_stylebox_override(state, UI._button_style(state))
	menu.add_theme_font_override("font", D.condensed())
	menu.add_theme_font_size_override("font_size", 19)
	menu.get_popup().add_item(tr("It's all rapped"))
	menu.get_popup().add_item(tr("Nothing is rapped (delete the syllables)"))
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
	n.erase("alt")  # its places in other tunings were for the old pitch (targets.gd finds new ones)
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
	Passage.keep_strumming(track)
	if not track.has("notes"):
		track["notes"] = []
	var t := _snap(playhead)
	var n := {"t": t, "d": _beat_length() / 2.0, "vel": 0.8, "diff": 1, "own": true}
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
	Passage.keep_strumming(track)
	var c := {"t": _snap(playhead), "d": _beat_length() * per_bar, "diff": 1, "own": true, "strum": true}  # a bar long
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
	return ChordShapes.barre(root_pc, intervals, strings)


func _undo() -> void:
	if undo.is_empty():
		return
	var kept: Dictionary = undo.pop_back()
	if kept.has("part"):
		chart["tracks"][kept["part"][0]] = kept["part"][1]
	else:
		chart.merge(kept, true)
	dirty = true
	_changed()


func _save() -> void:
	var folder: String = song["folder"]
	var original := folder.path_join("chart.original.json")
	if not FileAccess.file_exists(original):
		DirAccess.copy_absolute(folder.path_join("chart.json"), original)
	var now := Songs.load_song(folder, song["origin"])  # its lyrics, say, may have come while it was open here
	if not now.is_empty():
		chart = SongMedia.with_fixes(now["chart"], chart)
	chart.get_or_add("analysis", {})["edited"] = true
	if not Songs.write_chart(folder, chart):
		main.notify(tr("Couldn't save the chart."))
		return
	song["chart"] = chart.duplicate(true)
	dirty = false
	_forget_draft()
	main.notify(tr("Saved your fixes to %s") % Songs.title(song))


func _restore() -> void:
	var original: Variant = SafeFile.read_json(String(song["folder"]).path_join("chart.original.json"), ChartShape.mend, [])
	if original == null:
		return
	_remember(true)
	original["song"] = chart["song"]  # its title may have been changed since
	Levels.apply(original)
	chart = original
	_changed()
	main.notify(tr("The analyser's version is back. Save to keep it."))


func _leave() -> void:
	main.transport.pause()
	if not dirty:
		main.show_library(song["id"])
		return
	var dialog := ConfirmationDialog.new()
	dialog.cancel_button_text = tr("Cancel")
	dialog.dialog_text = tr("Save your changes to this chart?")
	dialog.ok_button_text = tr("Save")
	dialog.add_button(tr("Discard"), true, "discard")
	dialog.confirmed.connect(func():
		_save()
		if not dirty:  # (or it couldn't be saved)
			main.show_library(song["id"]))
	dialog.custom_action.connect(func(_a):
		dirty = false
		_forget_draft()
		main.show_library(song["id"]))
	add_child(dialog)
	dialog.popup_centered()


static func _clock(t: float, fine := false) -> String:
	if fine:
		return "%d:%05.2f" % [int(t / 60.0), fmod(t, 60.0)]
	return "%d:%02d" % [int(t / 60.0), int(fmod(t, 60.0))]
