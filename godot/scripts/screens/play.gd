## Playing a song: input -> judge -> playfield, plus the pause/practice menu and results.
## With a lesson (a tutorial or "Learn this song"), it runs the lesson's steps.
extends Control

const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Songs := preload("res://scripts/songs.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Targets := preload("res://scripts/targets.gd")
const Judge := preload("res://scripts/judge.gd")
const Playfield := preload("res://scripts/playfield.gd")
const KitGeometry := preload("res://scripts/kit_geometry.gd")
const Lessons := preload("res://scripts/lessons.gd")
const Tuner := preload("res://scripts/tuner.gd")

const LEAD_IN := 2.0
const STEM_FOR := {"guitar": "guitar", "bass": "bass", "keys": "keys", "drums": "drums", "pads": "drums"}

var main: Node
var song: Dictionary
var play_as := "drums"
var lesson: Dictionary = {}  ## {} for a normal play
var step_index := 0
var step_passed := false

var difficulty := 2
var mode := "names"
var perspective := true
var autoplay := false
var paused := false
var waiting := false
var wait_t := 0.0
var loop := Vector2.ZERO
var trainer := false

var judge: Judge
var targets: Array = []
var tuning: Dictionary = {}
var flats := false
var bursts: Array = []
var pressed := {}
var pressed_lanes := {}
var heard := {}

var playfield: Control
var _overlay: Control
var _lesson_panel: PanelContainer
var _lesson_status: Label
var _flags: Label
var _last_pass := -1.0  ## accuracy of the last step's passing run, or -1
var _banner := ""
var _banner_until := 0


func _ready() -> void:
	var s: Dictionary = main.settings.data
	difficulty = s["difficulty"]
	mode = s["mode"]
	perspective = s["perspective"]
	playfield = Playfield.new()
	playfield.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	playfield.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(playfield)
	var pause_button := UI.button("II", toggle_pause, false, Vector2(52, 46))
	pause_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	pause_button.offset_left = -64
	pause_button.offset_right = -12
	pause_button.offset_top = 14
	pause_button.offset_bottom = 60
	add_child(pause_button)
	_flags = UI.label("", 13, D.GOOD, true)  # above the highway, which would cover a drawn label
	_flags.position = Vector2(250, 62)
	add_child(_flags)
	if not lesson.is_empty() and song["origin"] == "lesson":
		difficulty = 4  # lessons are written note for note
	rebuild()
	var transport: Node = main.transport
	var files := Songs.audio_files(song)
	if files.is_empty():  # lessons have no recording: a metronome instead
		var tempo: Dictionary = song["chart"]["tempo"]
		transport.load_click(tempo["beats"], tempo["downbeats"], Songs.duration(song))
	else:
		transport.load_song(files, Songs.duration(song), STEM_FOR[play_as])
	transport.part_volume = s["part_volume"]
	transport.apply_volumes()
	transport.ended.connect(_on_ended)
	main.input_hub.note.connect(_on_note)
	main.input_hub.keyboard_mode = "keys" if play_as == "keys" else "drums"
	main.live_audio.profile = "bass" if play_as == "bass" else "guitar"
	if not lesson.is_empty():
		start_step(0)
		return
	transport.set_speed(s["speed"])
	restart_from(0.0)
	if not s["seen_hint"].get(play_as, false) and main.screenshot_dir.is_empty():
		_show_hint()


func _exit_tree() -> void:
	main.transport.pause()
	if main.transport.ended.is_connected(_on_ended):
		main.transport.ended.disconnect(_on_ended)
	if main.input_hub.note.is_connected(_on_note):
		main.input_hub.note.disconnect(_on_note)
	main.settings.data["mode"] = mode
	main.settings.data["perspective"] = perspective
	main.settings.save()


func rebuild() -> void:
	var s: Dictionary = main.settings.data
	var keyboard: Vector2i = main.settings.keyboard()
	var tuning_id: String = s["tuning_choice"].get("%s:%s" % [song["id"], play_as], "")
	var result := Targets.build(song, play_as, difficulty, keyboard, tuning_id)
	targets = result["targets"]
	tuning = result["tuning"]
	flats = result["flats"]
	var wait: bool = judge.wait_mode if judge else s["wait_mode"]
	judge = Judge.new(targets)
	judge.wait_mode = wait
	judge.octave_lenient = s["octave_lenient"]
	judge.reference_cents = song["chart"]["reference"].get("offsetCents", 0.0)
	judge.judged.connect(_on_judged)
	_relayout()


func _relayout() -> void:
	playfield.layout = Playfield.make_layout(play_as, mode, targets, tuning, main.settings.keyboard(), flats,
		main.settings.data["drum_style"])


func restart_from(t: float) -> void:
	waiting = false
	judge.reset(t - LEAD_IN)
	if t <= 0.0:
		judge.reset_stats()
	main.transport.seek(t - LEAD_IN)
	main.transport.play()


func freeze_at(t: float) -> void:
	## For screenshots: everything before `t` counts as played, then hold still.
	main.transport.pause()
	main.transport.seek(t - 0.02)
	judge.autoplay(t - 0.02)
	main.transport.seek(t)


func say(text: String, seconds := 2.5) -> void:
	_banner = text
	_banner_until = Time.get_ticks_msec() + int(seconds * 1000)


# ---- input -------------------------------------------------------------------------------------

func _song_time(t_usec: int) -> float:
	var speed: float = main.transport.speed
	return main.transport.now() - (Time.get_ticks_usec() - t_usec) / 1e6 * speed \
		- main.settings.data["latency_ms"] / 1000.0 * speed


func _on_note(midi: int, _velocity: float, on: bool, time_usec: int, _source: String) -> void:
	if not on or paused:
		return
	var t := _song_time(time_usec)
	if play_as == "drums" or play_as == "pads":
		var lane := Instruments.lane_for_note(main.settings.data["drum_map"], midi)
		if lane != "":
			pressed_lanes[lane] = Time.get_ticks_usec()
			judge.drum(lane, t)
	else:
		pressed[midi] = Time.get_ticks_usec()
		judge.note(midi, t)


func _on_judged(target: Dictionary, judgement: String, _time: float) -> void:
	var us := []
	for p in target["parts"]:
		var li: int = playfield.lane_of(p)
		if li >= 0:
			var lane: Dictionary = playfield.layout["lanes"][li]
			us.append(lane["x"] + lane["w"] / 2.0)
		elif li == -1:
			us.append(0.5)
	if us.is_empty():
		return
	var part: Dictionary = target["parts"][0]
	bursts.append({"u": us.reduce(func(a, b): return a + b) / us.size(), "color": playfield.color_of(part),
		"judgement": judgement, "key": part["lane"], "born": Time.get_ticks_usec()})
	if bursts.size() > 24:
		bursts.pop_front()


func _gui_input(event: InputEvent) -> void:
	# Tapping a drum or key on screen plays it (phones and tablets without an instrument).
	if paused or not (event is InputEventScreenTouch or event is InputEventMouseButton):
		return
	if not event.pressed:
		return
	var pos: Vector2 = event.position
	var layout: Dictionary = playfield.layout
	if layout["kind"] == "kit":
		var kv := KitGeometry.new(Rect2(0, 74, size.x, size.y - 74 - 26), 2.4)
		for piece in Instruments.KIT_MAP:
			var m: Array = Instruments.KIT_MAP[piece]
			if kv.disc(m[0], m[1], m[2] * 1.1).has_point(pos):
				main.input_hub.inject(int(main.settings.data["drum_map"][piece][0]), true, "Touch")
				return


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE, KEY_P:
				toggle_pause()
			KEY_ENTER, KEY_KP_ENTER:
				if not lesson.is_empty() and not paused and (step_passed or _step()["kind"] != "play"):
					next_step()
			KEY_F2:
				mode = "diagram" if mode == "names" else "names"
				_relayout()
			KEY_F3:
				perspective = not perspective
			KEY_F4:
				judge.wait_mode = not judge.wait_mode
				say("Wait mode %s" % ("on" if judge.wait_mode else "off"))
			KEY_F5:
				autoplay = not autoplay
				say("Autoplay %s" % ("on" if autoplay else "off"))
			KEY_UP, KEY_DOWN:
				main.transport.set_speed(main.transport.speed + (0.05 if event.keycode == KEY_UP else -0.05))
			KEY_LEFT, KEY_RIGHT:
				var t: float = clampf(main.transport.now() + (5.0 if event.keycode == KEY_RIGHT else -5.0), -LEAD_IN,
					Songs.duration(song))
				judge.reset(t)
				main.transport.seek(t)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:  # Android back button
		toggle_pause()


# ---- per frame -------------------------------------------------------------------------------

func _process(_delta: float) -> void:
	var transport: Node = main.transport
	var now: float = transport.now()
	if main.live_audio.active and (play_as == "guitar" or play_as == "bass") and not paused:
		heard = main.live_audio.analyse(440.0)  # the judge applies the recording's reference offset
		var onset: int = heard["last_onset_usec"]
		judge.audio(now, _song_time(onset) if onset >= 0 else -INF, heard["midi"], heard["clarity"], heard["chroma"])
	if autoplay and not paused:
		judge.autoplay(now)
	if judge.wait_mode and not paused and not step_passed:
		var nxt := judge.next_pending()
		if waiting:
			if nxt.is_empty() or nxt[0]["t"] > wait_t + 0.01:
				waiting = false
				transport.play()
		elif not nxt.is_empty() and transport.playing and nxt[0]["t"] <= now:
			waiting = true
			wait_t = nxt[0]["t"]
			transport.pause()
	judge.update(now)
	if loop != Vector2.ZERO and not paused and not waiting and not step_passed and now >= loop.y + 0.25:
		if lesson.is_empty():
			_finish_loop()
		else:
			_finish_pass(loop.x, loop.y)
	if _lesson_status and not step_passed:
		_lesson_status.text = "speed %d%%   ·   need %d%% to pass" % [roundi(transport.speed * 100),
			roundi(_step()["pass_accuracy"] * 100)]

	var tempo: Dictionary = song["chart"]["tempo"]
	var downbeats := {}
	for b in tempo["downbeats"]:
		downbeats[b] = true
	playfield.scene = {
		"now": now, "targets": targets, "beats": tempo["beats"], "downbeats": downbeats,
		"sections": song["chart"]["sections"], "bursts": bursts, "waiting": waiting, "loop": loop,
		"play_as": play_as, "mode": mode, "pressed": pressed, "pressed_lanes": pressed_lanes,
		"drum_map": main.settings.data["drum_map"], "perspective": perspective, "lookahead": 2.4,
		"stats": judge.stats, "multiplier": judge.multiplier(), "accuracy": judge.accuracy(),
		"duration": Songs.duration(song), "speed": transport.speed,
		"title": "%s  ·  %s" % [lesson["title"] if not lesson.is_empty() else Songs.title(song),
			Instruments.PLAY_AS_LABEL[play_as]],
	}
	queue_redraw()


func _draw() -> void:
	if Time.get_ticks_msec() < _banner_until:
		var w := size.x
		D.box(self, Rect2(w / 2.0 - 260, 90, 520, 40), Color8(40, 46, 72), 10)
		D.text(self, Vector2(w / 2.0, 110), _banner, 19, D.TEXT, "center", "middle", true)
	var flags := []
	if judge and judge.wait_mode:
		flags.append("WAIT MODE")
	if autoplay:
		flags.append("AUTOPLAY")
	if trainer:
		flags.append("SPEED TRAINER")
	_flags.text = "   ".join(flags)
	if play_as == "guitar" or play_as == "bass":
		if not main.live_audio.active:
			D.text(self, Vector2(16, size.y - 30), "No audio input: turn it on in Settings", 13, D.MUTED)
		elif heard.get("clarity", 0.0) > 0.8 and not is_nan(heard.get("midi", NAN)):
			var m: float = heard["midi"]
			D.text(self, Vector2(16, size.y - 30), "hearing %s %+dc" % [Instruments.note_with_octave(roundi(m)),
				roundi((m - roundf(m)) * 100.0)], 13, D.TEXT)
	var now: float = main.transport.now()
	if main.transport.playing and now < 0.0 and not paused:
		D.text(self, Vector2(size.x / 2.0, size.y * 0.36), "Get ready", 22, D.MUTED, "center", "middle", true)
		D.text(self, Vector2(size.x / 2.0, size.y * 0.36 + 56), str(ceili(-now)), 72, D.TEXT, "center", "middle", true)
	if not paused:
		D.text(self, Vector2(size.x / 2.0, size.y - 8),
			"Esc pause   F2 names/diagram   F3 3D   F4 wait mode   F5 autoplay   Up/Down speed   Left/Right seek",
			13, Color8(110, 118, 150), "center", "bottom")


func _finish_loop() -> void:
	var acc := judge.accuracy_in(loop.x, loop.y)
	var transport: Node = main.transport
	if trainer and acc >= 0.9 and transport.speed < 0.999:
		var faster := minf(1.0, transport.speed + 0.05)
		say("%d%%: clean pass! Speed up to %d%%" % [roundi(acc * 100), roundi(faster * 100)])
		transport.set_speed(faster)
	else:
		say("%d%% on that pass" % roundi(acc * 100))
	restart_from(loop.x)


func _on_ended() -> void:
	if not lesson.is_empty():
		if _step()["kind"] == "play" and loop == Vector2.ZERO and not step_passed:
			_finish_pass(0.0, Songs.duration(song))
		return
	if loop == Vector2.ZERO:
		_show_results()


# ---- pause / practice menu ----------------------------------------------------------------------

func toggle_pause() -> void:
	paused = not paused
	if paused:
		main.transport.pause()
		_open_overlay(_pause_menu())
	else:
		_close_overlay()
		if not lesson.is_empty():
			if _step()["kind"] != "play":
				_show_step_card()
				return
			if step_passed:
				return
		if not waiting:
			main.transport.play()


func _open_overlay(content: Control) -> void:
	_close_overlay()
	var shade := ColorRect.new()
	shade.color = Color(0.03, 0.04, 0.07, 0.82)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	# Before the first layout (cards opened from _ready) this screen has no size yet.
	var area := size if size.x > 0.0 else get_viewport_rect().size
	var box_size := Vector2(minf(900.0, area.x - 40.0), minf(640.0, area.y - 40.0))
	panel.custom_minimum_size = box_size
	var scroll := ScrollContainer.new()  # small phone screens scroll instead of overflowing
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = box_size - Vector2(40, 40)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.custom_minimum_size.y = box_size.y - 40
	scroll.add_child(content)
	panel.add_child(UI.margin(scroll, 20))
	center.add_child(panel)
	shade.add_child(center)
	_overlay = shade
	add_child(shade)


func _close_overlay() -> void:
	if _overlay:
		_overlay.queue_free()
		_overlay = null


func _pause_menu() -> Control:
	var s: Dictionary = main.settings.data
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 10)
	left.add_child(UI.label("Paused", 22, D.TEXT, true))
	left.add_child(UI.button("Resume", toggle_pause, true))
	left.add_child(UI.button("Restart this step" if not lesson.is_empty() else "Restart", _restart))
	left.add_child(UI.segmented([["names", "Names", true], ["diagram", "Diagram", true]], mode, func(v):
		mode = v
		_relayout()))
	left.add_child(UI.toggle("3D highway", perspective, func(v): perspective = v))
	left.add_child(UI.toggle("Wait mode", judge.wait_mode, func(v): judge.wait_mode = v))
	left.add_child(UI.toggle("Autoplay (watch the chart)", autoplay, func(v): autoplay = v))
	left.add_child(UI.toggle("Any octave counts", judge.octave_lenient, func(v):
		judge.octave_lenient = v
		s["octave_lenient"] = v))
	left.add_child(UI.slider("Speed", main.transport.speed, 0.25, 1.5, 0.05, func(v): return "%d%%" % roundi(v * 100.0),
		func(v): main.transport.set_speed(v)))
	if not song["chart"]["audio"]["stems"].is_empty():
		left.add_child(UI.slider("Your part in the backing", s["part_volume"], 0.0, 1.0, 0.05,
			func(v): return "%d%%" % roundi(v * 100.0), func(v):
				s["part_volume"] = v
				main.transport.part_volume = v
				main.transport.apply_volumes()))
	var diffs := []
	for i in Instruments.DIFFICULTIES.size():
		diffs.append([i + 1, Instruments.DIFFICULTIES[i], true])
	if lesson.is_empty() or song["origin"] != "lesson":
		left.add_child(UI.segmented(diffs, difficulty, _set_difficulty))
	left.add_child(UI.button("Quit lesson" if not lesson.is_empty() else "Quit to songs", _quit))

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 10)
	right.add_child(UI.label("Practice: pick a section to loop it", 16, D.MUTED, true))
	var sections := ItemList.new()
	sections.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for sec in song["chart"]["sections"]:
		sections.add_item("%s    %s - %s" % [sec["name"], _mmss(sec["start"]), _mmss(sec["end"])])
	sections.item_selected.connect(func(i):
		var sec: Dictionary = song["chart"]["sections"][i]
		loop = Vector2(sec["start"], sec["end"])
		say("Looping %s" % sec["name"]))
	right.add_child(sections)
	right.add_child(UI.toggle("Speed trainer (+5% per clean pass)", trainer, func(v): trainer = v))
	var buttons := HBoxContainer.new()
	var stop := UI.button("Stop looping", func():
		loop = Vector2.ZERO
		sections.deselect_all())
	stop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var play_loop := UI.button("Play loop", _play_loop, true)
	play_loop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(stop)
	buttons.add_child(play_loop)
	right.add_child(buttons)
	row.add_child(left)
	row.add_child(right)
	return row


const HINTS := {
	"drums": "Each drum and cymbal has its own track. Hit it when its note lands on it: the ring closing in shows exactly when. Kick notes ride the middle track to the pedal.",
	"pads": "Notes come down the lanes; hit the pad that lights up on the grid when a note reaches the line.",
	"keys": "Notes fall onto the keys you'll play. Press each key as its note touches the keyboard. Chords show their name on the left.",
	"guitar": "Each lane is a string; a note shows which note to play on it. Press F2 (or pause > Diagram) to see the frets on a neck instead.",
	"bass": "Each lane is a string; a note shows which note to play on it. Press F2 (or pause > Diagram) to see the frets on a neck instead.",
}


func _show_hint() -> void:
	paused = true
	main.transport.pause()
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 18)
	box.add_child(UI.label("How to play", 26, D.TEXT, true))
	box.add_child(UI.label(HINTS[play_as], 19, D.TEXT, false, true))
	box.add_child(UI.label("Too fast? Pause (Esc or II) to slow the song down, loop a section, or turn on wait mode.", 16, D.MUTED, false, true))
	box.add_child(UI.button("Let's play", _dismiss_hint, true, Vector2(0, 58)))
	_open_overlay(box)


func _dismiss_hint() -> void:
	main.settings.data["seen_hint"][play_as] = true
	main.settings.save()
	paused = false
	_close_overlay()
	restart_from(0.0)


func _play_loop() -> void:
	if loop != Vector2.ZERO:
		paused = false
		_close_overlay()
		restart_from(loop.x)


func _show_results() -> void:
	paused = true
	var stats: Dictionary = judge.stats
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 12)
	for item in [[Songs.title(song), 24, D.TEXT], ["%d%%" % roundi(judge.accuracy() * 100), 72, D.GOOD],
			["Score %s" % Playfield._thousands(stats["score"]), 20, D.TEXT],
			["Best streak %d" % stats["best_streak"], 20, D.TEXT],
			["Perfect %d   Great %d   Good %d   Missed %d" % [stats["perfect"], stats["great"], stats["good"], stats["miss"]], 18, D.MUTED]]:
		var l := UI.label(item[0], item[1], item[2], item[1] > 20)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(l)
	var buttons := HBoxContainer.new()
	var again := UI.button("Play again", func(): main.show_play(song, play_as), true)
	again.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var back := UI.button("Songs", func(): main.show_library(song["id"]))
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(again)
	buttons.add_child(back)
	box.add_child(buttons)
	_open_overlay(box)


func _restart() -> void:
	paused = false
	_close_overlay()
	if lesson.is_empty():
		restart_from(0.0)
	else:
		start_step(step_index)


func _set_difficulty(value: int) -> void:
	difficulty = value
	var wait := judge.wait_mode
	rebuild()
	judge.wait_mode = wait
	judge.reset(main.transport.now())


func _quit() -> void:
	if not lesson.is_empty() and song["origin"] == "lesson":
		main.show_lessons(play_as, lesson["id"])
	else:
		main.show_library(song["id"])


# ---- lessons ----------------------------------------------------------------------------------

func _step() -> Dictionary:
	return lesson["steps"][step_index]


func start_step(index: int) -> void:
	step_index = clampi(index, 0, lesson["steps"].size() - 1)
	step_passed = false
	_last_pass = -1.0
	waiting = false
	paused = false
	_close_overlay()
	var st := _step()
	if st["kind"] != "play":
		main.transport.pause()
		loop = Vector2.ZERO
		trainer = false
		_build_lesson_panel()
		_show_step_card()
		return
	loop = Vector2(st["start"], st["end"]) if st["start"] >= 0.0 else Vector2.ZERO
	trainer = st["trainer"]
	judge.wait_mode = st["wait"]
	main.transport.set_speed(st["speed"])
	_build_lesson_panel()
	restart_from(maxf(0.0, st["start"]))


func next_step() -> void:
	if step_index >= lesson["steps"].size() - 1:
		_finish_lesson()
	else:
		start_step(step_index + 1)


func _finish_pass(start: float, end: float) -> void:
	var acc := judge.accuracy_in(start, end)
	var need: float = _step()["pass_accuracy"]
	var result := Lessons.judge_pass(acc, need, trainer, main.transport.speed)
	match result["action"]:
		"faster":
			say("%d%%: clean pass! Speed up to %d%%" % [roundi(acc * 100), roundi(result["speed"] * 100)])
			main.transport.set_speed(result["speed"])
			restart_from(start)
		"passed":
			step_passed = true
			_last_pass = acc
			main.transport.pause()
			say("Step complete (%d%%)" % roundi(acc * 100), 4.0)
			_build_lesson_panel()
		_:
			say("%d%%: again! You need %d%% to pass" % [roundi(acc * 100), roundi(need * 100)])
			restart_from(start)


func _build_lesson_panel() -> void:
	## The step card beside the highway while playing a step.
	if _lesson_panel:
		_lesson_panel.queue_free()
		_lesson_panel = null
		_lesson_status = null
	var st := _step()
	if st["kind"] != "play":
		return
	_lesson_panel = PanelContainer.new()
	_lesson_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_lesson_panel.offset_left = -400
	_lesson_panel.offset_right = -16
	_lesson_panel.offset_top = 84
	_lesson_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_lesson_panel.add_theme_stylebox_override("panel", UI._style(Color(0.08, 0.09, 0.16, 0.92), 12,
		Color8(50, 56, 84), 1))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.add_child(UI.label("%s   ·   step %d of %d" % [lesson["title"], step_index + 1, lesson["steps"].size()],
		13, D.MUTED, false, true))
	box.add_child(UI.label(st["title"], 19, D.TEXT, true, true))
	box.add_child(UI.label(st["text"], 14, Color8(200, 210, 255), false, true))
	if step_passed:
		box.add_child(UI.label("Step complete!", 16, D.GOOD, true))
	else:
		_lesson_status = UI.label("", 13, D.MUTED)
		box.add_child(_lesson_status)
	box.add_child(_step_buttons(step_passed))
	_lesson_panel.add_child(UI.margin(box, 14))
	add_child(_lesson_panel)
	move_child(_lesson_panel, 1)  # above the highway, under the pause button and overlays


func _step_buttons(done: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	if step_index > 0:
		row.add_child(UI.button("Back", func(): start_step(step_index - 1), false, Vector2(90, 40)))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(gap)
	var last: bool = step_index == lesson["steps"].size() - 1
	if done:
		row.add_child(UI.button("Finish" if last else "Next step", next_step, true, Vector2(150, 40)))
	else:
		row.add_child(UI.button("Skip", next_step, false, Vector2(100, 40)))
	return row


func _show_step_card() -> void:
	## "About this song" and tuning steps fill the screen instead of the highway.
	var st := _step()
	var s: Dictionary = main.settings.data
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	box.add_child(UI.label("%s   ·   step %d of %d" % [lesson["title"], step_index + 1, lesson["steps"].size()],
		14, D.MUTED, true))
	box.add_child(UI.label(st["title"], 26, D.TEXT, true))
	box.add_child(UI.label(st["text"], 18, Color8(200, 210, 255), false, true))
	if st["kind"] == "tune":
		box.add_child(UI.toggle("Listen to my audio interface", s["audio_input"], _set_listening))
		var tuner := Tuner.new()
		tuner.name = "Tuner"
		tuner.live_audio = main.live_audio
		var track := Songs.track(song, play_as)
		tuner.tuning = track.get("tuning", tuning)
		tuner.a4 = song["chart"]["reference"].get("a4Hz", 440.0)
		tuner.flats = flats
		tuner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tuner.custom_minimum_size = Vector2(0, 220)
		box.add_child(tuner)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)
	var row := _step_buttons(true)
	var quit := UI.button("Quit lesson", _quit, false, Vector2(140, 40))
	row.add_child(quit)
	row.move_child(quit, 0)
	box.add_child(row)
	_open_overlay(box)


func _set_listening(on: bool) -> void:
	main.settings.data["audio_input"] = on
	main.apply_input_settings()


func _finish_lesson() -> void:
	main.transport.pause()
	paused = true
	main.settings.data["lessons_done"][lesson["id"]] = true
	main.settings.save()
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 16)
	var lines := [["Lesson complete", 20, D.MUTED], [lesson["title"], 30, D.TEXT]]
	if _last_pass >= 0.0:
		lines.append(["%d%% on the last step" % roundi(_last_pass * 100), 22, D.GOOD])
	for item in lines:
		var l := UI.label(item[0], item[1], item[2], true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(l)
	var after: Dictionary = Lessons.next_lesson(lesson["id"]) if song["origin"] == "lesson" else {}
	if not after.is_empty():
		box.add_child(UI.button("Next lesson: %s" % after["title"], _open_lesson.bind(after), true, Vector2(0, 56)))
	if song["origin"] == "lesson":
		box.add_child(UI.button("Back to tutorials", _quit, after.is_empty(), Vector2(0, 50)))
	else:
		box.add_child(UI.button("Play the whole song", _play_song, true, Vector2(0, 56)))
		box.add_child(UI.button("Back to songs", _quit, false, Vector2(0, 50)))
	_open_overlay(box)


func _open_lesson(next: Dictionary) -> void:
	main.show_play(next["song"], next["play_as"], next)


func _play_song() -> void:
	main.show_play(song, play_as)


func _mmss(t: float) -> String:
	return "%d:%02d" % [int(t / 60.0), int(fmod(t, 60.0))]
