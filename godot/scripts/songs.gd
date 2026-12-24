## Songs: a folder with chart.json plus audio (mix.ogg, stems/*.ogg), as written
## by the analysis engine. Built-in songs live in res://songs; the player's
## library in user://songs (on iPhone/iPad that folder is visible in the Files app).
extends RefCounted

const Ahead := preload("res://scripts/ahead.gd")
const Words := preload("res://scripts/words.gd")
const Levels := preload("res://scripts/levels.gd")
const ChartShape := preload("res://scripts/chart_shape.gd")
const SafeFile := preload("res://scripts/safe_file.gd")

const BUILTIN := "res://songs"


static var library_override := ""  ## tests use their own library folder


const BIN := ".removed"  ## removed songs, in the library's own folder, until KEEP_DAYS have gone by
const KEEP_DAYS := 30
const REMOVED_AT := "removed.txt"  ## in a removed song's folder: when (Unix time)


static func bin_dir() -> String:
	return library_dir().path_join(BIN)


static func remove(song: Dictionary) -> bool:
	## Out of the library into the bin, where it can come back from (restore) for KEEP_DAYS.
	var from := str(song["folder"])
	DirAccess.make_dir_recursive_absolute(bin_dir())
	var to := bin_dir().path_join(from.get_file())
	if DirAccess.dir_exists_absolute(to):
		remove_tree(to)  # (removed once before, brought back, removed again)
	if not SafeFile.move(from, to):
		return false
	_note_removed(to, {"when": int(Time.get_unix_time_from_system()), "title": title(song),
		"artist": str(song["chart"]["song"].get("artist", ""))})
	return true


static func _note_removed(folder: String, about: Dictionary) -> void:
	var f := FileAccess.open(folder.path_join(REMOVED_AT), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(about))


static func has_removed() -> bool:
	return DirAccess.dir_exists_absolute(bin_dir()) and not DirAccess.get_directories_at(bin_dir()).is_empty()


static func removed() -> Array:
	## [{"name", "title", "artist", "when"}] in the bin, the last removed first. From the note each one has (REMOVED_AT),
	## not its chart. One with no note, or a note that can't be read, gets one now: its 30 days start today, so a note
	## that couldn't be written (a full disk, a crash) doesn't have it deleted at the next start.
	var out := []
	if not DirAccess.dir_exists_absolute(bin_dir()):
		return out
	for name in DirAccess.get_directories_at(bin_dir()):
		var folder := bin_dir().path_join(name)
		var text := FileAccess.get_file_as_string(folder.path_join(REMOVED_AT)).strip_edges()
		var about: Variant = JSON.parse_string(text) if text.begins_with("{") else null
		if typeof(about) != TYPE_DICTIONARY or not about.has_all(["when", "title", "artist"]) or int(about["when"]) <= 0:
			var song := load_song(folder, "bin")  # (an older note had only the time)
			about = {"when": int(text) if text.is_valid_int() and int(text) > 0 else int(Time.get_unix_time_from_system()),
				"title": title(song) if not song.is_empty() else name,
				"artist": str(song["chart"]["song"].get("artist", "")) if not song.is_empty() else ""}
			_note_removed(folder, about)
		out.append({"name": name, "title": str(about["title"]), "artist": str(about["artist"]), "when": int(about["when"])})
	out.sort_custom(func(a, b): return a["when"] > b["when"])
	return out


static func restore(name: String) -> String:
	## Back into the library, under its old name if that's free (its scores and setlists find it again).
	## The name it has now, or "" if it couldn't come back.
	var back := name
	var k := 2
	while DirAccess.dir_exists_absolute(library_dir().path_join(back)):
		back = "%s-%d" % [name, k]
		k += 1
	if not SafeFile.move(bin_dir().path_join(name), library_dir().path_join(back)):
		return ""
	DirAccess.remove_absolute(library_dir().path_join(back).path_join(REMOVED_AT))
	return back


static func forget(name: String) -> void:
	## Gone for good.
	if name != "" and not "/" in name and not "\\" in name:
		remove_tree(bin_dir().path_join(name))


static func empty_bin(days := KEEP_DAYS) -> int:
	## Deletes what has been in the bin longer than `days` (all of it with 0). How many.
	var count := 0
	var now := int(Time.get_unix_time_from_system())
	for entry in removed():
		if days <= 0 or now - int(entry["when"]) > days * 86400:
			forget(entry["name"])
			count += 1
	return count


static func remove_tree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.include_hidden = true  # (a name with a dot in front is hidden everywhere but on Windows)
	for f in dir.get_files():
		DirAccess.remove_absolute(path.path_join(f))
	for sub in dir.get_directories():
		remove_tree(path.path_join(sub))
	DirAccess.remove_absolute(path)


static func library_dir() -> String:
	var path := library_override if library_override != "" else "user://songs"
	DirAccess.make_dir_recursive_absolute(path)
	return path


static func load_song(folder: String, origin: String) -> Dictionary:
	## {} if the folder isn't a valid song. A damaged chart is put right as far as it goes; if it can't be read at all,
	## the last one saved or the analyser's own takes its place.
	var path := folder.path_join("chart.json")
	var newer := [false]  # made by a later Riffline: nothing's wrong with it
	var good := func(chart: Variant) -> bool:
		newer[0] = typeof(chart) == TYPE_DICTIONARY and typeof(chart.get("version")) == TYPE_FLOAT and chart["version"] > 1.0
		return newer[0] or ChartShape.mend(chart)
	var damage := []
	var chart: Variant = SafeFile.read_json(path, good, damage)
	if newer[0]:
		return {}
	var original := false
	if chart == null and not damage.is_empty():
		chart = SafeFile.read_json(folder.path_join("chart.original.json"), good, [])
		original = chart != null and write_chart(folder, chart)
	if not damage.is_empty() and origin == "library":
		SafeFile.note({"song": folder.get_file() if chart == null else chart["song"]["title"], "back": chart != null, "original": original})
	if chart == null:
		return {}
	if chart["song"]["title"] == "":
		chart["song"]["title"] = folder.get_file().replace("-", " ").capitalize()
	Levels.apply(chart)
	return {"id": folder.get_file(), "folder": folder, "origin": origin, "chart": chart}


static func write_chart(folder: String, chart: Dictionary) -> bool:
	## The one before is kept beside it. False if there was no room for it, or it couldn't be written.
	return SafeFile.write(folder.path_join("chart.json"), JSON.stringify(chart, " "), true)


static func list_songs() -> Array:
	## Every song, for lists: the library's have a summary instead of a chart (song_index.gd), so
	## use full() before playing or editing one.
	var songs := []
	var dir := DirAccess.open(BUILTIN)
	if dir:
		for name in dir.get_directories():
			var song := load_song(BUILTIN.path_join(name), "builtin")
			if not song.is_empty():
				songs.append(song)
	return songs + _index().songs(library_dir(), load_song)


static func warm_index() -> void:
	_index().warm(library_dir(), load_song)


static func stop_index() -> void:
	_index().finish(true)


static func full(song: Dictionary) -> Dictionary:
	## The song with its whole chart ({} if it's gone).
	return load_song(song["folder"], song["origin"]) if song.get("summary", false) else song


static func _index() -> GDScript:
	return Ahead.script("res://scripts/song_index.gd")  # (it needs this script, by way of the ratings)


static func rename(song: Dictionary, new_title: String, artist: String) -> bool:
	## A library song's title and artist, kept in its chart. An empty title changes nothing.
	new_title = new_title.strip_edges()
	var whole := full(song)
	if new_title == "" or whole.is_empty() or whole["origin"] != "library":
		return false
	whole["chart"]["song"]["title"] = new_title
	whole["chart"]["song"]["artist"] = artist.strip_edges()
	return write_chart(whole["folder"], whole["chart"])


static func put_back(song: Dictionary) -> bool:
	## The chart as the analyser made it, before fixes and other files' notes. Its title stays as it is now.
	var folder: String = song["folder"]
	var original: Variant = SafeFile.read_json(folder.path_join("chart.original.json"), ChartShape.mend, [])
	if original == null:
		return false
	original["song"] = song["chart"]["song"]
	return write_chart(folder, original)


static func title(song: Dictionary) -> String:
	var said: String = song["chart"]["song"]["title"]
	return Words.t(said) if song.get("origin", "") == "lesson" else said


static func plain(text: String) -> String:
	## For finding and sorting: small letters without their accents, so "beyonce" finds Beyoncé.
	if text.is_empty():
		return text  # (Godot reports an error for an empty one: an empty search box would print it every time)
	var out := TextServerManager.get_primary_interface().strip_diacritics(text.to_lower())
	for pair in [["ł", "l"], ["ø", "o"], ["đ", "d"], ["ð", "d"], ["ß", "ss"], ["æ", "ae"], ["œ", "oe"], ["ı", "i"], ["’", "'"]]:
		out = out.replace(pair[0], pair[1])
	return out


static func duration(song: Dictionary) -> float:
	return float(song["chart"]["song"]["durationSec"])


const EVEN_LUFS := -14.0  ## every song plays at this loudness, as streaming services do


static func gain_db(song: Dictionary) -> float:
	## How much to turn this song up or down so it's as loud as the others. Quiet songs only come
	## up as far as their peaks allow: nothing distorts. 0 when its loudness isn't known.
	var loud: Dictionary = song["chart"]["audio"].get("loudness", {}) if song["chart"]["audio"].get("loudness") else {}
	if not loud.has("lufs"):
		return 0.0
	var room := maxf(0.0, -0.5 - float(loud.get("peakDb", 0.0)))
	return clampf(EVEN_LUFS - float(loud["lufs"]), -15.0, minf(9.0, room))


static func uses_flats(song: Dictionary) -> bool:
	var key: Dictionary = song["chart"].get("key", {})
	var tonic: String = key.get("tonic", "C")
	if "b" in tonic:
		return true
	if key.get("mode", "major") == "major":
		return tonic == "F"
	return tonic in ["D", "G", "C", "F"]


static func track(song: Dictionary, play_as: String) -> Dictionary:
	var tracks: Dictionary = song["chart"]["tracks"]
	return tracks.get("drums" if play_as == "pads" else play_as, {})


static func strummed(track: Dictionary, difficulty := 99) -> Array:
	## The chords that are played as chords: every one in a part without notes (on this difficulty), else those that
	## say so ("strum"). The others only name what the notes make.
	var chords: Array = track.get("chords", [])
	if chords.any(func(c): return c.has("strum")):
		return chords.filter(func(c): return c.get("strum", false))
	return [] if track.get("notes", []).any(func(n): return int(n.get("diff", 1)) <= difficulty) else chords


static func pad_label(sound: Dictionary) -> String:
	## A pad's name: a drum's in the player's language; a note or a chord as it is.
	return Words.t(sound["label"]) if sound.get("group", "drums") == "drums" and not sound.has("midi") else str(sound["label"])


static func playable(song: Dictionary) -> Array:
	var out := []
	for p in ["guitar", "bass", "keys", "drums", "pads", "vocals"]:
		var t := track(song, p)
		if not t.is_empty() and (not t.get("notes", []).is_empty() or not t.get("chords", []).is_empty()
				or not t.get("spoken", []).is_empty()):
			out.append(p)
	return out


static func audio_files(song: Dictionary) -> Dictionary:
	## Stems when the song has them, else {"mix": path}.
	var folder: String = song["folder"]
	var audio: Dictionary = song["chart"]["audio"]
	var stems := {}
	for name in audio.get("stems", {}):
		var path := folder.path_join(audio["stems"][name])
		if FileAccess.file_exists(path):
			stems[name] = path
	if not stems.is_empty():
		return stems
	if audio.get("mix") and FileAccess.file_exists(folder.path_join(audio["mix"])):
		return {"mix": folder.path_join(audio["mix"])}
	return {}
