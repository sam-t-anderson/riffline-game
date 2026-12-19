## A lesson's steps on the play screen: the card beside the highway, the full-screen cards for reading
## and tuning, and what happens when a step or the lesson is done.
extends RefCounted

const D := preload("res://scripts/draw.gd")
const Lessons := preload("res://scripts/lessons.gd")
const Songs := preload("res://scripts/songs.gd")
const Tuner := preload("res://scripts/tuner.gd")
const UI := preload("res://scripts/ui.gd")

var play: Control  ## screens/play.gd
var index := 0
var passed := false
var panel: PanelContainer
var status: Label
var _last_pass := -1.0  ## accuracy of the last step's passing run, or -1


func _init(screen: Control) -> void:
	play = screen


func step() -> Dictionary:
	return play.lesson["steps"][index]


func start_step(number: int) -> void:
	index = clampi(number, 0, play.lesson["steps"].size() - 1)
	passed = false
	_last_pass = -1.0
	play.waiting = false
	play.paused = false
	play._close_overlay()
	var st := step()
	play.tone.update()
	if st["kind"] != "play":
		play.main.transport.pause()
		play.loop = Vector2.ZERO
		play.trainer = false
		_build_panel()
		show_card()
		return
	play.loop = Vector2(st["start"], st["end"]) if st["start"] >= 0.0 else Vector2.ZERO
	play.trainer = st["trainer"]
	play.judge.wait_mode = st["wait"]
	play.main.transport.set_speed(st["speed"])
	_build_panel()
	play.restart_from(maxf(0.0, st["start"]))


func next_step() -> void:
	if index >= play.lesson["steps"].size() - 1:
		finish()
	else:
		start_step(index + 1)


func finish_pass(start: float, end: float) -> void:
	var acc: float = play.judge.accuracy_in(start, end)
	var need: float = step()["pass_accuracy"]
	var result: Dictionary = Lessons.judge_pass(acc, need, play.trainer, play.main.transport.speed)
	match result["action"]:
		"faster":
			play.say(tr("%d%%: clean pass! Speed up to %d%%") % [roundi(acc * 100), roundi(result["speed"] * 100)])
			play.main.transport.set_speed(result["speed"])
			if float(result["speed"]) >= 0.999 and not play.autoplay:
				play.main.award(play.main.achievements.on_trainer_full_speed())
			play.restart_from(start)
		"passed":
			passed = true
			_last_pass = acc
			play.main.transport.pause()
			play.say(tr("Step complete (%d%%)") % roundi(acc * 100), 4.0)
			_build_panel()
		_:
			play.say(tr("%d%%: again! You need %d%% to pass") % [roundi(acc * 100), roundi(need * 100)])
			play.restart_from(start)


func _build_panel() -> void:
	## The step card beside the highway while playing a step.
	if panel:
		panel.queue_free()
		panel = null
		status = null
	var st := step()
	if st["kind"] != "play":
		return
	panel = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	panel.offset_left = -400
	panel.offset_right = -16
	panel.offset_top = 84
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.add_theme_stylebox_override("panel", UI._style(Color(0.08, 0.09, 0.16, 0.92), 12,
		Color(D.LINE, 0.9), 1))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.add_child(UI.label(tr("%s   ·   step %d of %d") % [tr(play.lesson["title"]), index + 1, play.lesson["steps"].size()],
		13, D.MUTED, false, true))
	box.add_child(UI.label(tr(st["title"]), 19, D.TEXT, true, true))
	box.add_child(UI.label(tr(st["text"]), 14, D.TEXT, false, true))
	if passed:
		box.add_child(UI.label(tr("Step complete!"), 16, D.GOOD, true))
	else:
		status = UI.label("", 13, D.MUTED)
		box.add_child(status)
	box.add_child(_step_buttons(passed))
	panel.add_child(UI.margin(box, 14))
	play.add_child(panel)
	play.move_child(panel, play.playfield.get_index() + 1)  # above the highway, under the pause button and overlays


func _step_buttons(done: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	if index > 0:
		row.add_child(UI.button(tr("Back"), func(): start_step(index - 1), false, Vector2(90, 40)))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(gap)
	var last: bool = index == play.lesson["steps"].size() - 1
	if done:
		row.add_child(UI.button(tr("Finish") if last else tr("Next step"), next_step, true, Vector2(150, 40)))
	else:
		row.add_child(UI.button(tr("Skip"), next_step, false, Vector2(100, 40)))
	return row


func show_card() -> void:
	## "About this song" and tuning steps fill the screen instead of the highway.
	var st := step()
	var s: Dictionary = play.main.settings.data
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	box.add_child(UI.label(tr("%s   ·   step %d of %d") % [tr(play.lesson["title"]), index + 1, play.lesson["steps"].size()],
		14, D.MUTED, true))
	box.add_child(UI.label(tr(st["title"]), 26, D.TEXT, true))
	box.add_child(UI.label(tr(st["text"]), 18, D.TEXT, false, true))
	if st["kind"] == "tune":
		box.add_child(UI.toggle(tr("Listen to my audio interface"), s["audio_input"], _set_listening))
		var tuner := Tuner.new()
		tuner.name = "Tuner"
		tuner.live_audio = play.main.live_audio
		var track := Songs.track(play.song, play.play_as)
		tuner.tuning = play.tuning if not play.tuning.is_empty() else track.get("tuning", {})  # what you play on
		tuner.a4 = play.song["chart"]["reference"].get("a4Hz", 440.0)
		tuner.flats = play.flats
		tuner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tuner.custom_minimum_size = Vector2(0, 220)
		box.add_child(tuner)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)
	var row := _step_buttons(true)
	var quit := UI.button(tr("Quit lesson"), play._quit, false, Vector2(140, 40))
	row.add_child(quit)
	row.move_child(quit, 0)
	box.add_child(row)
	play._open_overlay(box)


func _set_listening(on: bool) -> void:
	play.main.settings.data["audio_input"] = on
	play.main.apply_input_settings()


func finish() -> void:
	play.main.transport.pause()
	play.paused = true
	play.main.settings.data["lessons_done"][play.lesson["id"]] = true
	play.main.settings.save()
	play.main.daily_step_done()
	if not play.autoplay:
		play.main.award(play.main.achievements.on_lesson(play.lesson["id"], play.main.settings.data["lessons_done"], Lessons.tutorials()))
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 16)
	var lines := [[tr("Lesson complete"), 20, D.MUTED], [tr(play.lesson["title"]), 30, D.TEXT]]
	if _last_pass >= 0.0:
		lines.append([tr("%d%% on the last step") % roundi(_last_pass * 100), 22, D.GOOD])
	for item in lines:
		var l := UI.label(item[0], item[1], item[2], true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(l)
	var after: Dictionary = Lessons.next_lesson(play.lesson["id"]) if play.song["origin"] == "lesson" else {}
	if not after.is_empty():
		box.add_child(UI.button(tr("Next lesson: %s") % tr(after["title"]), _open_lesson.bind(after), true, Vector2(0, 56)))
	if play.main.daily_step >= 0:
		box.add_child(play.results.with_hands_free(UI.button(tr("Back to today's practice"), play._quit, after.is_empty(), Vector2(0, 50)), [[tr("Back to today's practice"), play._quit]]))
	elif play.song["origin"] == "lesson":
		box.add_child(UI.button(tr("Back to tutorials"), play._quit, after.is_empty(), Vector2(0, 50)))
	else:
		box.add_child(UI.button(tr("Play the whole song"), _play_song, true, Vector2(0, 56)))
		box.add_child(UI.button(tr("Back to songs"), play._quit, false, Vector2(0, 50)))
	play._open_overlay(box)


func _open_lesson(next: Dictionary) -> void:
	play.main.show_play(next["song"], next["play_as"], next)


func _play_song() -> void:
	play.main.show_play(play.song, play.play_as)
