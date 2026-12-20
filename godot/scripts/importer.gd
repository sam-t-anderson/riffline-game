## Imports audio files by running the Riffline analysis engine (Python) on them.
##
## Drop any number of files on the window (or pick them): they queue up and are
## analysed one at a time in a background thread while the game stays playable.
## Progress comes from the engine's own output ("[ 58.0%] Detecting key and chords").
## MIDI files, Guitar Pro tabs and scores (MusicXML) come in too: on their own as a song Riffline plays itself,
## or as the exact notes of a song that's already here (add_notes).
## Desktop only: phones add song folders made on a computer instead.
extends Node

const Songs := preload("res://scripts/songs.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Words := preload("res://scripts/words.gd")

signal engine_checked(info: Dictionary)  ## {} when no engine was found
signal progress(file: String, fraction: float, stage: String, queued: int)
signal imported(song_id: String, summary: String)
signal failed(file: String, message: String)
signal notes_ready(song_id: String, result: Dictionary)  ## a song got a file's notes
signal notes_failed(song_id: String, message: String, wrong_song: bool)

const AUDIO_EXTENSIONS := ["mp3", "flac", "wav", "wave", "aif", "aiff", "aifc", "m4a", "aac", "alac", "caf", "dsf",
	"dff", "ogg", "oga", "opus", "wma", "ape", "wv", "tta", "mpc", "ac3", "mka", "webm", "mp4", "mkv", "mov"]
const NOTE_EXTENSIONS := ["mid", "midi", "kar", "gp", "gpx", "gp5", "gp4", "gp3", "musicxml", "mxl", "xml"]  # the same as score.py's
const WRONG_SONG := 3  # the analyser's exit code when a file's notes don't fit the recording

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
var _pid := -1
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
	var probe := Thread.new()
	probe.start(func():
		var found := _find_engine()
		_on_engine_found.call_deferred(found[0], found[1])
		probe.wait_to_finish.call_deferred())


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
	var out := []
	for dir in dirs:
		out.append(dir.path_join(exe))
	return out


static func readable_error(line: String) -> String:
	## "riffline.engine.decode.DecodeError: Decoding .m4a needs ffmpeg" -> "Decoding .m4a needs ffmpeg",
	## and so for "error: There are no notes in x.mid".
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
		var output := []
		var args: Array = command.slice(1) + ["info", "--json"]
		var code := OS.execute(command[0], PackedStringArray(args), output, true)
		if code == 0 and not output.is_empty():
			for line in str(output[0]).split("\n"):
				if not line.strip_edges().begins_with("{"):
					continue  # libraries may print notices before the JSON line
				var info = JSON.parse_string(line.strip_edges())
				if typeof(info) == TYPE_DICTIONARY and info.has("version"):
					return [command, info]
	return [[], {}]


func _on_engine_found(command: Array, info: Dictionary) -> void:
	engine = command
	engine_info = info
	engine_checked.emit(info)
	_next()
	_level_older_songs()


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
	busy = true
	fraction = 0.0
	stage = tr("Starting the analysis engine")
	progress.emit(current.get_file(), fraction, stage, _queue.size())
	_thread = Thread.new()
	_thread.start(_run.bind(engine[0], PackedStringArray(args), out))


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
	_pid = -1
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
	cancel_all()
	if _thread and _thread.is_started():
		_thread.wait_to_finish()
