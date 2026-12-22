## The song analyser as a download, for a game that came without it: the build for this computer, or for one with an
## NVIDIA graphics card the build that separates songs on it (a song analysed in about two thirds of the time: 90 s rather
## than 120 for a four-minute song on an RTX 5080; the rest of the analysis runs on the processor either way). Fetched in
## pieces, so a dropped
## connection goes on from the last whole piece; checked against its SHA-256; unpacked into the computer's own app data,
## where the importer finds it (importer.gd bundled_engine_paths). Where the builds are is SOURCE: a folder (a release
## on the web) with manifest.json in it:
##   {"version": "0.1.0", "builds": [{"platform": "windows-x64", "gpu": "", "file": "...zip", "size": 123, "sha256": "..."},
##                                  {"platform": "windows-x64", "gpu": "nvidia", ...}]}
extends Node

const Fetcher := preload("res://scripts/fetcher.gd")
const Words := preload("res://scripts/words.gd")

signal changed  ## the list of builds came, or a download moved on, ended or failed: see `state` and `said`

const SOURCE := ""  ## where the analyser's builds are; empty: none to offer yet (the game then says how to set it up)
const PIECE := 32 * 1024 * 1024  ## bytes asked for at a time
const TRIES := 4  ## times a piece is asked for before giving up

var source := SOURCE  ## (tests set their own)
var piece := PIECE  ## (and smaller pieces)
var builds: Array = []  ## those for this computer, from the manifest; the one for its graphics card first
var state := ""  ## "", "listing", "fetching", "checking", "unpacking", "done", "failed"
var said := ""  ## the latest thing to tell the player
var got := 0  ## bytes so far, of...
var total := 0
var _build := {}
var _http: Node  ## fetcher.gd: can be stopped at once, whatever the connection does
var _part := ""
var _tries := 0
var _task := -1
var _result := ""  ## what the thread found ("" when it went well)


static var install_override := ""  ## (tests: somewhere of their own)


static func install_dir() -> String:
	## Not in a roaming profile (it's large): the computer's own app data.
	if install_override != "":
		return install_override
	var local := OS.get_environment("LOCALAPPDATA") if OS.get_name() == "Windows" else ""
	return local.path_join("Riffline").path_join("riffline-engine") if local != "" else OS.get_user_data_dir().path_join("riffline-engine")


static func platform() -> String:
	match OS.get_name():
		"Windows":
			return "windows-x64"
		"macOS":
			return "macos"
		"Linux", "FreeBSD":
			return "linux-x64"
	return ""


static func graphics_card() -> String:
	## "nvidia" for a card the GPU build can use (RTX, or GTX 16: CUDA 13 needs Turing or newer), else "".
	var vendor := RenderingServer.get_video_adapter_vendor().to_lower()
	var name := RenderingServer.get_video_adapter_name().to_upper()
	if "nvidia" in vendor and ("RTX" in name or "GTX 16" in name):
		return "nvidia"
	return ""


static func choose(manifest: Variant, here: String, card: String) -> Array:
	## The manifest's builds for this computer: the one for its graphics card first, then the plain one.
	if typeof(manifest) != TYPE_DICTIONARY or typeof(manifest.get("builds")) != TYPE_ARRAY:
		return []
	var out := []
	for b in manifest["builds"]:
		if typeof(b) != TYPE_DICTIONARY or not b.has_all(["platform", "file", "size", "sha256"]) or str(b["platform"]) != here:
			continue
		if str(b.get("gpu", "")) != "" and str(b.get("gpu", "")) != card:
			continue
		if "/" in str(b["file"]) or "\\" in str(b["file"]) or ".." in str(b["file"]):
			continue
		out.append(b)
	out.sort_custom(func(a, b): return str(a.get("gpu", "")) > str(b.get("gpu", "")))
	return out


func _ready() -> void:
	_http = Fetcher.new()
	add_child(_http)
	_http.request_completed.connect(_on_response)


func offered() -> bool:
	return source != "" and platform() != ""


func list() -> void:
	## Asks what there is (builds, changed).
	if not offered() or state in ["listing", "fetching", "checking", "unpacking"]:
		return
	_build = {}
	_tell("listing", tr("Looking for the song analyser…"))
	if _http.request(source.path_join("manifest.json")) != OK:
		_tell("failed", tr("Couldn't reach the download."))


func start(build: Dictionary) -> void:
	## Fetches, checks and unpacks `build` (one of `builds`); goes on from where an earlier try stopped.
	if state in ["fetching", "checking", "unpacking"]:
		return
	_build = build
	total = int(build["size"])
	DirAccess.make_dir_recursive_absolute(install_dir().get_base_dir())
	_part = install_dir().get_base_dir().path_join(str(build["file"]) + ".part")
	var note := _part + ".sha256"
	if FileAccess.get_file_as_string(note) != str(build["sha256"]):  # an earlier try at another build: start again
		DirAccess.remove_absolute(_part)
		var f := FileAccess.open(note, FileAccess.WRITE)
		if f:
			f.store_string(str(build["sha256"]))
	got = FileAccess.get_size(_part) if FileAccess.file_exists(_part) else 0
	_tries = 0
	_tell("fetching", "")
	_next_piece()


func cancel() -> void:
	## Stops (what's fetched so far is kept for next time).
	if state == "fetching":
		_http.cancel_request()
		_tell("", tr("Stopped. It goes on from there next time."))


func _next_piece() -> void:
	if got >= total:
		_check()
		return
	var to := mini(got + piece, total) - 1
	var headers := PackedStringArray(["Range: bytes=%d-%d" % [got, to]])
	if _http.request(source.path_join(str(_build["file"])), headers) != OK:
		_tell("failed", tr("Couldn't reach the download."))


func _on_response(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if state == "listing":
		if result != HTTPRequest.RESULT_SUCCESS or code != 200:
			_tell("failed", tr("Couldn't reach the download."))
			return
		builds = choose(JSON.parse_string(body.get_string_from_utf8()), platform(), graphics_card())
		_tell("", tr("There's no song analyser to download for this computer yet.") if builds.is_empty() else "")
		return
	if state != "fetching":
		return
	var whole := code == 200 and got == 0 and body.size() == total  # (a server that sends it all at once)
	if result != HTTPRequest.RESULT_SUCCESS or not (code == 206 or whole) or body.is_empty():
		_tries += 1
		if _tries < TRIES:
			get_tree().create_timer(2.0 * _tries).timeout.connect(_next_piece)
			return
		_tell("failed", tr("The download stopped. It goes on from there next time."))
		return
	_tries = 0
	var f := FileAccess.open(_part, FileAccess.READ_WRITE if FileAccess.file_exists(_part) else FileAccess.WRITE)
	if f == null:
		_tell("failed", tr("Couldn't save the download: is the disk full?"))
		return
	f.seek_end()
	f.store_buffer(body)
	f.close()
	got += body.size()
	changed.emit()
	_next_piece()


func _check() -> void:
	## On a thread: the SHA-256 of what came, then unpacking it (a few seconds each for a gigabyte).
	_tell("checking", tr("Checking the download…"))
	var part := _part
	var want := str(_build["sha256"]).to_lower()
	var to := install_dir()
	_task = WorkerThreadPool.add_task(func(): _result = _verify_and_unpack(part, want, to))


func _process(_delta: float) -> void:
	if _task < 0 or not WorkerThreadPool.is_task_completed(_task):
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	if _result == "":
		DirAccess.remove_absolute(_part)
		DirAccess.remove_absolute(_part + ".sha256")
		_tell("done", tr("The song analyser is ready."))
	else:
		_tell("failed", _result)


static func _verify_and_unpack(part: String, want: String, to: String) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	var f := FileAccess.open(part, FileAccess.READ)
	if f == null:
		return Words.t("Couldn't read the download.")
	while not f.eof_reached():
		hash.update(f.get_buffer(8 * 1024 * 1024))
	f.close()
	if hash.finish().hex_encode() != want:
		DirAccess.remove_absolute(part)  # (not what was meant to come: it's fetched again from the start)
		return Words.t("The download wasn't right, so it was thrown away. Try again.")
	var zip := ZIPReader.new()
	if zip.open(part) != OK:
		return Words.t("Couldn't read the download.")
	var fresh := to + ".new"
	_remove_tree(fresh)
	for name in zip.get_files():
		if name.begins_with("/") or ".." in name.split("/") or ":" in name:  # (nothing may land outside the folder)
			zip.close()
			_remove_tree(fresh)
			return Words.t("The download wasn't right, so it was thrown away. Try again.")
		var path := fresh.path_join(name)
		if name.ends_with("/"):
			DirAccess.make_dir_recursive_absolute(path)
			continue
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var out := FileAccess.open(path, FileAccess.WRITE)
		if out == null:
			zip.close()
			_remove_tree(fresh)
			return Words.t("Couldn't save the download: is the disk full?")
		out.store_buffer(zip.read_file(name))
		out.close()
	zip.close()
	if DirAccess.dir_exists_absolute(to):  # the one before goes once the new one is in place
		if DirAccess.rename_absolute(to, to + ".old") != OK:
			_remove_tree(fresh)
			return Words.t("The song analyser that's there is in use. Close what uses it and try again.")
	if DirAccess.rename_absolute(fresh, to) != OK:
		DirAccess.rename_absolute(to + ".old", to)
		_remove_tree(fresh)
		return Words.t("Couldn't save the download: is the disk full?")
	_remove_tree(to + ".old")
	return ""


static func _remove_tree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.include_hidden = true  # (a name with a dot in front is hidden everywhere but on Windows)
	for f in dir.get_files():
		DirAccess.remove_absolute(path.path_join(f))
	for sub in dir.get_directories():
		_remove_tree(path.path_join(sub))
	DirAccess.remove_absolute(path)


func _tell(new_state: String, text: String) -> void:
	state = new_state
	said = text
	changed.emit()


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
