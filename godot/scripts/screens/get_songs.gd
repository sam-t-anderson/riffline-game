## "Get songs from a computer": find a computer running "Send songs to a phone" on this
## Wi-Fi (or type its address), enter its code, pick songs, and they're added as packs.
extends AcceptDialog

const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Songs := preload("res://scripts/songs.gd")
const SongMedia := preload("res://scripts/song_media.gd")
const SongShare := preload("res://scripts/song_share.gd")
const Importer := preload("res://scripts/importer.gd")
const LOOKING := "Looking for computers on this Wi-Fi…"

var main: Node
var _finder
var _fetch
var _found: VBoxContainer
var _address: LineEdit
var _code: LineEdit
var _songs: VBoxContainer
var _get: Button
var _bar: ProgressBar
var _status: Label
var _mode := ""  ## "list" | "pack"
var _queue: Array = []  ## songs still to download: [{id, title}]
var _added := 0


func _ready() -> void:
	build()


func build() -> void:
	## (Called from _ready; tests call it directly.)
	if _finder != null:
		return
	title = tr("Get songs from a computer")
	ok_button_text = tr("Done")
	var v := UI.dialog_column(640.0)
	add_child(v)
	v.add_child(UI.label(tr("On the computer, open Riffline and choose Songs, then \"Send songs to a phone\". "
		+ "Both need to be on the same Wi-Fi."), 15, D.TEXT, false, true))
	v.add_child(UI.button(tr("Find computers"), _find, false, Vector2(0, 46)))
	_found = VBoxContainer.new()
	v.add_child(_found)
	var row := HBoxContainer.new()
	_address = LineEdit.new()
	_address.placeholder_text = tr("Address, e.g. 192.168.1.20")
	_address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_address.custom_minimum_size = Vector2(0, 46)
	row.add_child(_address)
	_code = LineEdit.new()
	_code.placeholder_text = tr("Code")
	_code.max_length = 7
	_code.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	_code.custom_minimum_size = Vector2(130, 46)
	row.add_child(_code)
	row.add_child(UI.button(tr("Connect"), _connect, true, Vector2(130, 46)))
	v.add_child(row)
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true  # (moving through it with keys, a pad or a screen reader shows what's chosen)
	scroll.custom_minimum_size = Vector2(0, 110.0 if UI.compact() else 220.0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_songs = VBoxContainer.new()
	_songs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_songs)
	v.add_child(scroll)
	_get = UI.button(tr("Get the ticked songs"), _get_ticked, true, Vector2(0, 46))
	_get.disabled = true
	v.add_child(_get)
	_bar = ProgressBar.new()
	_bar.accessibility_name = tr("Progress")
	_bar.max_value = 1.0
	_bar.visible = false
	v.add_child(_bar)
	_status = UI.label("", 15, D.MUTED, false, true)
	v.add_child(_status)
	_finder = SongShare.Finder.new()
	_fetch = SongShare.Fetch.new()
	confirmed.connect(queue_free)
	canceled.connect(queue_free)
	_find()


func _find() -> void:
	for c in _found.get_children():
		c.queue_free()
	_status.text = tr(LOOKING)
	_finder.start(2.0)


func _connect() -> void:
	var address := _address.text.strip_edges()
	if address.is_empty():
		_status.text = tr("Type the computer's address (shown in its \"Send songs to a phone\" window).")
		return
	var port := SongShare.PORT
	if ":" in address:
		port = int(address.get_slice(":", 1))
		address = address.get_slice(":", 0)
	_fetch.host = address
	_fetch.port = port
	_fetch.code = _code.text.replace(" ", "").strip_edges()
	_mode = "list"
	_status.text = tr("Connecting…")
	_fetch.get_path("/riffline/songs")


func _get_ticked() -> void:
	_queue.clear()
	for c in _songs.get_children():
		if c is CheckBox and c.button_pressed:
			_queue.append({"id": c.get_meta("id"), "title": c.get_meta("title")})
	if _queue.is_empty():
		_status.text = tr("Tick the songs you want first.")
		return
	_added = 0
	_get.disabled = true
	_bar.visible = true
	_next()


func _next() -> void:
	if _queue.is_empty():
		_bar.visible = false
		_get.disabled = false
		_status.text = tr_n("Added %d song.", "Added %d songs.", _added) % _added
		if _added > 0:
			main.notify(tr_n("Added %d song from the computer.", "Added %d songs from the computer.", _added) % _added)
		return
	_mode = "pack"
	_status.text = tr("Getting %s…") % _queue[0]["title"]
	_fetch.get_path("/riffline/pack/%s" % str(_queue[0]["id"]).uri_encode())


func _process(_delta: float) -> void:
	if _finder.searching() or not _finder.found.is_empty():
		_finder.step()
		if not _finder.searching() and _found.get_child_count() != _finder.found.size():
			for c in _found.get_children():
				c.queue_free()
			for key in _finder.found:
				var comp: Dictionary = _finder.found[key]
				_found.add_child(UI.button(tr("Riffline on %s  (%s)") % [comp["name"], comp["ip"]], func():
					_address.text = "%s:%d" % [comp["ip"], comp["port"]] if comp["port"] != SongShare.PORT else comp["ip"]
					_code.grab_focus(), false, Vector2(0, 44)))
			if _finder.found.is_empty() and _status.text == tr(LOOKING):
				_status.text = tr("No computer answered. Type its address instead (some networks block finding).")
			elif _status.text == tr(LOOKING):
				_status.text = tr("Tap a computer, then type its code.")
	if _fetch.state == "busy":
		_fetch.step()
		_bar.value = _fetch.progress()
		return
	if _mode == "" or _fetch.state == "idle":
		return
	var mode := _mode
	_mode = ""
	if _fetch.state == "failed":
		_status.text = _fetch.error
		if mode == "pack":
			_queue.pop_front()
			_next()
		return
	if mode == "list":
		_show_list(JSON.parse_string(_fetch.body.get_string_from_utf8()))
	else:
		_save_pack(_queue.pop_front())
		_next()


func _show_list(list) -> void:
	for c in _songs.get_children():
		c.queue_free()
	if not (list is Array) or list.is_empty():
		_status.text = tr("That computer has no songs to send.")
		return
	var have := {}
	for s in Songs.list_songs():
		have["%s|%s" % [Songs.title(s).to_lower(), str(s["chart"]["song"].get("artist", "")).to_lower()]] = true
	for item in list:
		var box := CheckBox.new()
		var known := have.has("%s|%s" % [str(item["title"]).to_lower(), str(item["artist"]).to_lower()])
		box.text = "%s%s%s" % [item["title"], (" · " + str(item["artist"])) if str(item["artist"]) != "" else "",
			tr("   (already here)") if known else ""]
		box.button_pressed = not known
		box.set_meta("id", item["id"])
		box.set_meta("title", item["title"])
		box.custom_minimum_size = Vector2(0, 40)
		_songs.add_child(box)
	_get.disabled = false
	_status.text = tr_n("%d song on the computer.", "%d songs on the computer.", list.size()) % list.size()


func _save_pack(item: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute("user://incoming")
	var path := "user://incoming/%s.riffline" % Importer.slug(str(item["title"]))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		_status.text = tr("Couldn't save %s.") % item["title"]
		return
	f.store_buffer(_fetch.body)
	f.close()
	var result := SongMedia.import_pack(path)
	DirAccess.remove_absolute(path)
	if result["error"] == "":
		_added += 1
		if main.current and main.current.has_method("on_song_imported"):
			main.current.call("on_song_imported", String(result["folder"]).get_file())
	else:
		_status.text = "%s: %s" % [item["title"], result["error"]]
