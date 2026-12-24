## Every script the game loads while it runs, and the screens loaded in the background before they're asked for.
##
## Only one is ever loaded at a time. When two threads load scripts and one needs what the other has just finished with,
## Godot 4.8 now and then takes that for broken (gdscript_cache.cpp, get_parser), and it stays broken until the game is
## closed: a microphone nobody listens to, say. So the game uses `script` here, never load() by itself.
extends RefCounted

static var _due: Array = []
static var _under_way := ""


static func soon(paths: Array) -> void:
	## Loads these in the background, one after another (go_on).
	_due.append_array(paths)


static func go_on() -> void:
	## Every frame: the next one, once the one before it is there.
	if _under_way != "":
		if ResourceLoader.load_threaded_get_status(_under_way) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
		wait()
	if not _due.is_empty():
		var path: String = _due.pop_front()
		if not ResourceLoader.has_cached(path) and ResourceLoader.load_threaded_request(path, "", false) == OK:
			_under_way = path


static func wait() -> void:
	## Till the one under way is there (its screen would take as long to load without this).
	if _under_way != "":
		ResourceLoader.load_threaded_get(_under_way)
		_under_way = ""


static func busy() -> bool:
	return _under_way != "" or not _due.is_empty()


static func stop() -> void:
	_due.clear()
	wait()


static func script(path: String) -> GDScript:
	if not ResourceLoader.has_cached(path):  # (loaded before: nothing to wait for)
		wait()
	return load(path)
