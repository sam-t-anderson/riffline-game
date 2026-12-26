## Opens every screen at desktop, tablet and phone sizes and looks for what makes a screen
## unusable: buttons too narrow for their words, controls off the edge, contents spilling out of
## their box, text squeezed into a tall thin column. Run:
##   godot --headless --path godot --script res://tests/check_layout.gd
## Exits with 1 and lists what's wrong, if anything. Add `-- --size=1280x760` for just one of the sizes,
## and `--language=es` for another language. `--language=xx` is the tryout (words.gd): every text a third
## longer and full of accents, which also finds the ones still in plain English.
extends SceneTree

const D := preload("res://scripts/draw.gd")
const Songs := preload("res://scripts/songs.gd")
const Words := preload("res://scripts/words.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Lessons := preload("res://scripts/lessons.gd")
const Setlists := preload("res://scripts/setlists.gd")
const NotesDialog := preload("res://scripts/screens/notes_dialog.gd")
const Controllers := preload("res://scripts/controllers.gd")

const SIZES := [Vector2i(1280, 760), Vector2i(1280, 960), Vector2i(1126, 520), Vector2i(900, 520)]
const MORE_SONGS := 14
const ENOUGH := 0.6  ## a button must show this much of its words (long ones end in "…")
const ENOUGH_STRETCHED := 0.45  ## the same, for words a third longer

var main: Control
var demo := {}
var problems := {}  ## "what" -> [where it was seen]
var opened := 0
var tryout := false
var sung := {"one": 1, "two": 1, "three": 1, "four": 1, "and": 1}  ## words of the songs: they stay as they are
var here := ""  ## the screen being looked at
## Drawn only to look at: a screen reader has nothing to say about them.
const SILENT := ["backdrop.gd"]
## What charts, players and devices bring along, which stays as it is in any language.
const NAMES := ["A score with a fairly long name of its own.musicxml", "The right hand of the grand piano", "The left hand of the grand piano", "Kit",
	"The Unreasonably Long Title of a Song That Goes On (Live at the Old Theatre, 2019 Remaster)",
	"Somebody & the Very Long Band Name Orchestra", "First Light (demo)", "Another song", "A setlist with a fairly long name", "A setlist", "Riffline", "A guitar controller with a fairly long name of its own", "A guitar controller… (2)", "A guitar controller…", "Drum kit controller",
	"RIFFLINE", "Drop D", "E Standard", "E standard", "B standard", "Alesis", "Nitro Max", "Launchpad", "Godot", "Default", "English", "Español", "Français", "Deutsch", "Português", "Русский", "日本語", "Language", "Tryout",
	"standard", "Backspace", "README", "Wi-Fi", "MIDI", "Mine",
	"maj", "min", "sus", "dim", "aug", "add"]  # (kinds of chord)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Songs.library_override = "user://layout-check-%d" % OS.get_process_id()  # no songs of the player's own
	_add_own_song()
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE  # the canvas is exactly the size under test
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.scores.data = load("res://scripts/scores.gd").new().data
	main.achievements.data = {"unlocked": {}, "instruments": {}}
	main.settings.persist = false
	main.engine_download.source = ""  # (the web isn't asked)
	main.scores.persist = false
	main.achievements.persist = false
	main.setlists.persist = false
	main.settings.data = load("res://scripts/settings.gd").new().data  # the defaults, not the player's
	main.settings.data["reduce_motion"] = true
	AudioServer.set_bus_mute(0, true)
	demo = Songs.load_song("res://songs/demo", "builtin")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--language="):
			main.settings.data["language"] = a.trim_prefix("--language=")
			Words.use(main.settings.data["language"])
			tryout = Words.current == Words.TRYOUT
	for w in demo["chart"]["tracks"]["vocals"]["lyrics"]:
		sung[str(w["text"]).to_lower().trim_suffix(",").trim_suffix(".")] = 1
	D.on_text = _written
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--size="):
			only = a.trim_prefix("--size=")
	for canvas in SIZES:
		if only != "" and only != "%dx%d" % [canvas.x, canvas.y]:
			continue
		here = ""  # (the last screen of the size before is drawn once more, at this one)
		root.content_scale_size = canvas
		await _frames(2)
		await _every_screen("%dx%d" % [canvas.x, canvas.y])
	var made := ["own-song/chart.original.json", "own-song/chart.json", "own-song/cover.jpg", "own-song"]
	for i in MORE_SONGS:
		made += ["other-%d/chart.json" % i, "other-%d" % i]
	for name in made + ["song-index.json", ".removed", ""]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Songs.library_override.path_join(name)))
	for what in problems:
		print("LAYOUT: %s\n        in %s" % [what, ", ".join(problems[what].slice(0, 6)) + (" and %d more" % (problems[what].size() - 6)
			if problems[what].size() > 6 else "")])
	print("layout: %d screens opened, %d problem%s" % [opened, problems.size(), "" if problems.size() == 1 else "s"])
	quit(0 if problems.is_empty() else 1)


func _add_own_song() -> void:
	## An imported song as awkward as they come: long names, a cover, a background, unsure sections.
	var song := Songs.load_song("res://songs/demo", "builtin")
	var chart: Dictionary = song["chart"].duplicate(true)
	chart["song"]["title"] = "The Unreasonably Long Title of a Song That Goes On (Live at the Old Theatre, 2019 Remaster)"
	chart["song"]["artist"] = "Somebody & the Very Long Band Name Orchestra"
	chart["reference"] = {"a4Hz": 448.7, "offsetCents": 34.0}
	chart["sections"][1]["unsure"] = ["drums", "guitar", "keys", "bass", "vocals"]
	chart["analysis"]["from"] = {"keys": {"file": "A score with a fairly long name of its own.musicxml", "part": "Piano"}}
	var folder := Songs.library_dir().path_join("own-song")
	DirAccess.make_dir_recursive_absolute(folder)
	var f := FileAccess.open(folder.path_join("chart.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(chart))
	f.close()
	DirAccess.copy_absolute(folder.path_join("chart.json"), folder.path_join("chart.original.json"))
	Image.create(300, 300, false, Image.FORMAT_RGB8).save_jpg(folder.path_join("cover.jpg"))
	for i in MORE_SONGS:  # and enough others to fill any list
		chart["song"]["title"] = "Another song %d" % (i + 1)
		var other := Songs.library_dir().path_join("other-%d" % i)
		DirAccess.make_dir_recursive_absolute(other)
		var g := FileAccess.open(other.path_join("chart.json"), FileAccess.WRITE)
		g.store_string(JSON.stringify(chart))
		g.close()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _look(where: String) -> void:
	## Let the screen settle, then examine it (the top window, if one is open).
	here = where
	await _frames(6)  # (what's chosen is looked after every fourth frame: main._keep_focus)
	opened += 1
	var top: Control = main.current
	var shade: Control = main.current.get("_overlay") if main.current.get("_overlay") is Control else null
	if shade != null and is_instance_valid(shade) and shade.visible:
		top = shade
	_examine(top, where, main.get_viewport_rect(), false)
	var window: AcceptDialog = null
	for box in main.current.get_children():
		if box is AcceptDialog and box.visible:
			window = box
	if window == null:
		_without_mouse(top, main.get_viewport(), where)
	else:
		_without_mouse(window, window, where)
	for box in main.current.get_children():  # a window over it
		if box is AcceptDialog and box.visible:
			var with_title: float = box.size.y + box.get_theme_constant("title_height")
			if box.size.x > main.get_viewport_rect().size.x or with_title > main.get_viewport_rect().size.y:
				_report("the window \"%s\" is bigger than the screen (%d x %d)" % [box.title, box.size.x, with_title], where)
			for c in box.get_children(true):
				if c is Control:
					_examine(c, where, Rect2(Vector2.ZERO, box.size), false)


func _every_screen(size_name: String) -> void:
	var s: Dictionary = main.settings.data
	main.show_menu()
	await _look("menu " + size_name)
	main.show_library()
	await _look("songs " + size_name)
	main.importer.engine = ["an analyser"]  # with everything an analyser makes possible
	main.show_library("own-song")
	await _look("songs, with an analyser " + size_name)
	main.current.offer_notes("C:/scores/A score with a fairly long name of its own.musicxml")
	await _look("a score dropped " + size_name)
	main.show_library("own-song")
	main.current._copy_out()
	await _look("copy songs to a folder " + size_name)
	var gone := Songs.load_song(Songs.library_dir().path_join("other-0"), "library")
	Songs.remove(gone)
	main.show_library("own-song")
	main.current._show_removed()
	await _look("recently removed " + size_name)
	Songs.restore("other-0")
	main.show_library("own-song")
	var which := NotesDialog.new()
	which.song = Songs.load_song(Songs.library_dir().path_join("own-song"), "library")
	which.song["chart"]["analysis"]["edited"] = true
	which.file = "C:/scores/A score with a fairly long name of its own.musicxml"
	which.about = {"suggest": {"keys": [0, 1], "drums": [2]}, "parts": [
		{"name": "The right hand of the grand piano", "notes": 1200, "drums": false, "role": "keys"},
		{"name": "The left hand of the grand piano", "notes": 900, "drums": false, "role": "keys"},
		{"name": "Kit", "notes": 1, "drums": true, "role": "drums"}]}
	main.current.add_child(which)
	which.popup_centered()
	await _look("which part is for what " + size_name)
	main.importer.engine = []
	main.show_settings()
	await _look("settings " + size_name)
	var Fetch: Node = main.engine_download
	Fetch.builds = [{"platform": "x", "gpu": "nvidia", "file": "g.zip", "size": 1510000000, "sha256": "a", "terms": {"sha256": "t"},
		"also": range(10).map(func(i): return {"name": "nvidia-%d" % i, "size": 169000000})},
		{"platform": "x", "gpu": "", "file": "e.zip", "size": 1070000000, "sha256": "b"}]
	Fetch.source = "http://127.0.0.1:1"  # (offered, not asked for: the builds are here already)
	main.show_settings()
	await _look("settings, analyser to download " + size_name)
	main.current._show_terms(Fetch.builds[0], FileAccess.get_file_as_string("res://assets/fonts/OFL.txt").repeat(4))
	await _look("NVIDIA's terms " + size_name)
	Fetch.state = "fetching"
	Fetch.got = 1234000000
	Fetch.total = 3200000000
	main.show_settings()
	await _look("settings, analyser downloading " + size_name)
	Fetch.state = ""
	Fetch.builds = []
	Fetch.source = ""
	main.show_achievements()
	await _look("achievements " + size_name)
	main.show_progress()
	await _look("no progress yet " + size_name)
	var fresh: Dictionary = main.scores.data
	main.scores.data = _practised()
	main.show_progress()
	await _look("progress " + size_name)
	main.scores.data = fresh
	main.show_kit_editor()
	await _look("kit layout " + size_name)
	main.setlists.lists = []
	main.show_setlists()
	await _look("no setlists " + size_name)
	main.setlists.lists = [{"name": "A setlist with a fairly long name", "songs": ["demo", "own-song", "gone", "other-1", "other-2", "other-3", "other-4", "other-5", "other-6"]}]
	main.show_setlists()
	await _look("setlists " + size_name)
	main.setlist_run = Setlists.Run.new("A setlist", [demo, demo], "drums")
	main.setlist_run.record({"accuracy": 0.8, "notes": 10, "score": 1000, "miss": 2})
	main.end_setlist()
	await _look("setlist results " + size_name)
	await _controllers(size_name)
	main.scores.data = _practised()
	for instrument in Instruments.PLAY_AS:
		s["play_as"] = instrument
		var place := "%s %s" % [instrument, size_name]
		for id in ["demo", "own-song"]:
			main.show_library(id)
			await _look("songs (%s) %s" % [id, place])
		main.show_welcome()
		for step in 3:
			main.current.call("_go", step)
			await _look("welcome %d %s" % [step + 1, place])
		main.show_credits()
		await _look("credits " + place)
		main.settings.data["daily"] = {}
		main.show_daily()
		await _look("today's practice " + place)
		main.settings.data["daily"]["done"] = main.settings.data["daily"]["done"].map(func(_d): return true)
		main.show_daily()
		await _look("today's practice, done " + place)
		main.show_lessons(instrument)
		await _look("tutorials " + place)
		main.show_calibration(instrument)
		await _look("tune " + place)
		if instrument in ["guitar", "bass", "vocals"]:
			var tune: Control = main.current
			tune.set_process(false)  # (nothing is playing, so it would go straight on)
			tune._close_panel()
			tune.state = "alone"
			tune._add_running_buttons()
			await _look("tune by itself " + place)
			tune.state = "results"
			for count in [0, 8]:
				tune.result = {"delay_ms": 84.0, "spread_ms": 0.0, "detail": {}, "count": count, "alone": true}
				tune._show_results()
				await _look("tune by itself, %s %s" % ["done" if count else "nothing heard", place])
		main.show_editor(demo, instrument, 12.0)
		await _look("editor " + place)
		main.current.show_beat(true)
		await _look("editor, beat and bars " + place)
		main.current.show_bars(true)
		await _look("editor, whole bars " + place)
		await _play(instrument, place)
		var lesson: Dictionary = Lessons.tutorials()[instrument][0]
		main.show_play(lesson["song"], lesson["play_as"], lesson)
		await _look("lesson " + place)
		for id in ["guitar-capo", "%s-hammer" % instrument, "%s-openhat" % instrument, "vocals-rap", "vocals-harmony"]:
			lesson = Lessons.find(id)
			if lesson.is_empty() or lesson["play_as"] != instrument:
				continue
			main.show_play(lesson["song"], instrument, lesson)
			for step in lesson["steps"].size():
				main.current.guide.start_step(step)
				await _look("%s, step %d %s" % [id, step + 1, place])
	for count in [2, 4]:
		var players := []
		for i in count:
			players.append({"play_as": ["drums", "keys", "bass", "pads"][i], "difficulty": 4, "input": "any-midi"})
		main.show_band(demo)
		main.current.players = players.duplicate(true)
		main.current.call("_show_setup")
		await _look("band setup for %d %s" % [count, size_name])
		main.show_band(demo, players)
		await _frames(2)
		main.transport.pause()
		for p in main.current.players:
			p["judge"].autoplay(60.0)
		main.current.call("_show_results")
		await _look("band results for %d %s" % [count, size_name])


func _controllers(size_name: String) -> void:
	## Setting up a guitar and a drum kit that are game controllers, and playing on five buttons.
	Controllers.pretend = {900: "A guitar controller with a fairly long name of its own", 901: "Drum kit controller"}
	main.show_controller_setup()
	await _look("game controllers " + size_name)
	var setup: Control = main.current
	for kind in ["guitar", "drums"]:
		setup.begin(900 if kind == "guitar" else 901, kind)
		for step in setup.PARTS[kind].size():
			setup.step = step
			setup._ask()
			setup._status.text += tr("That's %s already. Try another one, or skip this.") % "?"
			await _look("%s controller, step %d %s" % [kind, step + 1, size_name])
		for i in setup.PARTS[kind].size():
			setup._map[setup.PARTS[kind][i]] = "b%d" % i
		setup._done()
		await _look("trying the %s controller %s" % [kind, size_name])
	setup._songs_on_buttons(true)
	setup._choose()
	await _look("game controllers, set up " + size_name)
	main.show_settings()
	await _look("settings with a controller " + size_name)
	main.settings.data["play_as"] = "guitar"
	main.show_library("demo")
	await _look("songs on five buttons " + size_name)
	await _play("guitar", "on five buttons " + size_name)
	main.show_calibration("buttons")
	await _look("tune strums " + size_name)
	main.show_band(demo)
	await _look("band setup with a drum controller " + size_name)
	Controllers.pretend[902] = "A guitar controller with a fairly long name of its own"
	main.settings.data["controllers"][Controllers.id_of(902)] = main.settings.data["controllers"][Controllers.id_of(900)].duplicate(true)
	main.show_band(demo)
	await _look("band setup with two guitar controllers " + size_name)
	var band: Control = main.show_band(demo, [{"play_as": "guitar", "difficulty": 4, "input": "guitar:" + Controllers.id_of(900)}, {"play_as": "bass", "difficulty": 4,
		"input": "guitar:" + Controllers.id_of(902)}, {"play_as": "drums", "difficulty": 4, "input": "controller"}, {"play_as": "guitar", "difficulty": 1, "input": "guitar:" + Controllers.id_of(900)}])
	await _look("a band on controllers " + size_name)
	band._pause_note = tr("The controller was disconnected. Plug it back in, then resume.")
	band.toggle_pause()
	await _look("a band on controllers, paused " + size_name)
	Controllers.pretend.erase(902)
	main.settings.data["controllers"] = {}
	setup = main.show_controller_setup()
	setup._songs_on_buttons(false)
	Controllers.pretend = {}
	setup._choose()
	await _look("no game controllers " + size_name)


func _practised() -> Dictionary:
	## Scores as they are after a few months: long names, close calls, a busy calendar.
	var data: Dictionary = load("res://scripts/scores.gd").new().data
	var now := int(Time.get_unix_time_from_system())
	for i in 150:
		if i % 7 != 3:
			data["days"][Time.get_date_string_from_unix_time(now - i * 86400)] = 300.0 + (i * 613) % 3400
	for p in ["guitar", "drums", "keys"]:
		for id in ["own-song", "other-1", "other-2", "other-3", "other-4", "demo"]:
			data["trouble"]["%s|%s" % [id, p]] = {"name": "bars 101–104", "start": 10.0, "end": 14.0, "diff": 3, "when": now}
			data["bests"]["%s|%s|3" % [id, p]] = {"score": 123456, "accuracy": 0.88, "best_streak": 200, "full_combo": false, "plays": 12}
			data["history"]["%s|%s" % [id, p]] = range(12).map(func(i): return {"when": now - i * 500000, "acc": 0.9 - i * 0.02, "score": 1000, "speed": 1.0, "diff": 3, "done": true})
	return data


func _play(instrument: String, place: String) -> void:
	## The play screen's windows: how to play, paused, failed, results, results in a setlist.
	main.settings.data["fail_mode"] = "normal"
	for window in ["hint", "pause", "failed", "results", "set", "follow", "listen", "save"]:
		main.settings.data["follow_me"] = window == "follow"
		main.settings.data["seen_hint"] = {instrument: window != "hint", "buttons": window != "hint"}
		if window == "set":
			main.start_setlist(Setlists.Run.new("A setlist", [demo, demo], instrument))
		else:
			main.show_play(demo, instrument)
		await _frames(2)
		var play: Control = main.current
		match window:
			"pause":
				play.call("toggle_pause")
			"failed":
				play.meter.failed_at = 20.0
				play.results.failed()
			"results", "set", "follow", "listen", "save":
				if play.follow:
					play.follow.steps.append([2.0, 4])
				play.listening.take.note(1.0, 60, 0.8)
				play.judge.autoplay(25.0)
				play.judge.update(80.0)
				play.results.show()
				if window == "listen":
					play.listening.start()
				if window == "save":
					main.importer.engine = ["an analyser"]  # every choice there is
					play.saving.open()
					play.saving.with_song = true
					play.saving._describe()
		await _look("%s %s" % [window, place])
	main.settings.data["fail_mode"] = "off"
	main.settings.data["follow_me"] = false


# ---- what counts as a problem ----------------------------------------------------------------------

func _report(what: String, where: String) -> void:
	if not problems.has(what):
		problems[what] = []
	if not where in problems[what]:
		problems[what].append(where)


func _name_of(c: Control) -> String:
	var words := ""
	if c is Button or c is Label:
		words = c.text
	elif c is LineEdit:
		words = c.placeholder_text
	words = words.replace("\n", " ").strip_edges()
	return "%s \"%s\"" % [c.get_class(), words.left(40)] if words != "" else c.get_class()


func _plain(text: String) -> String:
	## In the tryout every vowel has an accent: a word without is one that wasn't translated.
	for name in NAMES:
		text = text.replace(name, "").replace(name.to_upper(), "")
	for m in RegEx.create_from_string("[A-Za-z]{3,}").search_all(text):
		if RegEx.create_from_string("[aeiouAEIOU]").search(m.get_string()) and not m.get_string().to_lower() in sung:
			return text.strip_edges().replace("\n", " ").left(60)
	return ""


func _written(ci: CanvasItem, text: String, box: Rect2) -> void:
	## Everything the screens draw themselves.
	if here == "" or not ci is Control or text.strip_edges() == "":
		return
	if tryout and _plain(text) != "":
		_report("still in English: \"%s\" (drawn by %s)" % [_plain(text), str(ci.get_script().resource_path).get_file() if ci.get_script() else ci.get_class()], here)
	var at := ci.get_global_transform() * box
	var window: Rect2 = main.get_viewport_rect().grow(3.0)
	if at.position.y < window.end.y and at.end.y > 0.0 and (at.position.x < window.position.x or at.end.x > window.end.x) and at.size.x > 0.0:
		_report("\"%s\" is drawn off the side by %d" % [text.left(40), maxi(int(window.position.x - at.position.x), int(at.end.x - window.end.x))], here)


func _without_mouse(top: Node, view: Viewport, where: String) -> void:
	## With keys, a gamepad or a screen reader: something is chosen when it opens, and Tab reaches every control.
	if main._keys_its_own(main.current) and top == main.current:
		return
	var wanted := []
	for c in top.find_children("*", "Control", true, false):
		if c.is_visible_in_tree() and c.get_global_rect().size.x > 0.0 and (c is BaseButton and not c.disabled or c is LineEdit
				or c is TextEdit or c is ItemList or c is Slider or c is SpinBox):
			wanted.append(c)
	if wanted.is_empty():
		return
	var at: Control = view.gui_get_focus_owner()
	if at == null or not top.is_ancestor_of(at):
		_report("nothing is chosen when it opens", where)
		return
	var seen := {at: true}
	var c := at
	for i in 600:
		c = c.find_next_valid_focus()
		if c == null or seen.has(c):
			break
		seen[c] = true
	for w in wanted:
		if not seen.has(w):
			_report("%s can't be reached with Tab or a gamepad" % _name_of(w), where)


func _wants_name(c: Control) -> bool:
	## What somebody using a screen reader can reach or needs described: controls, and pictures that tell something.
	if c is ScrollContainer or c is ScrollBar or c is TabBar or c is Label or c is RichTextLabel:
		return false  # (words say themselves; an empty one, as in a window without its own text, has nothing to say)
	if c is BaseButton or c is LineEdit or c is TextEdit or c is Range or c is ItemList or c.focus_mode != Control.FOCUS_NONE:
		return true
	var script: Script = c.get_script()
	if script == null or script.resource_path.get_file() in SILENT or c.size.x < 40.0 or c.size.y < 20.0:
		return false
	return script.get_script_method_list().any(func(m): return m["name"] == "_draw")


func _spoken(c: Control) -> String:
	## What a screen reader says for it (Godot uses a button's or a field's words when it has no name of its own).
	if c.accessibility_name.strip_edges() != "" or not c.accessibility_labeled_by_nodes.is_empty():
		return c.accessibility_name if c.accessibility_name != "" else "(labelled)"
	var words := ""
	if c is Button or c is Label:
		words = c.text
	elif c is RichTextLabel:
		words = c.get_parsed_text()
	elif c is LineEdit or c is TextEdit:
		words = c.placeholder_text
	# A word, not a sign: "▶ / ❚❚" and "II" (pause) say nothing useful. (One Chinese character is a word.)
	var word := RegEx.create_from_string("[\\p{L}\\p{N}]{2,}|\\p{Han}|^\\s*\\d\\s*$").search(words)
	return words if word and words.strip_edges() != "II" else ""


func _read(c: Control, where: String) -> void:
	var said := []
	if c is OptionButton or c is ItemList:
		for i in c.item_count:
			said.append(c.get_item_text(i))
	elif c is Button or c is Label:
		said.append(c.text)
	elif c is LineEdit:
		said.append(c.placeholder_text)
	for text in said:
		if _plain(text) != "":
			_report("still in English: \"%s\" (%s)" % [_plain(text), c.get_class()], where)


func _examine(c: Control, where: String, window: Rect2, scrolled: bool) -> void:
	if not c.is_visible_in_tree():
		return
	if tryout and not where.begins_with("credits"):
		_read(c, where)
	var box := c.get_global_rect()
	var counts: bool = c is BaseButton or c is Label or c is LineEdit or c is Range or c is ItemList
	if counts and box.size.x > 0.0:
		if box.position.x < window.position.x - 2.0 or box.end.x > window.end.x + 2.0:
			_report("%s runs off the side" % _name_of(c), where)
		elif not scrolled and (box.position.y < window.position.y - 2.0 or box.end.y > window.end.y + 2.0):
			_report("%s runs off the top or bottom" % _name_of(c), where)
	if c is Label and c.text != "":
		var on := c.get_parent()
		while on is Container:
			on = on.get_parent()
		if on is Button and not on.get_global_rect().grow(2.0).encloses(box):
			_report("%s spills out of its button" % _name_of(c), where)
	if c is Button and c.text != "":
		var font: Font = c.get_theme_font("font")
		var wide := font.get_string_size(c.text, HORIZONTAL_ALIGNMENT_LEFT, -1, c.get_theme_font_size("font_size")).x
		var style: StyleBox = c.get_theme_stylebox("normal")
		var room := box.size.x - style.get_margin(SIDE_LEFT) - style.get_margin(SIDE_RIGHT)
		if c.icon or c is CheckBox or c is CheckButton or c is OptionButton:
			room -= 40.0 if c is CheckButton else 24.0
		if c.autowrap_mode == TextServer.AUTOWRAP_OFF and room < wide * (ENOUGH_STRETCHED if tryout else ENOUGH) - 1.0:
			_report("%s shows only %d%% of its words" % [_name_of(c), roundi(100.0 * maxf(0.0, room) / wide)], where)
	if box.size.x > 0.0 and _wants_name(c) and _spoken(c) == "":
		_report("%s has no name a screen reader can say%s" % [_name_of(c), " (%s)" % c.get_script().resource_path.get_file() if c.get_script() else ""], where)
	if c is Label and c.autowrap_mode != TextServer.AUTOWRAP_OFF and c.get_line_count() > 6 and box.size.x < 150.0:
		_report("%s is squeezed into a thin column" % _name_of(c), where)
	var inner := scrolled
	if c is ScrollContainer:
		inner = true
		if not c.follow_focus:  # (moving through it with keys or a screen reader would leave the choice out of sight)
			_report("a ScrollContainer doesn't follow the focus", where)
		window = window.intersection(Rect2(Vector2(box.position.x, window.position.y), Vector2(box.size.x, window.size.y)))
	for child in c.get_children():
		if child is Control and not child.top_level:
			if c is Container and not c is ScrollContainer and child.is_visible_in_tree():
				var spill: Vector2 = child.get_global_rect().end - box.end
				if spill.x > 2.0 or spill.y > 2.0:
					_report("%s spills out of its %s by %d x %d" % [_name_of(child), c.get_class(), maxi(0, int(spill.x)), maxi(0, int(spill.y))], where)
			_examine(child, where, window, inner)
