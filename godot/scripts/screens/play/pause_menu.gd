## The pause menu: how to play on the left, practising a stretch of the song on the right.
extends RefCounted

const NoteCues := preload("res://scripts/note_cues.gd")
const BarStrip := preload("res://scripts/bar_strip.gd")
const D := preload("res://scripts/draw.gd")
const Instruments := preload("res://scripts/instruments.gd")
const PartSound := preload("res://scripts/part_sound.gd")
const UI := preload("res://scripts/ui.gd")
const Words := preload("res://scripts/words.gd")


static func build(play: Control) -> Control:
	var s: Dictionary = play.main.settings.data
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 10)
	left.add_child(UI.label(Words.t("Paused"), 22, D.TEXT, true))
	if play._pause_note != "":
		left.add_child(UI.label(play._pause_note, 15, D.judgement_color("good"), true, true))
		play._pause_note = ""
	left.add_child(UI.button(Words.t("Resume"), play.toggle_pause, true))
	left.add_child(UI.button(Words.t("Restart this step") if not play.lesson.is_empty() else Words.t("Restart"), play._restart))
	# (up here, in sight without scrolling)
	left.add_child(UI.button(Words.t("Back to today's practice") if play.main.daily_step >= 0 else (Words.t("Quit lesson") if not play.lesson.is_empty() else Words.t("Quit to songs")), play._quit))
	left.add_child(UI.segmented([["names", Words.t("Names"), true], ["diagram", Words.t("Diagram"), true]], play.mode, func(v):
		play.mode = v
		play._relayout()))
	left.add_child(UI.toggle(Words.t("3D highway"), play.perspective, func(v): play.perspective = v))
	if play.play_as == "keys":
		left.add_child(UI.toggle(Words.t("Note names on the keys"), s["key_labels"], func(v): s["key_labels"] = v))
	if not play.main.transport.players.has("click"):  # (lessons have their own)
		left.add_child(UI.toggle(Words.t("Metronome"), s["metronome"], func(v):
			s["metronome"] = v
			play.main.transport.set_metronome(v)
			play.main.transport.apply_volumes()))
	if play.play_as == "vocals" and play.lesson.is_empty():
		left.add_child(UI.toggle(Words.t("Guide tone (sings your part)"), s["guide_tone"], func(v):
			s["guide_tone"] = v
			play.tone.update()))
	if play.play_as in PartSound.PLAYED:
		var hear := UI.toggle(Words.t("Hear your part (the game plays it)"), s["hear_part"], func(v):
			play.main.hear_part(v, play.play_as)
			play.tone.update())
		hear.tooltip_text = Words.t("How it should sound, at any speed.")
		left.add_child(hear)
	if play.play_as in NoteCues.CUED:
		var cues := UI.toggle(Words.t("Note cues (hear what's coming)"), s["note_cues"], func(v):
			play.main.note_cues(v, play.play_as)
			play.tone.update())
		cues.tooltip_text = Words.t("A sound just before each note, to play without watching the highway. How early: Settings.")
		left.add_child(cues)
	left.add_child(UI.toggle(Words.t("Wait mode"), play.judge.wait_mode, func(v):
		play.judge.wait_mode = v
		play.assisted = play.assisted or v))
	if play.lesson.is_empty():
		left.add_child(UI.toggle(Words.t("Listen, then play (two bars at a time)"), play.by_ear.on, func(v):
			s["listen_first"] = v
			var at: float = play.main.transport.now()
			play.paused = false
			play._close_overlay()
			if v:
				if not play.by_ear.start(play.by_ear.bar_at(at) if play.by_ear.on else BarStrip.measure(play.song, play.targets).map(
						func(b): return float(b["end"]) <= at).count(true)):
					s["listen_first"] = false  # (this song's bars aren't known: it goes on as it was)
					play.restart_from(at)
			else:
				play.by_ear.stop()
				play.restart_from(at)))
	left.add_child(UI.toggle(Words.t("Autoplay (watch the chart)"), play.autoplay, func(v):
		play.autoplay = v
		play.assisted = play.assisted or v))
	left.add_child(UI.toggle(Words.t("Any octave counts"), play.judge.octave_lenient, func(v):
		play.judge.octave_lenient = v
		s["vocals_any_octave" if play.play_as == "vocals" else "octave_lenient"] = v))
	left.add_child(UI.slider(Words.t("Speed"), play.main.transport.speed, 0.25, 1.5, 0.05, func(v): return "%d%%" % roundi(v * 100.0),
		func(v):
			play.main.transport.set_speed(v)
			play.assisted = play.assisted or v < 0.999))
	left.add_child(UI.slider(Words.t("Note speed"), s["note_speed"], 0.5, 2.5, 0.1, func(v): return "%.1f×" % v,
		func(v): s["note_speed"] = v))
	if not play.song["chart"]["audio"]["stems"].is_empty():
		left.add_child(UI.slider(Words.t("Your part in the backing"), s["part_volume"], 0.0, 1.0, 0.05,
			func(v): return "%d%%" % roundi(v * 100.0), func(v):
				s["part_volume"] = v
				play.main.transport.part_volume = v
				play.main.transport.apply_volumes()))
	var diffs := []
	for i in Instruments.DIFFICULTIES.size():
		diffs.append([i + 1, Instruments.level_name(i), true])
	if play.lesson.is_empty() or play.song["origin"] != "lesson":
		left.add_child(UI.segmented(diffs, play.difficulty, play._set_difficulty))
	if play.song["origin"] == "library" and play.lesson.is_empty():
		left.add_child(UI.button(Words.t("Fix the chart here"), func(): play.main.show_editor(play.song, play.play_as, maxf(0.0, play.main.transport.now()))))

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 10)
	var by_section := UI.label(Words.t("Practice: pick a section to loop it"), 16, D.MUTED, true)
	right.add_child(by_section)
	var cleared := []  # what else to do when looping stops
	var sections := ItemList.new()
	sections.accessibility_name = Words.t("Practice: pick a section to loop it")
	sections.custom_minimum_size = Vector2(0, 120)
	sections.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for sec in play.song["chart"]["sections"]:
		sections.add_item("%s    %s - %s" % [Words.section(sec["name"]), play._mmss(sec["start"]), play._mmss(sec["end"])])
	sections.item_selected.connect(func(i):
		var sec: Dictionary = play.song["chart"]["sections"][i]
		_own_loop(play)
		play.loop = Vector2(sec["start"], sec["end"])
		play.say(Words.t("Looping %s") % Words.section(sec["name"])))
	right.add_child(sections)
	var bars: Array = BarStrip.measure(play.song, play.targets)
	if not bars.is_empty():
		var by_bars := UI.label(Words.t("Practice: click a bar to loop it, another to stretch the loop"), 16, D.MUTED, true, true)
		right.add_child(by_bars)
		by_section.text = Words.t("...or pick a section")
		var strip := BarStrip.new()
		strip.bars = bars
		for i in bars.size():  # the loop that's set, if it's made of whole bars
			if absf(bars[i]["start"] - play.loop.x) < 0.05 and play.loop != Vector2.ZERO:
				strip.from = i
			if absf(bars[i]["end"] - play.loop.y) < 0.05 and strip.from >= 0:
				strip.to = i
		if strip.to < 0:
			strip.from = -1
		strip.picked.connect(func(a, b):
			sections.deselect_all()
			_own_loop(play)
			play.loop = Vector2(bars[a]["start"], bars[b]["end"])
			play.say(Words.t("Looping %s") % BarStrip.name_of(a, b)))
		right.add_child(strip)
		right.move_child(by_bars, 0)
		right.move_child(strip, 1)
		sections.item_selected.connect(func(_i):
			strip.from = -1
			strip.to = -1
			strip.queue_redraw())
		cleared.append(func():
			strip.from = -1
			strip.to = -1
			strip.queue_redraw())
	right.add_child(UI.toggle(Words.t("Speed trainer (+5% per clean pass)"), play.trainer, func(v): play.trainer = v))
	var buttons := HBoxContainer.new()
	var stop := UI.button(Words.t("Stop looping"), func():
		_own_loop(play)
		play.loop = Vector2.ZERO
		sections.deselect_all()
		for also in cleared:
			also.call())
	stop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var play_loop := UI.button(Words.t("Play loop"), play._play_loop, true)
	play_loop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(stop)
	buttons.add_child(play_loop)
	right.add_child(buttons)
	if not play.main.handheld():
		right.add_child(UI.label(Words.t(play.SHORTCUTS).replace("   ", "  ·  "), 13, D.MUTED, false, true))
	row.add_child(left)
	row.add_child(right)
	return row


static func _own_loop(play: Control) -> void:
	## A loop picked by hand takes over from Listen, then play (two bars at a time).
	if play.by_ear.on:
		play.by_ear.stop()
		play.main.settings.data["listen_first"] = false
