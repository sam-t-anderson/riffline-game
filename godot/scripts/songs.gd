## Songs: a folder with chart.json plus audio (mix.ogg, stems/*.ogg), as written
## by the analysis engine. Built-in songs live in res://songs; the player's
## library in user://songs (on iPhone/iPad that folder is visible in the Files app).
extends RefCounted

const Words := preload("res://scripts/words.gd")
const Levels := preload("res://scripts/levels.gd")

const BUILTIN := "res://songs"


static var library_override := ""  ## tests use their own library folder


static func library_dir() -> String:
	var path := library_override if library_override != "" else "user://songs"
	DirAccess.make_dir_recursive_absolute(path)
	return path


static func load_song(folder: String, origin: String) -> Dictionary:
	## {} if the folder isn't a valid song.
	var text := FileAccess.get_file_as_string(folder.path_join("chart.json"))
	if text.is_empty():
		return {}
	var chart = JSON.parse_string(text)
	if typeof(chart) != TYPE_DICTIONARY or chart.get("format") != "riffline-chart":
		return {}
	if int(chart.get("version", 0)) > 1:
		return {}
	if not chart.has("audio"):
		chart["audio"] = {"mix": null, "stems": {}}
	if not chart["audio"].has("stems") or chart["audio"]["stems"] == null:
		chart["audio"]["stems"] = {}
	for key in ["sections", "tracks"]:
		if not chart.has(key):
			chart[key] = [] if key == "sections" else {}
	if not chart.has("reference"):
		chart["reference"] = {"a4Hz": 440.0, "offsetCents": 0.0}
	if not chart["tempo"].has("downbeats"):
		chart["tempo"]["downbeats"] = []
	Levels.apply(chart)
	return {"id": folder.get_file(), "folder": folder, "origin": origin, "chart": chart}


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
	return load("res://scripts/song_index.gd")  # (it needs this script, by way of the ratings)


static func rename(song: Dictionary, new_title: String, artist: String) -> bool:
	## A library song's title and artist, kept in its chart. An empty title changes nothing.
	new_title = new_title.strip_edges()
	var whole := full(song)
	if new_title == "" or whole.is_empty() or whole["origin"] != "library":
		return false
	whole["chart"]["song"]["title"] = new_title
	whole["chart"]["song"]["artist"] = artist.strip_edges()
	var f := FileAccess.open(String(whole["folder"]).path_join("chart.json"), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(whole["chart"], " "))
	return true


static func put_back(song: Dictionary) -> bool:
	## The chart as the analyser made it, before fixes and other files' notes. Its title stays as it is now.
	var folder: String = song["folder"]
	var original = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("chart.original.json")))
	if typeof(original) != TYPE_DICTIONARY:
		return false
	original["song"] = song["chart"]["song"]
	var f := FileAccess.open(folder.path_join("chart.json"), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(original, " "))
	f.close()
	return true


static func title(song: Dictionary) -> String:
	var said: String = song["chart"]["song"]["title"]
	return Words.t(said) if song.get("origin", "") == "lesson" else said


static func plain(text: String) -> String:
	## For finding and sorting: small letters without their accents, so "beyonce" finds Beyoncé.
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
