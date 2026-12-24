## The song analyser as a download, for a game that came without it: the build for this computer, or for one with an
## NVIDIA graphics card the build that separates songs on it (a song analysed in about two thirds of the time: 90 s rather
## than 120 for a four-minute song on an RTX 5080; the rest of the analysis runs on the processor either way). Fetched in
## pieces, so a dropped connection goes on from the last whole piece; checked against its SHA-256; unpacked into the
## computer's own app data, where the importer finds it (importer.gd bundled_engine_paths). Where the builds are is
## SOURCE: a folder (a release on the web) with manifest.json in it (scripts/package_engine.py makes it, and says what
## MANIFEST has to be for it):
##   {"version": "0.1.2", "builds": [{"platform": "windows-x64", "gpu": "", "file": "...zip", "size": 1, "unpacked": 2, "sha256": "..."},
##     {"platform": "windows-x64", "gpu": "nvidia", ..., "terms": {"file": "nvidia-terms.txt", "size": 1, "sha256": "..."},
##      "also": [{"name": "nvidia-cublas 13.4.1.3", "url": "https://files.pythonhosted.org/...whl", "size": 1, "sha256": "..."}, ...]}]}
## NVIDIA's libraries aren't in the build: they're NVIDIA's to give out, on its terms. The game shows those (terms_ready),
## and once the player has accepted them fetches the packages NVIDIA publishes on pypi.org and puts their libraries in place.
extends Node

const Fetcher := preload("res://scripts/fetcher.gd")
const Words := preload("res://scripts/words.gd")

signal changed  ## the list of builds came, or a download moved on, ended or failed: see `state` and `said`
signal terms_ready(build: Dictionary, text: String)  ## to be accepted (accept()) before `build` is fetched

const SOURCE := "https://github.com/sam-t-anderson/riffline-game/releases/download/analyser-0.1.2"  ## where the analyser's builds are ("": none to offer)
const MANIFEST := "5050fd3bbe3f59fa573396b0aabe6c04d4ea679a6071398e7980f6e940fa6e0e"  ## the SHA-256 of the manifest.json there: every other checksum is in it, so nothing can be put in the builds' place
const PIECE := 32 * 1024 * 1024  ## bytes asked for at a time
const TRIES := 4  ## times a piece is asked for before giving up
const PROGRAMS := ["riffline-engine", "ffmpeg", "ffprobe"]  ## in the download, on Linux and macOS
const NOTE := "download.json"  ## in the analyser's folder: which download it is
const SOLID := ["exe", "dll", "pyd", "dylib", "bin", "pt", "pth", "th", "onnx", "npz", "zip", "json", "yaml"]  ## files that are never empty
const LEFT_OVER := 3600  ## seconds after which a folder somebody was unpacking into is a leftover
const START_TIME := 120000  ## ms a new analyser gets to answer before it takes the place of one that's there

static var source := SOURCE  ## (tests set their own)
static var manifest_sum := MANIFEST  ## (tests: "" for theirs)
static var tries_out := true  ## (tests: their analysers aren't programs)
static var also_from := ["https://files.pythonhosted.org/"]  ## where other people's packages may come from: pypi.org's files
var piece := PIECE  ## (tests: smaller pieces)
var terms_accepted := ""  ## the SHA-256 of the terms the player has accepted (settings "nvidia_terms")
var builds: Array = []  ## those for this computer, from the manifest; the one for its graphics card first
var state := ""  ## "", "listing", "terms", "fetching", "checking", "done", "failed"
var said := ""  ## the latest thing to tell the player
var got := 0  ## bytes so far, of...
var total := 0
var _build := {}
var _http: Node  ## fetcher.gd: can be stopped at once, whatever the connection does
var _files: Array = []  ## what `_build` is made of: {url, part (where it's kept meanwhile), size, sha256, have}
var _tries := 0
var _round := 0  ## (a piece waiting to be asked for again belongs to this start, not one before)
var _task := -1
var _result := ""  ## what the thread found ("" when it went well)
var _halt := [false]  ## told to the thread when the game closes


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
		if not _plain(str(b["file"])) or (b.has("terms") and not _entry_fits(b["terms"], "file")) or not _also_fits(b):
			continue
		out.append(b)
	out.sort_custom(func(a, b): return str(a.get("gpu", "")) > str(b.get("gpu", "")))
	return out


static func _plain(file: String) -> bool:
	return file != "" and not ("/" in file or "\\" in file or ".." in file or ":" in file)


static func _entry_fits(e: Variant, where: String) -> bool:
	return typeof(e) == TYPE_DICTIONARY and e.has_all([where, "size", "sha256"]) and (where != "file" or _plain(str(e["file"])))


static func _also_fits(b: Dictionary) -> bool:
	## Other people's packages: only from pypi.org's files, and only with terms to accept first.
	if not b.has("also"):
		return true
	if typeof(b["also"]) != TYPE_ARRAY or not b.has("terms"):
		return false
	for e in b["also"]:
		if not _entry_fits(e, "url") or not also_from.any(func(from): return str(e["url"]).begins_with(from)) \
				or not _plain(str(e["url"]).get_file()):
			return false
	return true


static func size_of(build: Dictionary) -> int:
	## Bytes to fetch in all.
	var bytes := int(build["size"])
	for e in build.get("also", []):
		bytes += int(e["size"])
	return bytes


static func installed() -> Dictionary:
	## Which download is in place: {file, gpu, sha256, source}; {} for none.
	var note: Variant = JSON.parse_string(FileAccess.get_file_as_string(install_dir().path_join(NOTE))) \
		if FileAccess.file_exists(install_dir().path_join(NOTE)) else null
	return note if typeof(note) == TYPE_DICTIONARY else {}


static func preferred() -> bool:
	## Whether the one downloaded goes before one that came with the game: it's for the graphics card, and of the release
	## this game goes with (a newer game's own analyser goes before an older download).
	var note := installed()
	return str(note.get("gpu", "")) != "" and str(note.get("source", "")) == source


static func runs(engine: Array) -> bool:
	## Whether that analyser (importer.gd `engine`) is the one downloaded.
	return not engine.is_empty() and str(engine[0]).get_base_dir().simplify_path() == install_dir().simplify_path()


static func outdated(engine: Array) -> bool:
	## The one downloaded is in use, and it's from a release before the one this game goes with.
	return runs(engine) and str(installed().get("source", "")) != source


func _ready() -> void:
	_http = Fetcher.new()
	add_child(_http)
	_http.request_completed.connect(_on_response)


func offered() -> bool:
	return source != "" and platform() != ""


func busy() -> bool:
	return state in ["listing", "terms", "fetching", "checking"]


func list() -> void:
	## Asks what there is (builds, changed).
	if not offered() or busy():
		return
	_build = {}
	_tell("listing", tr("Looking for the song analyser…"))
	if _http.request(source.path_join("manifest.json")) != OK:
		_tell("failed", tr("Couldn't reach the download."))


func start(build: Dictionary) -> void:
	## Fetches, checks and unpacks `build` (one of `builds`); goes on from where an earlier try stopped. One with terms
	## the player hasn't accepted yet: only those are fetched, for terms_ready.
	if busy():
		return
	_build = build
	_tries = 0
	if build.has("terms") and terms_accepted != str(build["terms"]["sha256"]):
		_tell("terms", tr("Getting NVIDIA's terms…"))
		if _http.request(source.path_join(str(build["terms"]["file"]))) != OK:
			_tell("failed", tr("Couldn't reach the download."))
		return
	var folder := install_dir().get_base_dir()
	DirAccess.make_dir_recursive_absolute(folder)
	_files = [_file(source.path_join(str(build["file"])), build, folder)]
	for e in build.get("also", []):
		_files.append(_file(str(e["url"]), e, folder))
	total = size_of(build)
	got = 0
	for f in _files:
		got += f["have"]
	var dir := DirAccess.open(folder)
	var room := dir.get_space_left() if dir else 0
	var need := total - got + int(build.get("unpacked", 0))
	if room > 0 and room < need:  # (it can't be told everywhere)
		_tell("failed", tr("There isn't enough room on the disk: this needs %s.") % String.humanize_size(need))
		return
	_round += 1
	_tell("fetching", "")
	_next_piece()


func accept(build: Dictionary) -> void:
	## The player accepted the build's terms: fetch it.
	terms_accepted = str(build["terms"]["sha256"])
	start(build)


func cancel() -> void:
	## Stops (what's fetched so far is kept for next time).
	if state == "fetching":
		_http.cancel_request()
		_round += 1
		_tell("", tr("Stopped. It goes on from there next time."))


static func _file(url: String, e: Dictionary, folder: String) -> Dictionary:
	## One file to fetch, with how much of it an earlier try left.
	var part := folder.path_join(url.get_file() + ".part")
	var note := part + ".sha256"
	var have := FileAccess.get_size(part) if FileAccess.file_exists(part) else 0
	if have > int(e["size"]) or not FileAccess.file_exists(note) or FileAccess.get_file_as_string(note) != str(e["sha256"]):
		DirAccess.remove_absolute(part)  # an earlier try at another build: start again
		have = 0
		var f := FileAccess.open(note, FileAccess.WRITE)
		if f:
			f.store_string(str(e["sha256"]))
	return {"url": url, "part": part, "size": int(e["size"]), "sha256": str(e["sha256"]).to_lower(), "have": have}


func _under_way() -> Dictionary:
	## The first file not all here yet; {} when they all are.
	for f in _files:
		if f["have"] < f["size"]:
			return f
	return {}


func _next_piece() -> void:
	var f := _under_way()
	if f.is_empty():
		_check()
		return
	var to := mini(f["have"] + piece, f["size"]) - 1
	if _http.request(f["url"], PackedStringArray(["Range: bytes=%d-%d" % [f["have"], to]])) != OK:
		_tell("failed", tr("Couldn't reach the download."))


func _on_response(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var came := result == HTTPRequest.RESULT_SUCCESS
	if state == "listing":
		if not came or code != 200:
			_tell("failed", tr("Couldn't reach the download."))
			return
		if manifest_sum != "" and _sha256(body) != manifest_sum:
			_tell("failed", tr("The download wasn't right, so it was thrown away. Try again."))
			return
		builds = choose(JSON.parse_string(body.get_string_from_utf8()), platform(), graphics_card())
		_tell("", tr("There's no song analyser to download for this computer yet.") if builds.is_empty() else "")
		return
	if state == "terms":
		if not came or code != 200 or _sha256(body) != str(_build["terms"]["sha256"]).to_lower():
			_tell("failed", tr("Couldn't reach the download."))
			return
		_tell("", "")
		terms_ready.emit(_build, body.get_string_from_utf8())
		return
	if state != "fetching":
		return
	var f := _under_way()
	var whole: bool = code == 200 and f["have"] == 0 and body.size() == f["size"]  # (a server that sends it all at once)
	if not came or not (code == 206 or whole) or body.is_empty() or f["have"] + body.size() > f["size"]:
		_tries += 1
		if _tries < TRIES:
			var of := _round
			get_tree().create_timer(2.0 * _tries).timeout.connect(func():
				if state == "fetching" and of == _round:  # (not stopped meanwhile)
					_next_piece())
			return
		_tell("failed", tr("The download stopped. It goes on from there next time."))
		return
	_tries = 0
	if (FileAccess.get_size(f["part"]) if FileAccess.file_exists(f["part"]) else 0) != f["have"]:
		_tell("failed", tr("Something else changed the download, maybe another Riffline that's open. Close that one and try again."))
		return
	var out := FileAccess.open(f["part"], FileAccess.READ_WRITE if FileAccess.file_exists(f["part"]) else FileAccess.WRITE)
	if out:
		out.seek_end()
		out.store_buffer(body)
		out.flush()
	if out == null or out.get_error() != OK:
		_tell("failed", tr("Couldn't save the download: is the disk full?"))
		return
	out.close()
	f["have"] += body.size()
	got += body.size()
	changed.emit()
	_next_piece()


func _check() -> void:
	## On a thread: the SHA-256 of what came, then unpacking it (a few seconds each for a gigabyte).
	_tell("checking", tr("Checking the download…"))
	var files := _files.duplicate(true)
	var to := install_dir()
	var note := {"file": _build["file"], "gpu": str(_build.get("gpu", "")), "sha256": str(_build["sha256"]), "source": source}
	_halt = [false]
	var halt := _halt
	_task = WorkerThreadPool.add_task(func(): _result = _verify_and_unpack(files, note, to, halt))


func _process(_delta: float) -> void:
	if _task < 0 or not WorkerThreadPool.is_task_completed(_task):
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	if _result == "":
		for f in _files:
			DirAccess.remove_absolute(f["part"])
			DirAccess.remove_absolute(f["part"] + ".sha256")
		_tell("done", tr("The song analyser is ready."))
	else:
		_tell("failed", _result)


static func _sha256(bytes: PackedByteArray) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	return hash.finish().hex_encode()


static func _verify_and_unpack(files: Array, note: Dictionary, to: String, halt := [false]) -> String:
	## On a thread. `halt[0]`: the game is closing (what came is kept for next time).
	for file in files:
		var hash := HashingContext.new()
		hash.start(HashingContext.HASH_SHA256)
		var f := FileAccess.open(file["part"], FileAccess.READ)
		if f == null:
			return Words.t("Couldn't read the download.")
		while not f.eof_reached():
			if halt[0]:
				return STOPPED
			hash.update(f.get_buffer(8 * 1024 * 1024))
		f.close()
		if hash.finish().hex_encode() != file["sha256"]:
			DirAccess.remove_absolute(file["part"])  # (not what was meant to come: it's fetched again from the start)
			return Words.t("The download wasn't right, so it was thrown away. Try again.")
	_clear_leftovers(to)
	var fresh := to + ".new-%d" % OS.get_process_id()
	_remove_tree(fresh)
	DirAccess.make_dir_recursive_absolute(fresh)
	_write_note(fresh, {})  # (says since when somebody has been at it)
	for i in files.size():
		var wrong := _unpack(files[i]["part"], fresh, i > 0, halt)
		if wrong != "":
			_remove_tree(fresh)
			return wrong
	_write_note(fresh, note)
	var old := ""
	if DirAccess.dir_exists_absolute(to):  # the one before goes once the new one has answered, and is in place
		if tries_out and not _starts(fresh.path_join("riffline-engine" + (".exe" if OS.get_name() == "Windows" else "")), halt):
			_remove_tree(fresh)
			return STOPPED if halt[0] else Words.t("The new song analyser doesn't start on this computer, so the one that was there stays.")
		old = to + ".old-%d" % Time.get_ticks_usec()
		if not _moved(to, old, halt):
			_remove_tree(fresh)
			return Words.t("The song analyser that's there is in use. Close what uses it and try again.")
	if not _moved(fresh, to, halt):
		if old != "":
			_moved(old, to, [false])
		_remove_tree(fresh)
		return Words.t("Couldn't save the download: is the disk full?")
	if old != "":
		_remove_tree(old)
	return ""


const STOPPED := "stopped"


static func _write_note(folder: String, note: Dictionary) -> void:
	var n := FileAccess.open(folder.path_join(NOTE), FileAccess.WRITE)
	if n:
		n.store_string(JSON.stringify(note))
		n.close()


static func _clear_leftovers(to: String) -> void:
	## Analysers that were on their way in or out when a game was closed; not what another Riffline is unpacking now.
	var base := to.get_base_dir()
	for name in DirAccess.get_directories_at(base):
		var path := base.path_join(name)
		if name.begins_with(to.get_file() + ".old"):
			if DirAccess.dir_exists_absolute(to):
				_remove_tree(path)
			else:  # it was closed between the two: there's only this one
				_moved(path, to, [false])
		elif name.begins_with(to.get_file() + ".new"):
			var note := path.path_join(NOTE)
			if not FileAccess.file_exists(note) or Time.get_unix_time_from_system() - FileAccess.get_modified_time(note) > LEFT_OVER:
				_remove_tree(path)


static func _moved(from: String, to: String, halt: Array) -> bool:
	## A virus scanner can hold on to thousands of new programs for a while.
	for attempt in 40:
		if DirAccess.rename_absolute(from, to) == OK:
			return true
		if halt[0]:
			return false
		OS.delay_msec(250)
	return false


static func _starts(program: String, halt: Array) -> bool:
	## Whether an analyser answers at all.
	var pid := OS.create_process(program, PackedStringArray(["info", "--json"]))
	if pid <= 0:
		return false
	var until := Time.get_ticks_msec() + START_TIME
	while OS.is_process_running(pid):
		if halt[0] or Time.get_ticks_msec() > until:
			OS.kill(pid)
			return false
		OS.delay_msec(50)
	return OS.get_process_exit_code(pid) == 0


static func _never_empty(name: String) -> bool:
	return name.get_extension().to_lower() in SOLID or ".so" in name.get_file() or name.get_file() in PROGRAMS


static func _unpack(part: String, fresh: String, package: bool, halt := [false]) -> String:
	## A zip into `fresh`: all of it, or (a Python package of NVIDIA's) only where_it_goes(). Returns what went wrong.
	var zip := ZIPReader.new()
	if zip.open(part) != OK:
		return Words.t("Couldn't read the download.")
	for name in zip.get_files():
		if halt[0]:
			zip.close()
			return STOPPED
		if name.begins_with("/") or ".." in name.split("/") or ":" in name or "\\" in name:  # (nothing may land outside the folder)
			zip.close()
			return Words.t("The download wasn't right, so it was thrown away. Try again.")
		var to := where_it_goes(name) if package else name
		if to == "":
			continue
		var path := fresh.path_join(to)
		if name.ends_with("/"):
			DirAccess.make_dir_recursive_absolute(path)
			continue
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var inside := zip.read_file(name)
		if inside.is_empty() and _never_empty(name):  # (a file that can't be read, or doesn't fit into memory, comes as nothing)
			zip.close()
			return Words.t("Couldn't read the download.")
		var out := FileAccess.open(path, FileAccess.WRITE)
		if out:
			out.store_buffer(inside)
			out.flush()
		if out == null or out.get_error() != OK:
			zip.close()
			return Words.t("Couldn't save the download: is the disk full?")
		out.close()
		if name.get_file() in PROGRAMS and OS.get_name() != "Windows":  # (a zip read here doesn't say what may be run)
			FileAccess.set_unix_permissions(path, 0x1ed)  # rwxr-xr-x
	zip.close()
	return ""


static func where_it_goes(name: String) -> String:
	## A file of one of NVIDIA's Python packages, in the analyser's folder: its libraries where the analyser looks for them
	## (engine_main.py), its licence beside them; "" for the rest (headers, Python files).
	if name.begins_with("nvidia/") and (name.ends_with(".dll") or name.get_file().contains(".so")):
		return "_internal/" + name
	if "licen" in name.get_file().to_lower() and name.get_extension().to_lower() in ["", "txt", "md"]:
		if ".dist-info/" in name:
			return "_internal/nvidia/licences/" + name.get_slice(".dist-info/", 0) + "/" + name.get_file()
		return "_internal/" + name if name.begins_with("nvidia/") else ""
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
	_halt[0] = true
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
