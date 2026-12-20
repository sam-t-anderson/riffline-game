## Personal bests, favourites and when each song was last played, in user://scores.json.
## A best is kept per song, instrument and difficulty, and only for a full run at full speed
## (no loops, wait mode or autoplay): practice doesn't overwrite it.
extends RefCounted

const SafeFile := preload("res://scripts/safe_file.gd")
const Shape := preload("res://scripts/shape.gd")
const PATH := "user://scores.json"
const FORM := {  ## as shape.gd wants it
	"bests": {"*": {"score!": 0.0, "accuracy!": 0.0, "best_streak": 0, "full_combo": false, "plays": 1, "when": 0, "curve?": [0.0]}},
	"favourites": {"*": true}, "played": {"*": 0.0}, "days": {"*": 0.0},
	"history": {"*": [{"when!": 0.0, "acc!": 0.0, "score": 0, "speed": 1.0, "diff": 1, "done": true}]},
	"trouble": {"*": {"name!": "", "start!": 0.0, "end!": 0.0, "diff!": 1.0, "when": 0}}}

var data := {"bests": {}, "favourites": {}, "played": {}, "history": {}, "days": {},
	"trouble": {}}  ## trouble: "song|instrument" -> the bars that went wrong last time (for today's practice)
const HISTORY_KEEP := 60  ## runs kept per song and instrument
var path := PATH  ## (tests use their own)
var _due := false  ## a save has been asked for
var _task := -1  ## the one being written
var persist := true  ## off for screenshots, tests and the test-play bot


func load_file() -> void:
	var saved: Variant = SafeFile.read_json(path, func(v): return typeof(v) == TYPE_DICTIONARY)
	if saved != null:
		data = Shape.fit(FORM, saved)


func save() -> void:
	## Soon, once, however often it's asked for meanwhile: the end of a song asks four times. Years of play make this
	## megabytes, so it's written on another thread, from a copy.
	if persist and not _due:
		_due = true
		_write.call_deferred()


func write_now() -> void:
	## Before the game closes.
	if _due:
		_write()
	finish()


func finish() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _write() -> void:
	if not _due:
		return
	_due = false
	finish()
	var copy := data.duplicate(true)
	var where := path
	_task = WorkerThreadPool.add_task(func(): SafeFile.write(where, JSON.stringify(copy), true))


static func key(song_id: String, play_as: String, difficulty: int) -> String:
	return "%s|%s|%d" % [song_id, play_as, difficulty]


func best(song_id: String, play_as: String, difficulty: int) -> Dictionary:
	return data["bests"].get(key(song_id, play_as, difficulty), {})


func record(song_id: String, play_as: String, difficulty: int, stats: Dictionary, accuracy: float,
		curve := []) -> Dictionary:
	## Store a finished run (`curve`: its score through the song, for race.gd). Returns {"new_best": bool, "previous": the old best or {}}.
	var k := key(song_id, play_as, difficulty)
	var previous: Dictionary = data["bests"].get(k, {})
	var run := {"score": int(stats["score"]), "accuracy": snappedf(accuracy, 0.001),
		"best_streak": int(stats["best_streak"]), "full_combo": int(stats["miss"]) == 0,
		"plays": int(previous.get("plays", 0)) + 1, "when": int(Time.get_unix_time_from_system())}
	if not curve.is_empty():
		run["curve"] = curve
	var better: bool = previous.is_empty() or run["score"] > int(previous.get("score", 0))
	if better:
		data["bests"][k] = run
	else:
		previous["plays"] = run["plays"]
		previous["full_combo"] = previous.get("full_combo", false) or run["full_combo"]
	played(song_id)
	return {"new_best": better and not previous.is_empty(), "first": previous.is_empty(), "previous": previous}


func log_run(song_id: String, play_as: String, difficulty: int, accuracy: float, score: int, speed: float,
		finished: bool) -> void:
	## Every run counts toward the history, practice included (finished: played to the end).
	var k := "%s|%s" % [song_id, play_as]
	var runs: Array = data["history"].get(k, [])
	runs.append({"when": int(Time.get_unix_time_from_system()), "acc": snappedf(accuracy, 0.001), "score": score,
		"speed": snappedf(speed, 0.01), "diff": difficulty, "done": finished})
	while runs.size() > HISTORY_KEEP:
		runs.pop_front()
	data["history"][k] = runs
	save()


func set_trouble(song_id: String, play_as: String, bars: Dictionary) -> void:
	## Remember the hardest bars of a run ({"name", "start", "end", "diff"}), or {}: there were none.
	var k := "%s|%s" % [song_id, play_as]
	if bars.is_empty():
		data["trouble"].erase(k)
	else:
		data["trouble"][k] = bars.merged({"when": int(Time.get_unix_time_from_system())}, true)
	save()


func history(song_id: String, play_as: String) -> Array:
	return data["history"].get("%s|%s" % [song_id, play_as], [])


func add_practice(seconds: float, day := "") -> void:
	## Time spent playing (songs or lessons), per calendar day.
	if seconds < 1.0:
		return
	if day == "":
		day = Time.get_date_string_from_system()
	data["days"][day] = float(data["days"].get(day, 0.0)) + seconds
	save()


func day_streak(today := "") -> int:
	## Days in a row with some practice, ending today (or yesterday: today isn't over yet).
	if today == "":
		today = Time.get_date_string_from_system()
	var t := Time.get_unix_time_from_datetime_string(today + "T12:00:00")
	if not data["days"].has(today):
		t -= 86400
	var n := 0
	while data["days"].has(Time.get_date_string_from_unix_time(int(t))):
		n += 1
		t -= 86400
	return n


func week_seconds(today := "") -> float:
	if today == "":
		today = Time.get_date_string_from_system()
	var t := Time.get_unix_time_from_datetime_string(today + "T12:00:00")
	var total := 0.0
	for i in 7:
		total += float(data["days"].get(Time.get_date_string_from_unix_time(int(t - i * 86400)), 0.0))
	return total


func played(song_id: String) -> void:
	data["played"][song_id] = int(Time.get_unix_time_from_system())
	save()


func last_played(song_id: String) -> int:
	return int(data["played"].get(song_id, 0))


func is_favourite(song_id: String) -> bool:
	return data["favourites"].get(song_id, false)


func set_favourite(song_id: String, on: bool) -> void:
	if on:
		data["favourites"][song_id] = true
	else:
		data["favourites"].erase(song_id)
	save()


func best_any(song_id: String) -> Dictionary:
	## The highest-scoring best for a song on any instrument or difficulty (for sorting).
	var top := {}
	for k in data["bests"]:
		if str(k).begins_with(song_id + "|") and (top.is_empty() or data["bests"][k]["accuracy"] > top["accuracy"]):
			top = data["bests"][k]
	return top
