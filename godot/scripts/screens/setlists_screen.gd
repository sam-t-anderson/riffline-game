## Setlists: make them, put songs in order, choose what you play, and play them straight through.
extends Control

const Words := preload("res://scripts/words.gd")
const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Songs := preload("res://scripts/songs.gd")
const Setlists := preload("res://scripts/setlists.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Library := preload("res://scripts/screens/library.gd")
const Covers := preload("res://scripts/covers.gd")

var main: Node
var pick := 0  ## the setlist shown
var songs := {}  ## id -> song
var _lists: ItemList
var _details: VBoxContainer
var _footer: HBoxContainer


func _ready() -> void:
	for song in Songs.list_songs():
		songs[song["id"]] = song
	var small := UI.compact()
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	var top := HBoxContainer.new()
	var heading := UI.heading(tr("Setlists"), 40)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(heading)
	top.add_child(UI.button(tr("Back"), func(): main.show_library(), false, Vector2(120, 46)))
	root.add_child(top)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 20)
	root.add_child(body)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(300 if small else 360, 0)
	left.add_theme_constant_override("separation", 12)
	_lists = ItemList.new()
	_lists.accessibility_name = tr("Setlists")
	_lists.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_lists.add_theme_font_size_override("font_size", 18)
	_lists.item_selected.connect(func(i):
		pick = i
		_show())
	left.add_child(_lists)
	left.add_child(UI.button(tr("New setlist"), func():
		pick = main.setlists.create()
		_fill(), main.setlists.lists.is_empty()))
	body.add_child(left)
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true  # (moving through it with keys, a pad or a screen reader shows what's chosen)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_details = VBoxContainer.new()
	_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_details.add_theme_constant_override("separation", 8)
	scroll.add_child(UI.slant_room(_details))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	column.add_child(scroll)
	_footer = HBoxContainer.new()
	_footer.add_theme_constant_override("separation", 14)
	column.add_child(UI.slant_room(_footer))
	panel.add_child(UI.margin(column, 12 if small else 18))
	body.add_child(panel)
	add_child(UI.margin(root, 20))
	_fill()


func _known(list: Dictionary) -> Array:
	## The list's songs that are still in the library.
	return list["songs"].filter(func(id): return songs.has(id)).map(func(id): return songs[id])


static func playable_run(list_name: String, list: Array, play_as: String) -> Setlists.Run:
	return Setlists.Run.new(list_name, list.filter(func(s): return play_as in Songs.playable(s)), play_as)


func _fill() -> void:
	var lists: Array = main.setlists.lists
	_lists.clear()
	for list in lists:
		var known := _known(list)
		var seconds := 0.0
		for s in known:
			seconds += Songs.duration(s)
		_lists.add_item("%s   ·   %s" % [list["name"], tr_n("%d song, %d min", "%d songs, %d min", known.size()) % [known.size(), roundi(seconds / 60.0)]])
	pick = clampi(pick, 0, maxi(0, lists.size() - 1))
	if not lists.is_empty():
		_lists.select(pick)
	_show()


func _show() -> void:
	for c in _details.get_children() + _footer.get_children():
		c.queue_free()
	if main.setlists.lists.is_empty():
		_details.add_child(UI.label(tr("No setlists yet"), 26, D.TEXT, true))
		_details.add_child(UI.label(tr("A setlist plays several songs in a row, like a gig: each one starts by itself after the "
			+ "last, and at the end you get a grade for the whole set."), 17, D.MUTED, false, true))
		return
	var list: Dictionary = main.setlists.lists[pick]
	var s: Dictionary = main.settings.data
	var name := LineEdit.new()
	name.text = list["name"]
	name.placeholder_text = tr("Name")
	name.max_length = 60
	name.custom_minimum_size = Vector2(0, 46)
	name.add_theme_font_size_override("font_size", 22)
	name.text_submitted.connect(func(t):
		main.setlists.rename(pick, t)
		_fill())
	name.focus_exited.connect(func():
		if is_inside_tree() and pick < main.setlists.lists.size() and main.setlists.lists[pick] == list and name.text != list["name"]:
			main.setlists.rename(pick, name.text)
			_lists.set_item_text(pick, _lists.get_item_text(pick).replace(_lists.get_item_text(pick).get_slice("   ·   ", 0), list["name"])))
	_details.add_child(name)
	for i in list["songs"].size():
		_details.add_child(_song_row(list, i, s["play_as"]))
	var add := MenuButton.new()
	add.focus_mode = Control.FOCUS_ALL  # (Godot leaves a MenuButton out of Tab and the gamepad)
	add.text = tr("Add a song…")
	add.flat = false
	add.custom_minimum_size = Vector2(0, 46)
	for state in ["normal", "hover", "pressed"]:
		add.add_theme_stylebox_override(state, UI._button_style(state))
	add.add_theme_font_override("font", D.condensed())
	add.add_theme_font_size_override("font_size", 21)
	var order := Library.sort_songs(songs.values(), "title", null, {}).map(func(i): return songs.values()[i])
	for song in order:
		var who: String = song["chart"]["song"].get("artist", "")
		add.get_popup().add_item(Songs.title(song) + ("  ·  " + who if who != "" else ""))
	add.get_popup().index_pressed.connect(func(i):
		main.setlists.add_song(pick, order[i]["id"])
		_fill())
	_details.add_child(add)
	_details.add_child(UI.label(tr("Play it on"), 14, D.MUTED))
	var known := _known(list)
	var options := []
	for p in Instruments.PLAY_AS:
		options.append([p, Instruments.name_of(p), known.any(func(song): return p in Songs.playable(song))])
	_details.add_child(UI.segmented(options, s["play_as"], func(v):
		s["play_as"] = v
		_show()))
	var diffs := []
	for i in Instruments.DIFFICULTIES.size():
		diffs.append([i + 1, Instruments.level_name(i), true])
	_details.add_child(UI.segmented(diffs, s["difficulty"], func(v): s["difficulty"] = v))
	var run := playable_run(list["name"], known, s["play_as"])
	var play := UI.button(tr("Play setlist") if not run.songs.is_empty() else tr("Add a song first"), func():
		main.settings.save()
		main.start_setlist(run), true, Vector2(0, 58))
	play.disabled = run.songs.is_empty()
	play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer.add_child(play)
	_footer.add_child(UI.button(tr("Delete"), _delete, false, Vector2(130, 58)))


func _song_row(list: Dictionary, i: int, play_as: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var id: String = list["songs"][i]
	var known := songs.has(id)
	var number := UI.label(str(i + 1), 20, D.MUTED, true)
	number.custom_minimum_size = Vector2(28, 0)
	row.add_child(number)
	if known:
		var cover := TextureRect.new()
		cover.texture = Covers.of(songs[id], 40)
		cover.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		row.add_child(cover)
	var words := tr("(no longer in your songs)")
	if known:
		words = Songs.title(songs[id])
		if not play_as in Songs.playable(songs[id]):
			words += tr("   (no %s part: skipped)") % Words.in_sentence(Instruments.name_of(play_as))
	var title := UI.label(words, 18, D.TEXT if known and play_as in Songs.playable(songs[id]) else D.MUTED, true)
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	for step in [[tr("Up"), -1, i > 0], [tr("Down"), 1, i < list["songs"].size() - 1]]:
		var b := UI.button(step[0], func():
			main.setlists.move_song(pick, i, step[1])
			_fill(), false, Vector2(72, 42))
		b.disabled = not step[2]
		row.add_child(b)
	row.add_child(UI.button(tr("Remove"), func():
		main.setlists.remove_song(pick, i)
		_fill(), false, Vector2(96, 42)))
	return row


func _delete() -> void:
	var ask := ConfirmationDialog.new()
	ask.cancel_button_text = tr("Cancel")
	ask.title = tr("Delete this setlist?")
	ask.dialog_text = tr("\"%s\" will be deleted. Your songs stay.") % main.setlists.lists[pick]["name"]
	ask.ok_button_text = tr("Delete")
	ask.confirmed.connect(func():
		var at := pick
		var kept: Dictionary = main.setlists.lists[at].duplicate(true)
		main.setlists.remove(at)
		_fill()
		var host: Node = main
		var screen := self
		main.notify_undo(tr("Deleted %s") % kept["name"], func():
			host.setlists.lists.insert(mini(at, host.setlists.lists.size()), kept)
			host.setlists.save()
			if is_instance_valid(screen) and host.current == screen:
				screen._fill()))
	ask.visibility_changed.connect(func(): if not ask.visible: ask.queue_free())
	add_child(ask)
	ask.popup_centered()
