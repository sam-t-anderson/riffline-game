## End-to-end import check (needs the Python engine installed):
##   godot --headless --path godot --script res://tests/import_check.gd -- --file=PATH [--engine="python -m riffline"]
## Imports PATH through the game's importer, prints its progress, then removes the song again.
extends SceneTree

const ImporterScript := preload("res://scripts/importer.gd")
const Songs := preload("res://scripts/songs.gd")

var importer: Node
var started := 0
var stages := 0


func _initialize() -> void:
	var file := ""
	importer = ImporterScript.new()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--file="):
			file = arg.split("=", true, 1)[1]
		elif arg.begins_with("--engine="):
			importer.custom_command = arg.split("=", true, 1)[1]
	root.add_child(importer)
	importer.engine_checked.connect(func(info):
		print("engine: ", importer.engine, " ", info if not info.is_empty() else "NOT FOUND")
		if info.is_empty():
			quit(2))
	importer.progress.connect(func(f, fraction, stage, waiting):
		stages += 1
		print("  [%3d%%] %s  (%s, %d waiting)" % [roundi(fraction * 100), stage, f, waiting]))
	importer.imported.connect(_on_imported)
	importer.failed.connect(func(f, message):
		print("FAILED %s: %s" % [f, message])
		quit(1))
	started = Time.get_ticks_msec()
	print("queued: ", importer.add_files(PackedStringArray([file, file + ".txt"])))
	importer.check_engine()


func _on_imported(song_id: String, summary: String) -> void:
	var folder := Songs.library_dir().path_join(song_id)
	var song := Songs.load_song(folder, "library")
	print("imported %s in %.0f s: %s" % [song_id, (Time.get_ticks_msec() - started) / 1000.0, summary])
	print("title: %s, instruments: %s, progress updates: %d" % [Songs.title(song), Songs.playable(song), stages])
	importer._remove_dir(ProjectSettings.globalize_path(folder))
	print("cleaned up: ", not DirAccess.dir_exists_absolute(folder))
	quit(0 if not song.is_empty() and stages > 3 else 1)


func _process(_delta: float) -> bool:
	if Time.get_ticks_msec() - started > 300000:
		print("TIMEOUT")
		quit(3)
	return false
