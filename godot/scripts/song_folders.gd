## Many songs at once, to a folder and back: a cloud folder (OneDrive, Dropbox, iCloud Drive), a USB stick, a new
## computer, a phone that reads the same cloud folder. Each song is its own folder, as in the library.
##
## A copy goes into "<name>.partial" with its chart.json last, and gets its name only when every file is there: a copy
## cut off half way (the cable pulled, the game closed) never looks like a song, and is cleared away the next time.
## Songs that are there already (the same title, artist and length) aren't copied again.
extends RefCounted

const Songs := preload("res://scripts/songs.gd")
const Importer := preload("res://scripts/importer.gd")

const PARTIAL := ".partial"
const MARK := ".riffline-copy"  ## in a copy being made, so it's known to be the game's
const CHART := "chart.json"
## Left behind: the safe-saving and the chart editor's own files.
const LEAVE_OUT := [".new", ".bak", "chart.draft.json", "chart.draft.base"]

signal progress(text: String, fraction: float)  ## (sent from the copying thread, so connect it deferred)
signal finished(result: Dictionary)  ## {"copied": [names], "there": n, "unreadable": n, "failed": n, "no_room": bool}

static var pretend_room := -1  ## tests: bytes free, as if the disk were that full

var _thread: Thread
var _stop := false


static func found_in(path: String) -> Array:
	## The song folders in `path`: the folder itself if it is one, else those in it, or one level further down.
	if FileAccess.file_exists(path.path_join(CHART)):
		return [path]
	var out := []
	for sub in _folders(path):
		if FileAccess.file_exists(sub.path_join(CHART)):
			out.append(sub)
		else:
			for deeper in _folders(sub):
				if FileAccess.file_exists(deeper.path_join(CHART)):
					out.append(deeper)
	return out


static func _folders(path: String) -> Array:
	var dir := DirAccess.open(path)
	if dir == null:
		return []
	return Array(dir.get_directories()).filter(func(n): return not n.ends_with(PARTIAL)).map(func(n): return path.path_join(n))


static func same_song(a: Dictionary, b: Dictionary) -> bool:
	return Songs.plain(Songs.title(a)) == Songs.plain(Songs.title(b)) \
		and Songs.plain(str(a["chart"]["song"].get("artist", ""))) == Songs.plain(str(b["chart"]["song"].get("artist", ""))) \
		and absf(Songs.duration(a) - Songs.duration(b)) < 1.0


static func told(main: Node, result: Dictionary, into_library: bool, to: String) -> void:
	## How a copy went, in a few words; the song list shows the first song brought in.
	var n: int = result["copied"].size()
	var words: String = (main.tr_n("Added %d song.", "Added %d songs.", n) % n) if into_library else \
		(main.tr_n("Copied %d song to %s.", "Copied %d songs to %s.", n) % [n, to.get_file() if to.get_file() != "" else to])
	if result["there"]:
		words += " " + main.tr_n("%d was there already.", "%d were there already.", result["there"]) % result["there"]
	if result["unreadable"]:
		words += " " + main.tr_n("%d couldn't be read.", "%d couldn't be read.", result["unreadable"]) % result["unreadable"]
	if result.get("not_yet", 0):
		words += " " + main.tr_n("%d isn't all there yet (still syncing?): add it again later.",
			"%d aren't all there yet (still syncing?): add them again later.", result["not_yet"]) % result["not_yet"]
	if result["failed"]:
		words += " " + main.tr_n("%d couldn't be copied.", "%d couldn't be copied.", result["failed"]) % result["failed"]
	if result["no_room"]:
		words += " " + main.tr("There isn't enough room on the disk.")
	main.copying("", 1.0)
	main.notify(words, 6.0)
	if into_library and n > 0 and main.current and main.current.has_method("on_song_imported"):
		main.current.call("on_song_imported", result["copied"][0])


static func clear_leftovers(parent: String, ours_only := true) -> int:
	## Copies cut off half way (see above). How many were cleared. In a folder the player chose, only those with the
	## game's own mark (MARK): somebody else's folder may happen to end in ".partial".
	var count := 0
	var dir := DirAccess.open(parent)
	if dir == null:
		return 0
	for name in dir.get_directories():
		if name.ends_with(PARTIAL) and (not ours_only or FileAccess.file_exists(parent.path_join(name).path_join(MARK))):
			_remove(parent.path_join(name))
			count += 1
	return count


static func folder_name(song: Dictionary, readable := true) -> String:
	## "Artist - Title" as a folder name anybody can read in a file manager, in any alphabet ("夜明けの歌" stays so).
	## In the library a song's folder is its id, kept to plain letters and numbers (`readable` false).
	var artist := str(song["chart"]["song"].get("artist", ""))
	var text := ("%s - %s" % [artist, Songs.title(song)]) if artist != "" else Songs.title(song)
	return Importer.file_name(text) if readable else Importer.slug(text)


func bring_in(folders: Array) -> void:
	## Into the library, on another thread.
	_start(folders, Songs.library_dir(), true)


func send_out(songs: Array, to: String) -> void:
	## The songs' folders into `to`, on another thread.
	_start(songs.map(func(s): return str(s["folder"])), to, false)


func busy() -> bool:
	return _thread != null and _thread.is_alive()


func stop() -> void:
	## (when the game closes)
	_stop = true
	if _thread:
		_thread.wait_to_finish()
		_thread = null


func _start(folders: Array, to: String, into_library: bool) -> void:
	stop()
	_stop = false
	var there := Songs.list_songs() if into_library else []  # (what's in the other folder is read on the thread)
	_thread = Thread.new()
	_thread.start(_copy_all.bind(folders, to, into_library, there))


static func _songs_in(path: String) -> Array:
	var out := []
	for f in found_in(path):
		var song := Songs.load_song(f, "folder")
		if not song.is_empty():
			out.append(song)
	return out


static func all_there(song: Dictionary) -> bool:
	## Whether every sound file its chart names is there: a cloud folder that's still syncing may have the chart and not
	## yet the sound.
	var audio: Dictionary = song["chart"]["audio"]
	var names: Array = audio.get("stems", {}).values()
	if audio.get("mix"):
		names.append(audio["mix"])
	return names.all(func(n): return FileAccess.file_exists(str(song["folder"]).path_join(str(n))))


func _copy_all(folders: Array, to: String, into_library: bool, there: Array) -> void:
	var result := {"copied": [], "there": 0, "unreadable": 0, "not_yet": 0, "failed": 0, "no_room": false}
	DirAccess.make_dir_recursive_absolute(to)
	clear_leftovers(to, not into_library)
	if not into_library:
		there = _songs_in(to)
	for k in folders.size():
		if _stop:
			break
		var from: String = folders[k]
		var song := Songs.load_song(from, "library" if not into_library else "folder")
		if song.is_empty():
			result["unreadable"] += 1
			continue
		if into_library and not all_there(song):
			result["not_yet"] += 1
			continue
		if there.any(func(s): return same_song(s, song)):
			result["there"] += 1
			continue
		progress.emit(Songs.title(song), float(k) / folders.size())
		var files := _files(from)
		var size := 0
		for f in files:
			size += FileAccess.get_size(from.path_join(f))
		if _room(to) < size + 50 * 1024 * 1024:  # (and a little to spare)
			result["no_room"] = true
			break
		var name := _free_name(to, folder_name(song) if not into_library else "%s-%d" % [folder_name(song, false), Time.get_unix_time_from_system()])
		if _copy(from, to.path_join(name), files):
			result["copied"].append(name)
			there.append(song)
		else:
			result["failed"] += 1
	progress.emit("", 1.0)
	finished.emit.call_deferred(result)


static func _files(folder: String, under := "") -> Array:
	## Every file of a song, by its path inside the folder; chart.json last.
	var out := []
	var dir := DirAccess.open(folder.path_join(under))
	if dir == null:
		return out
	for f in dir.get_files():
		if LEAVE_OUT.any(func(end): return f.ends_with(end)) or ".damaged-" in f:
			continue
		out.append(under.path_join(f) if under != "" else f)
	for sub in dir.get_directories():
		out += _files(folder, under.path_join(sub) if under != "" else sub)
	out.sort_custom(func(a, b): return a != CHART and b == CHART)
	return out


static func _free_name(parent: String, name: String) -> String:
	var out := name
	var k := 2
	while DirAccess.dir_exists_absolute(parent.path_join(out)) or DirAccess.dir_exists_absolute(parent.path_join(out + PARTIAL)):
		out = "%s-%d" % [name, k]
		k += 1
	return out


static func _room(path: String) -> int:
	if pretend_room >= 0:
		return pretend_room
	var dir := DirAccess.open(path)
	var room := dir.get_space_left() if dir else 0
	return room if room > 0 else 1 << 62  # (it can't be told everywhere)


func _copy(from: String, to: String, files: Array) -> bool:
	var partial := to + PARTIAL
	DirAccess.make_dir_recursive_absolute(partial)
	var mark := FileAccess.open(partial.path_join(MARK), FileAccess.WRITE)
	if mark:
		mark.close()
	for f in files:
		if _stop:
			_remove(partial)
			return false
		DirAccess.make_dir_recursive_absolute(partial.path_join(f).get_base_dir())
		if DirAccess.copy_absolute(from.path_join(f), partial.path_join(f)) != OK \
				or FileAccess.get_size(partial.path_join(f)) != FileAccess.get_size(from.path_join(f)):
			_remove(partial)
			return false
	DirAccess.remove_absolute(partial.path_join(MARK))
	for attempt in 10:  # (a cloud folder or virus scanner may hold on to a file for a moment)
		if DirAccess.rename_absolute(partial, to) == OK:
			return true
		OS.delay_msec(50 * (attempt + 1))
	_remove(partial)
	return false


static func _remove(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.include_hidden = true  # (a name with a dot in front is hidden everywhere but on Windows)
	for f in dir.get_files():
		DirAccess.remove_absolute(path.path_join(f))
	for sub in dir.get_directories():
		_remove(path.path_join(sub))
	DirAccess.remove_absolute(path)
