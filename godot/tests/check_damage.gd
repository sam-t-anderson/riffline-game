extends SceneTree
## Damaged files, on purpose: one thing in a chart, the settings, the scores... is gone, of another kind or cut off. The
## game has to go on with the rest. Fails if a script error comes up, which it can't see itself: check_all.py and CI look
## for "SCRIPT ERROR" in what's printed after each CASE.
##   godot --headless --audio-driver Dummy --path godot --script res://tests/check_damage.gd -- --charts=60 --starts=12 [--seed=1]
## Run it with APPDATA (or HOME) pointing somewhere else: it damages its own files.

const Songs := preload("res://scripts/songs.gd")
const Targets := preload("res://scripts/targets.gd")
const FILES := ["settings", "scores", "achievements", "setlists"]

var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var opt := {"charts": "60", "starts": "12", "seed": "1"}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		opt[kv[0]] = kv[1]
	if FileAccess.file_exists("user://scores.json") and not FileAccess.file_exists("user://damage-test"):
		print("There's a player's data here. Point APPDATA (or HOME) somewhere else first.")
		quit(1)
		return
	_put("user://damage-test", "")
	rng.seed = int(opt["seed"])
	_charts(int(opt["charts"]))
	await _starts(int(opt["starts"]))
	print("damage: %s charts and %s starts survived" % [opt["charts"], opt["starts"]])
	quit()


func _charts(count: int) -> void:
	var text := FileAccess.get_file_as_string("res://songs/demo/chart.json")
	var folder := "user://damaged-song"
	DirAccess.make_dir_recursive_absolute(folder)
	for i in count:
		for left in DirAccess.get_files_at(folder):
			DirAccess.remove_absolute(folder.path_join(left))
		var chart: Dictionary = JSON.parse_string(text)
		var what := _damage(chart, 0.75)
		for more in i % 3:
			what += " and " + _damage(chart, 0.75)
		print("CASE chart ", what)
		_put(folder.path_join("chart.json"), JSON.stringify(chart))
		var song := Songs.load_song(folder, "library")
		if song.is_empty():
			print("  can't be used")
			continue
		for part in Songs.playable(song):
			for level in [1, 4]:
				Targets.build(song, part, level)


func _starts(count: int) -> void:
	## The whole game, started with them, and the screens that use them.
	var main := await _start()
	main.settings.data["onboarded"] = true
	for part in ["drums", "keys"]:
		main.scores.record("demo", part, 1, {"score": 900, "best_streak": 20, "miss": 2}, 0.9, [1, 2, 3])
		main.scores.log_run("demo", part, 1, 0.9, 900, 1.0, true)
		main.scores.set_trouble("demo", part, {"name": "Verse", "start": 3.0, "end": 8.0, "diff": 1})
	main.scores.add_practice(100.0)
	main.scores.set_favourite("demo", true)
	main.achievements.unlock("FIRST_SONG")
	main.achievements.save()
	main.todays_plan()
	main.setlists.create("Mine")
	main.setlists.lists[0]["songs"] = ["demo", "demo"]
	main.setlists.save()
	main.settings.save()
	main.scores.write_now()
	var whole := {}
	for f in FILES:
		whole[f] = FileAccess.get_file_as_string("user://%s.json" % f)
	await _stop(main)
	for i in count:
		for f in FILES:
			_put("user://%s.json" % f, whole[f])
		var which: String = FILES[rng.randi() % 4]
		var what := "cut off"
		if rng.randf() < 0.15:
			_put("user://%s.json" % which, whole[which].left(rng.randi() % whole[which].length()))
		else:
			var data: Variant = JSON.parse_string(whole[which])
			what = _damage(data, 0.6)
			_put("user://%s.json" % which, JSON.stringify(data))
		print("CASE ", which, " ", what)
		main = await _start()
		for screen in [main.show_menu, main.show_settings, main.show_progress, main.show_daily, main.show_library, main.show_setlists, main.show_achievements]:
			screen.call()
			await process_frame
		for part in ["drums", "guitar"]:
			main.show_play(Songs.load_song("res://songs/demo", "builtin"), part)
			for k in 3:
				await process_frame
		await _stop(main)


func _start() -> Control:
	var main: Control = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for k in 2:
		await process_frame
	return main


func _stop(main: Control) -> void:
	main.queue_free()
	for k in 2:
		await process_frame


func _put(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _damage(node: Variant, deeper: float) -> String:
	## One thing somewhere in there. Returns where, and what was done to it.
	var path := ""
	while true:
		if node.is_empty():
			return path + " (empty already)"
		var key: Variant = node.keys()[rng.randi() % node.size()] if node is Dictionary else rng.randi() % node.size()
		var inner: Variant = node[key]
		path += "/%s" % (key if node is Dictionary else "#")
		if (inner is Dictionary or inner is Array) and not inner.is_empty() and rng.randf() < deeper:
			node = inner
			continue
		match rng.randi() % 5:
			0:
				if node is Dictionary:
					node.erase(key)
				else:
					node.remove_at(key)
				return path + " gone"
			1:
				node[key] = null
			2:
				node[key] = "nonsense"
			3:
				node[key] = {} if rng.randi() % 2 else []
			4:
				node[key] = [-5, 1e9, 0][rng.randi() % 3]
		return path + " = " + JSON.stringify(node[key])
	return ""
