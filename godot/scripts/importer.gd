## Imports audio files by running the Riffline analysis engine (Python) on them.
##
## Drop any number of files on the window (or pick them): they queue up and are
## analysed one at a time in a background thread while the game stays playable.
## Progress comes from the engine's own output ("[ 58.0%] Detecting key and chords").
## MIDI files, Guitar Pro tabs and scores (MusicXML) come in too: on their own as a song Riffline plays itself,
## or as the exact notes of a song that's already here (add_notes).
## Desktop only: phones add song folders made on a computer instead.
extends Node

const EngineDownload := preload("res://scripts/engine_download.gd")
const Songs := preload("res://scripts/songs.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Words := preload("res://scripts/words.gd")
const SafeFile := preload("res://scripts/safe_file.gd")
const ChartShape := preload("res://scripts/chart_shape.gd")
const Shape := preload("res://scripts/shape.gd")

signal engine_checked(info: Dictionary)  ## {} when no engine was found
signal progress(file: String, fraction: float, stage: String, queued: int)
signal imported(song_id: String, summary: String)
signal failed(file: String, message: String)
signal notes_ready(song_id: String, result: Dictionary)  ## a song got a file's notes
signal left_over(files: Array)  ## files that were waiting when the game was last closed, or went down
signal notes_failed(song_id: String, message: String, wrong_song: bool)

const AUDIO_EXTENSIONS := ["mp3", "flac", "wav", "wave", "aif", "aiff", "aifc", "m4a", "aac", "alac", "caf", "dsf",
	"dff", "ogg", "oga", "opus", "wma", "ape", "wv", "tta", "mpc", "ac3", "mka", "webm", "mp4", "mkv", "mov"]
const NOTE_EXTENSIONS := ["mid", "midi", "kar", "gp", "gpx", "gp5", "gp4", "gp3", "musicxml", "mxl", "xml"]  # the same as score.py's
const WRONG_SONG := 3  # the analyser's exit code when a file's notes don't fit the recording

var _probe_again := false  ## the command changed while looking for the analyser
var engine: Array = []  ## command + leading args, e.g. ["riffline"] or ["py", "-m", "riffline"]
var engine_info := {}
var custom_command := ""  ## from Settings; tried first
var busy := false
var current := ""
var fraction := 0.0
var stage := ""
var notes_for := ""  ## the song getting a file's notes just now, if that's what's being done
var _queue := []  ## files to import, and {"file", "folder", "use"} for notes to line up
var _thread: Thread
var _out := ""  ## the folder the song being imported goes into
var _pid := -1
var _probe: Thread  ## looks for the engine...
var _probe_pid := -1  ## ...and the program it's asking
var _probe_since := 0  ## (ms)
var _ended := -1  ## the program that was told to stop, so it's told once
const ASKING := 120000  ## ms a program gets to say whether it's the analyser: the wrong command may open one that never ends
var _closing := false
var remembers := false  ## writes down what's being imported (not in tests and for screenshots)
var _written_down := 0  ## when (ms)
var _left: Array = []  ## files left over from last time, until the player has said what to do with them
var waiting_file := "user://importing.json"  ## {"files", "folder"}, written again every `still_here` seconds while it lasts
var still_here := 15.0
const ROOM := 400 * 1024 * 1024  ## bytes free on the disk for an import to begin
var _levelling := false
var _level_pid := -1


func supported() -> bool:
	return OS.has_feature("pc")


func is_audio(path: String) -> bool:
	return path.get_extension().to_lower() in AUDIO_EXTENSIONS


static func is_notes(path: String) -> bool:
	return path.get_extension().to_lower() in NOTE_EXTENSIONS


func check_engine() -> void:
	## Finds the engine in the background; emits engine_checked.
	if not supported():
		engine_checked.emit({})
		return
	# On a PC with Windows' Python manager but no Python, merely asking for `py` downloads one. Not for this.
	OS.set_environment("PYTHON_MANAGER_AUTOMATIC_INSTALL", "false")
	if _probe:
		_probe_again = true  # (what that search finds is for the command it started with)
		return
	_probe = Thread.new()
	_probe.start(func(): _probed.call_deferred(_find_engine()))


func searching() -> bool:
	## Whether the engine is still being looked for: at the start that takes a few seconds, and songs added meanwhile wait.
	return _probe != null


func _probed(found: Array) -> void:
	if _probe == null:  # the game is closing
		return
	_probe.wait_to_finish()
	_probe = null
	if _probe_again:  # the command was changed meanwhile: look again for that
		_probe_again = false
		check_engine()
		return
	_on_engine_found(found[0], found[1])


func _candidates() -> Array:
	var list := []
	var custom := split_command(custom_command)
	if not custom.is_empty():
		list.append(custom)
	# A release build ships the analyser beside the game, so players need no Python.
	for path in bundled_engine_paths():
		if FileAccess.file_exists(path):
			list.append([path])
	list.append(["riffline-engine"])
	list.append(["riffline"])
	if OS.get_name() == "Windows":
		list.append(["py", "-m", "riffline"])
	list.append(["python3", "-m", "riffline"])
	list.append(["python", "-m", "riffline"])
	return list


static func bundled_engine_paths() -> Array:
	## Where a shipped riffline-engine can be, most specific first.
	var exe := "riffline-engine.exe" if OS.get_name() == "Windows" else "riffline-engine"
	var game_dir := OS.get_executable_path().get_base_dir()
	var dirs := [game_dir.path_join("riffline-engine"), game_dir]
	if OS.get_name() == "macOS":  # Riffline.app/Contents/MacOS/Riffline -> Contents/Resources
		dirs.push_front(game_dir.get_base_dir().path_join("Resources/riffline-engine"))
	if OS.has_feature("editor"):  # running from the Godot editor: the repo's dist/ folder
		dirs.append(ProjectSettings.globalize_path("res://").path_join("../dist/riffline-engine").simplify_path())
	if EngineDownload.preferred():  # downloaded in the game (engine_download.gd)
		dirs.push_front(EngineDownload.install_dir())
	else:
		dirs.append(EngineDownload.install_dir())
	var out := []
	for dir in dirs:
		out.append(dir.path_join(exe))
	return out


static func readable_error(line: String) -> String:
	## "riffline.engine.decode.DecodeError: Decoding .m4a needs ffmpeg" -> "Decoding .m4a needs ffmpeg",
	## and so for "error: There are no notes in x.mid".
	if "No space left on device" in line or "[Errno 28]" in line:
		return Words.t("There isn't enough room on the disk.")
	var m := RegEx.create_from_string("^(?:[A-Za-z_][\\w.]*(?:Error|Exception)|error): (.+)$").search(line.strip_edges())
	return m.get_string(1) if m else line.strip_edges()


static func split_command(text: String) -> Array:
	## "C:/Program Files/Python/python.exe" -m riffline  ->  [path, "-m", "riffline"].
	## Quotes group words; an unquoted path with spaces works when it ends in .exe.
	var words := []
	var word := ""
	var quoted := false
	var has_word := false
	for ch in text.strip_edges():
		if ch == "\"":
			quoted = not quoted
			has_word = true
		elif ch == " " and not quoted:
			if has_word:
				words.append(word)
			word = ""
			has_word = false
		else:
			word += ch
			has_word = true
	if has_word:
		words.append(word)
	# Unquoted "C:/Program Files/x/python.exe -m riffline": rejoin up to the .exe.
	for i in words.size():
		if words[i].to_lower().ends_with(".exe") and i > 0 and not FileAccess.file_exists(words[0]):
			return [" ".join(words.slice(0, i + 1))] + words.slice(i + 1)
	return words


func _find_engine() -> Array:
	for command in _candidates():
		if _closing or _probe_again:
			break
		for line in _ask(command, ["info", "--json"]):
			if not line.begins_with("{"):
				continue  # libraries may print notices before the JSON line
			var info = JSON.parse_string(line)
			if typeof(info) == TYPE_DICTIONARY and info.has("version"):
				return [command, info]
	return [[], {}]


func _ask(command: Array, args: Array) -> Array:
	## What a program says, line by line; nothing if it fails, or isn't there. Closing the game ends it.
	var pipe := OS.execute_with_pipe(command[0], PackedStringArray(command.slice(1) + args))
	if pipe.is_empty():
		return []
	_probe_since = Time.get_ticks_msec()
	_probe_pid = pipe["pid"]
	var drain := Thread.new()
	drain.start(_tail_lines.bind(pipe["stderr"]))
	var said := _tail_lines(pipe["stdio"])
	drain.wait_to_finish()
	while OS.is_process_running(_probe_pid):
		OS.delay_msec(10)
	var code := OS.get_process_exit_code(_probe_pid)
	_probe_pid = -1
	return said if code == 0 else []


func _on_engine_found(command: Array, info: Dictionary) -> void:
	engine = command
	engine_info = info
	engine_checked.emit(info)
	_look_for_left_over()
	_next()
	_level_older_songs()


func _look_for_left_over() -> void:
	if not remembers or engine.is_empty() or not _left.is_empty() or not FileAccess.file_exists(waiting_file):
		return
	var waiting: Variant = SafeFile.read_json(waiting_file, func(v): return Shape.fit({"files": [""], "folder": ""}, v) != null, [])
	if waiting == null:
		return
	_left = waiting["files"].filter(func(f): return FileAccess.file_exists(f))
	var stamp := FileAccess.get_modified_time(waiting_file)
	if Time.get_unix_time_from_system() - stamp < still_here * 2.0:  # just now: maybe another Riffline is at it
		var since := Time.get_ticks_msec()
		await get_tree().create_timer(still_here * 2.0).timeout
		if _written_down < since and (not FileAccess.file_exists(waiting_file) or FileAccess.get_modified_time(waiting_file) != stamp):
			_left = []
			return
	# What was half done has no chart yet, so it isn't a song.
	var half := Songs.library_dir().path_join(waiting["folder"])
	if ChartShape.inside(waiting["folder"]) and not SafeFile.exists(half.path_join("chart.json")):
		_remove_dir(half)
	if _left.is_empty():
		_write_down()
	else:
		left_over.emit(_left)


func forget() -> void:
	## What was left over isn't wanted any more.
	_left = []
	_write_down()


func _nothing_waits() -> void:
	if FileAccess.file_exists(waiting_file):
		DirAccess.remove_absolute(waiting_file)


func _write_down() -> void:
	## What's being imported and what comes after, for the next start if this one doesn't get there.
	_written_down = Time.get_ticks_msec()
	if not remembers or _closing:
		return
	var files := _queue.filter(func(f): return f is String)
	if current != "" and notes_for == "":
		files.push_front(current)
	files.append_array(_left.filter(func(f): return not f in files))
	if files.is_empty():
		_nothing_waits()
	else:
		SafeFile.write(waiting_file, JSON.stringify({"files": files, "folder": _out.get_file()}))


func waiting() -> int:
	## How many files wait to be imported.
	return _queue.size()


func _process(_delta: float) -> void:
	if _probe_pid > 0 and _probe_pid != _ended and (_probe_again or Time.get_ticks_msec() - _probe_since > ASKING):
		_ended = _probe_pid
		OS.kill(_ended)
	if busy and Time.get_ticks_msec() - _written_down > still_here * 1000.0:
		_write_down()


func _level_older_songs() -> void:
	## Songs imported before the game evened out volumes have no loudness noted: the analyser adds
	## it in the background, about a second a song, once per session.
	if engine.is_empty() or _levelling:
		return
	var missing := Songs.list_songs().filter(func(s): return s["origin"] == "library" and not s["chart"]["audio"].get("loudness"))
	if missing.is_empty():
		return
	_levelling = true
	var args: Array = engine.slice(1) + ["loudness", ProjectSettings.globalize_path(Songs.library_dir())]
	_level_pid = OS.create_process(engine[0], PackedStringArray(args))


func add_files(paths: PackedStringArray) -> int:
	## Queues the audio files, MIDI files, tabs and scores among `paths`; returns how many were added.
	## A score with the name of a recording beside it isn't another song: the analyser finds it.
	var added := 0
	var recordings := {}
	for path in paths:
		if is_audio(path):
			recordings[path.get_basename()] = true
	for path in paths:
		var fits := is_audio(path) or is_notes(path) and not recordings.has(path.get_basename())
		if fits and not path in _queue and path != current:
			_queue.append(path)
			added += 1
	if added and not engine.is_empty():
		_next()
	if added:
		_write_down()
	return added


func add_notes(folder: String, file: String, use: Dictionary) -> void:
	## Gives a song the notes of a MIDI file or score. `use`: {"guitar": [2], "keys": [0, 1]}.
	_queue.append({"file": file, "folder": ProjectSettings.globalize_path(folder), "use": use})
	_next()


static func notes_args(job: Dictionary) -> Array:
	var args := ["notes", job["file"], job["folder"]]
	for name in job["use"]:
		args += ["--use", "%s=%s" % [name, "+".join(job["use"][name].map(func(n): return str(int(n))))]]
	return args


func queued() -> int:
	return _queue.size()


func _next() -> void:
	if busy or _queue.is_empty() or engine.is_empty():
		return
	var next = _queue.pop_front()
	if next is Dictionary:
		current = next["file"]
		notes_for = String(next["folder"]).get_file()
		_start(engine.slice(1) + notes_args(next), next["folder"])
		return
	current = next
	var out := ProjectSettings.globalize_path(Songs.library_dir()).path_join(
		"%s-%d" % [slug(current.get_file().get_basename()), Time.get_unix_time_from_system()])
	_start(engine.slice(1) + ["analyze", current, "-o", out], out)  # (its name is in its tags, or its file's name)


func _start(args: Array, out: String) -> void:
	if notes_for == "" and room_left() < ROOM:  # (notes for a song already in: a chart, a few hundred KB)
		_finish.call_deferred(false, out, tr("There isn't enough room on the disk. An import needs 400 MB."))
		busy = true
		return
	busy = true
	_out = out
	_write_down()
	fraction = 0.0
	stage = tr("Starting the analysis engine")
	progress.emit(current.get_file(), fraction, stage, _queue.size())
	_thread = Thread.new()
	_thread.start(_run.bind(engine[0], PackedStringArray(args), out))


static func room_left() -> int:
	## Bytes free where the songs are.
	var dir := DirAccess.open(Songs.library_dir())
	var room := dir.get_space_left() if dir else 0
	return room if room > 0 else ROOM  # (it can't be told everywhere)


static func slug(text: String) -> String:
	## "The Band - My Song!" -> "the-band-my-song"
	var out := ""
	for ch in Songs.plain(text):
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
		elif not out.ends_with("-") and out != "":
			out += "-"
	out = out.trim_suffix("-")
	return out.left(48) if out != "" else "song"


static func file_name(text: String) -> String:
	## The same for a file the player saves, in any alphabet: "Żółć: 夜明けの歌" -> "żółć-夜明けの歌"
	var out := ""
	for ch in text.to_lower():
		var c := ch.unicode_at(0)
		var letter := c > 0xBF and not (c >= 0x2000 and c <= 0x2E7F) and not (c >= 0x3000 and c <= 0x3004) and not (c >= 0x3008 and c <= 0x3020) \
			and not (c >= 0xFF00 and c <= 0xFF0F) and c < 0x1F000 and c != 0xD7 and c != 0xF7
		if letter or (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
		elif not out.ends_with("-") and out != "":
			out += "-"
	out = out.left(48).trim_suffix("-")
	return out if out != "" else "song"


func _run(command: String, args: PackedStringArray, out: String) -> void:
	var pipe := OS.execute_with_pipe(command, args)
	if pipe.is_empty():
		_finish.call_deferred(false, out, tr("Could not start the analysis engine"), -1, "")
		return
	_pid = pipe["pid"]
	# Drain error output on its own thread so a chatty engine can't fill the pipe and stall.
	var drain := Thread.new()
	drain.start(_tail_lines.bind(pipe["stderr"]))
	var stdio: FileAccess = pipe["stdio"]
	var tail := []
	var regex := RegEx.create_from_string("^\\[\\s*([0-9.]+)%\\]\\s*(.*)$")
	while stdio.is_open() and stdio.get_error() == OK:
		var line := stdio.get_line()
		if line.is_empty() and stdio.eof_reached():
			break
		var m := regex.search(line.strip_edges())
		if m:
			_report.call_deferred(float(m.get_string(1)) / 100.0, m.get_string(2))
		elif line.strip_edges() != "":
			tail.append(line.strip_edges())
			tail = tail.slice(-6)
	while OS.is_process_running(_pid):
		OS.delay_msec(50)
	var code := OS.get_process_exit_code(_pid)
	var errors: Array = drain.wait_to_finish()
	var message := ""
	for line in errors:
		if not "warn" in line.to_lower():
			message = readable_error(line)  # the last real error line
	if message == "" and not tail.is_empty():
		message = tail[-1]
	_finish.call_deferred(code == 0 and FileAccess.file_exists(out.path_join("chart.json")), out, message, code,
		tail[-1] if not tail.is_empty() else "")


static func _tail_lines(f: FileAccess) -> Array:
	var lines := []
	while f and f.is_open() and f.get_error() == OK:
		var line := f.get_line()
		if line.is_empty() and f.eof_reached():
			break
		if line.strip_edges() != "":
			lines.append(line.strip_edges())
			if lines.size() > 40:
				lines.pop_front()
	return lines


func _report(value: float, text: String) -> void:
	fraction = value
	stage = text
	progress.emit(current.get_file(), fraction, stage, _queue.size())


func _finish(ok: bool, out: String, message: String, code := 0, last := "") -> void:
	if _thread:
		_thread.wait_to_finish()
		_thread = null
	var file := current
	busy = false
	current = ""
	_out = ""
	_pid = -1
	_write_down()
	if notes_for != "":  # (a song that's already here: whatever happened, it stays)
		var song_id := notes_for
		notes_for = ""
		var result = JSON.parse_string(last) if ok else null
		if result is Dictionary:
			notes_ready.emit(song_id, result)
		else:
			notes_failed.emit(song_id, message if message != "" else tr("The analysis failed"), code == WRONG_SONG)
		_next()
		return
	if ok:
		var song := Songs.load_song(out, "library")
		imported.emit(out.get_file(), summarize(song))
	else:
		_remove_dir(out)
		failed.emit(file.get_file(), message if message != "" else tr("The analysis failed"))
	_next()


func _remove_dir(path: String) -> void:
	## A failed import leaves no half-written song behind.
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.include_hidden = true  # (a name with a dot in front is hidden everywhere but on Windows)
	for f in dir.get_files():
		DirAccess.remove_absolute(path.path_join(f))
	for sub in dir.get_directories():
		_remove_dir(path.path_join(sub))
	DirAccess.remove_absolute(path)


func cancel_all() -> void:
	_queue.clear()
	if _pid > 0 and OS.is_process_running(_pid):
		OS.kill(_pid)


static func summarize(song: Dictionary) -> String:
	## "E♭ minor · 89 BPM · Bass: Drop C♯ · Guitar: Drop C♯"
	if song.is_empty():
		return ""
	var chart: Dictionary = song["chart"]
	var parts := [Words.key(chart["key"]["name"]), Words.t("%d BPM") % roundi(chart["tempo"]["bpm"])]
	for inst in ["guitar", "bass"]:
		var t := Songs.track(song, inst)
		if t.has("tuning"):
			parts.append("%s: %s" % [Instruments.name_of(inst), t["tuning"]["name"]])
	return "  ·  ".join(parts)


func _exit_tree() -> void:
	_closing = true
	if _probe:  # still looking for the engine, which can take seconds the first time
		if _probe_pid > 0 and OS.is_process_running(_probe_pid):
			OS.kill(_probe_pid)
		_probe.wait_to_finish()
		_probe = null
	cancel_all()
	if _thread and _thread.is_started():
		_thread.wait_to_finish()
