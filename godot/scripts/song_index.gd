## What the song lists need to know about every song, without reading every chart: title, artist,
## key, which parts it has and how hard they are. Kept in song-index.json in the library and
## brought up to date for songs that changed. A full chart (close to a megabyte for a whole song,
## and many times that in memory) is only read when a song is opened: Songs.full().
extends RefCounted

const Ratings := preload("res://scripts/ratings.gd")
const Instruments := preload("res://scripts/instruments.gd")

const SafeFile := preload("res://scripts/safe_file.gd")

const VERSION := 3  ## raise it when a summary or the ratings change: everything is read again
const FILE := "song-index.json"

static var _entries := {}  ## folder name -> {"stamp", "size", "chart", "ratings"}
static var _library := ""  ## the library _entries is about
static var _worker: Thread
static var _stop := false  ## the game is closing: leave the rest for next time


static func warm(library: String, load_song: Callable) -> void:
	## Start bringing the index up to date in the background (when the game opens).
	finish()
	_worker = Thread.new()
	_worker.start(_refresh.bind(library, load_song))


static func finish(early := false) -> void:
	## Wait for the background thread; `early` stops it after the song it's reading.
	if _worker:
		_stop = early
		_worker.wait_to_finish()
		_worker = null
		_stop = false


static func songs(library: String, load_song: Callable) -> Array:
	## Every song in the library as Songs.load_song gives it, but with a summary for a chart.
	finish()
	_refresh(library, load_song)
	var out := []
	for name in _entries:
		out.append({"id": name, "folder": library.path_join(name), "origin": "library", "summary": true,
			"chart": _entries[name]["chart"], "ratings": _entries[name]["ratings"], "added": added(name, _entries[name])})
	return out


static func added(name: String, entry: Dictionary) -> int:
	## When a song came into the library: from its folder's name ("my-song-1734700000", as importing and copying in
	## name it), else when the index first saw it. Not when its chart last changed: renaming it, its lyrics or a fix in
	## the chart editor don't make it new.
	var m := RegEx.create_from_string("-(1[5-9]\\d{8})$").search(name)
	if m and int(m.get_string(1)) <= int(Time.get_unix_time_from_system()) + 86400:
		return int(m.get_string(1))
	return int(entry.get("first", entry["stamp"]))


static func _refresh(library: String, load_song: Callable) -> void:
	if _library != library:
		_library = library
		_entries = _read(library.path_join(FILE))
	var dir := DirAccess.open(library)
	if dir == null:
		_entries = {}
		return
	var changed := false
	var here := {}
	var due := []  # [name, stamp, size] of the ones to read
	for name in dir.get_directories():
		if _stop:
			break
		if name.ends_with(".partial"):  # a copy that isn't finished (song_folders.gd)
			continue
		var path := library.path_join(name).path_join("chart.json")
		if not SafeFile.exists(path):
			continue
		here[name] = true
		var stamp := int(FileAccess.get_modified_time(path))
		var size := int(FileAccess.get_size(path))
		var known: Dictionary = _entries.get(name, {})
		if known.is_empty() or int(known["stamp"]) != stamp or int(known["size"]) != size:
			due.append([name, stamp, size])
	# Read on every core: after an update that changes the summaries, that's every song.
	var read := []
	read.resize(due.size())
	var one := func(i: int) -> void:
		if not _stop:
			var song: Dictionary = load_song.call(library.path_join(due[i][0]), "library")
			read[i] = summary(song) if not song.is_empty() else {}
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(one, due.size()))
	for i in due.size():
		var name: String = due[i][0]
		var entry: Dictionary = read[i] if read[i] != null else {}
		if entry.is_empty():
			if read[i] != null:
				here.erase(name)
			continue
		changed = true
		var path := library.path_join(name).path_join("chart.json")
		entry["stamp"] = int(FileAccess.get_modified_time(path))  # (a damaged one has been replaced just now)
		entry["size"] = int(FileAccess.get_size(path))
		var before: Dictionary = _entries.get(name, {})
		entry["first"] = int(before.get("first", before.get("stamp", entry["stamp"])))
		_entries[name] = entry
	for name in _entries.keys():
		if not here.has(name) and not _stop:
			_entries.erase(name)
			changed = true
	if changed:
		_write(library.path_join(FILE))


static func summary(song: Dictionary) -> Dictionary:
	## {"chart", "ratings"}: a chart with the same shape, but only the first note of every part.
	var chart: Dictionary = song["chart"]
	var tracks := {}
	for p in chart["tracks"]:
		var track: Dictionary = chart["tracks"][p]
		var short := {"instrument": track.get("instrument", p)}
		for kind in ["notes", "chords", "spoken", "harmony"]:
			if not track.get(kind, []).is_empty():
				short[kind] = [track[kind][0]]
		tracks[p] = short
	var ratings := {}
	for p in Instruments.PLAY_AS:
		ratings[p] = Ratings.all_levels(song, p)
	return {"ratings": ratings, "chart": {"format": chart["format"], "version": chart.get("version", 1), "song": chart["song"],
		"key": chart.get("key", {}), "tempo": {"bpm": chart["tempo"].get("bpm", 0.0), "beatsPerBar": chart["tempo"].get("beatsPerBar", 4),
		"beats": [], "downbeats": []}, "audio": chart["audio"], "reference": chart["reference"], "sections": [], "tracks": tracks}}


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json := JSON.new()  # (if it's damaged, it's simply made again)
	var saved: Variant = json.data if json.parse(FileAccess.get_file_as_string(path)) == OK else null
	if typeof(saved) != TYPE_DICTIONARY or int(saved.get("version", 0)) != VERSION or typeof(saved.get("songs")) != TYPE_DICTIONARY:
		return {}
	var out := {}
	for name in saved["songs"]:
		var e = saved["songs"][name]
		if typeof(e) == TYPE_DICTIONARY and e.has_all(["stamp", "size", "chart", "ratings"]):
			out[name] = e
	return out


static func _write(path: String) -> void:
	SafeFile.write(path, JSON.stringify({"version": VERSION, "songs": _entries}))
