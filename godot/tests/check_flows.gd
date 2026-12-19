## Walks through the real game the way a player does, with MIDI notes coming in at the input hub:
## choosing what's next hands-free, today's practice from start to finish, songs from the index.
##   godot --headless --audio-driver Dummy --path godot --script res://tests/check_flows.gd
extends SceneTree

const Songs := preload("res://scripts/songs.gd")
const KIT := "Test kit"
const CRASH := 49
const RIDE := 51
const FLOOR := 43

var main: Node
var passed := 0
var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	passed += int(ok)
	failed += int(not ok)
	if not ok:
		print("FAIL: ", what)


func _run() -> void:
	Songs.library_override = "user://flow-check-%d" % OS.get_process_id()  # nothing of the player's own
	var folder := Songs.library_override.path_join("mine")
	DirAccess.make_dir_recursive_absolute(folder)
	var chart: Dictionary = Songs.load_song("res://songs/demo", "builtin")["chart"].duplicate(true)
	chart["song"]["title"] = "Mine"
	chart["audio"] = {}  # no recording: the game keeps time by itself
	var f := FileAccess.open(folder.path_join("chart.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(chart))
	f.close()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	for kept in [main.settings, main.scores, main.achievements, main.setlists]:
		kept.persist = false
	main.scores.data = load("res://scripts/scores.gd").new().data
	main.achievements.data = {"unlocked": {}, "instruments": {}}
	main.settings.data = load("res://scripts/settings.gd").new().data
	main.settings.data.merge({"onboarded": true, "play_as": "drums", "reduce_motion": true, "previews": false,
		"fail_mode": "off", "seen_hint": {"drums": true, "keys": true}}, true)
	AudioServer.set_bus_mute(0, true)
	await _songs()
	await _taps()
	await _hands_free()
	await _listen_back()
	await _follow()
	await _lesson()
	await _harmony()
	_jobs()
	await _daily()
	main.queue_free()
	await process_frame
	for name in ["mine/chart.json", "mine", "song-index.json", ""]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Songs.library_override.path_join(name)))
	print("flows: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _hit(midi: int, source := KIT) -> void:
	main.input_hub._emit(midi, 0.8, true, source)
	main.input_hub._emit(midi, 0.0, false, source)
	await _wait(0.2)


func _twice(midi: int, source := KIT) -> void:
	await _wait(1.0)
	await _hit(midi, source)
	await _hit(midi, source)
	await _wait(0.5)


func _results() -> Control:
	## The results window of the player's own song, after missing everything.
	main.show_library("mine")
	var play: Control = main.show_play(_mine(), "drums")
	await _wait(0.1)
	play.judge.update(Songs.duration(play.song) + 5.0)
	play.results.show()
	return play


func _mine() -> Dictionary:
	return Songs.list_songs().filter(func(s): return s["id"] == "mine")[0]


func _songs() -> void:
	check(_mine().get("summary", false), "the list has a summary of the player's song")
	main.show_library("mine")
	await _wait(0.1)
	check(main.current.select_id == "mine", "the song list opens on it")
	var play: Control = main.show_play(_mine(), "drums")
	await _wait(0.1)
	check(play.targets.size() > 50, "played from its summary, it has all its notes (%d)" % play.targets.size())
	main.show_editor(_mine(), "drums")
	await _wait(0.1)
	check(main.current.song["chart"]["tracks"]["drums"]["notes"].size() > 50, "and so has the editor")
	main.show_band(_mine())
	await _wait(0.1)
	check(not main.current.song.get("summary", false), "and the band")


func _taps() -> void:
	## Drums and keys on the screen make a sound; a kit or keyboard over MIDI has its own.
	for instrument in ["drums", "keys"]:
		main.show_library("mine")
		var play: Control = main.show_play(_mine(), instrument)
		await _wait(1.5)
		var sounding := func() -> int:
			return play.taps._sampler._players.filter(func(p): return p.playing).size()
		var midi: int = 36 if instrument == "drums" else 60
		main.input_hub._emit(midi, 0.8, true, KIT)
		check(sounding.call() == 0, "%s: a MIDI instrument gets no sound from the game" % instrument)
		main.input_hub._emit(midi, 0.8, true, "Touch")
		check(sounding.call() == 1, "%s: a tap on the screen does" % instrument)
		main.settings.data["tap_sounds"] = false
		main.input_hub._emit(midi, 0.8, true, "Computer keyboard")
		check(sounding.call() == 1, "%s: not when it's switched off" % instrument)
		main.settings.data["tap_sounds"] = true


func _hands_free() -> void:
	var play := await _results()
	await _hit(CRASH)
	await _hit(CRASH)
	await _wait(1.6)
	check(play._overlay != null, "hits as the song ends do nothing")
	for i in 5:
		await _hit(RIDE)
	check(play._overlay != null and main.current == play, "playing on does nothing")
	await _twice(CRASH, "Touch")
	check(play._overlay != null, "nor do taps on the screen's own drums")
	await _twice(CRASH)
	check(main.current == play and play._overlay == null and not play.paused, "two crashes after a pause: play again")
	play = await _results()
	await _wait(0.6)
	await _twice(FLOOR)
	check(main.current != play and main.current.get("select_id") == "mine", "two floor toms: the song list")
	main.settings.data["hands_free"] = false
	play = await _results()
	await _wait(0.6)
	await _twice(CRASH)
	check(play._overlay != null, "switched off, it stays quiet")
	main.settings.data["hands_free"] = true


func _listen_back() -> void:
	## Play the first seconds of the song, then hear them again.
	main.show_library("mine")
	var play: Control = main.show_play(_mine(), "drums")
	main.transport.seek(-0.1)
	main.transport.play()
	var times := []
	for t in play.targets.slice(0, 6):
		while main.transport.now() < float(t["t"]) and main.transport.playing:
			await process_frame
		times.append(main.transport.now())
		main.input_hub._emit(int(main.settings.data["drum_map"][t["parts"][0]["lane"]][0]), 0.9, true, KIT)
	await _wait(0.3)
	check(play.listening.take.notes.size() == 6 and play.listening.take.judged.size() >= 6, "the run is kept as it's played (%d notes, %d judged)" %
		[play.listening.take.notes.size(), play.listening.take.judged.size()])
	play.judge.update(Songs.duration(play.song) + 5.0)
	main.transport.pause()
	play.results.show()
	var stats: Dictionary = play.judge.stats.duplicate()
	var part: float = main.transport.part_volume
	play.listening.ask()
	var since := Time.get_ticks_msec()
	while not play.listening.on and Time.get_ticks_msec() - since < 5000:
		await process_frame
	check(play.listening.on and not play._overlay.visible and main.transport.playing, "listening back starts, with the results put aside")
	var tracks: Array = main.transport.players.keys().filter(func(k): return str(k).begins_with("take:"))
	check(not tracks.is_empty(), "what was played has tracks of its own: %s" % [tracks])
	_hit(CRASH)
	_hit(CRASH)
	while main.transport.now() < times[-1] + 0.4 and Time.get_ticks_msec() - since < 12000:
		await process_frame
	var hits: int = play.judge.stats["perfect"] + play.judge.stats["great"] + play.judge.stats["good"]
	check(hits == stats["perfect"] + stats["great"] + stats["good"] and hits == 6, "every hit shows again (%d of 6), and nothing played meanwhile counts" % hits)
	play.toggle_pause()
	check(not play.listening.on and play._overlay.visible and play.judge.stats == stats and main.transport.part_volume == part
		and main.transport.players.keys().all(func(k): return not str(k).begins_with("take:")), "stopping brings the results back as they were")
	await _wait(1.2)
	check(main.current == play and play._overlay != null, "the hits meanwhile chose nothing")
	play.listening.ask()
	play.quick_restart()
	play.toggle_pause()
	await _wait(1.0)
	check(not play.listening.on and play.paused, "asked for, then on to something else: it doesn't start")
	check(play.listening.take.notes.is_empty(), "a new run forgets the last one")


func _follow() -> void:
	## Difficulty that follows you, on the first ten seconds played clean.
	main.settings.data["follow_me"] = true
	main.settings.data["difficulty"] = 1
	main.show_library("mine")
	var play: Control = main.show_play(_mine(), "drums")
	await _wait(0.1)
	var before: int = play.targets.size()
	main.transport.silent = true  # (quicker than real time)
	main.transport.pause()
	var t := 0.0
	while t < 14.0:
		main.transport.seek(t)
		main.transport.playing = true
		play.judge.autoplay(t)
		play._follow_along(t)
		t += 0.05
	main.transport.playing = false
	main.transport.silent = false
	check(play.difficulty >= 2 and play.targets.size() > before and play.judge.targets == play.targets, "clean bars step it up (to %d, %d notes from %d)" %
		[play.difficulty, play.targets.size(), before])
	play.judge.update(Songs.duration(play.song) + 5.0)
	play.results.show()
	check(main.scores.best("mine", "drums", 1).is_empty(), "it isn't a best on any one level")
	play.quick_restart()
	check(play.difficulty == 1 and play.targets.size() == before, "again from the start: back to the first level")
	main.settings.data["follow_me"] = false
	main.settings.data["difficulty"] = 2


func _lesson() -> void:
	## The capo lesson from its first card to the end, on somebody's seven-string.
	var own: Dictionary = load("res://scripts/instruments.gd").own_kind
	own["guitar"] = "7"
	var lesson: Dictionary = load("res://scripts/lessons.gd").find("guitar-capo")
	var play: Control = main.show_play(lesson["song"], "guitar", lesson)
	await _wait(0.1)
	check(play.tuning.get("capo", 0) == 2 and play.targets.size() == 32, "a lesson brings its own tuning (%s)" % play.tuning.get("name", ""))
	check(play._overlay != null and play.guide.panel == null and not main.transport.playing, "it opens on a card to read")
	play.guide.next_step()
	await _wait(0.1)
	var tuners: Array = play._overlay.find_children("Tuner", "", true, false)
	check(tuners.size() == 1 and tuners[0].tuning["strings"][0] == 42, "then the tuner, with the capo on")
	play.guide.next_step()
	await _wait(0.1)
	check(play._overlay == null and play.guide.panel != null and play.judge.wait_mode and main.transport.speed < 1.0, "then playing, slowly, waiting for each chord")
	play.judge.autoplay(100.0)
	play.guide.finish_pass(0.0, 100.0)
	check(play.guide.passed, "played through: passed")
	play.guide.next_step()
	check(play.guide.index == 3 and play.trainer and not play.guide.passed, "on to the last step, up to speed")
	play.guide.next_step()
	check(main.settings.data["lessons_done"].get("guitar-capo", false), "and the lesson is done")
	own["guitar"] = "6"


func _harmony() -> void:
	## Singing a third above a song, with the guide tone; the harmony lesson; two singers in a band.
	main.settings.data["seen_hint"]["vocals"] = true
	main.settings.data["guide_tone"] = true
	main.settings.data["tuning_choice"]["mine:vocals"] = "voice:above"
	main.show_library("mine")
	var play: Control = main.show_play(_mine(), "vocals")
	await _wait(1.0)
	var tune: Array = play.song["chart"]["tracks"]["vocals"]["notes"]
	check(play.voice == "above" and int(play.targets[0]["parts"][0]["midi"]) > int(tune[0]["midi"]) and play.other_voice.size() == tune.size(),
		"a third above the tune, with the tune beside it")
	check(main.transport.has_guides() and play.playfield.layout["low"] < int(tune[0]["midi"]), "the guide tone is on, and there's room for both")
	play._restart()
	play.judge.wait_mode = true
	main.transport.seek(float(play.targets[0]["t"]) - 0.05)
	await _wait(0.4)
	check(play.waiting and play.tone._holding == int(play.targets[0]["parts"][0]["midi"]) and play.tone._held.playing, "while the song waits, the tone holds your note")
	play.judge.update(Songs.duration(play.song) + 5.0)
	play.results.show()
	check(main.scores.best("mine", "vocals", 2).is_empty(), "harmony isn't counted as a best on the tune")
	main.settings.data["tuning_choice"].erase("mine:vocals")
	main.settings.data["guide_tone"] = false
	var lesson: Dictionary = load("res://scripts/lessons.gd").find("vocals-harmony")
	play = main.show_play(lesson["song"], "vocals", lesson)
	for want in [1, 2, 1]:
		await _wait(0.5)
		var guides: int = main.transport.players.keys().filter(func(k): return str(k).begins_with("guide:")).size()
		check(guides == want, "harmony lesson, step %d: %d voice%s in the tone (%d)" % [play.guide.index + 1, want, "" if want == 1 else "s", guides])
		if play.guide.index < 2:
			play.guide.next_step()
	main.show_band(_mine())
	main.current.players = [{"play_as": "vocals", "difficulty": 2, "input": "any-midi"}, {"play_as": "vocals", "difficulty": 2, "input": "keyboard"}]
	main.current._show_setup()
	check(main.current.players.map(func(p): return p["sings"]) == ["tune", "above"], "two singers get a voice each")
	main.current._start()
	await _wait(0.3)
	var low: Array = main.current.players[0]["targets"]
	var high: Array = main.current.players[1]["targets"]
	check(low.size() == high.size() and int(high[0]["parts"][0]["midi"]) > int(low[0]["parts"][0]["midi"]), "and sing different notes")
	main.current._start()
	await _wait(0.3)
	check(main.current.players[1]["targets"].size() == high.size() and int(main.current.players[1]["targets"][0]["parts"][0]["midi"]) == int(high[0]["parts"][0]["midi"]), "a second time through too")


func _jobs() -> void:
	## A slow job that finishes while you're playing doesn't pull you out of the song.
	var worker := Thread.new()
	worker.start(func(): pass)
	var play: Control = main.show_play(_mine(), "drums")
	main.job_done(worker, "Done.", "mine")
	check(main.current == play, "a job done while playing only says so")
	worker = Thread.new()
	worker.start(func(): pass)
	main.show_library()
	var list: Control = main.current
	main.job_done(worker, "Done.", "mine")
	check(main.current != list and main.current.select_id == "mine", "in the song list it shows the song again")


func _daily() -> void:
	var hard: Dictionary = main.scores.data["trouble"].get("mine|drums", {})
	check(not hard.is_empty() and hard["end"] > hard["start"], "a run leaves its hardest bars behind")
	main.show_daily()
	var steps: Array = main.settings.data["daily"]["steps"]
	check(steps.map(func(s): return s["kind"]) == ["lesson", "bars", "song"], "today: a lesson, those bars, a song")
	main.start_daily_step(0)
	await _wait(0.1)
	check(main.current.lesson.get("id", "") == steps[0]["lesson"], "the first step is the lesson")
	main.current._quit()
	await _wait(0.1)
	check(main.settings.data["daily"]["done"] == [false, false, false] and main.daily_step == -1, "leaving it early: not done")
	main.start_daily_step(0)
	await _wait(0.1)
	main.current.guide.finish()
	check(main.settings.data["daily"]["done"] == [true, false, false], "finishing it: done")
	main.current._quit()
	await _wait(0.1)
	main.start_daily_step(1)
	await _wait(0.1)
	var play: Control = main.current
	check(play.loop.is_equal_approx(Vector2(hard["start"], hard["end"])) and main.transport.speed < 1.0, "the second loops the hard bars, slower")
	for i in 4:
		check(not main.settings.data["daily"]["done"][1], "...not done after %d times" % i)
		play._finish_loop()
	check(main.settings.data["daily"]["done"][1], "...done after four")
	play._quit()
	check(main.todays_plan()["done"] == [true, true, false], "back on the day's list")
	main.start_daily_step(2)
	await _wait(0.1)
	main.current.results.show()
	await _wait(0.6)
	await _twice(CRASH)
	check(main.settings.data["daily"]["done"] == [true, true, true] and main.daily_step == -1, "the song finished, and two crashes lead back")
	main.settings.data["daily"] = {"day": Time.get_date_string_from_system(), "play_as": "drums", "done": [false],
		"steps": [{"kind": "song", "song": "deleted", "title": "Gone", "difficulty": 2, "why": ""}]}
	main.start_daily_step(0)
	check(main.settings.data["daily"]["done"] == [true] and main.daily_step == -1, "a song that's gone is skipped")
