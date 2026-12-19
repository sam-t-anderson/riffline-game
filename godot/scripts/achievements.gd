## Achievements: each unlocked once and kept in user://achievements.json, shown as a toast
## and on the Achievements screen. When the game runs through Steam (the GodotSteam
## add-on registers a "Steam" singleton), every unlock is also set there under the same
## id, so Steam shows it too; the ids below are the API names to create in Steamworks.
extends RefCounted

signal unlocked(id: String)

const PATH := "user://achievements.json"
const INSTRUMENTS := ["guitar", "bass", "keys", "drums", "pads", "vocals"]
const LIST := [
	{"id": "FIRST_SONG", "title": "First song", "text": "Play a song to the end."},
	{"id": "FULL_COMBO", "title": "Full combo", "text": "Finish a song without missing a note."},
	{"id": "FLAWLESS", "title": "Flawless", "text": "Every note of a song Perfect."},
	{"id": "EXPERT", "title": "Expert", "text": "Finish a song on Expert with 80 % or more."},
	{"id": "STREAK_100", "title": "In the pocket", "text": "100 notes in a row."},
	{"id": "STREAK_500", "title": "Locked in", "text": "500 notes in a row."},
	{"id": "COMEBACK", "title": "Comeback", "text": "Finish a song after the fail meter dropped to its last tenth."},
	{"id": "ALL_INSTRUMENTS", "title": "Multi-instrumentalist", "text": "Finish a song on guitar, bass, keys, drums, pads and vocals."},
	{"id": "BAND", "title": "The band", "text": "Finish a song in band mode."},
	{"id": "KEYS_ON_PADS", "title": "Finger keys", "text": "Play a keys part on the pads."},
	{"id": "OWN_GEAR", "title": "Extended range", "text": "Play a song on your own 7- or 8-string, ukulele or 5- or 6-string bass."},
	{"id": "FIRST_LESSON", "title": "Lesson one", "text": "Finish a lesson."},
	{"id": "GRADUATE", "title": "Graduate", "text": "Finish every lesson for one instrument."},
	{"id": "LEARNED_SONG", "title": "Learned it", "text": "Finish a \"Learn this song\" walkthrough."},
	{"id": "UP_TO_SPEED", "title": "Up to speed", "text": "Take a section from slow to full speed with the speed trainer."},
	{"id": "FIRST_IMPORT", "title": "My music", "text": "Import a song of your own."},
	{"id": "SONGS_10", "title": "Collection", "text": "Have ten songs in your library."},
	{"id": "TUNED", "title": "Dialled in", "text": "Run Tune for an instrument."},
	{"id": "SHEET_MUSIC", "title": "On paper", "text": "Export a song as MIDI or sheet music."},
	{"id": "ON_TAPE", "title": "On tape", "text": "Save one of your performances as a file."},
	{"id": "DAYS_7", "title": "Habit", "text": "Practise seven days in a row."},
	{"id": "HOURS_10", "title": "Ten hours", "text": "Practise for ten hours in all."},
]

var data := {"unlocked": {}, "instruments": {}}
var persist := true  ## off for screenshots, tests and the test-play bot
var backend: Object = null  ## anything with setAchievement(id) and storeStats(): Steam when present


func _init() -> void:
	if Engine.has_singleton("Steam"):
		backend = Engine.get_singleton("Steam")


static func info(id: String) -> Dictionary:
	for a in LIST:
		if a["id"] == id:
			return a
	return {}


func load_file() -> void:
	if not FileAccess.file_exists(PATH):
		return
	var saved = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if typeof(saved) != TYPE_DICTIONARY:
		return
	for key in data:
		if typeof(saved.get(key)) == TYPE_DICTIONARY:
			data[key] = saved[key]


func save() -> void:
	if not persist:
		return
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, "  "))


func is_unlocked(id: String) -> bool:
	return data["unlocked"].has(id)


func count() -> int:
	return data["unlocked"].size()


func unlock(id: String) -> bool:
	## True when this is new. Steam (or any backend) hears about every unlock, even one
	## the game already knew, so a player who starts using Steam later gets them there too.
	var fresh := not is_unlocked(id) and not info(id).is_empty()
	if fresh:
		data["unlocked"][id] = int(Time.get_unix_time_from_system())
		save()
		unlocked.emit(id)
	if backend and not info(id).is_empty():
		backend.call("setAchievement", id)
		backend.call("storeStats")
	return fresh


func _award(ids: Array) -> Array:
	return ids.filter(func(id): return unlock(id))


func on_run(run: Dictionary) -> Array:
	## After a song (not a lesson). run: finished, counted (a full run at full speed, no
	## help), autoplay, accuracy, perfect, miss, total, best_streak, difficulty, play_as,
	## melodic, own_instrument, meter_lowest (1.0 with no fail meter), failed.
	## Returns the newly unlocked ids.
	if run.get("autoplay", false):
		return []
	var ids := []
	var total := int(run.get("total", 0))
	var finished: bool = run.get("finished", false) and not run.get("failed", false)
	if finished:
		ids.append("FIRST_SONG")
		data["instruments"][str(run.get("play_as", ""))] = true
		if INSTRUMENTS.all(func(i): return data["instruments"].has(i)):
			ids.append("ALL_INSTRUMENTS")
		if run.get("melodic", false):
			ids.append("KEYS_ON_PADS")
		if run.get("own_instrument", false):
			ids.append("OWN_GEAR")
		if float(run.get("meter_lowest", 1.0)) < 0.1:
			ids.append("COMEBACK")
	if finished and run.get("counted", false) and total >= 20:
		if int(run.get("miss", 1)) == 0:
			ids.append("FULL_COMBO")
		if int(run.get("perfect", 0)) == total:
			ids.append("FLAWLESS")
		if int(run.get("difficulty", 0)) >= 4 and float(run.get("accuracy", 0.0)) >= 0.8:
			ids.append("EXPERT")
	var streak := int(run.get("best_streak", 0))
	if streak >= 100:
		ids.append("STREAK_100")
	if streak >= 500:
		ids.append("STREAK_500")
	save()
	return _award(ids)


func on_lesson(lesson_id: String, done: Dictionary, tutorials: Dictionary) -> Array:
	## A lesson (or "Learn this song" walkthrough) finished. done: lesson id -> true;
	## tutorials: instrument -> its lessons (Lessons.tutorials()).
	var ids := []
	if lesson_id.begins_with("learn-"):
		ids.append("LEARNED_SONG")
	else:
		ids.append("FIRST_LESSON")
	for instrument in tutorials:
		var all: Array = tutorials[instrument]
		if not all.is_empty() and all.all(func(l): return done.get(l["id"], false)):
			ids.append("GRADUATE")
			break
	return _award(ids)


func on_band() -> Array:
	return _award(["BAND"])


func on_trainer_full_speed() -> Array:
	return _award(["UP_TO_SPEED"])


func on_library(imported: bool, songs: int) -> Array:
	var ids := []
	if imported:
		ids.append("FIRST_IMPORT")
	if songs >= 10:
		ids.append("SONGS_10")
	return _award(ids)


func on_practice(day_streak: int, total_seconds: float) -> Array:
	var ids := []
	if day_streak >= 7:
		ids.append("DAYS_7")
	if total_seconds >= 10 * 3600:
		ids.append("HOURS_10")
	return _award(ids)


func on_tune() -> Array:
	return _award(["TUNED"])


func on_export() -> Array:
	return _award(["SHEET_MUSIC"])


func on_saved_take() -> Array:
	return _award(["ON_TAPE"])
