## Song backgrounds and shareable song packs.
##
## A background is an image (PNG, JPEG, WebP) or a video saved next to the chart as
## background.<ext>; videos are converted to Ogg Theora (what Godot plays) by the
## analysis engine. A song pack (.riffline) is a zip of the song folder: the chart
## (with any fixes), the pad sounds and the background, plus the audio only when the
## player chooses to include it. A pack without audio asks the receiver for their own
## copy of the song, which the engine attaches (riffline attach-audio).
extends RefCounted

const Songs := preload("res://scripts/songs.gd")
const Covers := preload("res://scripts/covers.gd")
const Words := preload("res://scripts/words.gd")
const ChartShape := preload("res://scripts/chart_shape.gd")
const SafeFile := preload("res://scripts/safe_file.gd")

const IMAGE_TYPES := ["png", "jpg", "jpeg", "webp"]
const VIDEO_TYPES := ["ogv", "mp4", "mov", "webm", "mkv", "m4v", "avi"]
const PACK_EXTENSION := "riffline"
const DRAFT := "chart.draft.json"  ## fixes not saved yet (screens/editor.gd)
const AUDIO_FILES := ["mix.ogg", "stems/"]


static func save_chart(song: Dictionary) -> bool:
	return Songs.write_chart(song["folder"], song["chart"])


static func set_background(song: Dictionary, source: String, engine: Array) -> String:
	## Copy (or convert) a picture or video into the song; "" on success, else why not.
	var ext := source.get_extension().to_lower()
	var folder: String = song["folder"]
	remove_background(song)
	var target := ""
	if ext in IMAGE_TYPES:
		target = "background." + ext
		if DirAccess.copy_absolute(source, folder.path_join(target)) != OK:
			return Words.t("Couldn't copy that picture.")
	elif ext == "ogv":
		target = "background.ogv"
		if DirAccess.copy_absolute(source, folder.path_join(target)) != OK:
			return Words.t("Couldn't copy that video.")
	elif ext in VIDEO_TYPES:
		if engine.is_empty():
			return Words.t("Videos need the song analyser to convert them (or use an .ogv video).")
		target = "background.ogv"
		var out := []
		var args: Array = engine.slice(1) + ["video", source, ProjectSettings.globalize_path(folder.path_join(target))]
		if OS.execute(engine[0], PackedStringArray(args), out, true) != 0:
			return Words.t("Couldn't convert that video.")
	else:
		return Words.t("Backgrounds can be pictures (PNG, JPEG, WebP) or videos.")
	song["chart"]["background"] = {"file": target, "kind": "video" if target.ends_with(".ogv") else "image"}
	return "" if save_chart(song) else Words.t("Couldn't save the song.")


static func remove_background(song: Dictionary) -> void:
	var bg: Dictionary = song["chart"].get("background", {})
	if bg.is_empty():
		return
	DirAccess.remove_absolute(String(song["folder"]).path_join(bg["file"]))
	song["chart"].erase("background")
	save_chart(song)


static func background_node(song: Dictionary) -> Control:
	## A full-screen picture or looping silent video for the play screen, or null.
	var bg: Dictionary = song["chart"].get("background", {})
	if bg.is_empty() or not song.get("folder"):
		return null
	var path := String(song["folder"]).path_join(bg["file"])
	if not FileAccess.file_exists(path):
		return null
	if bg["kind"] == "video":
		var video := VideoStreamPlayer.new()
		var stream := VideoStreamTheora.new()
		stream.file = path
		video.stream = stream
		video.loop = true
		video.volume_db = -80.0
		video.expand = true
		video.autoplay = true
		return video
	var image := Image.load_from_file(path)
	if image == null:
		return null
	var rect := TextureRect.new()
	rect.texture = ImageTexture.create_from_image(image)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	return rect


# ---- packs ----------------------------------------------------------------------------------------

static func _files(folder: String, prefix := "") -> Array:
	var out := []
	var dir := DirAccess.open(folder.path_join(prefix))
	if dir == null:
		return out
	for f in dir.get_files():
		out.append(prefix.path_join(f) if prefix != "" else f)
	for d in dir.get_directories():
		out += _files(folder, prefix.path_join(d) if prefix != "" else d)
	return out


static func is_audio_file(name: String) -> bool:
	return name == "mix.ogg" or name.begins_with("stems/")


static func without_lyrics(chart_bytes: PackedByteArray) -> PackedByteArray:
	var chart = JSON.parse_string(chart_bytes.get_string_from_utf8())
	if typeof(chart) != TYPE_DICTIONARY or not chart.get("tracks", {}).has("vocals"):
		return chart_bytes
	chart["tracks"]["vocals"].erase("lyrics")
	chart["tracks"]["vocals"].erase("lyricsSource")
	return JSON.stringify(chart, " ").to_utf8_buffer()


static func export_pack(song: Dictionary, path: String, include_audio: bool) -> String:
	var folder: String = song["folder"]
	var zip := ZIPPacker.new()
	if zip.open(path) != OK:
		return Words.t("Couldn't create %s") % path.get_file()
	for name in _files(folder):
		if name in ["chart.original.json", DRAFT] or SafeFile.is_ours(name) or (is_audio_file(name) and not include_audio):
			continue
		if name in Covers.FILES and not include_audio:
			continue  # the album's artwork isn't the player's to pass on either
		var bytes := FileAccess.get_file_as_bytes(folder.path_join(name))
		if name == "chart.json" and not include_audio:
			bytes = without_lyrics(bytes)  # lyrics, like the recording, travel only with the right to share
		zip.start_file(name)
		zip.write_file(bytes)
		zip.close_file()
	zip.close()
	return ""


static func _remove(folder: String) -> void:
	for name in _files(folder):
		DirAccess.remove_absolute(folder.path_join(name))
	for sub in DirAccess.get_directories_at(folder):
		DirAccess.remove_absolute(folder.path_join(sub))
	DirAccess.remove_absolute(folder)


static func import_pack(path: String) -> Dictionary:
	## Unpack into the library. Returns {"folder", "needs_audio", "error"}.
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		return {"error": Words.t("That isn't a Riffline song pack.")}
	var names := zip.get_files()
	if not "chart.json" in names:
		zip.close()
		return {"error": Words.t("That pack has no chart.")}
	var base := path.get_file().get_basename().to_lower().replace(" ", "-")
	var folder := Songs.library_dir().path_join("%s-%d" % [base, Time.get_unix_time_from_system()])
	var fits := true
	for name in names:
		if name.ends_with("/") or not ChartShape.inside(name):
			continue  # folders, and anything trying to leave the song's folder
		var target := folder.path_join(name)
		DirAccess.make_dir_recursive_absolute(target.get_base_dir())
		fits = fits and SafeFile.write_bytes(target, zip.read_file(name))
	zip.close()
	if not fits or Songs.load_song(folder, "pack").is_empty():
		_remove(folder)
		return {"error": Words.t("There isn't enough room on the disk.") if not fits else Words.t("That pack's chart can't be read.")}
	return {"folder": folder, "needs_audio": not "mix.ogg" in names, "error": ""}
