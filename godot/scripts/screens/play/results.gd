## The windows at the end of a song: how it went, what next, and "Song failed". In a setlist the next
## song starts by itself.
extends RefCounted

const BarStrip := preload("res://scripts/bar_strip.gd")
const D := preload("res://scripts/draw.gd")
const FailMeter := preload("res://scripts/fail_meter.gd")
const GradeBadge := preload("res://scripts/grade_badge.gd")
const HandsFree := preload("res://scripts/hands_free.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Playfield := preload("res://scripts/playfield.gd")
const Songs := preload("res://scripts/songs.gd")
const TimingChart := preload("res://scripts/timing_chart.gd")
const UI := preload("res://scripts/ui.gd")
const Words := preload("res://scripts/words.gd")

const SETLIST_BREAK := 12  ## seconds between the songs of a setlist

var play: Control  ## screens/play.gd


func _init(screen: Control) -> void:
	play = screen


func show() -> void:
	play.song_stopped()
	play.paused = true
	play._log_run(true)
	var stats: Dictionary = play.judge.stats
	var acc: float = play.judge.accuracy()
	var counted: bool = play.lesson.is_empty() and play.loop == Vector2.ZERO and not play.assisted and not play.autoplay \
		and not play.judge.wait_mode and play.main.transport.speed >= 0.999
	var record: Dictionary = play.main.scores.record(play.song["id"], play.scored_as(), play.difficulty, stats, acc, play.race.curve) if counted else {}
	if not counted:
		play.main.scores.played(play.song["id"])
	play.main.daily_step_done()
	play.main.play_sound("grade_" + GradeBadge.of(acc))
	play.speak(tr("The song is over: %d%%, grade %s.") % [roundi(acc * 100.0), GradeBadge.of(acc)])
	if play.lesson.is_empty() and play.loop == Vector2.ZERO and not play.autoplay:  # what to work on next time
		var hard_bars := BarStrip.measure(play.song, play.targets)
		var hard := BarStrip.hardest(hard_bars)
		play.main.scores.set_trouble(play.song["id"], play.scored_as(), play._bars_as_section(hard_bars, hard.x, hard.y).merged({"diff": play._level()}) if hard.x >= 0 else {})
	if play.lesson.is_empty():
		play.main.award(play.main.achievements.on_run({"finished": true, "counted": counted, "autoplay": play.autoplay,
			"accuracy": acc, "perfect": stats["perfect"], "miss": stats["miss"],
			"total": stats["perfect"] + stats["great"] + stats["good"] + stats["miss"], "best_streak": stats["best_streak"],
			"difficulty": play._level(), "play_as": play.play_as, "melodic": play.melodic,
			"own_instrument": play.tuning.get("id", "") == "own" and not play.on_buttons, "meter_lowest": play.meter.lowest if play.meter else 1.0,
			"failed": play.meter != null and play.meter.failed}))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	var title := UI.heading(Songs.title(play.song), 34)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 28)
	box.add_child(row)

	# Left: the score, and how it compares with your best.
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(300, 0)
	left.add_theme_constant_override("separation", 6)
	var grade_row := HBoxContainer.new()
	grade_row.add_theme_constant_override("separation", 18)
	var grade := GradeBadge.new()
	grade.grade = GradeBadge.of(acc)
	grade.full_combo = int(stats["miss"]) == 0 and play.lesson.is_empty()
	grade.custom_minimum_size = Vector2(96, 96)
	grade_row.add_child(grade)
	var big := UI.heading("%d%%" % roundi(acc * 100), 72, D.GOOD)
	grade_row.add_child(big)
	left.add_child(grade_row)
	if grade.full_combo:  # its words go under the badge
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(0, 14)
		left.add_child(gap)
	for item in [[tr("Score %s") % Playfield._thousands(stats["score"]), 22, D.TEXT],
			[tr("Best streak %d") % stats["best_streak"], 17, D.TEXT],
			[tr("Perfect %d   Great %d   Good %d   Missed %d") % [stats["perfect"], stats["great"], stats["good"], stats["miss"]], 15, D.MUTED]]:
		left.add_child(UI.label(item[0], item[1], item[2], item[1] > 18))
	var best_text := ""
	var best_color := D.MUTED
	if counted and record.get("new_best", false):
		var was: Dictionary = record["previous"]
		best_text = tr("New personal best! (was %d%%, %s)") % [roundi(float(was["accuracy"]) * 100.0), Playfield._thousands(int(was["score"]))]
		best_color = D.GOOD
	elif counted and record.get("first", false):
		best_text = tr("Your first score on %s: the one to beat") % Instruments.level_name(play.difficulty - 1)
	elif counted:
		var b: Dictionary = record["previous"]
		best_text = tr("Your best: %d%%, %s") % [roundi(float(b["accuracy"]) * 100.0), Playfield._thousands(int(b["score"]))]
	elif play.voice != "tune":
		best_text = tr("Sung in harmony, so it isn't counted for your best on the tune.")
	elif play.follow:
		best_text = tr("Mostly on %s. It followed how you played, so it isn't counted for your best.") % Instruments.level_name(play._level() - 1)
	else:
		best_text = tr("Practice run: not counted for your best (slower, looped, wait mode or autoplay)")
	if stats["miss"] == 0 and stats["perfect"] + stats["great"] + stats["good"] > 0:
		best_text += tr("\nFull combo: nothing missed!")
	left.add_child(UI.label(best_text, 15, best_color, true, true))
	if play.listening.take.heard() and play.lesson.is_empty():
		var listen := UI.button(tr("Listen back"), play.listening.ask, false, Vector2(0, 44))
		listen.tooltip_text = tr("Hear and watch what you played, with your part in the song turned down")
		var again := HBoxContainer.new()
		again.add_theme_constant_override("separation", 12)
		var keep := UI.button(tr("Save it…"), play.saving.open, false, Vector2(0, 44))
		keep.tooltip_text = tr("Keep what you played as a sound file or as MIDI")
		for b in [listen, keep]:
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			again.add_child(b)
		left.add_child(again)
	if play.follow and play.follow.steps.size() > 1 and play._level() != play.follow.steps[0][1]:
		var level: int = play._level()
		left.add_child(UI.button(tr("Play it on %s") % Instruments.level_name(level - 1), func():
			play.main.settings.data["difficulty"] = level
			play.main.settings.data["follow_me"] = false
			play.main.show_play(play.song, play.play_as), false, Vector2(0, 44)))
	if play.meter and not play.meter.failed:
		left.add_child(UI.label(tr("Made it through on %s") % tr(FailMeter.LEVELS[play.meter.level]["label"]), 15, D.GOOD))
	row.add_child(left)

	# Right: when you played (early or late), and how each section went.
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	var timing: Dictionary = TimingChart.summary(play.offsets)
	if not play.offsets.is_empty():  # (vocals are judged on pitch: no timing chart)
		right.add_child(UI.label(tr("Timing"), 15, D.MUTED, true))
		var chart := TimingChart.new()
		chart.offsets = play.offsets
		right.add_child(chart)
		var feel := tr("Right on time on average") if timing["tendency"] == "on time" else \
			(tr("On average %d ms early") if timing["tendency"] == "early" else tr("On average %d ms late")) % roundi(absf(timing["mean_ms"]))
		right.add_child(UI.label(tr("%s, give or take %d ms.") % [feel, roundi(timing["spread_ms"])], 14, D.MUTED, false, true))
	if timing["tendency"] != "on time" and play.offsets.size() >= 20 and absf(timing["mean_ms"]) >= 20.0:
		right.add_child(UI.button(tr("Always early? Tune your input delay") if timing["tendency"] == "early" else tr("Always late? Tune your input delay"),
			play.main.show_calibration.bind("buttons" if play.on_buttons else play.play_as), false, Vector2(0, 40)))
	var weakest := {}
	var weakest_acc := 2.0
	var sections := VBoxContainer.new()
	for sec in play.song["chart"]["sections"]:
		var n: int = play.targets.filter(func(t): return t["t"] >= sec["start"] and t["t"] < sec["end"]).size()
		if n == 0:
			continue
		var a: float = play.judge.accuracy_in(sec["start"], sec["end"])
		if n >= 4 and a < weakest_acc:
			weakest_acc = a
			weakest = sec
		var line := HBoxContainer.new()
		var name := UI.label(Words.section(sec["name"]), 15, D.TEXT)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name)
		var bar := ProgressBar.new()
		bar.accessibility_name = "%s: %d%%" % [Words.section(sec["name"]), roundi(a * 100.0)]
		bar.show_percentage = false
		bar.max_value = 1.0
		bar.value = a
		bar.custom_minimum_size = Vector2(160, 10)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(bar)
		var share := UI.label("%d%%" % roundi(a * 100.0), 15, D.TEXT, true)
		share.custom_minimum_size = Vector2(48, 0)  # the bars line up whatever it says
		share.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		line.add_child(share)
		sections.add_child(line)
	var bars: Array = BarStrip.measure(play.song, play.targets)
	var spot := BarStrip.hardest(bars)
	if spot.x >= 0:  # the few bars that went worst, rather than the whole section
		weakest = play._bars_as_section(bars, spot.x, spot.y)
		weakest_acc = 0.0
	if not bars.is_empty():
		right.add_child(UI.label(tr("Bar by bar: click one to practise it") if play.lesson.is_empty() else tr("Bar by bar"), 15, D.MUTED, true))
		var strip := BarStrip.new()
		strip.bars = bars
		if spot.x >= 0:
			strip.from = spot.x
			strip.to = spot.y
		strip.picked.connect(func(a, b): play._practise(play._bars_as_section(bars, a, b)))
		right.add_child(strip)
	if sections.get_child_count() > 0:
		right.add_child(UI.label(tr("Sections (notes hit)"), 15, D.MUTED, true))
		right.add_child(sections)
	row.add_child(right)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	var run = play.main.setlist_run if play.lesson.is_empty() else null
	if run != null:
		_record_in_set(false)
		play._open_overlay(box, true, _setlist_buttons(run))
		play._overlay.set_meta("results", true)
		return
	var choices := [[tr("Play again"), play.quick_restart]]
	if play.main.daily_step >= 0:
		choices.push_front([tr("Back to today's practice"), play.main.show_daily])
	if not weakest.is_empty() and weakest_acc < 0.9:
		choices.append([tr("Practise %s") % Words.section(weakest["name"]), play._practise.bind(weakest)])
	if play.main.daily_step < 0:
		choices.append([tr("Songs"), func(): play.main.show_library(play.song["id"])])
	for c in choices:
		var b := UI.button(c[0] + (tr("  (Backspace)") if c[1] == play.quick_restart else ""), c[1], c == choices[0], Vector2(0, 52))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buttons.add_child(b)
	play._open_overlay(box, true, with_hands_free(buttons, choices))
	play._overlay.set_meta("results", true)


func with_hands_free(buttons: Control, choices: Array) -> Control:
	## The buttons, and under them how to press them from the instrument.
	if not play.main.settings.data["hands_free"] or play.on_buttons:  # (a controller chooses among them itself: main.gd)
		return buttons
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	column.add_child(buttons)
	column.add_child(HandsFree.create(play.main, play.play_as, play.tuning, choices))
	return column


func _record_in_set(failed: bool) -> void:
	var stats: Dictionary = play.judge.stats
	play.main.setlist_run.record({"title": Songs.title(play.song), "accuracy": play.judge.accuracy(), "score": stats["score"], "miss": stats["miss"],
		"notes": stats["perfect"] + stats["great"] + stats["good"] + stats["miss"], "failed": failed})


func _setlist_buttons(run) -> VBoxContainer:
	## After a song in a setlist: the next one starts by itself, so you can stay at your instrument.
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	var upcoming: Dictionary = run.upcoming()
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	var next := UI.button("", play.main.next_in_setlist, true, Vector2(0, 56))
	next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	next.size_flags_stretch_ratio = 2.0
	next.clip_text = true
	next.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	next.text = tr("Setlist results") if upcoming.is_empty() else tr("Next: %s") % Songs.title(upcoming)
	buttons.add_child(next)
	var where := tr("%s  ·  song %d of %d") % [run.name, run.index + 1, run.songs.size()]
	var status := UI.label(where, 16, D.MUTED)
	if not upcoming.is_empty():
		var countdown := Timer.new()
		var left := [SETLIST_BREAK]
		status.text = tr("%s  ·  the next one starts in %d") % [where, left[0]]
		countdown.wait_time = 1.0
		countdown.autostart = true
		countdown.timeout.connect(func():
			left[0] -= 1
			status.text = tr("%s  ·  the next one starts in %d") % [where, left[0]]
			if left[0] <= 0:
				countdown.stop()
				play.main.next_in_setlist.call_deferred())
		column.add_child(countdown)
		var stay := UI.button(tr("Take a break"), func():
			countdown.stop()
			status.text = where, false, Vector2(0, 56))
		stay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buttons.add_child(stay)
	for spec in [[tr("Play it again"), play.quick_restart], [tr("End the set"), play.main.end_setlist]]:
		var b := UI.button(spec[0], spec[1], false, Vector2(0, 56))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buttons.add_child(b)
	column.add_child(status)
	column.add_child(with_hands_free(buttons, [[next.text, play.main.next_in_setlist], [tr("Play it again"), play.quick_restart], [tr("End the set"), play.main.end_setlist]]))
	return column


func failed() -> void:
	play.song_stopped()
	play.paused = true
	play.main.transport.pause()
	play._log_run(false)
	var at: float = play.meter.failed_at
	var duration: float = Songs.duration(play.song)
	var stats: Dictionary = play.judge.stats
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 12)
	for item in [[Songs.title(play.song), 24, D.TEXT], [tr("Song failed"), 60, D.JUDGEMENT["miss"][1]],
			[tr("You made it %s into %s (%d%%)") % [play._mmss(at), play._mmss(duration), roundi(100.0 * at / maxf(duration, 0.01))], 20, D.TEXT],
			[tr("Perfect %d   Great %d   Good %d   Missed %d") % [stats["perfect"], stats["great"], stats["good"], stats["miss"]], 18, D.MUTED]]:
		var l := UI.label(item[0], item[1], item[2], item[1] > 20)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(l)
	var section := {}
	for sec in play.song["chart"]["sections"]:
		if sec["start"] <= at and at < sec["end"]:
			section = sec
	var try_again := func():
		play.paused = false
		play._close_overlay()
		play.restart_from(0.0)
	box.add_child(UI.button(tr("Try again"), try_again, true, Vector2(0, 56)))
	if not section.is_empty():
		box.add_child(UI.button(tr("Practise %s slower") % Words.section(section["name"]), play._practise.bind(section), false, Vector2(0, 50)))
	box.add_child(UI.button(tr("Keep going without failing"), func():
		play.meter = null
		play.paused = false
		play._close_overlay()
		play.restart_from(at), false, Vector2(0, 50)))
	if play.main.setlist_run != null and play.lesson.is_empty():
		_record_in_set(true)
		var upcoming: Dictionary = play.main.setlist_run.upcoming()
		box.add_child(UI.button(tr("Setlist results") if upcoming.is_empty() else tr("Next: %s") % Songs.title(upcoming), play.main.next_in_setlist,
			false, Vector2(0, 50)))
	box.add_child(with_hands_free(UI.button(tr("Back to songs") if play.main.daily_step < 0 else tr("Back to today's practice"), play._quit, false, Vector2(0, 50)),
		[[tr("Try again"), try_again]] + ([[tr("Practise %s slower") % Words.section(section["name"]), play._practise.bind(section)]] if not section.is_empty() else [])))
	play._open_overlay(box)
