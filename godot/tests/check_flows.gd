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
		"fail_mode": "off", "seen_hint": {"drums": true}}, true)
	AudioServer.set_bus_mute(0, true)
	await _songs()
	await _hands_free()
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
	play._show_results()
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
	main.current._finish_lesson()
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
	main.current._show_results()
	await _wait(0.6)
	await _twice(CRASH)
	check(main.settings.data["daily"]["done"] == [true, true, true] and main.daily_step == -1, "the song finished, and two crashes lead back")
	main.settings.data["daily"] = {"day": Time.get_date_string_from_system(), "play_as": "drums", "done": [false],
		"steps": [{"kind": "song", "song": "deleted", "title": "Gone", "difficulty": 2, "why": ""}]}
	main.start_daily_step(0)
	check(main.settings.data["daily"]["done"] == [true] and main.daily_step == -1, "a song that's gone is skipped")
