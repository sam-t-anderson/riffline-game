## Saving so that nothing gets lost, whatever happens meanwhile: a crash, a power cut, a full disk.
##
## A file is never written over. The new one is written beside it, checked, and only then takes its place; the last
## good one can be kept too (.bak). Reading takes the first of them that's whole. A damaged one is set aside under
## another name and not thrown away, and `trouble` says so, for the player to be told.
extends RefCounted

const NEW := ".new"
const LAST := ".bak"
const DAMAGED := ".damaged-"

static var trouble: Array = []  ## [{"file", "back" (an earlier copy was there), "kept" (the damaged one's name)}] since the start
static var _lock := Mutex.new()  ## songs are read on other threads too
static var unsaved := ""  ## the latest file that couldn't be saved
static var full_disk := false  ## tests pretend


static func note(what: Dictionary) -> void:
	_lock.lock()
	trouble.append(what)
	_lock.unlock()


static func take_trouble() -> Array:
	_lock.lock()
	var out := trouble
	trouble = []
	_lock.unlock()
	return out


static func write(path: String, text: String, keep_last := false) -> bool:
	return write_bytes(path, text.to_utf8_buffer(), keep_last)


static func write_bytes(path: String, bytes: PackedByteArray, keep_last := false) -> bool:
	## False if it couldn't be saved: then what was there before is still there. `keep_last`: as .bak, too.
	var saved := _write(path, bytes, keep_last)
	if not saved and OS.get_thread_caller_id() == OS.get_main_thread_id():
		unsaved = path.get_file()
	elif not saved:  # (the game looks at `unsaved` every frame)
		_unsaved_now.call_deferred(path.get_file())
	return saved


static func _unsaved_now(file: String) -> void:
	unsaved = file


static func _write(path: String, bytes: PackedByteArray, keep_last: bool) -> bool:
	var fresh := path + NEW
	var f := FileAccess.open(fresh, FileAccess.WRITE)
	if f == null:
		return false
	var fits := f.store_buffer(bytes) and not full_disk
	f.flush()
	fits = fits and f.get_error() == OK and f.get_position() == bytes.size()
	f.close()
	if not fits:
		DirAccess.remove_absolute(fresh)
		return false
	if keep_last and FileAccess.file_exists(path):
		_move(path, path + LAST)
	return _move(fresh, path)


static func move(from: String, to: String) -> bool:
	## A file or folder to another name, trying again for a moment if something holds on to it.
	return _move(from, to)


static func _move(from: String, to: String) -> bool:
	## Virus scanners and cloud folders hold on to a file for a moment now and then.
	for attempt in 8:
		if DirAccess.rename_absolute(from, to) == OK:
			return true
		OS.delay_msec(15 * (attempt + 1))
	return false


static func exists(path: String) -> bool:
	## It, or what's left of it.
	return FileAccess.file_exists(path) or FileAccess.file_exists(path + NEW) or FileAccess.file_exists(path + LAST)


static func read_json(path: String, good: Callable, told: Array = trouble) -> Variant:
	## What's in a JSON file, or null if there's nothing to be had. `good(value)` says whether it's what it should be.
	## Damage goes into `told`.
	if not exists(path):
		return null
	var there := FileAccess.file_exists(path)
	for copy in [path, path + NEW, path + LAST]:
		if not FileAccess.file_exists(copy):
			continue
		var json := JSON.new()
		if json.parse(FileAccess.get_file_as_string(copy)) != OK or not good.call(json.data):
			continue
		if copy != path:
			var kept := _set_aside(path) if there else ""
			if there:
				told.append({"file": path.get_file(), "back": true, "kept": kept})
			if not there:  # cut off between the two moves: nothing is damaged
				_move(copy, path)
			else:
				DirAccess.copy_absolute(copy, path)
		return json.data
	if there:
		var kept := _set_aside(path)
		told.append({"file": path.get_file(), "back": false, "kept": kept})
	return null


static func _set_aside(path: String) -> String:
	var name := "%s%s%s.%s" % [path.get_basename(), DAMAGED, Time.get_datetime_string_from_system().replace(":", "-"), path.get_extension()]
	return name.get_file() if _move(path, name) else ""


static func is_ours(name: String) -> bool:
	## Files made here that aren't part of a song: not for packs or other devices.
	return name.ends_with(NEW) or name.ends_with(LAST) or DAMAGED in name
