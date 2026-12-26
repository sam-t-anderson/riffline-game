## Song list and the options for the next play.
##
## Songs are folders made by the analysis engine. On a computer with the engine
## set up (bundled with the game, or installed with pip), importing runs it directly: pick files or
## drop them anywhere on the window. On phones and tablets, add song folders made
## on a computer: Android has a folder picker; on iPhone/iPad, copy them into
## Riffline's folder in the Files app.
extends Control

const SongFolders := preload("res://scripts/song_folders.gd")
const Unspoken := preload("res://scripts/unspoken.gd")
const QuietPlayer := preload("res://scripts/quiet_player.gd")
const LISTENER := 3  # the same as in src/riffline/engine/voices.py (a test compares them)
const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Songs := preload("res://scripts/songs.gd")
const Lyrics := preload("res://scripts/lyrics.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Targets := preload("res://scripts/targets.gd")
const Lessons := preload("res://scripts/lessons.gd")
const MelodicPads := preload("res://scripts/melodic_pads.gd")
const MidiExport := preload("res://scripts/midi_export.gd")
const MusicXmlExport := preload("res://scripts/musicxml_export.gd")
const PartSound := preload("res://scripts/part_sound.gd")
const SendSongs := preload("res://scripts/screens/send_songs.gd")
const GetSongs := preload("res://scripts/screens/get_songs.gd")
const NotesDialog := preload("res://scripts/screens/notes_dialog.gd")
const SongMedia := preload("res://scripts/song_media.gd")
const Covers := preload("res://scripts/covers.gd")
const Harmony := preload("res://scripts/harmony.gd")
const ChordShapes := preload("res://scripts/chord_shapes.gd")
const Ratings := preload("res://scripts/ratings.gd")
const RatingDots := preload("res://scripts/rating_dots.gd")
const Importer := preload("res://scripts/importer.gd")
const Playfield := preload("res://scripts/playfield.gd")
const HistoryChart := preload("res://scripts/history_chart.gd")
const Words := preload("res://scripts/words.gd")
const SORTS := [["title", "Title"], ["artist", "Artist"], ["added", "Recently added"], ["played", "Recently played"],
	["best", "Best score"], ["easiest", "Easiest first"], ["hardest", "Hardest first"]]
## Which songs the list shows: [setting, words].
const SHOWS := [["all", "All songs"], ["favourites", "Favourites"], ["mine", "With a part for me"], ["new", "Not played yet"],
	["easy", "Easy for me"], ["hard", "A challenge"], ["recent", "Added this week"]]
const PREVIEW_SECONDS := 15.0
const NOTE_FILTERS := ["*.mid, *.midi, *.kar, *.gp, *.gpx, *.gp5, *.gp4, *.gp3, *.musicxml, *.mxl, *.xml ; MIDI files, tabs and scores", "* ; All files"]
const IMPORT_FILTERS := ["*.mp3, *.flac, *.wav, *.aif, *.aiff, *.m4a, *.aac, *.alac, *.caf, *.dsf, *.dff, *.ogg, *.opus, *.wma, *.ape, *.wv, *.mp4, *.mkv, *.mid, *.midi, *.kar, *.gp, *.gpx, *.gp5, *.gp4, *.gp3, *.musicxml, *.mxl ; Audio, MIDI files, tabs and scores", "* ; All files"]
const AUDIO_FILTERS := ["*.mp3, *.flac, *.wav, *.aif, *.aiff, *.m4a, *.aac, *.alac, *.caf, *.dsf, *.dff, *.ogg, *.opus, *.wma, *.ape, *.wv, *.mp4, *.mkv ; Audio files", "* ; All files"]

var main: Node
var select_id := ""
var _keep_chosen := false  ## the list's next fill keeps the chosen song, though it doesn't fit Show: after the
## instrument or difficulty changed (its details mustn't jump to another song), or it was just added
var open_import := false
var songs: Array = []
var _shown: Array = []  ## indexes into `songs` after the search filter
var _order: Array = []  ## indexes into `songs` in the order chosen...
var _order_by := ""  ## ...which was this
var _added := {}  ## song id -> when it came
var _words := {}  ## song id -> its title and artist, to search
var _details_of := ""  ## the song whose details are showing
var _list: ItemList
var _search: LineEdit
var _details: VBoxContainer
var _covers_due: Array = []  ## [row, song] still waiting for its cover
static var _blank: Texture2D = _blank_cover()
var _footer: HBoxContainer  ## Play and Learn, always in reach under the details
var _engine: Label
var _drop_hint: Label
var _preview: Array = []  ## AudioStreamPlayers of the song being previewed
var _preview_id := ""
var _preview_tween: Tween


func _ready() -> void:
	songs = Songs.list_songs()
	if select_id == "":  # where the player was last time
		select_id = str(main.settings.data["last_song"])
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	var top := HBoxContainer.new()
	var heading := UI.heading(tr("Songs"), 40)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(heading)
	top.add_child(UI.button(tr("Setlists"), func(): main.show_setlists(), false, Vector2(140, 46)))
	top.add_theme_constant_override("separation", 16)
	top.add_child(UI.button(tr("Back"), func(): main.show_menu(), false, Vector2(120, 46)))
	root.add_child(top)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 20)
	root.add_child(body)

	var left := VBoxContainer.new()
	var small := UI.compact()
	left.custom_minimum_size = Vector2(350 if small else 420, 0)
	left.add_theme_constant_override("separation", 10)
	_search = LineEdit.new()
	_search.placeholder_text = tr("Search songs and artists")
	_search.clear_button_enabled = true
	_search.custom_minimum_size = Vector2(0, 44)
	_search.text_changed.connect(func(_t): _fill_list())
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var search_row := HBoxContainer.new()
	search_row.add_theme_constant_override("separation", 8)
	search_row.add_child(_search)
	var lucky := UI.button(tr("Surprise me"), surprise, false, Vector2(0, 44))
	lucky.tooltip_text = tr("A song from the ones shown, chosen at random")
	search_row.add_child(lucky)
	left.add_child(search_row)
	var s: Dictionary = main.settings.data
	var sort_row := HBoxContainer.new()
	sort_row.add_theme_constant_override("separation", 8)
	var sort := OptionButton.new()
	sort.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sort.custom_minimum_size = Vector2(0, 40)
	for i in SORTS.size():
		sort.add_item(tr("Sort: %s") % tr(SORTS[i][1]))
		if SORTS[i][0] == s["library_sort"]:
			sort.select(i)
	sort.item_selected.connect(func(i):
		s["library_sort"] = SORTS[i][0]
		_fill_list())
	sort_row.add_child(sort)
	sort.clip_text = true
	sort.fit_to_longest_item = false
	var show := OptionButton.new()
	show.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	show.custom_minimum_size = Vector2(0, 40)
	show.clip_text = true
	show.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS  # (a long choice ends in "…")
	show.fit_to_longest_item = false
	show.focus_mode = Control.FOCUS_ALL
	for i in SHOWS.size():
		show.add_item(tr("Show: %s") % tr(SHOWS[i][1]))
		if SHOWS[i][0] == s["library_show"]:
			show.select(i)
	show.item_selected.connect(func(i):
		s["library_show"] = SHOWS[i][0]
		_fill_list())
	sort_row.add_child(show)
	left.add_child(sort_row)
	_list = ItemList.new()
	_list.accessibility_name = tr("Songs")
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.add_theme_font_size_override("font_size", 17)
	_list.max_text_lines = 2
	_list.item_selected.connect(func(i): _select(_shown[i]))
	_list.item_activated.connect(func(i): _play(songs[_shown[i]]))
	left.add_child(_list)
	_drop_hint = UI.label(tr("Drop audio files, MIDI files, tabs or scores anywhere on this window to add them."), 15, D.MUTED, true, true)
	_drop_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(_drop_hint)
	var ways := []  ## ways to add songs: [text, what it does]
	if main.importer.supported():
		ways.append([tr("Import songs…"), _import_audio])
	ways.append([tr("Add songs from a folder…"), _add_folder])
	ways.append([tr("Open a song pack…"), _open_pack])
	ways.append([tr("Get songs from a computer…"), _share_dialog.bind(GetSongs)])
	if not main.handheld():
		ways.append([tr("Send to a phone…"), _share_dialog.bind(SendSongs)])
		ways.append([tr("Copy songs to a folder…"), _copy_out])
	if Songs.has_removed():
		ways.append([tr("Recently removed…"), _show_removed])
	if small:  # one button that opens them all, so the song list keeps its room
		var add := MenuButton.new()
		add.focus_mode = Control.FOCUS_ALL  # (Godot leaves a MenuButton out of Tab and the gamepad)
		add.text = tr("Add songs…")
		add.flat = false
		add.custom_minimum_size = Vector2(0, 48)
		add.add_theme_font_override("font", D.condensed())
		add.add_theme_font_size_override("font_size", 22)
		add.add_theme_color_override("font_color", D.TEXT)
		for state in ["normal", "hover", "pressed"]:
			add.add_theme_stylebox_override(state, UI.primary_style("hover" if state != "normal" else "normal"))
		for way in ways:
			add.get_popup().add_item(way[0])
		add.get_popup().index_pressed.connect(func(i): ways[i][1].call())
		left.add_child(add)
	else:
		var pair := HBoxContainer.new()
		for i in ways.size():
			var b := UI.button(ways[i][0], ways[i][1], i == 0 and main.importer.supported(), Vector2(0, 52 if i < ways.size() - 2 else 44))
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			(left if i < ways.size() - 2 else pair).add_child(b)
		left.add_child(pair)
	_engine = UI.label("", 13, D.MUTED, false, true)
	_engine.visible = not small or not main.importer.supported()
	left.add_child(_engine)
	body.add_child(left)

	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true  # (moving through it with keys, a pad or a screen reader shows what's chosen)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_details = VBoxContainer.new()
	_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_details.add_theme_constant_override("separation", 12)
	scroll.add_child(UI.slant_room(_details))
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	column.add_child(scroll)
	_footer = HBoxContainer.new()
	_footer.add_theme_constant_override("separation", 14)
	column.add_child(UI.slant_room(_footer))
	panel.add_child(UI.margin(column, 12 if small else 18))
	body.add_child(panel)
	add_child(UI.margin(root, 20))

	_update_engine_status(main.importer.engine_info)
	main.importer.engine_checked.connect(_update_engine_status)
	_fill_list()
	if open_import and main.importer.supported():
		_import_audio.call_deferred()


func _exit_tree() -> void:
	if main.importer.engine_checked.is_connected(_update_engine_status):
		main.importer.engine_checked.disconnect(_update_engine_status)
	_stop_preview()


static func sort_songs(list: Array, by: String, scores, added: Dictionary, rate := Callable()) -> Array:
	## Indexes into `list`, in the chosen order (newest or best first where that's the point).
	## `rate`: a song's rating for the part being played, 0 without one (those go last).
	var order := range(list.size())
	var titles := list.map(func(song): return Songs.plain(Songs.title(song)))
	var keys := range(list.size()).map(func(i: int):
		var song: Dictionary = list[i]
		match by:
			"artist":
				return Songs.plain(str(song["chart"]["song"].get("artist", ""))) + "\u0001" + titles[i]
			"added":
				return -int(added.get(song["id"], 0))
			"played":
				return -scores.last_played(song["id"]) if scores else 0
			"best":
				return -float(scores.best_any(song["id"]).get("accuracy", -1.0)) if scores else 0.0
			"easiest", "hardest":
				var hard: float = rate.call(song) if rate.is_valid() else 0.0
				return 99.0 if hard <= 0.0 else (hard if by == "easiest" else -hard)
		return titles[i])
	order.sort_custom(func(a, b): return keys[a] < keys[b] if keys[a] != keys[b] else titles[a] < titles[b])
	return order


func _fill_list(again := false) -> void:
	## `again`: build the details of the chosen song again too.
	var query := Songs.plain(_search.text.strip_edges())
	var s: Dictionary = main.settings.data
	_list.clear()
	_covers_due.clear()
	_shown.clear()
	if _added.size() != songs.size():
		_added.clear()
		for song in songs:  # (the song index knows it already for the library's own)
			_added[song["id"]] = song.get("added", FileAccess.get_modified_time(str(song["folder"]).path_join("chart.json")))
	if _order_by != s["library_sort"] or _order.size() != songs.size():
		_order = sort_songs(songs, s["library_sort"], main.scores, _added, _rating_of)
		_order_by = s["library_sort"]
	for i in _order:
		var song: Dictionary = songs[i]
		var chart: Dictionary = song["chart"]
		var who: String = chart["song"].get("artist", "")
		if query != "" and not query in _words_of(song):
			continue
		var fav: bool = main.scores.is_favourite(song["id"])
		var played: bool = not main.scores.history(song["id"], Instruments.scored_as(s["play_as"])).is_empty()
		if not (_keep_chosen and song["id"] == select_id) and not shows(s["library_show"], song, fav, played, int(_added.get(song["id"], 0)), _rating_of(song)):
			continue
		_shown.append(i)
		_list.add_item("%s%s  ·  %s%s" % ["★ " if fav else "", Songs.title(song), (who + "  ·  ") if who != "" else "", _mmss(Songs.duration(song))], _blank)
		_list.set_item_tooltip(_list.item_count - 1, tr("%s  ·  %d BPM") % [Words.key(chart["key"]["name"]), roundi(chart["tempo"]["bpm"])])
		_covers_due.append([_list.item_count - 1, song])
	_keep_chosen = false
	var own := songs.filter(func(s): return s["origin"] == "library").size()
	_drop_hint.visible = own == 0 and main.importer.supported()
	if _shown.is_empty():
		for child in _details.get_children() + _footer.get_children():
			child.queue_free()
		_details_of = ""
		return
	var pick := 0
	for j in _shown.size():
		if songs[_shown[j]]["id"] == select_id:
			pick = j
	_list.select(pick)
	_list.ensure_current_is_visible.call_deferred()  # a long list opens at the song
	if again or songs[_shown[pick]]["id"] != _details_of:
		_select(_shown[pick])  # (while somebody types, the song that's shown usually stays)


func focus_here() -> Control:
	## What keys and a gamepad start on (main.focus_first): the list, where the arrows choose a song.
	return _list if _list.item_count > 0 else null


static func shows(which: String, song: Dictionary, favourite: bool, played: bool, added: int, rating: float) -> bool:
	## Whether the list shows `song` under SHOWS[which]. `played`: on this instrument, all through or not. `rating`: how
	## hard its part is for this instrument (0: none); easy and hard go by the dots shown (Ratings.dots).
	match which:
		"favourites":
			return favourite
		"mine":
			return rating > 0.0
		"new":
			return rating > 0.0 and not played
		"easy":
			return rating > 0.0 and Ratings.dots(rating) <= 2
		"hard":
			return Ratings.dots(rating) >= 4
		"recent":
			return added > 0 and Time.get_unix_time_from_system() - added <= 7 * 86400
	return true


func surprise() -> void:
	## A song from those shown, at random: not the one chosen now, if there's another.
	if _shown.is_empty():
		main.notify(tr("No song is shown. Try another choice under Show."))
		return
	var pick: int = _shown.pick_random()
	if _shown.size() > 1:
		while songs[pick]["id"] == select_id:
			pick = _shown.pick_random()
	select_id = songs[pick]["id"]
	var row := _shown.find(pick)
	_list.select(row)
	_list.ensure_current_is_visible()
	_select(pick)


func _forget_order() -> void:
	## The songs have changed.
	_order.clear()
	_added.clear()
	_words.clear()


func _words_of(song: Dictionary) -> String:
	## What a search looks in, as Songs.plain makes it, worked out once.
	if not _words.has(song["id"]):
		_words[song["id"]] = Songs.plain(Songs.title(song)) + "\n" + Songs.plain(str(song["chart"]["song"].get("artist", "")))
	return _words[song["id"]]


func _index_of(id: String) -> int:
	for i in songs.size():
		if songs[i]["id"] == id:
			return i
	return 0


func _rating_of(song: Dictionary) -> float:
	var s: Dictionary = main.settings.data
	return Ratings.of(song, s["play_as"], int(s["difficulty"]))


func _rate_again() -> void:
	## The instrument or difficulty changed: the dots in the list follow.
	_order_by = ""  # (sorted by how hard they are, the order changes too)
	if main.settings.data["library_show"] in ["mine", "new", "easy", "hard"]:  # which songs show changes too
		_keep_chosen = true  # (but not the song being looked at)
		_fill_list.call_deferred()  # (after the details that asked have been built)
		return
	_covers_due.clear()
	for row in _shown.size():
		_covers_due.append([row, songs[_shown[row]]])


func on_song_imported(song_id: String) -> void:
	## Called by main when an import finishes while this screen is open.
	select_id = song_id
	_keep_chosen = true  # (shown, whatever Show is set to)
	songs = Songs.list_songs()
	_forget_order()
	_search.text = ""
	_fill_list()


func _update_engine_status(info: Dictionary) -> void:
	if not main.importer.supported():
		_engine.text = tr("On this device, add songs made by Riffline on a computer: there, Copy songs to a folder… (a cloud folder works); here, Add songs from a folder…, or Get songs from a computer… over Wi-Fi.")
	elif info.is_empty() and main.importer.searching():
		_engine.text = tr("Looking for the song analyser…")
	elif info.is_empty():
		_engine.text = tr("To import audio, set up Riffline's song analyser (README: \"Importing songs\"), or set its command in Settings.")
	else:
		var extras := []
		extras.append(tr("stem separation ✓") if info.get("demucs") else tr("stem separation off (more accurate drums and bass when on)"))
		extras.append(tr("note transcription ✓") if info.get("basicPitch") else tr("note transcription off (exact guitar and keys notes when on)"))
		_engine.text = tr("Song analyser %s ready.  %s") % [info.get("version", ""), "  ·  ".join(extras)]


func _select(index: int) -> void:
	for child in _details.get_children() + _footer.get_children():
		child.queue_free()
	var song: Dictionary = Songs.full(songs[index])
	select_id = songs[index]["id"]
	_details_of = select_id
	main.settings.data["last_song"] = select_id  # (the list opens on it next time)
	if song.is_empty():  # deleted while the list was open
		_details.add_child(UI.label(tr("This song isn't there any more."), 17, D.MUTED))
		return
	var chart: Dictionary = song["chart"]
	var s: Dictionary = main.settings.data
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 18)
	var cover := TextureRect.new()
	cover.texture = Covers.of(song, 72 if UI.compact() else 108)
	cover.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	head.add_child(cover)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_child(UI.label(Songs.title(song), 28, D.TEXT, true, true))
	head.add_child(words)
	_details.add_child(head)
	var facts := [tr("Key %s") % Words.key(chart["key"]["name"]), tr("%d BPM") % roundi(chart["tempo"]["bpm"]), _mmss(Songs.duration(song))]
	var per_bar := int(chart["tempo"].get("beatsPerBar", 4))
	if per_bar != 4:
		facts.insert(2, tr("%d/4 time") % per_bar)
	if absf(chart["reference"].get("offsetCents", 0.0)) >= 10.0:
		facts.append(tr("tuned to A = %s Hz") % chart["reference"]["a4Hz"])
	if chart.get("song", {}).get("artist", "") != "":
		facts.insert(0, chart["song"]["artist"])
	words.add_child(UI.label("   ·   ".join(facts), 15, D.MUTED, false, true))
	var fav_row := HBoxContainer.new()
	fav_row.add_theme_constant_override("separation", 10)
	var fav := Button.new()
	fav.toggle_mode = true
	fav.button_pressed = main.scores.is_favourite(song["id"])
	var small := UI.compact()
	fav.text = ("★" if small else tr("★ Favourite")) if fav.button_pressed else ("☆" if small else tr("☆ Add to favourites"))
	if small:
		Unspoken.sign(fav, tr("Favourite"))
	fav.tooltip_text = tr("Favourite")
	fav.custom_minimum_size = Vector2(56 if small else 200, 40)
	fav.toggled.connect(func(on):
		main.scores.set_favourite(song["id"], on)
		_fill_list(true))
	fav_row.add_child(fav)
	fav_row.add_child(_setlist_menu(song))
	var best_label := UI.label("", 15, D.TEXT)
	best_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	best_label.clip_text = true
	best_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	fav_row.add_child(best_label)
	_details.add_child(fav_row)
	_start_preview(song)

	var playable := Songs.playable(song)
	if not s["play_as"] in playable and not playable.is_empty():
		s["play_as"] = playable[0]
	_details.add_child(UI.label(tr("Instrument"), 14, D.MUTED))
	var options := []
	for p in Instruments.PLAY_AS:
		options.append([p, Instruments.name_of(p), p in playable])
	_details.add_child(UI.segmented(options, s["play_as"], func(v):
		s["play_as"] = v
		_rate_again()
		_select(index)))
	_tuning_choice(song, s["play_as"])
	if s["play_as"] == "vocals":
		_voice_choice(song)
	if s["play_as"] == "pads" and MelodicPads.available(song):
		_details.add_child(UI.label(tr("The pads play"), 14, D.MUTED))
		var kit_label := tr("The song's pad kit") if song["chart"].has("pads") else tr("The drums")
		_details.add_child(UI.segmented([["kit", kit_label, true], ["melodic", tr("The keys part (in fourths)"), true]],
			s["pads_layout"], func(v): s["pads_layout"] = v))
	if s["play_as"] == "keys":
		var kb: Vector2i = main.settings.keyboard()
		_details.add_child(UI.label(tr("Your keyboard: %d keys, %s-%s (change in Settings)") % [s["keyboard_size"],
			Instruments.note_with_octave(kb.x), Instruments.note_with_octave(kb.y)], 13, D.MUTED, false, true))
		_details.add_child(UI.segmented([["both", tr("Both hands"), true], ["left", tr("Left hand (teal)"), true],
			["right", tr("Right hand (orange)"), true]], s["keys_hand"], func(v):
			s["keys_hand"] = v
			_show_best(best_label, song)))
	_details.add_child(UI.label(tr("Difficulty"), 14, D.MUTED))
	var dots := RatingDots.new()
	var diffs := []
	for i in Instruments.DIFFICULTIES.size():
		diffs.append([i + 1, Instruments.level_name(i), true])
	_details.add_child(UI.segmented(diffs, s["difficulty"], func(v):
		s["difficulty"] = v
		dots.rating = Ratings.dots(_rating_of(song))
		_rate_again()
		_show_best(best_label, song)))
	var rated := HBoxContainer.new()
	rated.add_theme_constant_override("separation", 12)
	rated.add_child(UI.label(tr("How hard that is"), 14, D.MUTED))
	dots.rating = Ratings.dots(_rating_of(song))
	dots.tooltip_text = tr("From this song's speed, coordination, shapes, jumps and range")
	rated.add_child(dots)
	_details.add_child(rated)
	if s["play_as"] != "vocals":  # (every sung note is in every difficulty)
		var follow := UI.toggle(tr("Follow me: more or fewer notes as I play"), s["follow_me"], func(v): s["follow_me"] = v)
		follow.tooltip_text = tr("Starts on the difficulty above. Four good bars step it up; a rough patch eases it off.")
		_details.add_child(follow)
	_show_best(best_label, song)
	var runs: Array = main.scores.history(song["id"], Instruments.scored_as(s["play_as"]))
	var progress := HistoryChart.new()
	progress.runs = runs.slice(-24)
	_details.add_child(UI.label(_progress_text(runs), 14, D.MUTED, false, true))
	_details.add_child(progress)
	_details.add_child(UI.label(tr("Show notes as"), 14, D.MUTED))
	_details.add_child(UI.segmented([["names", tr("Names (G string, G chord)"), true],
		["diagram", tr("Diagram (neck, keyboard, kit)"), true]], s["mode"], func(v): s["mode"] = v))
	_details.add_child(UI.slider(tr("Speed"), s["speed"], 0.25, 1.5, 0.05, func(v): return "%d%%" % roundi(v * 100.0),
		func(v): s["speed"] = v))
	var stem: String = "drums" if s["play_as"] == "pads" else s["play_as"]
	if chart["audio"]["stems"].has(stem):
		_details.add_child(UI.slider(tr("Your part in the backing"), s["part_volume"], 0.0, 1.0, 0.05,
			func(v): return "%d%%" % roundi(v * 100.0), func(v): s["part_volume"] = v))
	if s["play_as"] in PartSound.PLAYED:
		var hear := UI.toggle(tr("Hear your part (the game plays it)"), s["hear_part"], func(v): main.hear_part(v, s["play_as"]))
		hear.tooltip_text = tr("How it should sound, at any speed.")
		_details.add_child(hear)
	_details.add_child(UI.toggle(tr("Wait mode (the song waits for you)"), s["wait_mode"], func(v): s["wait_mode"] = v))
	var by_ear := UI.toggle(tr("Listen, then play (two bars at a time)"), s["listen_first"], func(v): s["listen_first"] = v)
	by_ear.tooltip_text = tr("The game plays two bars with your part turned up, then it's your turn. Play them well and it moves on.")
	_details.add_child(by_ear)
	_details.add_child(UI.toggle(tr("3D highway"), s["perspective"], func(v): s["perspective"] = v))
	var play := UI.button(tr("Play"), _play.bind(song), true, Vector2(0, 58))
	play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var learn := UI.button(tr("Learn this song"), _learn.bind(song), false, Vector2(0, 58))
	learn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	learn.tooltip_text = tr("A guided walkthrough: each section slowly, then up to speed, then the whole song.")
	_footer.add_child(play)
	_footer.add_child(learn)
	var band := UI.button(tr("Play as a band…"), func():
		_stop_preview()
		main.show_band(song), false, Vector2(0, 44))
	band.tooltip_text = tr("Two to four players on one computer, each on their own instrument.")
	_details.add_child(band)
	if song["origin"] == "library":
		var part: String = "drums" if s["play_as"] == "pads" else s["play_as"]
		var unsure: int = chart["sections"].filter(func(sec): return part in sec.get("unsure", [])).size()
		if unsure > 0:
			_details.add_child(UI.label(tr_n("⚠ The analyser is unsure about %d section of this part: worth a check.",
				"⚠ The analyser is unsure about %d sections of this part: worth a check.", unsure) % unsure, 14, D.GOLD, false, true))
		var fix := UI.button(tr("Fix this chart"), func(): main.show_editor(song, s["play_as"]), false, Vector2(0, 44))
		fix.tooltip_text = tr("Correct notes, chords or drum hits the analyser got wrong; the original is kept.")
		_details.add_child(fix)
		_notes_row(song)
		var name_row := HBoxContainer.new()
		name_row.add_theme_constant_override("separation", 8)
		var name_label := UI.label(tr("Title and artist"), 15, D.MUTED)
		UI.shorten(name_label)
		name_row.add_child(name_label)
		name_row.add_child(UI.button(tr("Change…"), _rename.bind(song), false, Vector2(110, 40)))
		_details.add_child(name_row)
		var bg: Dictionary = chart.get("background", {})
		var bg_row := HBoxContainer.new()
		bg_row.add_theme_constant_override("separation", 8)
		var bg_label := UI.label(tr("Background: a video") if bg.get("kind", "") == "video" else
			(tr("Background: a picture") if not bg.is_empty() else tr("Background: none")), 15, D.MUTED)
		UI.shorten(bg_label)
		bg_row.add_child(bg_label)
		bg_row.add_child(UI.button(tr("Choose…"), _choose_background.bind(song), false, Vector2(110, 40)))
		if not bg.is_empty():
			bg_row.add_child(UI.button(tr("Remove"), _remove_background.bind(song), false, Vector2(100, 40)))
		_details.add_child(bg_row)
		var cover_row := HBoxContainer.new()
		cover_row.add_theme_constant_override("separation", 8)
		var has_cover := Covers.path_of(song) != ""
		var cover_label := UI.label(tr("Cover: the album's") if has_cover else tr("Cover: made up"), 15, D.MUTED)
		UI.shorten(cover_label)
		cover_row.add_child(cover_label)
		cover_row.add_child(UI.button(tr("Choose…"), _choose_cover.bind(song), false, Vector2(110, 40)))
		if has_cover:
			cover_row.add_child(UI.button(tr("Remove"), func():
				Covers.remove(song)
				main.show_library(song["id"]), false, Vector2(100, 40)))
		_details.add_child(cover_row)
		var vocals: Dictionary = chart["tracks"].get("vocals", {})
		var lyric_row := HBoxContainer.new()
		lyric_row.add_theme_constant_override("separation", 8)
		var lyric_label := UI.label(tr("Lyrics: %d words (%s)") % [vocals["lyrics"].size(), tr(vocals.get("lyricsSource", ""))]
			if not vocals.get("lyrics", []).is_empty() else tr("Lyrics: none yet"), 15, D.MUTED)
		UI.shorten(lyric_label)
		lyric_row.add_child(lyric_label)
		lyric_row.add_child(UI.button(tr("Lyrics…"), _edit_lyrics.bind(song), false, Vector2(110, 40)))
		_details.add_child(lyric_row)
		if chart["audio"]["stems"].has("vocals") and not main.importer.engine.is_empty() and _heard_by_an_older_analyser(vocals):
			var voices_row := HBoxContainer.new()
			voices_row.add_theme_constant_override("separation", 8)
			var voices_label := UI.label(tr("The vocals can be heard better now"), 15, D.MUTED)
			UI.shorten(voices_label)
			voices_row.add_child(voices_label)
			voices_row.add_child(UI.button(tr("Listen again"), _find_voices.bind(song), false, Vector2(140, 40)))
			_details.add_child(voices_row)
		if s["play_as"] == "vocals" and vocals.get("notes", []).is_empty():
			_details.add_child(UI.label(tr("Singing needs the song's vocals separated (stem separation on when it was imported)."),
				14, D.GOLD, false, true))
		_details.add_child(UI.button(tr("Share this song…"), _share.bind(song), false, Vector2(0, 44)))
		var exports := HFlowContainer.new()  # side by side where there's room
		exports.add_child(UI.button(tr("Export as MIDI…"), _export_midi.bind(song, "mid"), false, Vector2(0, 44)))
		exports.add_child(UI.button(tr("Export as sheet music (MusicXML)…"), _export_midi.bind(song, "musicxml"), false,
			Vector2(0, 44)))
		_details.add_child(exports)
		_details.add_child(UI.button(tr("Remove from my songs"), _confirm_remove.bind(song), false, Vector2(0, 44)))


static func _progress_text(runs: Array) -> String:
	if runs.is_empty():
		return Words.t("Progress: not played yet on this instrument")
	var best := 0.0
	for r in runs:
		best = maxf(best, float(r["acc"]))
	return TranslationServer.translate_plural("Progress: %d play · first %d%% · best %d%% · last %d%%", "Progress: %d plays · first %d%% · best %d%% · last %d%%", runs.size()) % [runs.size(),
		roundi(float(runs[0]["acc"]) * 100.0), roundi(best * 100.0), roundi(float(runs[-1]["acc"]) * 100.0)]


func _show_best(label: Label, song: Dictionary) -> void:
	var s: Dictionary = main.settings.data
	var b: Dictionary = main.scores.best(song["id"], Instruments.scored_as(s["play_as"]), int(s["difficulty"]))
	if b.is_empty():
		label.text = tr("No score yet on %s %s") % [Instruments.name_of(s["play_as"]), Instruments.level_name(int(s["difficulty"]) - 1)]
		label.add_theme_color_override("font_color", D.MUTED)
	else:
		label.text = tr("Your best: %d%% · %s%s") % [roundi(float(b["accuracy"]) * 100.0), Playfield._thousands(int(b["score"])),
			tr(" · full combo") if b.get("full_combo", false) else ""]
		label.add_theme_color_override("font_color", D.TEXT)


# ---- previews -----------------------------------------------------------------------------------

func _setlist_menu(song: Dictionary) -> MenuButton:
	var menu := MenuButton.new()
	menu.focus_mode = Control.FOCUS_ALL  # (Godot leaves a MenuButton out of Tab and the gamepad)
	menu.text = tr("Add to setlist…")
	menu.flat = false
	menu.custom_minimum_size = Vector2(150, 40)
	for state in ["normal", "hover", "pressed"]:
		menu.add_theme_stylebox_override(state, UI._button_style(state))
	menu.add_theme_font_override("font", D.condensed())
	menu.add_theme_font_size_override("font_size", 18)
	var names: Array = main.setlists.lists.map(func(l): return l["name"])
	for name in names:
		menu.get_popup().add_item(name)
	menu.get_popup().add_item(tr("A new setlist"))
	menu.get_popup().index_pressed.connect(func(i):
		var at: int = i if i < names.size() else main.setlists.create()
		main.setlists.add_song(at, song["id"])
		main.notify(tr("Added to %s") % main.setlists.lists[at]["name"])
		_select(_index_of(song["id"])))
	return menu


func _start_preview(song: Dictionary) -> void:
	## A snippet of the selected song (from its first chorus, or a third of the way in), faded in.
	if not main.settings.data["previews"] or song["id"] == _preview_id or main.screenshot_dir != "":
		return
	_stop_preview()
	_preview_id = song["id"]
	var files := Songs.audio_files(song)
	var folder: String = song["folder"]
	var mix: String = song["chart"]["audio"].get("mix", "")
	if mix != "" and FileAccess.file_exists(folder.path_join(mix)):
		files = {"mix": folder.path_join(mix)}
	var start := Songs.duration(song) / 3.0
	for sec in song["chart"]["sections"]:
		if "chorus" in str(sec["name"]).to_lower():
			start = sec["start"]
			break
	var level: float = linear_to_db(maxf(0.0001, float(main.settings.data["volume"]["music"]) * 0.8)) + main.song_gain(song)
	for name in files:
		var stream := AudioStreamOggVorbis.load_from_buffer(FileAccess.get_file_as_bytes(files[name]))
		if stream == null:
			continue
		var p: AudioStreamPlayer = QuietPlayer.new()
		p.stream = stream
		p.volume_db = -60.0
		add_child(p)
		p.play(minf(start, maxf(0.0, stream.get_length() - PREVIEW_SECONDS)))
		_preview.append(p)
	if _preview.is_empty():
		return
	_preview_tween = create_tween().set_parallel(true)
	for p in _preview:
		_preview_tween.tween_property(p, "volume_db", level, 0.8)
	_preview_tween.chain().tween_interval(PREVIEW_SECONDS - 1.6)
	_preview_tween.chain().tween_property(_preview[0], "volume_db", -60.0, 0.8)  # a new step: all fade together
	for p in _preview.slice(1):
		_preview_tween.tween_property(p, "volume_db", -60.0, 0.8)
	_preview_tween.chain().tween_callback(_stop_preview)


func _stop_preview() -> void:
	if _preview_tween:
		_preview_tween.kill()
		_preview_tween = null
	for p in _preview:
		if is_instance_valid(p):
			p.stop()
			p.queue_free()
	_preview.clear()


func _process(_delta: float) -> void:
	## Covers arrive a few at a time: a big library opens at once and fills in.
	var until := Time.get_ticks_usec() + 4000
	while not _covers_due.is_empty() and Time.get_ticks_usec() < until:
		var due: Array = _covers_due.pop_front()
		if due[0] < _list.item_count:
			_list.set_item_icon(due[0], Covers.with_rating(due[1], Ratings.dots(_rating_of(due[1])), 44))


func _tuning_choice(song: Dictionary, play_as: String) -> void:
	## Guitar and bass: the recording's tuning, an alternative the player prefers, or
	## the part re-placed on the player's own 7-string, ukulele, 5-string bass...
	var track := Songs.track(song, play_as)
	if Instruments.on_buttons(play_as):
		_details.add_child(UI.label(tr("On five buttons, for a guitar that's a game controller"), 15, D.TEXT, false, true))
		return
	if not track.has("tuning"):
		return
	var own := Instruments.player_tuning(play_as) if not Instruments.owns_standard(play_as) else {}
	if play_as == "guitar" and own.is_empty() and not track.get("chords", []).is_empty() and not track["tuning"].has("capo"):
		_capo_choice(song, track)
	if track["tuning"].get("alternatives", []).is_empty() and own.is_empty():
		_details.add_child(UI.label(tr("Tuning: %s") % track["tuning"]["name"], 15, D.TEXT))
		return
	var key := "%s:%s" % [song["id"], play_as]
	var choices: Dictionary = main.settings.data["tuning_choice"]
	var options := [[track["tuning"]["id"], tr("%s (as recorded)") % track["tuning"]["name"], true]]
	for alt in track["tuning"].get("alternatives", []):
		var label: String = alt["name"]
		if int(alt.get("octaveShifted", 0)) > 0:
			label += tr(" (%d notes moved an octave)") % int(alt["octaveShifted"])
		options.append([alt["id"], label, true])
	if not own.is_empty():
		options.append(["own", tr("Your %s") % (tr(own["label"]) + own["name"].trim_prefix(own["label"])), true])
	_details.add_child(UI.label(tr("Tuning"), 14, D.MUTED))
	_details.add_child(UI.segmented(options, main.settings.tuning_for(song["id"], play_as), func(v):
		if v == track["tuning"]["id"] and own.is_empty():
			choices.erase(key)
		else:
			choices[key] = v))


func _voice_choice(song: Dictionary) -> void:
	## Vocals: the tune, the harmony somebody sings in the song, or one the game makes up.
	var voices := Harmony.available(song)
	if voices.size() < 2:
		return
	var choices: Dictionary = main.settings.data["tuning_choice"]
	var key := "%s:vocals" % song["id"]
	var now := Harmony.voice_of(str(choices.get(key, "")))
	if not now in voices:
		now = "tune"
	_details.add_child(UI.label(tr("You sing"), 14, D.MUTED))
	_details.add_child(UI.segmented(voices.map(func(v): return [v, Harmony.name_of(v), true]), now, func(v):
		if v == "tune":
			choices.erase(key)
		else:
			choices[key] = "voice:" + v))
	var found: int = Songs.track(song, "vocals").get("harmony", []).size()
	var about := tr("The thirds are made up by the game, from the song's key and chords.")
	if found > 0:
		about = tr("Somebody sings along in this song: %d notes. ") % found + about
	_details.add_child(UI.label(about, 13, D.MUTED, false, true))
	_details.add_child(UI.toggle(tr("Guide tone (sings your part with you)"), main.settings.data["guide_tone"],
		func(v): main.settings.data["guide_tone"] = v))


func _capo_choice(song: Dictionary, track: Dictionary) -> void:
	## A capo turns many songs' chords into open shapes; the fret that does it best is marked.
	var choices: Dictionary = main.settings.data["tuning_choice"]
	var key := "%s:guitar" % song["id"]
	var now := ChordShapes.capo_of(str(choices.get(key, "")))
	var best := ChordShapes.best_capo(track["chords"])
	var pick := OptionButton.new()
	pick.fit_to_longest_item = false
	pick.custom_minimum_size = Vector2(0, 42)
	pick.add_item(tr("No capo"))
	for fret in range(1, ChordShapes.HIGHEST_CAPO + 1):
		pick.add_item(tr("Capo %d   ·   %d%% open chords%s") % [fret, roundi(ChordShapes.open_share(track["chords"], fret) * 100.0),
			tr("   ★ easiest") if fret == best else ""])
	pick.select(now)
	pick.item_selected.connect(func(i):
		if i > 0:
			choices[key] = "capo:%d" % i
		elif now > 0:
			choices.erase(key)
		_select(_index_of(song["id"])))
	_details.add_child(UI.label(tr("Capo  (fret %d makes this one easiest)") % best if best > 0 else tr("Capo"), 14, D.MUTED))
	_details.add_child(pick)


func _play(song: Dictionary) -> void:
	_stop_preview()
	main.settings.save()
	main.show_play(song, main.settings.data["play_as"])


func _learn(song: Dictionary) -> void:
	var s: Dictionary = main.settings.data
	# (On real strings, also for somebody whose songs are on five buttons.)
	var tuning_id: String = "" if Instruments.on_buttons(s["play_as"]) else main.settings.tuning_for(song["id"], s["play_as"])
	var probe := Targets.build(song, s["play_as"], s["difficulty"], main.settings.keyboard(), tuning_id)
	main.settings.save()
	main.show_play(song, s["play_as"], Lessons.learn_song(song, s["play_as"], probe["targets"], probe["tuning"]))


# ---- backgrounds and song packs -----------------------------------------------------------------

static func _blank_cover() -> Texture2D:
	var img := Image.create(44, 56, false, Image.FORMAT_RGBA8)
	img.fill_rect(Rect2i(0, 0, 44, 44), Color(D.SURFACE_HI, 0.5))
	return ImageTexture.create_from_image(img)


func _choose_cover(song: Dictionary) -> void:
	var dialog := _dialog(FileDialog.FILE_MODE_OPEN_FILE, ["*.png, *.jpg, *.jpeg, *.webp ; Pictures"])
	dialog.file_selected.connect(func(path: String):
		var error := Covers.set_cover(song, path)
		main.notify(error if error != "" else tr("Cover changed."))
		main.show_library(song["id"]))
	dialog.popup_centered_ratio(0.7)


func _choose_background(song: Dictionary) -> void:
	var dialog := _dialog(FileDialog.FILE_MODE_OPEN_FILE, ["*.png, *.jpg, *.jpeg, *.webp ; Pictures",
		"*.ogv, *.mp4, *.mov, *.webm, *.mkv, *.m4v ; Videos", "* ; All files"])
	dialog.file_selected.connect(func(path: String):
		main.notify(tr("Adding the background…"))
		var host := main
		var engine: Array = main.importer.engine
		var worker := Thread.new()
		worker.start(func():
			var error := SongMedia.set_background(song, path, engine)
			host.job_done.call_deferred(worker, error if error != "" else tr("Background added."), song["id"])))
	dialog.popup_centered_ratio(0.7)


func _remove_background(song: Dictionary) -> void:
	SongMedia.remove_background(song)
	main.show_library(song["id"])


func _share(song: Dictionary) -> void:
	var box := ConfirmationDialog.new()
	box.cancel_button_text = tr("Cancel")
	box.title = tr("Share this song")
	box.ok_button_text = tr("Save pack…")
	var v := VBoxContainer.new()
	v.add_child(UI.label(tr("Saves one .riffline file with the chart, your fixes, the pad sounds and the background. "
		+ "Whoever opens it attaches their own copy of the song. The lyrics go with the audio: only when you tick the box."),
		14, D.TEXT, false, true))
	var audio := CheckBox.new()
	audio.text = tr("Include the song's audio and lyrics (only if you have the right to share them)")
	v.add_child(audio)
	v.custom_minimum_size = Vector2(520, 0)
	box.add_child(v)
	box.confirmed.connect(func():
		var save := _dialog(FileDialog.FILE_MODE_SAVE_FILE, ["*.riffline ; Riffline song packs"])
		save.current_file = Importer.file_name(Songs.title(song)) + ".riffline"
		save.file_selected.connect(func(path: String):
			var error := SongMedia.export_pack(song, path, audio.button_pressed)
			main.notify(error if error != "" else tr("Saved %s") % path.get_file()))
		save.popup_centered_ratio(0.7))
	add_child(box)
	box.popup_centered()


func _export_midi(song: Dictionary, format := "mid") -> void:
	## The chart as a MIDI file for a DAW, or as MusicXML sheet music (with tab) for a notation
	## program: every part, the song's tempo, sections and chord names. Lyrics only when ticked.
	var xml := format == "musicxml"
	var box := ConfirmationDialog.new()
	box.cancel_button_text = tr("Cancel")
	box.title = tr("Export as sheet music") if xml else tr("Export as MIDI")
	box.ok_button_text = tr("Save…")
	var v := VBoxContainer.new()
	if xml:
		v.add_child(UI.label(tr("Saves a .musicxml score for MuseScore, Guitar Pro, Sibelius or Dorico: every part on "
			+ "its own staff (guitar and bass with tab, keys split between the hands), chord symbols, sections, "
			+ "and the song's tempo, key and time signatures. Notes are rounded to sixteenths."), 14, D.TEXT, false, true))
	else:
		v.add_child(UI.label(tr("Saves a .mid file with every part on its own track (with your chart fixes), the song's "
			+ "tempo map, its sections and the chord names. Line it up with the recording at the very start."),
			14, D.TEXT, false, true))
	var words := CheckBox.new()
	words.text = tr("Include the lyrics (only if you have the right to share them)")
	if not song["chart"]["tracks"].get("vocals", {}).get("lyrics", []).is_empty():
		v.add_child(words)
	v.custom_minimum_size = Vector2(520, 0)
	box.add_child(v)
	box.confirmed.connect(func():
		var ext := ".musicxml" if xml else ".mid"
		var save := _dialog(FileDialog.FILE_MODE_SAVE_FILE, ["*.musicxml ; MusicXML scores"] if xml else ["*.mid ; MIDI files"])
		save.current_file = Importer.file_name(Songs.title(song)) + ext
		save.file_selected.connect(func(path: String):
			path = UI.with_ending(path, ext)
			var error: String = MusicXmlExport.save(song["chart"], path, words.button_pressed) if xml else \
				MidiExport.save(song["chart"], path, words.button_pressed)
			if error == "":
				main.award(main.achievements.on_export())
			main.notify(error if error != "" else tr("Saved %s") % path.get_file()))
		save.popup_centered_ratio(0.7))
	add_child(box)
	box.popup_centered()


func _share_dialog(script: GDScript) -> void:
	## Songs over Wi-Fi: send from this computer, or get from one (see song_share.gd).
	var dialog: AcceptDialog = script.new()
	dialog.set("main", main)
	add_child(dialog)
	dialog.popup_centered()


func _open_pack() -> void:
	var dialog := _dialog(FileDialog.FILE_MODE_OPEN_FILE, ["*.riffline ; Riffline song packs", "* ; All files"])
	dialog.file_selected.connect(func(path: String):
		var result := SongMedia.import_pack(path)
		if result["error"] != "":
			main.notify(result["error"])
		elif result["needs_audio"]:
			_ask_for_audio(result["folder"])
		else:
			main.notify(tr("Added the song."))
			main.show_library(String(result["folder"]).get_file()))
	dialog.popup_centered_ratio(0.7)


func _notes_row(song: Dictionary) -> void:
	## Where the notes come from, and a file to take them from instead.
	if main.importer.engine.is_empty():
		return
	var from := NotesDialog.summary(song["chart"])
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var about := tr("Notes: heard in the recording") if from == "" else tr("Notes: from %s") % from
	if song["chart"].get("analysis", {}).get("separation", "") == "played by Riffline":  # it came with no recording
		about = tr("From %s, played by Riffline") % song["chart"]["song"].get("sourceFile", from)
	var label := UI.label(about, 15, D.MUTED)
	UI.shorten(label)
	row.add_child(label)
	var use := UI.button(tr("Use a file…"), _pick_notes.bind(song), false, Vector2(130, 40))
	use.tooltip_text = tr("The exact notes, from a MIDI file, a Guitar Pro tab or a score (MusicXML) of this song. Riffline lines them up with your recording.")
	row.add_child(use)
	if from != "" and FileAccess.file_exists(String(song["folder"]).path_join("chart.original.json")):
		row.add_child(UI.button(tr("Put back"), _put_notes_back.bind(song), false, Vector2(110, 40)))
	_details.add_child(row)


func offer_notes(path: String) -> bool:
	## A MIDI file or score dropped here: for the song that's showing, or a song of its own?
	var at := _index_of(select_id)
	var song: Dictionary = Songs.full(songs[at]) if at >= 0 and at < songs.size() else {}
	if song.is_empty() or song["id"] != select_id or song["origin"] != "library" or main.importer.engine.is_empty():
		return false
	var dialog := ConfirmationDialog.new()
	dialog.title = path.get_file()
	dialog.dialog_text = tr("Are these the notes of \"%s\", to line up with its recording, or a song of their own?") % Songs.title(song)
	dialog.dialog_autowrap = true
	dialog.min_size = Vector2i(480, 0)
	dialog.ok_button_text = tr("For this song")
	dialog.cancel_button_text = tr("Cancel")
	dialog.add_button(tr("A new song"), true, "new")
	dialog.confirmed.connect(_read_notes.bind(song, path))
	dialog.custom_action.connect(func(_a):
		dialog.hide()
		if main.importer.add_files(PackedStringArray([path])) > 0:
			main.notify(tr_n("Importing %d song. Keep playing while it works.", "Importing %d songs. Keep playing while it works.", 1) % 1))
	add_child(dialog)
	dialog.popup_centered()
	return true


func _pick_notes(song: Dictionary) -> void:
	var dialog := _dialog(FileDialog.FILE_MODE_OPEN_FILE, NOTE_FILTERS)
	dialog.file_selected.connect(func(path: String): _read_notes(song, path))
	dialog.popup_centered_ratio(0.7)


func _read_notes(song: Dictionary, path: String) -> void:
	## Asks the analyser what's in the file, then the player what each part is for.
	var engine: Array = main.importer.engine
	var worker := Thread.new()
	worker.start(func():
		var out := []
		var args: Array = engine.slice(1) + ["notes", path]
		var code := OS.execute(engine[0], PackedStringArray(args), out, true)
		_choose_parts.call_deferred(worker, song, path, code, "".join(out).strip_edges().split("\n")[-1]))


func _choose_parts(worker: Thread, song: Dictionary, path: String, code: int, said: String) -> void:
	worker.wait_to_finish()
	var about = JSON.parse_string(said) if code == 0 else null
	if not about is Dictionary:
		main.notify(tr("Couldn't use those notes: %s") % Importer.readable_error(said.trim_prefix("error: ")), 8.0)
		return
	var dialog := NotesDialog.new()
	dialog.song = song
	dialog.about = about
	dialog.file = path
	dialog.chosen.connect(func(use: Dictionary):
		if use.is_empty():
			main.notify(tr("No part was chosen, so nothing changed."))
		else:
			_stop_preview()
			main.importer.add_notes(song["folder"], path, use))
	add_child(dialog)
	dialog.popup_centered()


func _put_notes_back(song: Dictionary) -> void:
	var dialog := ConfirmationDialog.new()
	dialog.cancel_button_text = tr("Cancel")
	dialog.ok_button_text = tr("Put back")
	dialog.dialog_text = tr("Go back to the notes the analyser heard? Fixes you made in the chart editor go too.")
	dialog.dialog_autowrap = true
	dialog.min_size = Vector2i(480, 0)
	dialog.confirmed.connect(func():
		main.notify(tr("The analyser's notes are back.") if Songs.put_back(song) else tr("Couldn't save the chart."))
		main.show_library(song["id"]))
	add_child(dialog)
	dialog.popup_centered()


func _edit_lyrics(song: Dictionary) -> void:
	## Paste lyrics (or load an .lrc / .txt): the analyser lines them up with the sung notes.
	if main.importer.engine.is_empty():
		main.notify(tr("Adding lyrics needs the song analyser (see Settings)."), 8.0)
		return
	var dialog := ConfirmationDialog.new()
	dialog.cancel_button_text = tr("Cancel")
	dialog.title = tr("Lyrics: %s") % Songs.title(song)
	dialog.ok_button_text = tr("Save")
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(720, 460)
	box.add_child(UI.label(tr("Paste the words, one sung line per line, or load an .lrc file (with times, the most "
		+ "accurate). They stay with this song on this device."), 15, D.MUTED, false, true))
	var text := TextEdit.new()
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	var current: Array = song["chart"]["tracks"].get("vocals", {}).get("lyrics", [])
	var lines := {}
	for w in current:
		lines[int(w["line"])] = Lyrics.line([lines.get(int(w["line"]), ""), str(w["text"])])
	var keys := lines.keys()
	keys.sort()
	text.text = "\n".join(keys.map(func(k): return lines[k]))
	box.add_child(text)
	box.add_child(UI.button(tr("Load a file (.lrc or .txt)…"), func():
		var pick := _dialog(FileDialog.FILE_MODE_OPEN_FILE, ["*.lrc, *.txt ; Lyrics", "* ; All files"])
		pick.file_selected.connect(func(path: String): text.text = _read_text(path))
		pick.popup_centered_ratio(0.7), false, Vector2(0, 40)))
	dialog.add_child(box)
	dialog.confirmed.connect(func():
		var tmp := "user://lyrics-edit.txt"
		var f := FileAccess.open(tmp, FileAccess.WRITE)
		f.store_string(text.text)
		f.close()
		var folder: String = song["folder"]
		main.notify(tr("Lining up the lyrics…"))
		var host := main
		var engine: Array = main.importer.engine
		var worker := Thread.new()
		worker.start(func():
			var out := []
			var args: Array = engine.slice(1) + ["lyrics", ProjectSettings.globalize_path(folder),
				ProjectSettings.globalize_path(tmp)]
			var code := OS.execute(engine[0], PackedStringArray(args), out, true)
			var last: String = "".join(out).strip_edges().split("\n")[-1].trim_prefix("error: ")
			var result: Variant = JSON.parse_string(last) if code == 0 and last.begins_with("{") else {}
			host.job_done.call_deferred(worker, Lyrics.saved(str(result.get("times", "")) if result is Dictionary else "") if code == 0 else
				tr("Couldn't add those lyrics: ") + Importer.readable_error(last), folder.get_file())))
	add_child(dialog)
	dialog.popup_centered()


func _read_text(path: String) -> String:
	## A text file in whatever encoding: the analyser knows the old ones (engine/text.py).
	var engine: Array = main.importer.engine
	var out := []
	if OS.execute(engine[0], PackedStringArray(engine.slice(1) + ["text", path]), out) == 0 and not out.is_empty():
		var said = JSON.parse_string(str(out[0]).strip_edges())
		if said is Dictionary and said.has("text"):
			return said["text"]
	return FileAccess.get_file_as_string(path)


static func _heard_by_an_older_analyser(vocals: Dictionary) -> bool:
	return not vocals.is_empty() and vocals.get("source", "") != "demo" and int(vocals.get("listener", 0)) < LISTENER


func _find_voices(song: Dictionary) -> void:
	## Songs imported by an older analyser (see LISTENER in voices.py): it listens to the vocals again.
	main.notify(tr("Listening to the vocals again…"), 8.0)
	var folder: String = song["folder"]
	var host := main
	var engine: Array = main.importer.engine
	var worker := Thread.new()
	worker.start(func():
		var out := []
		var args: Array = engine.slice(1) + ["voices", ProjectSettings.globalize_path(folder)]
		var code := OS.execute(engine[0], PackedStringArray(args), out, true)
		var last: String = "".join(out).strip_edges().split("\n")[-1]
		var found = JSON.parse_string(last) if code == 0 else null
		var message := tr("Couldn't do that: ") + Importer.readable_error(last.trim_prefix("error: "))
		if typeof(found) == TYPE_DICTIONARY:
			message = tr("Done. There's a harmony too: %d notes.") % int(found["harmony"]) if int(found.get("harmony", 0)) > 0 \
				else tr("Done: one voice all through. You can still sing a third above or below.")
		host.job_done.call_deferred(worker, message, folder.get_file()))


func _ask_for_audio(folder: String) -> void:
	if main.importer.engine.is_empty():
		main.notify(tr("This pack has no audio. Attaching your copy needs the song analyser (see Settings)."), 8.0)
		return
	main.notify(tr("This pack has no audio: choose your copy of the song."), 8.0)
	var dialog := _dialog(FileDialog.FILE_MODE_OPEN_FILE, AUDIO_FILTERS)
	dialog.file_selected.connect(func(path: String):
		main.notify(tr("Attaching your copy of the song…"), 10.0)
		var host := main
		var engine: Array = main.importer.engine
		var worker := Thread.new()
		worker.start(func():
			var out := []
			var args: Array = engine.slice(1) + ["attach-audio", ProjectSettings.globalize_path(folder), path]
			var code := OS.execute(engine[0], PackedStringArray(args), out, true)
			var last: String = "".join(out).strip_edges().split("\n")[-1].trim_prefix("error: ")
			host.job_done.call_deferred(worker, tr("Song ready.") if code == 0 else
				tr("Couldn't attach that audio: ") + Importer.readable_error(last), folder.get_file())))
	dialog.popup_centered_ratio(0.7)


func _rename(song: Dictionary) -> void:
	## Files without tags come in under their file name.
	var dialog := ConfirmationDialog.new()
	dialog.cancel_button_text = tr("Cancel")
	dialog.title = tr("Title and artist")
	dialog.ok_button_text = tr("Save")
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(480, 0)
	var fields := []
	for spec in [[tr("Title"), Songs.title(song)], [tr("Artist"), str(song["chart"]["song"].get("artist", ""))]]:
		box.add_child(UI.label(spec[0], 14, D.MUTED))
		var edit := LineEdit.new()
		edit.text = spec[1]
		edit.max_length = 200
		edit.custom_minimum_size = Vector2(0, 44)
		box.add_child(edit)
		fields.append(edit)
		dialog.register_text_enter(edit)
	dialog.add_child(box)
	dialog.confirmed.connect(func():
		if Songs.rename(song, fields[0].text, fields[1].text):
			main.show_library(song["id"])
		else:
			main.notify(tr("A song needs a title.")))
	add_child(dialog)
	dialog.popup_centered()
	fields[0].grab_focus()
	fields[0].select_all()


func _confirm_remove(song: Dictionary) -> void:
	var dialog := ConfirmationDialog.new()
	dialog.cancel_button_text = tr("Cancel")
	dialog.dialog_text = tr("Remove \"%s\" from your songs?\nIt stays in Recently removed for 30 days, then its chart and audio are deleted from Riffline (your original file isn't touched).") % Songs.title(song)
	dialog.ok_button_text = tr("Remove")
	dialog.confirmed.connect(func():
		var name := str(song["folder"]).get_file()
		var host: Node = main
		if not Songs.remove(song):
			main.notify(tr("Couldn't remove %s.") % Songs.title(song))
			return
		main.notify_undo(tr("Removed %s") % Songs.title(song), func():
			var back := Songs.restore(name)
			if back == "":
				host.notify(host.tr("Couldn't bring %s back.") % Songs.title(song))
			elif host.current and host.current.get_script().resource_path == "res://scripts/screens/library.gd":
				host.show_library(back))
		main.show_library())
	add_child(dialog)
	dialog.popup_centered()


func _mmss(t: float) -> String:
	return "%d:%02d" % [int(t / 60.0), int(fmod(t, 60.0))]


# ---- adding songs ---------------------------------------------------------------------------------

func _dialog(mode: FileDialog.FileMode, filters: Array) -> FileDialog:
	return UI.file_dialog(self, mode, filters)


func _import_audio() -> void:
	var dialog := _dialog(FileDialog.FILE_MODE_OPEN_FILES, IMPORT_FILTERS)
	dialog.files_selected.connect(func(paths): main.import_files(paths))
	dialog.popup_centered_ratio(0.7)


func _add_folder() -> void:
	var dialog := _dialog(FileDialog.FILE_MODE_OPEN_DIR, [])
	dialog.dir_selected.connect(_copy_song_folder)
	dialog.popup_centered_ratio(0.7)


func _copy_song_folder(path: String) -> void:
	## One song's folder, or a folder of them (as "Copy songs to a folder…" makes on another computer).
	var found := SongFolders.found_in(path)
	if found.is_empty():
		main.notify(tr("There are no Riffline songs in that folder."))
		return
	_copy_with(func(): main.folders.bring_in(found), true)


func _copy_with(start: Callable, into_library: bool, to := "") -> void:
	## Runs a copy by song_folders.gd, its progress in the corner, and says how it went.
	var copier: RefCounted = main.folders
	if copier.busy():
		main.notify(tr("Songs are being copied already."))
		return
	for c in copier.progress.get_connections():
		copier.progress.disconnect(c["callable"])
	for c in copier.finished.get_connections():
		copier.finished.disconnect(c["callable"])
	var host: Node = main
	copier.progress.connect(func(text, fraction): host.copying.call_deferred(text, fraction))
	copier.finished.connect(func(result): SongFolders.told(host, result, into_library, to), CONNECT_ONE_SHOT)
	start.call()


func _show_removed() -> void:
	## The bin: each song back, or gone for good.
	var dialog := AcceptDialog.new()
	dialog.title = tr("Recently removed")
	dialog.ok_button_text = tr("Done")
	dialog.min_size = Vector2i(560, 0)
	var box := VBoxContainer.new()
	var about := UI.label(tr("Songs you removed stay here for 30 days, with their fixes and sound."), 15, D.MUTED, false, true)
	about.custom_minimum_size = Vector2(520, 0)
	box.add_child(about)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true  # (moving through it with keys, a pad or a screen reader shows what's chosen)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, 100 if UI.compact() else 240)
	scroll.add_child(list)
	box.add_child(scroll)
	var refill := func(again: Callable) -> void:
		for c in list.get_children():
			c.queue_free()
		for entry in Songs.removed():
			var row := HBoxContainer.new()
			var name := UI.label("%s%s" % [entry["title"], ("  ·  " + entry["artist"]) if entry["artist"] != "" else ""], 15, D.TEXT, false, true)
			name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(name)
			var id: String = entry["name"]
			row.add_child(UI.button(tr("Bring back"), func():
				var back := Songs.restore(id)
				main.notify(tr("%s is back.") % entry["title"] if back != "" else tr("Couldn't bring %s back.") % entry["title"])
				dialog.hide()
				main.show_library(back), false, Vector2(130, 38)))
			row.add_child(UI.button(tr("Delete"), func():
				var sure := ConfirmationDialog.new()
				sure.title = tr("Delete for good?")
				sure.dialog_text = tr("%s will be deleted for good, with its fixes and sound. This can't be undone.") % entry["title"]
				sure.dialog_autowrap = true
				sure.min_size = Vector2i(440, 0)
				sure.ok_button_text = tr("Delete")
				sure.cancel_button_text = tr("Cancel")
				sure.confirmed.connect(func():
					Songs.forget(id)
					again.call(again))
				sure.visibility_changed.connect(func():
					if not sure.visible:
						sure.queue_free())
				dialog.add_child(sure)
				sure.popup_centered(), false, Vector2(100, 38)))
			list.add_child(row)
	refill.call(refill)
	dialog.add_child(box)
	add_child(dialog)
	dialog.popup_centered()


func _copy_out() -> void:
	## Ticks for the songs to copy, then the folder.
	var own := songs.filter(func(s): return s["origin"] == "library")
	if own.is_empty():
		main.notify(tr("Your library has no songs of your own to send yet: import some first."))
		return
	var dialog := ConfirmationDialog.new()
	dialog.title = tr("Copy songs to a folder")
	dialog.ok_button_text = tr("Choose the folder…")
	dialog.cancel_button_text = tr("Cancel")
	dialog.min_size = Vector2i(520, 0)
	var box := VBoxContainer.new()
	var about := UI.label(tr("Each song goes into a folder of its own, with its sound, for your own devices. On another computer, or a phone that reads the same cloud folder: Add songs from a folder…"),
		15, D.MUTED, false, true)
	about.custom_minimum_size = Vector2(480, 0)  # (a wrapping label needs a width, or it stands a word to a line)
	box.add_child(about)
	var ticks := []
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL  # (the whole width, so the titles have room)
	for song in own:
		var tick := CheckBox.new()
		tick.text = Songs.title(song) + (("  ·  " + str(song["chart"]["song"]["artist"])) if str(song["chart"]["song"].get("artist", "")) != "" else "")
		tick.button_pressed = true
		tick.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART  # a long title takes two lines rather than widening the window
		tick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tick.tooltip_text = tick.text
		ticks.append([tick, song])
		list.add_child(tick)
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true  # (moving through it with keys, a pad or a screen reader shows what's chosen)
	scroll.custom_minimum_size = Vector2(0, 100 if UI.compact() else 240)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.add_child(list)
	box.add_child(scroll)
	var row := HBoxContainer.new()
	row.add_child(UI.button(tr("All"), func(): for t in ticks: t[0].button_pressed = true, false, Vector2(90, 38)))
	row.add_child(UI.button(tr("None"), func(): for t in ticks: t[0].button_pressed = false, false, Vector2(90, 38)))
	box.add_child(row)
	dialog.add_child(box)
	dialog.confirmed.connect(func():
		var chosen := ticks.filter(func(t): return t[0].button_pressed).map(func(t): return t[1])
		if chosen.is_empty():
			return
		var pick := _dialog(FileDialog.FILE_MODE_OPEN_DIR, [])
		pick.dir_selected.connect(func(to: String): _copy_with(func(): main.folders.send_out(chosen, to), false, to))
		pick.popup_centered_ratio(0.7))
	add_child(dialog)
	dialog.popup_centered()



