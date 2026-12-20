extends SceneTree
## How long the game takes, with a big library and long songs (make one with scripts/big_library.py):
##   godot --headless --audio-driver Dummy --path godot --script res://tests/measure_speed.gd -- --library=FOLDER [--song=long-28]
## Prints one line per thing measured: "SPEED what: ms". Use a library made for it, and APPDATA (or HOME) somewhere else.

const Songs := preload("res://scripts/songs.gd")

var main: Control
var opt := {"library": "", "song": "long-28"}


func _initialize() -> void:
	_go.call_deferred()


func _ms(what: String, began: int) -> void:
	print("SPEED %s: %.1f ms" % [what, (Time.get_ticks_usec() - began) / 1000.0])


func _frames(what: String, count: int, each := Callable()) -> void:
	## The longest and the usual frame while something goes on.
	var times := []
	for i in count:
		if each.is_valid():
			each.call(i)
		var began := Time.get_ticks_usec()
		await process_frame
		times.append((Time.get_ticks_usec() - began) / 1000.0)
	times.sort()
	print("SPEED %s, frame: %.1f ms usual, %.1f ms longest" % [what, times[times.size() / 2], times[-1]])


func _go() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		opt[kv[0]] = kv[1] if kv.size() > 1 else ""
	Songs.library_override = opt["library"]
	DirAccess.remove_absolute(opt["library"].path_join("song-index.json"))
	var began := Time.get_ticks_usec()
	var all := Songs.list_songs()
	_ms("the song index made, %d songs" % all.size(), began)
	load("res://scripts/song_index.gd")._library = ""
	began = Time.get_ticks_usec()
	Songs.list_songs()
	_ms("the song index read again (starting the game)", began)
	began = Time.get_ticks_usec()
	Songs.list_songs()
	_ms("the songs listed again", began)
	began = Time.get_ticks_usec()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	_ms("the game started, to its menu", began)
	await create_timer(1.0).timeout  # (nobody chooses quicker than that)
	for kept in [main.settings, main.scores, main.achievements, main.setlists]:
		kept.persist = false
	main.settings.data.merge({"onboarded": true, "reduce_motion": true, "previews": false}, true)
	AudioServer.set_bus_mute(0, true)
	for i in 300:  # (some scores, so that sorting by them has work to do)
		main.scores.data["bests"]["song-%04d|drums|2" % i] = {"score": i * 7, "accuracy": fmod(i * 0.37, 1.0), "best_streak": 3, "full_combo": false, "plays": 1, "when": 0}
		main.scores.data["played"]["song-%04d" % i] = i
	began = Time.get_ticks_usec()
	main.show_library()
	_ms("the song list opened", began)
	await _frames("the song list, covers coming in", 60)
	var list: Control = main.current
	var search: LineEdit = list._search
	for text in ["n", "ni", "nig", "nigh", "night", ""]:
		began = Time.get_ticks_usec()
		search.text = text
		search.text_changed.emit(text)
		_ms("searching \"%s\"" % text, began)
	for by in ["title", "artist", "added", "played", "best", "easiest", "hardest"]:
		main.settings.data["library_sort"] = by
		began = Time.get_ticks_usec()
		list._fill_list()
		_ms("sorted by %s" % by, began)
	main.settings.data["library_sort"] = "title"
	list._fill_list()
	began = Time.get_ticks_usec()
	for i in 20:
		list._list.select(i)
		list._list.item_selected.emit(i)
	print("SPEED 20 songs chosen one after the other, each: %.1f ms" % ((Time.get_ticks_usec() - began) / 20000.0))
	print("SPEED memory with the song list: %.0f MB" % (OS.get_static_memory_usage() / 1e6))
	var long := Songs.load_song(opt["library"].path_join(opt["song"]), "library")
	for part in ["drums", "bass", "vocals"]:
		began = Time.get_ticks_usec()
		var play: Control = main.show_play(long, part)
		_ms("a %.0f-minute song opened to play %s" % [Songs.duration(long) / 60.0, part], began)
		await _frames("playing %s" % part, 240)
		main.transport.seek(Songs.duration(long) * 0.8)
		await _frames("playing %s near the end" % part, 120)
	print("SPEED memory while playing: %.0f MB" % (OS.get_static_memory_usage() / 1e6))
	began = Time.get_ticks_usec()
	main.show_editor(long, "drums")
	_ms("the long song opened in the chart editor", began)
	var editor: Control = main.current
	await _frames("the chart editor", 60)
	began = Time.get_ticks_usec()
	for i in 10:
		editor._remember()
		editor.chart["tracks"]["drums"]["notes"][i]["t"] += 0.01
		editor._changed()
	_ms("10 changes in the editor", began)
	await _frames("the chart editor while it plays", 120, func(i): if i == 0: editor._toggle_play())
	editor._toggle_play()
	began = Time.get_ticks_usec()
	editor._seek(Songs.duration(long) * 0.9)
	_ms("jumping to near the end in the editor", began)
	editor.dirty = false
	main.show_menu()
	await process_frame
	print("SPEED done")
	quit()
