## The player's progress as one file: scores, history, practice days, achievements, setlists and
## settings (not the songs). Bringing a backup in merges it, so nothing here is ever lost: the
## better score, the longer day and the earlier achievement win. Also the way to move to a new computer
## or phone.
extends RefCounted

const Scores := preload("res://scripts/scores.gd")
const Achievements := preload("res://scripts/achievements.gd")
const Words := preload("res://scripts/words.gd")

const FORMAT := "riffline-backup"
## Settings that belong to this device rather than to the player.
const STAYS := ["audio_input", "audio_input_device", "audio_channel", "input_gate", "input_delay", "input_delay_detail", "input_delay_found",
	"engine_command", "ui_scale", "fullscreen", "vsync", "computer_keyboard", "onboarded", "pad_lights", "daily"]


static func make(main: Node, day := "") -> Dictionary:
	var settings: Dictionary = main.settings.data.duplicate(true)
	for key in STAYS:
		settings.erase(key)
	return {"format": FORMAT, "version": 1, "made": day if day != "" else Time.get_date_string_from_system(),
		"scores": main.scores.data.duplicate(true), "achievements": main.achievements.data.duplicate(true),
		"setlists": main.setlists.lists.duplicate(true), "settings": settings}


static func save(main: Node, path: String) -> String:
	## "" on success, else why not.
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return Words.t("Couldn't write %s.") % path.get_file()
	f.store_string(JSON.stringify(make(main), " "))
	f.close()
	return ""


static func read(text: String) -> Dictionary:
	## The backup in a file's text, or {} if it isn't one.
	var saved = JSON.parse_string(text)
	if typeof(saved) != TYPE_DICTIONARY or saved.get("format") != FORMAT or int(saved.get("version", 0)) != 1:
		return {}
	for key in ["scores", "achievements", "settings"]:
		if typeof(saved.get(key)) != TYPE_DICTIONARY:
			saved[key] = {}
	if typeof(saved.get("setlists")) != TYPE_ARRAY:
		saved["setlists"] = []
	return saved


static func bring_in(main: Node, backup: Dictionary, with_settings: bool) -> void:
	main.scores.data = merged_scores(main.scores.data, backup["scores"])
	main.scores.save()
	main.achievements.data = merged_achievements(main.achievements.data, backup["achievements"])
	main.achievements.save()
	for list in backup["setlists"]:
		if typeof(list) == TYPE_DICTIONARY and typeof(list.get("songs")) == TYPE_ARRAY and not _has_list(main.setlists.lists, list):
			var i: int = main.setlists.create(str(list.get("name", "")))
			main.setlists.lists[i]["songs"] = list["songs"].map(func(id): return str(id))
	main.setlists.save()
	if with_settings:
		for key in backup["settings"]:
			if main.settings.data.has(key) and not key in STAYS and _same_kind(main.settings.data[key], backup["settings"][key]):
				main.settings.data[key] = _like(main.settings.data[key], backup["settings"][key])
		main.settings.repair()
		main.settings.save()


static func _has_list(lists: Array, list: Dictionary) -> bool:
	## The same songs in the same order, whatever it's called here (it may have been renamed to fit in).
	return lists.any(func(l): return l["songs"] == list["songs"].map(func(id): return str(id)))


static func _same_kind(a, b) -> bool:
	var numbers := [TYPE_INT, TYPE_FLOAT]
	return typeof(a) == typeof(b) or (typeof(a) in numbers and typeof(b) in numbers)


static func _like(mine, theirs):
	return int(theirs) if typeof(mine) == TYPE_INT else theirs  # JSON has no whole numbers


static func _dict(data: Dictionary, key: String) -> Dictionary:
	return data[key] if typeof(data.get(key)) == TYPE_DICTIONARY else {}


static func merged_scores(mine: Dictionary, theirs: Dictionary) -> Dictionary:
	var out := mine.duplicate(true)
	var bests := _dict(theirs, "bests")
	for key in bests:
		var run = bests[key]
		if typeof(run) != TYPE_DICTIONARY or not run.has("score") or not run.has("accuracy"):
			continue
		var have: Dictionary = out["bests"].get(key, {})
		if have.is_empty() or int(run["score"]) > int(have["score"]):
			out["bests"][key] = run.duplicate()
		if not have.is_empty():
			out["bests"][key]["plays"] = maxi(int(run.get("plays", 1)), int(have.get("plays", 1)))
			out["bests"][key]["full_combo"] = bool(run.get("full_combo", false)) or bool(have.get("full_combo", false))
	for id in _dict(theirs, "favourites"):
		out["favourites"][id] = true
	for pair in [["played", _dict(theirs, "played")], ["days", _dict(theirs, "days")]]:
		for key in pair[1]:
			out[pair[0]][key] = maxf(float(out[pair[0]].get(key, 0.0)), float(pair[1][key]))
	var trouble := _dict(theirs, "trouble")
	for key in trouble:
		if typeof(trouble[key]) == TYPE_DICTIONARY and trouble[key].has_all(["start", "end", "name", "diff", "when"]) \
				and int(trouble[key]["when"]) > int(out["trouble"].get(key, {}).get("when", 0)):
			out["trouble"][key] = trouble[key]
	var history := _dict(theirs, "history")
	for key in history:
		if typeof(history[key]) != TYPE_ARRAY:
			continue
		var runs: Array = out["history"].get(key, []).duplicate()
		var known := {}
		for r in runs:
			known["%d|%d" % [int(r["when"]), int(r.get("score", 0))]] = true
		for r in history[key]:
			if typeof(r) == TYPE_DICTIONARY and r.has("when") and r.has("acc") and not known.has("%d|%d" % [int(r["when"]), int(r.get("score", 0))]):
				runs.append(r)
		runs.sort_custom(func(a, b): return int(a["when"]) < int(b["when"]))
		out["history"][key] = runs.slice(maxi(0, runs.size() - Scores.HISTORY_KEEP))
	return out


static func merged_achievements(mine: Dictionary, theirs: Dictionary) -> Dictionary:
	var out := mine.duplicate(true)
	var unlocked := _dict(theirs, "unlocked")
	for id in unlocked:
		if Achievements.info(id).is_empty() or not typeof(unlocked[id]) in [TYPE_INT, TYPE_FLOAT]:
			continue
		if not out["unlocked"].has(id) or int(unlocked[id]) < int(out["unlocked"][id]):
			out["unlocked"][id] = int(unlocked[id])
	for name in _dict(theirs, "instruments"):
		if not out["instruments"].has(name):
			out["instruments"][name] = theirs["instruments"][name]
	return out
