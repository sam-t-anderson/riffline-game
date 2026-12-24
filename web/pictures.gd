extends SceneTree
## Takes the seven pictures in docs/screenshots (the README's and the web page's), with made-up scores: nothing
## of the player's own is shown or changed. OUT says where to:
##
##     OUT=/tmp/pictures godot --path godot --audio-driver Dummy --resolution 1280x760 --script "$PWD/web/pictures.gd"

const Songs := preload("res://scripts/songs.gd")
var main: Control


func _initialize() -> void:
	_go.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _snap(name: String) -> void:
	await _frames(6)
	main._toast.visible = false
	await _frames(2)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	print(name, " ", image.get_size(), " ", image.save_png(OS.get_environment("OUT").path_join(name + ".png")))


func _go() -> void:
	seed(4)
	Songs.library_override = OS.get_environment("OUT").path_join("no-songs")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.screenshot_dir = OS.get_environment("OUT")  # (after it's ready: before, it takes its own pictures)
	main.backdrop.still = true
	for kept in [main.settings, main.scores, main.achievements, main.setlists]: kept.persist = false
	main.engine_download.source = ""
	main.settings.data = load("res://scripts/settings.gd").new().data
	var s: Dictionary = main.settings.data
	s["onboarded"] = true
	s["reduce_motion"] = false
	main.scores.data = load("res://scripts/scores.gd").new().data
	var data: Dictionary = main.scores.data
	var now := int(Time.get_unix_time_from_system())
	var demo := Songs.load_song("res://songs/demo", "builtin")
	main.show_menu()
	await _snap("menu")
	for cfg in [["drums", "diagram", "fan", "play-drums"], ["guitar", "names", "fan", "play-guitar"], ["keys", "diagram", "fan", "play-keys"]]:
		main.show_menu()
		await _frames(1)
		s["mode"] = cfg[1]
		s["drum_style"] = cfg[2]
		s["key_labels"] = cfg[0] == "keys"
		s["difficulty"] = 3
		var play: Control = main.show_play(demo, cfg[0])
		await _frames(2)
		play.call("freeze_at", 12.3)
		await _snap(cfg[3])
	main.show_menu()
	var accs := [0.57, 0.58, 0.61, 0.64, 0.66, 0.69, 0.70, 0.73, 0.75, 0.78, 0.80, 0.83, 0.86, 0.87]
	data["history"]["demo|drums"] = range(accs.size()).map(func(i): return {"when": now - (accs.size() - i) * 90000, "acc": accs[i], "score": int(37000 * accs[i]), "speed": 1.0, "diff": 3, "done": true})
	data["bests"]["demo|drums|3"] = {"score": 31870, "accuracy": 0.86, "best_streak": 48, "full_combo": false, "plays": 14, "when": now - 90000}
	data["trouble"]["demo|drums"] = {"name": "bars 11–13", "start": 24.6, "end": 31.9, "diff": 3, "when": now - 90000}
	data["played"]["demo"] = now - 90000
	for i in 30:
		if i % 7 != 3: data["days"][Time.get_date_string_from_unix_time(now - i * 86400)] = 300.0 + (i * 613) % 1700
	s["play_as"] = "drums"
	s["difficulty"] = 3
	s["mode"] = "diagram"
	main.importer.engine = ["an analyser"]
	main.importer.engine_info = {"version": ProjectSettings.get_setting("application/config/version"), "demucs": true, "basicPitch": true}
	main.importer.engine_checked.emit(main.importer.engine_info)
	main.show_library("demo")
	await _snap("songs")
	s["daily"] = {}
	main.show_daily()
	await process_frame
	s["daily"]["done"][0] = true
	main.show_daily()
	await _snap("practice")
	# A run as a person plays it: mostly in time, a few notes missed in bars 11 to 13.
	main.show_menu()
	await _frames(1)
	var run: Control = main.show_play(demo, "drums")
	await _frames(2)
	main.transport.pause()
	for t in run.judge.targets:
		var hard: bool = t["t"] > 24.6 and t["t"] < 31.9
		if randf() < (0.2 if hard else 0.015): continue
		var off := randfn(0.004, 0.034 if hard else 0.024)
		run.judge.update(t["t"] + off - 0.001)
		run.judge.drum(t["parts"][0]["lane"], t["t"] + off)
	run.judge.update(80.0)
	run.results.show()
	await _snap("results")
	quit()
