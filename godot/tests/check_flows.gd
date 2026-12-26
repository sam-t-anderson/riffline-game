## Walks through the real game the way a player does, with MIDI notes coming in at the input hub:
## choosing what's next hands-free, today's practice from start to finish, songs from the index.
##   godot --headless --audio-driver Dummy --path godot --script res://tests/check_flows.gd
## (-- --only=_bin after it for one part by itself)
extends SceneTree

const GUITAR := 900  ## a pretend controller (controllers.gd)
const KIT_PADS := 901
const FRETS := ["green", "red", "yellow", "blue", "orange"]
const Controllers := preload("res://scripts/controllers.gd")
const Lessons := preload("res://scripts/lessons.gd")
const NoteCues := preload("res://scripts/note_cues.gd")
const Instruments := preload("res://scripts/instruments.gd")
const D := preload("res://scripts/draw.gd")
const Songs := preload("res://scripts/songs.gd")
const SongFolders := preload("res://scripts/song_folders.gd")
const Ratings := preload("res://scripts/ratings.gd")
const Calibration := preload("res://scripts/calibration.gd")
const SafeFile := preload("res://scripts/safe_file.gd")
const KIT := "Test kit"
const CRASH := 49
const RIDE := 51
const FLOOR := 43

var main: Node
var passed := 0
var failed := 0
var _last := ["the start", 0]  ## the check before, and when that was (_watch)
var _over := false


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	_last = [what, Time.get_ticks_msec()]
	passed += int(ok)
	failed += int(not ok)
	if not ok:
		print("FAIL: ", what)


func _watch() -> void:
	## On a thread of its own: a run that's stuck says where, instead of standing still until somebody stops it.
	while not _over:
		OS.delay_msec(250)
		if Time.get_ticks_msec() - int(_last[1]) > 120000:
			printerr("FAIL: stuck for two minutes after \"%s\"" % _last[0])
			OS.kill(OS.get_process_id())


func _run() -> void:
	OS.set_environment("PYTHON_MANAGER_AUTOMATIC_INSTALL", "")
	Songs.library_override = "user://flow-check-%d" % OS.get_process_id()  # nothing of the player's own
	_last[1] = Time.get_ticks_msec()
	var watcher := Thread.new()
	watcher.start(_watch)
	var folder := Songs.library_override.path_join("mine")
	DirAccess.make_dir_recursive_absolute(folder)
	var chart: Dictionary = Songs.load_song("res://songs/demo", "builtin")["chart"].duplicate(true)
	chart["song"]["title"] = "Mine"
	chart["audio"] = {}  # no recording: the game keeps time by itself
	var f := FileAccess.open(folder.path_join("chart.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(chart))
	f.close()
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	for kept in [main.settings, main.scores, main.achievements, main.setlists]:
		kept.persist = false
	main.engine_download.source = ""  # (the web isn't asked)
	await _no_analyser_of_its_own()
	check(OS.get_environment("PYTHON_MANAGER_AUTOMATIC_INSTALL") == "false", "looking for the analyser doesn't make Windows download Python")
	main.scores.data = load("res://scripts/scores.gd").new().data
	main.achievements.data = {"unlocked": {}, "instruments": {}}
	main.settings.data = load("res://scripts/settings.gd").new().data
	main.settings.data.merge({"onboarded": true, "play_as": "drums", "reduce_motion": true, "previews": false,
		"fail_mode": "off", "seen_hint": {"drums": true, "keys": true}}, true)
	AudioServer.set_bus_mute(0, true)
	var only := ""
	for arg in OS.get_cmdline_user_args():
		only = arg.trim_prefix("--only=") if arg.begins_with("--only=") else only
	if only == "":
		await _all()
	else:
		await call(only)
	main.queue_free()
	await process_frame
	for name in ["mine/chart.original.json", "mine/chart.json", "mine/chart.json.bak", "mine", "song-index.json", ".removed", ""]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Songs.library_override.path_join(name)))
	_over = true
	watcher.wait_to_finish()
	print("flows: %d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _all() -> void:
	await _songs()
	await _taps()
	await _hands_free()
	await _listen_back()
	await _save()
	await _follow()
	await _lesson()
	await _harmony()
	_jobs()
	await _notes_from_files()
	await _hear_the_part()
	await _whole_bars()
	await _strum_in()
	await _sing_in()
	await _editor_keys()
	await _drafts()
	await _damage_told()
	await _left_over()
	await _input_gone()
	await _pads_redrawn()
	await _daily()
	await _computer_asks()
	await _without_mouse()
	await _by_ear()
	await _cues()
	var regular: FontFile = D.FONT_REGULAR  # (through a variable: a constant's property is read once, when this is compiled)
	var display: FontFile = D.FONT_DISPLAY
	check(regular.fallbacks.is_empty() and display.fallbacks.is_empty() and main._fallback_fonts.is_empty(),
		"in English the fonts for other alphabets aren't loaded (lines stay as tall as Barlow's)")
	await _song_folders()
	await _bin()
	await _find_a_song()
	await _analyser_download()
	await _review_fixes()
	await _older_review()
	await _newest_review()
	await _lost_sound()
	await _whole_sound()
	await _away()
	await _delay_put_right()
	await _controllers()
	await _band_on_controllers()


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _hit(midi: int, source := KIT) -> void:
	main.input_hub._emit(midi, 0.8, true, source)
	main.input_hub._emit(midi, 0.0, false, source)
	await _wait(0.2)


func _twice(midi: int, source := KIT) -> void:
	await _wait(1.0)
	await _hit(midi, source)
	await _hit(midi, source)
	await _wait(0.5)


func _results() -> Control:
	## The results window of the player's own song, after missing everything.
	main.show_library("mine")
	var play: Control = main.show_play(_mine(), "drums")
	await _wait(0.1)
	play.judge.update(Songs.duration(play.song) + 5.0)
	play.results.show()
	return play


func _find_button(where: Node, text: String) -> Button:
	for b in where.find_children("*", "Button", true, false):
		if b.text == text and b.is_visible_in_tree() and not b.is_queued_for_deletion():
			return b
	return null


func _mine() -> Dictionary:
	return Songs.list_songs().filter(func(s): return s["id"] == "mine")[0]


func _songs() -> void:
	check(_mine().get("summary", false), "the list has a summary of the player's song")
	main.show_library("mine")
	await _wait(0.1)
	check(main.current.select_id == "mine", "the song list opens on it")
	var play: Control = main.show_play(_mine(), "drums")
	await _wait(0.1)
	check(play.targets.size() > 50, "played from its summary, it has all its notes (%d)" % play.targets.size())
	main.show_editor(_mine(), "drums")
	await _wait(0.1)
	check(main.current.song["chart"]["tracks"]["drums"]["notes"].size() > 50, "and so has the editor")
	main.show_band(_mine())
	await _wait(0.1)
	check(not main.current.song.get("summary", false), "and the band")
	# Typing in the search keeps the song's details while it's still in the list; the favourite button changes.
	main.show_library("mine")
	await _wait(0.1)
	var list: Control = main.current
	var head: Node = list._details.get_child(0)
	list._search.text = "my"
	list._search.text_changed.emit("my")
	check(list._details.get_child(0) == head and list.select_id == "mine", "searching on, the details of the song stay")
	list._search.text = "dem"
	list._search.text_changed.emit("dem")
	await _wait(0.05)
	check(list.select_id == "demo", "and change when it's left out")
	list._search.text = ""
	list._search.text_changed.emit("")
	list._select(list._index_of("mine"))
	await _wait(0.05)
	var fav: Button = _find_button(list, "☆ Add to favourites")
	fav.button_pressed = true
	await _wait(0.05)
	check(_find_button(list, "★ Favourite") != null, "a song made a favourite says so")
	main.scores.set_favourite("mine", false)
	list.on_song_imported("demo")
	await _wait(0.05)
	check(list.select_id == "demo" and list._details_of == "demo", "a song that comes in is chosen and shown")


func _taps() -> void:
	## Drums and keys on the screen make a sound; a kit or keyboard over MIDI has its own.
	for instrument in ["drums", "keys"]:
		main.show_library("mine")
		var play: Control = main.show_play(_mine(), instrument)
		await _wait(1.5)
		var sounding := func() -> int:
			return play.taps._sampler._players.filter(func(p): return p.playing).size()
		var midi: int = 36 if instrument == "drums" else 60
		main.input_hub._emit(midi, 0.8, true, KIT)
		check(sounding.call() == 0, "%s: a MIDI instrument gets no sound from the game" % instrument)
		main.input_hub._emit(midi, 0.8, true, "Touch")
		check(sounding.call() == 1, "%s: a tap on the screen does" % instrument)
		main.settings.data["tap_sounds"] = false
		main.input_hub._emit(midi, 0.8, true, "Computer keyboard")
		check(sounding.call() == 1, "%s: not when it's switched off" % instrument)
		main.settings.data["tap_sounds"] = true


func _hands_free() -> void:
	var play := await _results()
	await _hit(CRASH)
	await _hit(CRASH)
	await _wait(1.6)
	check(play._overlay != null, "hits as the song ends do nothing")
	for i in 5:
		await _hit(RIDE)
	check(play._overlay != null and main.current == play, "playing on does nothing")
	await _twice(CRASH, "Touch")
	check(play._overlay != null, "nor do taps on the screen's own drums")
	await _twice(CRASH)
	check(main.current == play and play._overlay == null and not play.paused, "two crashes after a pause: play again")
	play = await _results()
	await _wait(0.6)
	await _twice(FLOOR)
	check(main.current != play and main.current.get("select_id") == "mine", "two floor toms: the song list")
	main.settings.data["hands_free"] = false
	play = await _results()
	await _wait(0.6)
	await _twice(CRASH)
	check(play._overlay != null, "switched off, it stays quiet")
	main.settings.data["hands_free"] = true


func _listen_back() -> void:
	## Play the first seconds of the song, then hear them again.
	main.show_library("mine")
	var play: Control = main.show_play(_mine(), "drums")
	main.transport.seek(-0.1)
	main.transport.play()
	var times := []
	for t in play.targets.slice(0, 6):
		while main.transport.now() < float(t["t"]) and main.transport.playing:
			await process_frame
		times.append(main.transport.now())
		main.input_hub._emit(int(main.settings.data["drum_map"][t["parts"][0]["lane"]][0]), 0.9, true, KIT)
	await _wait(0.3)
	check(play.listening.take.notes.size() == 6 and play.listening.take.judged.size() >= 6, "the run is kept as it's played (%d notes, %d judged)" %
		[play.listening.take.notes.size(), play.listening.take.judged.size()])
	play.judge.update(Songs.duration(play.song) + 5.0)
	main.transport.pause()
	play.results.show()
	var stats: Dictionary = play.judge.stats.duplicate()
	var part: float = main.transport.part_volume
	main.settings.data["hear_part"] = true
	play.tone.update()
	play.listening.ask()
	var since := Time.get_ticks_msec()
	while not play.listening.on and Time.get_ticks_msec() - since < 5000:
		await process_frame
	check(play.listening.on and not play._overlay.visible and main.transport.playing, "listening back starts, with the results put aside")
	await _until(func(): return not play.tone._player.busy())
	check(play.listening.on and not main.transport.has_guides(), "and without the game's own version of the part over it")
	main.settings.data["hear_part"] = false
	var tracks: Array = main.transport.players.keys().filter(func(k): return str(k).begins_with("take:"))
	check(not tracks.is_empty(), "what was played has tracks of its own: %s" % [tracks])
	_hit(CRASH)
	_hit(CRASH)
	while main.transport.now() < times[-1] + 0.4 and Time.get_ticks_msec() - since < 12000:
		await process_frame
	var hits: int = play.judge.stats["perfect"] + play.judge.stats["great"] + play.judge.stats["good"]
	check(hits == stats["perfect"] + stats["great"] + stats["good"] and hits == 6, "every hit shows again (%d of 6), and nothing played meanwhile counts" % hits)
	play.toggle_pause()
	check(not play.listening.on and play._overlay.visible and play.judge.stats == stats and main.transport.part_volume == part
		and main.transport.players.keys().all(func(k): return not str(k).begins_with("take:")), "stopping brings the results back as they were")
	await _wait(1.2)
	check(main.current == play and play._overlay != null, "the hits meanwhile chose nothing")
	play.listening.ask()
	play.quick_restart()
	play.toggle_pause()
	await _wait(1.0)
	check(not play.listening.on and play.paused, "asked for, then on to something else: it doesn't start")
	check(play.listening.take.notes.is_empty(), "a new run forgets the last one")


func _save() -> void:
	## What was played, kept: alone, with the song behind it and as MIDI.
	var path := ProjectSettings.globalize_path("user://flow-save-%d" % OS.get_process_id())
	var demo: Dictionary = Songs.load_song("res://songs/demo", "builtin")
	main.show_library("demo")
	main.importer.engine = []
	var play: Control = main.show_play(demo, "drums")
	await _wait(0.1)
	main.transport.pause()
	for t in [1.0, 2.0, 3.0]:
		play.listening.take.note(t, "kick", 1.0)
	play.judge.update(Songs.duration(demo) + 5.0)
	play.results.show()
	play.saving.open()
	await process_frame
	var box: ConfirmationDialog = play.get_children().filter(func(c): return c is ConfirmationDialog)[0]
	check(box.visible and not play._overlay.can_process(), "the save window opens, and the results wait")
	_twice(CRASH)
	await _wait(2.2)
	check(main.current == play and play._overlay != null, "hits meanwhile choose nothing")
	box.canceled.emit()
	check(play._overlay.can_process(), "closed, they carry on")
	main.settings.data["take_level"] = 6.0
	play.saving.save(path + "-1.wav")
	play.saving.open()
	check(play.get_children().filter(func(c): return c is ConfirmationDialog and not c.is_queued_for_deletion()).is_empty(), "one at a time")
	play.quick_restart()  # on to the next run while it's being made
	await _saved()
	play.listening.take = play.listening.Take.new()
	var alone := AudioStreamWAV.load_from_file(path + "-1.wav")
	check(absf(alone.get_length() - 3.28) < 0.05 and main.achievements.data["unlocked"].has("ON_TAPE"), "just the drums: up to the last one (%.2f s)" % alone.get_length())
	main.transport.pause()
	play.listening.take.note(1.0, "kick", 1.0)
	play.results.show()
	check(play.saving.song_fits() and main.transport.backing().size() == 4, "the song without its own drums: %d of 5 tracks" % main.transport.backing().size())
	play.listening.take._pieces = [{"t": 0.0, "from": 0, "speed": 1.2, "off": 0.0, "n": 1}]
	check(not play.saving.song_fits(), "a recording made at another speed can't have the song behind it")
	play.listening.take._pieces = []
	play.saving.with_song = true
	play.saving.save(path + "-2.wav")
	await _saved()
	var both := AudioStreamWAV.load_from_file(path + "-2.wav")
	check(absf(both.get_length() - main.transport.duration) < 0.01, "with the song, all of it (%.1f s)" % both.get_length())
	play.saving.as_midi = true
	play.saving.save(path + "-3.mid")
	check(FileAccess.get_file_as_bytes(path + "-3.mid").slice(0, 4).get_string_from_ascii() == "MThd", "and its notes")
	play.saving.as_midi = false
	play.saving.save(path + "-no-such-folder/x.wav")
	await _saved()
	check("Couldn't write" in main._toast_label.text, "somewhere it can't be written, it says so: %s" % main._toast_label.text)
	main.show_library("demo")
	play = main.show_play(demo, "pads")
	await _wait(0.1)
	main.transport.pause()
	play.listening.take.note(2.0, play.pad_kit["sounds"][0]["id"], 1.0)
	play.results.show()
	play.saving.save(path + "-4.wav")
	main.show_library("demo")  # (leaving doesn't stop it)
	await _saved()
	var pads := AudioStreamWAV.load_from_file(path + "-4.wav")
	var pcm := pads.data if pads else PackedByteArray()
	var first := 0
	while first < pcm.size() / 4 and absi(pcm.decode_s16(first * 4)) < 1000:
		first += 1
	check(pads and absf(first / float(pads.mix_rate) - 2.0) < 0.03, "a pad's own sound, when it was hit (%.3f s)" % (first / float(pads.mix_rate) if pads else 0.0))
	for ending in ["-1.wav", "-2.wav", "-3.mid", "-4.wav"]:
		DirAccess.remove_absolute(path + ending)
	main.settings.data["take_level"] = 0.0


func _saved() -> void:
	var since := Time.get_ticks_msec()
	while load("res://scripts/take_file.gd").worker and Time.get_ticks_msec() - since < 20000:
		await process_frame


func _follow() -> void:
	## Difficulty that follows you, on the first ten seconds played clean.
	main.settings.data["follow_me"] = true
	main.settings.data["difficulty"] = 1
	main.show_library("mine")
	var play: Control = main.show_play(_mine(), "drums")
	await _wait(0.1)
	var before: int = play.targets.size()
	main.transport.silent = true  # (quicker than real time)
	main.transport.pause()
	var t := 0.0
	while t < 14.0:
		main.transport.seek(t)
		main.transport.playing = true
		play.judge.autoplay(t)
		play._follow_along(t)
		t += 0.05
	main.transport.playing = false
	main.transport.silent = false
	check(play.difficulty >= 2 and play.targets.size() > before and play.judge.targets == play.targets, "clean bars step it up (to %d, %d notes from %d)" %
		[play.difficulty, play.targets.size(), before])
	play.judge.update(Songs.duration(play.song) + 5.0)
	play.results.show()
	check(main.scores.best("mine", "drums", 1).is_empty(), "it isn't a best on any one level")
	play.quick_restart()
	check(play.difficulty == 1 and play.targets.size() == before, "again from the start: back to the first level")
	main.settings.data["follow_me"] = false
	main.settings.data["difficulty"] = 2


func _lesson() -> void:
	## The capo lesson from its first card to the end, on somebody's seven-string.
	var own: Dictionary = load("res://scripts/instruments.gd").own_kind
	own["guitar"] = "7"
	var lesson: Dictionary = load("res://scripts/lessons.gd").find("guitar-capo")
	var play: Control = main.show_play(lesson["song"], "guitar", lesson)
	await _wait(0.1)
	check(play.tuning.get("capo", 0) == 2 and play.targets.size() == 32, "a lesson brings its own tuning (%s)" % play.tuning.get("name", ""))
	check(play._overlay != null and play.guide.panel == null and not main.transport.playing, "it opens on a card to read")
	play.guide.next_step()
	await _wait(0.1)
	var tuners: Array = play._overlay.find_children("Tuner", "", true, false)
	check(tuners.size() == 1 and tuners[0].tuning["strings"][0] == 42, "then the tuner, with the capo on")
	play.guide.next_step()
	await _wait(0.1)
	check(play._overlay == null and play.guide.panel != null and play.judge.wait_mode and main.transport.speed < 1.0, "then playing, slowly, waiting for each chord")
	play.judge.autoplay(100.0)
	play.guide.finish_pass(0.0, 100.0)
	check(play.guide.passed, "played through: passed")
	play.guide.next_step()
	check(play.guide.index == 3 and play.trainer and not play.guide.passed, "on to the last step, up to speed")
	play.guide.next_step()
	check(main.settings.data["lessons_done"].get("guitar-capo", false), "and the lesson is done")
	own["guitar"] = "6"


func _harmony() -> void:
	## Singing a third above a song, with the guide tone; the harmony lesson; two singers in a band.
	main.settings.data["seen_hint"]["vocals"] = true
	main.settings.data["guide_tone"] = true
	main.settings.data["tuning_choice"]["mine:vocals"] = "voice:above"
	main.show_library("mine")
	var play: Control = main.show_play(_mine(), "vocals")
	await _wait(1.0)
	var tune: Array = play.song["chart"]["tracks"]["vocals"]["notes"]
	check(play.voice == "above" and int(play.targets[0]["parts"][0]["midi"]) > int(tune[0]["midi"]) and play.other_voice.size() == tune.size(),
		"a third above the tune, with the tune beside it")
	check(main.transport.has_guides() and play.playfield.layout["low"] < int(tune[0]["midi"]), "the guide tone is on, and there's room for both")
	play._restart()
	play.judge.wait_mode = true
	main.transport.seek(float(play.targets[0]["t"]) - 0.05)
	await _wait(0.4)
	check(play.waiting and play.tone._holding == int(play.targets[0]["parts"][0]["midi"]) and play.tone._held.playing, "while the song waits, the tone holds your note")
	play.judge.update(Songs.duration(play.song) + 5.0)
	play.results.show()
	check(main.scores.best("mine", "vocals", 2).is_empty(), "harmony isn't counted as a best on the tune")
	main.settings.data["tuning_choice"].erase("mine:vocals")
	main.settings.data["guide_tone"] = false
	var lesson: Dictionary = load("res://scripts/lessons.gd").find("vocals-harmony")
	play = main.show_play(lesson["song"], "vocals", lesson)
	for want in [1, 2, 1]:
		await _wait(0.5)
		var guides: int = main.transport.players.keys().filter(func(k): return str(k).begins_with("guide:")).size()
		check(guides == want, "harmony lesson, step %d: %d voice%s in the tone (%d)" % [play.guide.index + 1, want, "" if want == 1 else "s", guides])
		if play.guide.index < 2:
			play.guide.next_step()
	main.show_band(_mine())
	main.current.players = [{"play_as": "vocals", "difficulty": 2, "input": "any-midi"}, {"play_as": "vocals", "difficulty": 2, "input": "keyboard"}]
	main.current._show_setup()
	check(main.current.players.map(func(p): return p["sings"]) == ["tune", "above"], "two singers get a voice each")
	main.current._start()
	await _wait(0.3)
	var low: Array = main.current.players[0]["targets"]
	var high: Array = main.current.players[1]["targets"]
	check(low.size() == high.size() and int(high[0]["parts"][0]["midi"]) > int(low[0]["parts"][0]["midi"]), "and sing different notes")
	main.current._start()
	await _wait(0.3)
	check(main.current.players[1]["targets"].size() == high.size() and int(main.current.players[1]["targets"][0]["parts"][0]["midi"]) == int(high[0]["parts"][0]["midi"]), "a second time through too")


func _jobs() -> void:
	## A slow job that finishes while you're playing doesn't pull you out of the song.
	var worker := Thread.new()
	worker.start(func(): pass)
	var play: Control = main.show_play(_mine(), "drums")
	main.job_done(worker, "Done.", "mine")
	check(main.current == play, "a job done while playing only says so")
	worker = Thread.new()
	worker.start(func(): pass)
	main.show_library()
	var list: Control = main.current
	main.job_done(worker, "Done.", "mine")
	check(main.current != list and main.current.select_id == "mine", "in the song list it shows the song again")


func _notes_from_files() -> void:
	## A score for a song that's here: choosing parts, its notes coming in, the wrong song, and back again.
	main.importer.engine = [OS.get_executable_path(), "--headless", "--path", ProjectSettings.globalize_path("res://"), "--script",
		"res://tests/pretend_engine.gd", "--"]
	var before: int = Songs.full(_mine())["chart"]["tracks"]["bass"]["notes"].size()
	main.show_library("mine")
	main.import_files(PackedStringArray(["C:/scores/My song.musicxml"]))
	var ask: ConfirmationDialog = _window()
	check(ask != null and not main.importer.busy, "dropping a score asks which song it's for")
	ask.hide()
	ask.confirmed.emit()
	var box: ConfirmationDialog = null
	for i in 100:
		await _wait(0.1)
		box = _window()
		if box != null:
			break
	check(box != null and box.use() == {"bass": [1], "keys": [2, 3]}, "then which part is for which instrument")
	if box == null:
		return
	box.picks["keys"].select(0)
	box.hide()
	box.confirmed.emit()
	check(main.importer.busy and main.importer.notes_for == "mine" and main._import_panel.visible, "it's lined up in the background")
	await _idle()
	var chart: Dictionary = Songs.full(_mine())["chart"]
	check(chart["tracks"]["bass"]["notes"].size() == 1 and "2 semitones" in main._toast_label.text and main.current.select_id == "mine",
		"the song has the file's notes: " + main._toast_label.text)
	main.importer.add_notes(_mine()["folder"], "C:/scores/wrong.mid", {"bass": [1]})
	await _idle()
	check("same song" in main._toast_label.text and Songs.full(_mine())["chart"]["tracks"]["bass"]["notes"].size() == 1, "another song's notes: " + main._toast_label.text)
	main.current._put_notes_back(_mine())
	var sure: ConfirmationDialog = _window()
	sure.hide()
	sure.confirmed.emit()
	chart = Songs.full(_mine())["chart"]
	check(chart["tracks"]["bass"]["notes"].size() == before and not chart["analysis"].has("from"), "the analyser's notes put back")
	main.importer.engine = []


func _hear_the_part() -> void:
	## The game plays the part too: while playing, on another difficulty, and in the chart editor after a fix.
	var demo := Songs.load_song("res://songs/demo", "builtin")
	main._toast.visible = false
	main.hear_part(true, "bass")
	check(not main._toast.visible, "nothing to warn about without an audio input")
	var was: bool = main.live_audio.active
	main.live_audio.active = true
	main.hear_part(true, "drums")
	check(not main._toast.visible, "...or with drums, which don't use one")
	main.hear_part(true, "bass")
	check(main._toast.visible and main.settings.data["hear_part"], "with one, a word about headphones")
	main.live_audio.active = was
	main.settings.data["seen_hint"]["bass"] = true
	var play: Control = main.show_play(demo, "bass")
	await _until(func(): return main.transport.has_guides())
	check(main.transport.has_guides(), "the bass line is heard along with the song")
	var full: int = main.transport.players["guide:0"].stream.data.size()
	play._set_difficulty(1)
	await _until(func(): return not play.tone._player.busy())
	check(main.transport.has_guides() and main.transport.players["guide:0"].stream.data.size() != full, "on Easy, Easy's notes are heard")
	play._set_difficulty(2)
	main.settings.data["hear_part"] = false
	play.tone.update()  # switched off while it was still being made
	await _until(func(): return not play.tone._player.busy())
	check(not main.transport.has_guides(), "and it can be switched off at any time")
	main.settings.data["hear_part"] = true
	play = main.show_play(demo, "pads")
	await _wait(0.3)
	check(not main.transport.has_guides(), "pads make their own sounds")
	main.settings.data["hear_part"] = false
	main.show_editor(demo, "drums", 3.0)
	var editor: Control = main.current
	await _wait(0.1)
	check(not main.transport.has_guides(), "the editor is quiet until it's asked")
	editor.hearing = true
	editor._sound()
	await _until(func(): return main.transport.has_guides())
	var before: int = main.transport.players.keys().filter(func(k): return str(k).begins_with("guide:")).size()
	for n in editor.chart["tracks"]["drums"]["notes"].filter(func(n): return n["piece"] == "kick"):
		editor.chart["tracks"]["drums"]["notes"].erase(n)
	editor._changed()
	await _until(func(): return not editor._player.busy())
	check(main.transport.players.keys().filter(func(k): return str(k).begins_with("guide:")).size() == before - 1, "the kicks taken out aren't heard any more")
	editor.dirty = false
	main.show_library()


func _whole_bars() -> void:
	## The chart editor's bar tools: a bar copied, and two played in on the drums, on keys and cancelled.
	var demo := Songs.load_song("res://songs/demo", "builtin")
	main.settings.data["drum_map"] = load("res://scripts/settings.gd").new().data["drum_map"]
	main.show_editor(demo, "drums", 3.0)
	var editor: Control = main.current
	await _wait(0.1)
	editor.show_bars(true)
	var bars: RefCounted = editor.bars
	var lines: Array = editor.chart["tempo"]["downbeats"]
	check(bars.first == bars.last and bars.start() <= 3.0 and bars.end() > 3.0, "the bar at the playhead is chosen to begin with")
	var within := func(screen: Control, i: int, j := -1) -> Array:
		return screen.chart["tracks"][screen.play_as]["notes"].filter(func(n): return screen.Passage.inside(screen._beats(), n, lines[i], lines[maxi(i, j) + 1]))
	var whole: int = editor.chart["tracks"]["drums"]["notes"].size()
	bars.choose(4, 4)
	bars.empty()
	check(within.call(editor, 4).is_empty() and editor.dirty, "a bar emptied")
	bars.choose(2, 2)
	bars.copy()
	bars.choose(4, 4)
	bars.paste()
	check(within.call(editor, 4).size() == within.call(editor, 2).size() and not within.call(editor, 4).is_empty(), "and filled from another: %d hits" % within.call(editor, 4).size())
	editor._undo()
	editor._undo()
	check(editor.chart["tracks"]["drums"]["notes"].size() == whole, "both undone")
	# Two bars on the drums: kicks and snares on the beats, a little late.
	bars.choose(1, 2)
	var from: float = bars.start()
	var beat: float = (bars.end() - from) / 8.0
	bars.record()
	check(editor.playing and main.transport.now() < from - beat * 3.0 and bars.shown().size() < editor.targets.size(), "the song starts a bar early, with the old notes out of the way")
	var hits := range(8).map(func(i): return [from + i * beat + 0.012, 36 if i % 2 == 0 else 38])
	await _play_along(hits, bars)
	var got: Array = within.call(editor, 1, 2)
	check(got.map(func(n): return n["piece"]) == ["kick", "snare", "kick", "snare", "kick", "snare", "kick", "snare"], "what was played is the part now: %s" % [got.map(func(n): return n["piece"])])
	check(got.size() == 8 and range(8).all(func(i): return absf(got[i]["t"] - (from + i * beat)) < 0.03), "on the beats")
	check(not editor.playing and is_equal_approx(editor.playhead, from) and bars.recorder == null, "it stops by itself and goes back to the start")
	# Nothing played, or stopped halfway: as it was.
	var before := JSON.stringify(editor.chart["tracks"])
	bars.choose(0, 0)
	bars.record()
	await _wait(0.3)
	editor._toggle_play()
	check(bars.recorder == null and not editor.playing and JSON.stringify(editor.chart["tracks"]) == before, "stopped halfway, nothing changes")
	check(not main.input_hub.note.is_connected(bars._on_note), "and nobody listens any more")
	editor.dirty = false
	main.show_editor(demo, "keys", 3.0)
	editor = main.current
	await _wait(0.1)
	editor.show_bars(true)
	bars = editor.bars
	bars.choose(1, 1)
	from = bars.start()
	beat = (bars.end() - from) / 4.0
	bars.record()
	await _play_along([[from, 60], [from, 64], [from + beat, 62, beat * 2.0]], bars)
	got = within.call(editor, 1)
	check(got.map(func(n): return int(n["midi"])) == [60, 64, 62] and got.size() == 3 and absf(got[2]["d"] - beat * 2.0) < beat / 3.0, "keys, held as long as they were held: %s" % [got])
	editor.dirty = false
	main.show_library()


func _sing_in() -> void:
	## A bar of the tune sung again, into the microphone; and the same from a keyboard.
	var demo := Songs.load_song("res://songs/demo", "builtin")
	main.live_audio.active = true
	main.live_audio.mix_rate = 22050.0
	main.show_editor(demo, "vocals", 3.0)
	var editor: Control = main.current
	await _wait(0.1)
	editor.show_bars(true)
	var bars: RefCounted = editor.bars
	check(bars.snap == 0, "singing isn't moved onto the beat")
	bars.choose(2, 2)
	var words: int = editor.chart["tracks"]["vocals"]["lyrics"].size()
	var beat: float = (bars.end() - bars.start()) / 4.0
	var tune := [[0.0, 62], [1.0, 64], [2.0, 65]]
	bars.record()
	var began: float = main.transport.now()
	var pcm := PackedFloat32Array()
	pcm.resize(int((bars.end() - began + 1.0) * 22050.0))
	for n in tune:
		var from := int((bars.start() + n[0] * beat - began) * 22050.0)
		for i in int(beat * 0.9 * 22050.0):
			var t := i / 22050.0
			var swing := TAU * 440.0 * pow(2.0, (n[1] - 69) / 12.0) * t
			pcm[from + i] = (sin(swing) + 0.4 * sin(2.0 * swing)) * 0.15 * minf(1.0, minf(t, beat * 0.9 - t) / 0.03)
	await _let_hear(pcm, began, bars)
	var got: Array = editor.chart["tracks"]["vocals"]["notes"].filter(func(n): return editor.Passage.inside(editor._beats(), n, bars.start(), bars.end()))
	check(got.map(func(n): return int(n["midi"])) == [62, 64, 65] and range(3).all(func(i): return absf(got[i]["t"] - bars.start() - tune[i][0] * beat) < 0.06), "sung in: %s" % [got])
	check(editor.chart["tracks"]["vocals"]["lyrics"].size() == words, "the words are still there")
	main.live_audio.active = false
	bars.record()
	await _play_along([[bars.start() + beat, 67, beat]], bars)
	got = editor.chart["tracks"]["vocals"]["notes"].filter(func(n): return editor.Passage.inside(editor._beats(), n, bars.start(), bars.end()))
	check(got.map(func(n): return int(n["midi"])) == [67], "or played on a keyboard")
	editor.dirty = false
	main.show_library()


func _let_hear(pcm: PackedFloat32Array, began: float, bars: RefCounted) -> void:
	## Sound into the game's ear as time passes, as a sound card would give it, until the recording is written down.
	var fed := 0
	while bars.busy():
		if bars.recorder:
			var upto := mini(pcm.size(), int((main.transport.now() - began) * 22050.0))
			var block := PackedVector2Array()
			for i in range(fed, upto):
				block.append(Vector2(pcm[i], pcm[i]))
			if not block.is_empty():
				main.live_audio.on_sound.call(block, Time.get_ticks_usec() - int(block.size() / 22050.0 * 1e6), PackedVector2Array())
			fed = upto
		await process_frame


func _editor_keys() -> void:
	## The editor's shortcuts work for somebody who plays on the computer keyboard, where many of those keys are drums or
	## piano keys; they're that only while recording.
	var press := func(code: int, ctrl := false) -> void:
		for down in [true, false]:
			var e := InputEventKey.new()
			e.keycode = code
			e.pressed = down
			_with_ctrl(e, ctrl)
			root.push_input(e, true)
	main.settings.data["computer_keyboard"] = true
	main.input_hub.keyboard_enabled = true
	main.input_hub.keyboard_mode = "drums"
	main.show_editor(Songs.load_song("res://songs/demo", "builtin"), "drums", 3.0)
	var editor: Control = main.current
	await _wait(0.1)
	press.call(KEY_SPACE)
	check(editor.playing, "Space plays")
	press.call(KEY_SPACE)
	editor.show_bars(true)
	editor.bars.choose(1, 1)
	press.call(KEY_C, true)
	press.call(KEY_V, true)
	check(not editor.playing and editor.undo.size() == 1, "Ctrl+C and Ctrl+V copy and paste")
	press.call(KEY_Z, true)
	check(editor.undo.is_empty(), "Ctrl+Z undoes")
	editor.bars.record()
	press.call(KEY_SPACE)
	check(editor.playing and editor.bars.recorder.notes.map(func(n): return n["piece"]) == ["kick"], "while recording, Space is the kick drum")
	press.call(KEY_ESCAPE)
	check(not editor.playing and editor.bars.recorder == null and main.current == editor, "and Escape stops")
	editor.dirty = false
	main.show_library()
	await process_frame
	check(main.input_hub.keyboard_enabled, "outside the editor the keyboard plays again")
	main.settings.data["computer_keyboard"] = false
	main.input_hub.keyboard_enabled = false


func _strum_in() -> void:
	## A guitar's strums, as sound: the rhythm that was played, with the chords the part has.
	var demo := Songs.load_song("res://songs/demo", "builtin")
	var was: bool = main.live_audio.active
	main.live_audio.active = true
	main.live_audio.mix_rate = 22050.0
	main.show_editor(demo, "guitar", 3.0)
	var editor: Control = main.current
	await _wait(0.1)
	editor.show_bars(true)
	var bars: RefCounted = editor.bars
	bars.choose(2, 2)
	var strings: Array = editor.tuning["strings"]
	var chord: Dictionary = editor.chart["tracks"]["guitar"]["chords"].filter(func(c): return float(c["t"]) <= bars.start() + 0.1 and float(c["t"]) + float(c["d"]) > bars.start() + 0.2)[0]
	var beat: float = (bars.end() - bars.start()) / 4.0
	var times := [0.0, 1.0, 1.5, 2.0, 3.0].map(func(b): return bars.start() + b * beat)
	bars.record()
	var began: float = main.transport.now()
	var pcm := PackedFloat32Array()
	pcm.resize(int((bars.end() - began + 1.0) * 22050.0))
	for t in times:
		for s in strings.size():
			if chord["frets"][s] != null:
				var sound: PackedFloat32Array = load("res://scripts/part_sound.gd").pluck(int(strings[s]) + int(chord["frets"][s]), false)
				for i in int(beat * 0.45 * 22050.0):
					pcm[int((t - began + s * 0.004) * 22050.0) + i] += sound[i] * 0.12
	await _let_hear(pcm, began, bars)
	var got: Array = editor.targets.filter(func(t): return editor.Passage.inside(editor._beats(), t, bars.start(), bars.end()))
	check(got.map(func(t): return t["label"]) == [chord["name"], chord["name"], chord["name"], chord["name"], chord["name"]] and range(got.size()).all(func(i): return absf(got[i]["t"] - times[i]) < 0.03),
		"five strums of %s, where they were played: %s" % [chord["name"], got.map(func(t): return [t["label"], t["t"]])])
	check(editor.targets.size() > 40, "and the rest of the song is still strummed")
	check(not main.live_audio.on_sound.is_valid(), "nobody listens any more")
	main.live_audio.active = was
	editor.dirty = false
	main.show_library()


func _play_along(hits: Array, bars: RefCounted) -> void:
	## [song time, MIDI note, seconds held (0.1)] into the game as they come due, until the recording ends. Each carries
	## the moment it was due, as a real key's does: a computer that stands still for a while doesn't make the player late.
	var due := []
	for h in hits:
		due.append([h[0], h[1], true])
		due.append([h[0] + (h[2] if h.size() > 2 else 0.1), h[1], false])
	due.sort_custom(func(a, b): return a[0] < b[0])
	while bars.busy():
		while not due.is_empty() and main.transport.now() >= due[0][0]:
			var d: Array = due.pop_front()
			var ago: float = (main.transport.now() - d[0]) / main.transport.speed
			main.input_hub.note.emit(d[1], 0.8 if d[2] else 0.0, d[2], Time.get_ticks_usec() - int(ago * 1e6), "Bot")
		await process_frame


func _no_analyser_of_its_own() -> void:
	## This computer may have an analyser (a developer's Python, say). Found in the middle of things, it would take the
	## place of the pretend ones, so the search the game starts with is ended.
	var importer: Node = main.importer
	var ended := -1
	importer._closing = true
	while importer.searching():
		if importer._probe_pid > 0 and importer._probe_pid != ended:
			ended = importer._probe_pid
			OS.kill(ended)
		await process_frame
	importer._closing = false
	importer.engine = []
	importer.engine_info = {}


func _until(done: Callable) -> void:
	for i in 100:
		await _wait(0.05)
		if done.call():
			return


func _window() -> ConfirmationDialog:
	for child in main.current.get_children():
		if child is ConfirmationDialog and child.visible:
			return child
	return null


func _idle() -> void:
	for i in 100:
		await _wait(0.1)
		if not main.importer.busy:
			return


func _drafts() -> void:
	## Fixes to a chart that weren't saved when the game was closed, or went down.
	var folder := Songs.library_override.path_join("mine")
	var draft := folder.path_join("chart.draft.json")
	var before := FileAccess.get_file_as_string(folder.path_join("chart.json"))
	var take_one_away := func() -> Control:
		main.show_editor(_mine(), "drums")
		var editor: Control = main.current
		editor._remember()
		editor.chart["tracks"]["drums"]["notes"].remove_at(0)
		editor._changed()
		return editor
	var editor: Control = take_one_away.call()
	var left: int = editor.chart["tracks"]["drums"]["notes"].size()
	editor._draft_due = 1
	await _wait(0.1)
	editor._wait_for_draft()
	check(FileAccess.file_exists(draft), "a moment after a change it's put by")
	DirAccess.remove_absolute(draft)
	main._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	check(FileAccess.file_exists(draft) and FileAccess.get_file_as_string(folder.path_join("chart.json")) == before, "closing the window puts it by too; the song stays as it was")
	main.show_editor(_mine(), "drums")
	await _wait(0.1)
	var ask := _window()
	check(ask != null and main.current.chart["tracks"]["drums"]["notes"].size() == left + 1, "next time it asks")
	ask.hide()
	ask.confirmed.emit()
	check(main.current.chart["tracks"]["drums"]["notes"].size() == left and main.current.dirty, "and goes on with them")
	main.current._save()
	check(not FileAccess.file_exists(draft) and _drum_notes() == left, "saved: nothing is left to ask about")
	var f := FileAccess.open(folder.path_join("chart.json"), FileAccess.WRITE)
	f.store_string(before)
	f.close()
	take_one_away.call()
	main.show_editor(_mine(), "drums")
	await _wait(0.1)
	ask = _window()
	ask.canceled.emit()
	check(FileAccess.file_exists(draft), "closing the question doesn't throw them away")
	ask.hide()
	ask.get_cancel_button().pressed.emit()
	check(not FileAccess.file_exists(draft) and not main.current.dirty and _drum_notes() == left + 1, "or throws them away")
	SafeFile.full_disk = true
	editor = take_one_away.call()
	editor._save()
	check(editor.dirty and "Couldn't save" in main._toast_label.text and _drum_notes() == left + 1, "a full disk: it says so, and nothing is lost")
	SafeFile.full_disk = false
	editor.dirty = false
	main.show_library("mine")


func _drum_notes() -> int:
	return Songs.full(_mine())["chart"]["tracks"]["drums"]["notes"].size()


func _told() -> AcceptDialog:
	for child in main.get_children():
		if child is AcceptDialog and child.visible:
			return child
	return null


func _damage_told() -> void:
	main.show_play(_mine(), "drums")
	SafeFile.note({"song": "Mine", "back": true, "original": false})
	SafeFile.note({"file": "scores.json", "back": true, "kept": "scores.damaged-1.json"})
	await _wait(0.1)
	check(_told() == null, "nobody is told about damaged files in the middle of a song")
	main.show_menu()
	await _wait(0.1)
	check(_told() != null and "Mine" in _told().dialog_text and "Your scores" in _told().dialog_text, "but afterwards")
	_told().hide()
	await _wait(0.1)
	check(_told() == null and SafeFile.trouble.is_empty(), "once")
	# A save that fails on another thread (the scores, a draft) is told by the game, not from that thread.
	main._unsaved_told = 0
	SafeFile.full_disk = true
	WorkerThreadPool.wait_for_task_completion(WorkerThreadPool.add_task(func(): SafeFile.write("user://flows-thread.json", "{}")))
	SafeFile.full_disk = false
	check(SafeFile.unsaved == "", "a save that failed on another thread isn't noted from there")
	await _wait(0.1)
	check(main._unsaved_told > Time.get_ticks_msec() and main._toast.visible, "but the player is told, a moment later")


func _left_over() -> void:
	## The game goes down while songs are being imported.
	var importer: Node = main.importer
	var library := Songs.library_override
	var files := []
	for name in ["first.mp3", "second.mp3"]:
		files.append(ProjectSettings.globalize_path(library.path_join(name)))
		FileAccess.open(files[-1], FileAccess.WRITE).store_string("x")
	importer.waiting_file = library.path_join("importing.json")
	importer.still_here = 0.1
	importer.remembers = true
	importer.engine = [OS.get_executable_path(), "--headless", "--path", ProjectSettings.globalize_path("res://"), "--script",
		"res://tests/pretend_engine.gd", "--"]
	main.show_library()
	DirAccess.make_dir_recursive_absolute(library.path_join("half-done-1/stems"))
	FileAccess.open(library.path_join("half-done-1/stems/bass.ogg"), FileAccess.WRITE).store_string("x")
	SafeFile.write(importer.waiting_file, JSON.stringify({"files": files + ["C:/gone.mp3"], "folder": "half-done-1"}))
	importer._look_for_left_over()
	await _wait(0.6)
	check(_told() is ConfirmationDialog and "first.mp3" in _told().dialog_text and not "gone" in _told().dialog_text, "the next start asks about them")
	check(not DirAccess.dir_exists_absolute(library.path_join("half-done-1")), "what was half done is cleared away")
	var ask := _told()
	ask.hide()
	ask.confirmed.emit()
	await _wait(0.1)
	var waiting: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(importer.waiting_file))
	importer._left = ["D:/from last time.mp3"]
	importer._write_down()
	check(JSON.parse_string(FileAccess.get_file_as_string(importer.waiting_file))["files"] == files + ["D:/from last time.mp3"], "a new import doesn't push out what's still left over")
	importer._left = []
	check(importer.busy and waiting["files"] == files, "they're imported, and written down meanwhile")
	await _idle()
	await _wait(0.2)
	await _idle()
	check(not FileAccess.file_exists(importer.waiting_file) and Songs.list_songs().filter(func(s): return s["id"].begins_with("first-") or s["id"].begins_with("second-")).size() == 2,
		"both are there, and nothing is waiting")
	SafeFile.write(importer.waiting_file, JSON.stringify({"files": files, "folder": ""}))
	importer._look_for_left_over()
	await _wait(0.6)
	ask = _told()
	ask.hide()
	ask.get_cancel_button().pressed.emit()
	check(not FileAccess.file_exists(importer.waiting_file) and not importer.busy, "or not, and then it isn't asked again")
	importer.remembers = false
	importer.engine = []
	importer._probe = Thread.new()  # as in the first seconds, while the analyser is being looked for
	importer._probe.start(func(): return ["", {}])
	main.show_library("")
	main.import_files(["C:/early.mp3"])
	check(main.current._engine.text == tr("Looking for the song analyser…") and importer.queued() == 1
		and main._toast_label.text.begins_with("Importing 1 song"), "a song added before the analyser is found waits for it")
	importer._queue.clear()
	importer._probed([[], {}])
	check(main.current._engine.text.begins_with("To import audio, set up"), "...and only once there's none does the game say so")
	for s in Songs.list_songs():
		if s["id"].begins_with("first-") or s["id"].begins_with("second-"):
			importer._remove_dir(s["folder"])
	for file in files:
		DirAccess.remove_absolute(file)


func _input_gone() -> void:
	## The microphone is unplugged in the middle of a song, and plugged in again.
	var live: Node = main.live_audio
	var Live: GDScript = live.get_script()
	Live.pretend_devices = ["Default", "USB Mic"]
	live.start("USB Mic")
	main.settings.data["seen_hint"]["vocals"] = true
	var play: Control = main.show_play(_mine(), "vocals")
	await _wait(1.0)
	check(main.transport.playing and not play.paused, "somebody sings")
	live._sound_at = Time.get_ticks_msec() - 5000
	live._looked_at = 0
	live._watch_device()
	check(not play.paused, "a moment of silence is nothing")
	Live.pretend_devices = ["Default"]
	live._looked_at = -5000
	live._watch_device()
	check(live.lost and play.paused and not main.transport.playing, "the microphone is gone: the song waits")
	Live.pretend_devices = ["Default", "USB Mic"]
	live._sound_at = Time.get_ticks_msec() - 5000
	live._looked_at = -5000
	live._watch_device()
	check(not live.lost and live.active and "is back" in main._toast_label.text, "and is told when it's back")
	# Not a sound since it was started, though it's there: that's said, once.
	live.stop()
	Live._said_nothing.clear()
	live.start("USB Mic")
	for again in 2:
		main._toast_label.text = ""
		live._heard = false
		live._sound_at = Time.get_ticks_msec() - 3000
		live._looked_at = -5000
		live._watch_device()
		check(main._toast_label.text == "", "three seconds of nothing may be a moment's quiet")
		live._sound_at = Time.get_ticks_msec() - 5000
		live._looked_at = -5000
		live._watch_device()
		check(("not even hiss" in main._toast_label.text) == (again == 0) and not live.lost, "nothing at all comes in: the player is told where to look, once")
	Live._said_nothing.clear()
	live.hear(PackedVector2Array([Vector2(0.001, 0.0)]), Time.get_ticks_usec())
	live._sound_at = Time.get_ticks_msec() - 5000
	live._looked_at = -5000
	live._watch_device()
	check(main._toast_label.text == "", "a microphone that was heard before is only quiet now")
	Live.pretend_devices = []
	live.stop()
	main.show_menu()


func _computer_asks() -> void:
	## Windows' own accessibility settings: less motion and more contrast come on by themselves, until the player chooses.
	var s: Dictionary = main.settings.data
	var was := [s["reduce_motion"], s["high_contrast"], s["follow_system"]]
	s.merge({"reduce_motion": false, "high_contrast": false, "follow_system": true}, true)
	main.pretend_system = {"motion": true, "contrast": true}
	var before: Theme = main.theme
	main.apply_look_and_sound()
	check(not s["reduce_motion"] and not s["high_contrast"] and main.backdrop.still and D.high_contrast and D.MUTED != D.MUTED_USUAL
		and main.theme != before, "less motion and more contrast come on when the computer asks for them (not kept as the player's choice)")
	main.show_settings()
	await _wait(0.1)
	var contrast: CheckButton = null
	for b in main.current.find_children("*", "CheckButton", true, false):
		if b.text == tr("High contrast (brighter words and edges)"):
			contrast = b
	check(contrast != null and contrast.button_pressed, "Settings shows high contrast on")
	contrast.button_pressed = false
	await _wait(0.1)
	main.apply_look_and_sound()
	check(not s["high_contrast"] and not s["follow_system"] and not D.high_contrast and D.MUTED == D.MUTED_USUAL,
		"the player turning it off wins over the computer")
	var toast: Label = main._toast_label
	check(toast.accessibility_live == AccessibilityServer.LIVE_POLITE, "a screen reader is told what comes up in the corner")
	main.pretend_system = {}
	s.merge({"reduce_motion": was[0], "high_contrast": was[1], "follow_system": was[2]}, true)
	main.apply_look_and_sound()
	main.show_menu()


func _without_mouse() -> void:
	## Keys alone: a screen opens with something chosen, Esc goes back, the kit's drums and the bars move.
	var press := func(code: int) -> void:
		for down in [true, false]:
			var e := InputEventKey.new()
			e.keycode = code
			e.pressed = down
			root.push_input(e, true)
	var chosen := func() -> Control: return main.get_viewport().gui_get_focus_owner()
	main.show_settings()
	await _wait(0.1)
	check(chosen.call() != null and main.current.is_ancestor_of(chosen.call()), "a screen opens with something chosen")
	main.showing_focus = false
	main.focus_first(main.current)
	var hidden: bool = not chosen.call().has_focus(true)
	press.call(KEY_TAB)
	await _wait(0.05)
	check(hidden and main.showing_focus and chosen.call().has_focus(true), "the choice shows only once a key is pressed")
	press.call(KEY_ESCAPE)
	await _wait(0.1)
	check(main.current.get_script() == main.MenuScreen, "Esc goes back")
	var map: Dictionary = Instruments.kit_map.duplicate(true)
	var kit: Control = main.show_kit_editor()
	await _wait(0.1)
	kit._plan.grab_focus()
	var was: Array = kit.working[kit.selected].duplicate()
	for code in [KEY_ENTER, KEY_RIGHT, KEY_RIGHT, KEY_UP]:
		press.call(code)
	await _wait(0.05)
	var moved: Array = kit.working[kit.selected]
	check(kit._carrying and moved[0] > was[0] and moved[1] > was[1], "Enter picks a drum up; the arrows move it")
	press.call(KEY_ENTER)
	var piece: String = kit.selected
	press.call(KEY_PAGEDOWN)
	var size: float = kit.working[kit.selected][2]
	press.call(KEY_EQUAL)
	await _wait(0.05)
	check(not kit._carrying and kit.selected != piece and kit.working[kit.selected][2] > size and "Selected" in kit._plan.accessibility_description,
		"Enter puts it down; Page Down chooses another; + makes it bigger")
	Instruments.kit_map = map
	var play := await _results()
	var strip: Control = play.find_children("*", "Control", true, false).filter(func(c): return c.get_script() == load("res://scripts/bar_strip.gd"))[0]
	var picked := []
	strip.picked.connect(func(a, b): picked.append([a, b]))
	strip.grab_focus()
	strip.from = -1
	press.call(KEY_RIGHT)
	press.call(KEY_RIGHT)
	var said: String = strip.accessibility_description
	press.call(KEY_ENTER)  # (practising it takes the results away)
	await _wait(0.05)
	check(picked.size() == 1 and picked[0] == [1, 1] and "Bar 2" in said, "keys go through the bars and pick one")
	main.show_menu()


func _cues() -> void:
	## Note cues: a track of their own along the song, in step with it at any speed, quiet while the game plays the part.
	var s: Dictionary = main.settings.data
	var demo := Songs.load_song("res://songs/demo", "builtin")
	s["note_cues"] = true
	var play: Control = main.show_play(demo, "drums")
	var transport: Node = main.transport
	await _until(func(): return not play.tone._cues.busy())
	var cue: AudioStreamPlayer = transport.players.get("cue:0")
	check(cue != null and cue.stream.stereo and cue.bus == "Music" and is_equal_approx(cue.volume_db, NoteCues.LEVEL),
		"note cues play along with the song, on the bus that keeps their pitch")
	play.tone.update()
	check(not play.tone._cues.busy() and transport.players.get("cue:0") == cue, "...and aren't made again when nothing changed")
	await _wait(0.6)
	transport.seek(12.0)
	transport.set_speed(0.5)
	await _wait(0.4)
	var apart: float = absf(cue.get_playback_position() - transport.master.get_playback_position())
	check(cue.playing and cue.pitch_scale == 0.5 and apart < 0.05, "in step with the song after a jump and at half speed (%.3f s apart)" % apart)
	transport.set_speed(1.0)
	check(play.by_ear.start(0) and is_equal_approx(cue.volume_db, -80.0), "not heard while the game plays the part (listen, then play)")
	play._finish_loop()
	check(play.by_ear.phase == "play" and is_equal_approx(cue.volume_db, NoteCues.LEVEL), "heard again when it's your turn")
	play.by_ear.stop()
	check(_cue_switch(play), "the pause menu switches them")
	s["note_cues"] = false
	play.tone.update()
	await _until(func(): return not play.tone._cues.busy())
	check(not transport.players.has("cue:0"), "switched off, they're gone")
	# Beside loudspeakers a microphone first works out how late they are, and the cues' sharp starts would get in the way.
	s["note_cues"] = true
	var guitar: Control = main.show_play(demo, "guitar")
	await _wait(0.1)
	var found: Dictionary = s["input_delay_found"]
	var had: Dictionary = found.duplicate()
	found.erase("guitar")
	main.live_audio.active = true
	main._told_cue_headphones = false
	main.cue_headphones("vocals")
	var sung: bool = main._told_cue_headphones
	main.cue_headphones("guitar")
	check(not sung and main._told_cue_headphones, "a guitar microphone is told about headphones, a singer isn't")
	var listened: Dictionary = main.heard_for.duplicate()
	main.heard_for.erase("guitar")
	var held: float = guitar.tone._cue_level()
	var measuring: bool = not guitar.tone.cues_heard()
	main.heard_for["guitar"] = NoteCues.HOLD + 0.5
	var then: float = guitar.tone._cue_level()
	main.heard_for.erase("guitar")
	found["guitar"] = Calibration.BY_HAND
	var set_by_hand: float = guitar.tone._cue_level()
	main.live_audio.active = false
	main.heard_for = listened
	s["input_delay_found"] = had
	check(held == -80.0 and measuring and then == NoteCues.LEVEL and set_by_hand == NoteCues.LEVEL,
		"a microphone's cues wait the first seconds it listens, while the game finds out how late the loudspeakers are; not after, nor when the player set that (%s, %s, %s)" % [held, then, set_by_hand])
	s["note_cues"] = false
	main.show_play(demo, "pads")
	await _wait(0.1)
	check(main.current.play_as == "pads" and not _cue_switch(main.current), "pads play the song's own sounds: no cues")
	main.show_menu()


func _cue_switch(play: Control) -> bool:
	## Whether the play screen's pause menu has the note cues switch.
	var menu: Control = load("res://scripts/screens/play/pause_menu.gd").build(play)
	play.add_child(menu)
	var found := _find_button(menu, "Note cues (hear what's coming)") != null
	menu.free()
	return found


func _by_ear() -> void:
	## Listen, then play: two bars played to you, then your turn; a good pass moves on, a poor one listens again.
	var demo := Songs.load_song("res://songs/demo", "builtin")
	var play: Control = main.show_play(demo, "drums")
	await _wait(0.1)
	var part: float = main.settings.data["part_volume"]
	check(play.by_ear.start(0) and play.by_ear.phase == "listen" and play.autoplay and main.transport.part_volume == 1.0
		and play.loop.x < play.loop.y, "listen first: two bars play themselves, your part turned up")
	check("Listen" in play._spoken.text, "a screen reader hears what's happening")
	play._finish_loop()
	check(play.by_ear.phase == "play" and not play.autoplay and is_equal_approx(main.transport.part_volume, part), "then it's your turn")
	play.judge.autoplay(play.loop.y)
	play._finish_loop()
	check(play.by_ear.phase == "listen" and play.by_ear.first == 2, "a good pass moves on two bars")
	play._finish_loop()
	play.judge.update(play.loop.y + 1.0)
	play._finish_loop()
	check(play.by_ear.first == 2 and play.by_ear.phase == "listen" and "again" in play._spoken.text, "a poor one hears them again")
	play.by_ear.first = 9999
	play.by_ear.stop()
	main.settings.data["listen_first"] = true
	play.from_start()
	var bars: int = play.by_ear._bars.size()
	play.by_ear.first = bars - 2 if bars % 2 == 0 else bars - 1
	play.by_ear._turn()
	play.judge.autoplay(play.loop.y)
	play._finish_loop()
	check(not play.by_ear.on and play.loop == Vector2.ZERO and not play.autoplay, "after the last bars, the whole song in one go")
	var sections: Array = demo["chart"]["sections"]
	play._section = -1
	play._said_until = 0  # (nothing being said just now)
	play._tell_section(float(sections[1]["start"]) + 0.1)
	check(play._spoken.text.begins_with(load("res://scripts/words.gd").section(sections[1]["name"])), "a screen reader hears each section as it starts")
	play.results.show()
	check("%" in play._spoken.text and play._spoken.accessibility_live == AccessibilityServer.LIVE_POLITE, "...and the result at the end")
	main.settings.data["listen_first"] = false
	main.show_menu()


func _song_folders() -> void:
	## Many songs to a folder and back: doubles skipped, a damaged one told, a full disk, a copy cut off.
	var Folders := load("res://scripts/song_folders.gd")
	var work := "user://flow-folders-%d" % OS.get_process_id()
	var library := Songs.library_override
	var before: Array = Array(DirAccess.get_directories_at(library))
	for name in ["One", "Two"]:  # two songs, as another computer would have copied them out
		var folder := work.path_join("in").path_join(name.to_lower())
		DirAccess.make_dir_recursive_absolute(folder)
		var chart: Dictionary = Songs.load_song("res://songs/demo", "builtin")["chart"].duplicate(true)
		chart["song"]["title"] = name
		chart["audio"] = {}
		var f := FileAccess.open(folder.path_join("chart.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify(chart))
		f.close()
		FileAccess.open(folder.path_join("chart.draft.json"), FileAccess.WRITE).store_string("{}")
	DirAccess.make_dir_recursive_absolute(work.path_join("in/broken"))
	FileAccess.open(work.path_join("in/broken/chart.json"), FileAccess.WRITE).store_string("{ not a chart")
	DirAccess.make_dir_recursive_absolute(library.path_join("cut-off.partial"))
	FileAccess.open(library.path_join("cut-off.partial/chart.json"), FileAccess.WRITE).store_string("{}")
	check(not Songs.list_songs().any(func(s): return str(s["id"]).ends_with(".partial")), "a copy cut off half way isn't a song")
	var theirs := work.path_join("theirs.partial")  # (another program's, in a folder the player chose)
	DirAccess.make_dir_recursive_absolute(theirs)
	check(Folders.clear_leftovers(work) == 0 and DirAccess.dir_exists_absolute(theirs)
		and Folders.clear_leftovers(library, false) == 1 and not DirAccess.dir_exists_absolute(library.path_join("cut-off.partial")),
		"...and is cleared away; another program's folder that happens to end so isn't")
	DirAccess.remove_absolute(theirs)
	var copier: RefCounted = main.folders
	var results := []
	copier.finished.connect(func(r): results.append(r))
	copier.bring_in(Folders.found_in(work.path_join("in")))
	await _until(func(): return results.size() == 1)
	var r: Dictionary = results[0]
	var added: Array = Array(DirAccess.get_directories_at(library)).filter(func(n): return not n in before)
	check(r["copied"].size() == 2 and r["unreadable"] == 1 and added.size() == 2
		and not FileAccess.file_exists(library.path_join(added[0]).path_join("chart.draft.json")), "songs come in from a folder; a damaged one is told")
	copier.bring_in(Folders.found_in(work.path_join("in")))
	await _until(func(): return results.size() == 2)
	check(results[1]["copied"].is_empty() and results[1]["there"] == 2, "songs that are there already aren't copied again")
	var mine := Songs.list_songs().filter(func(s): return s["origin"] == "library" and Songs.title(s) in ["One", "Two"])
	copier.send_out(mine, work.path_join("out"))
	await _until(func(): return results.size() == 3)
	var out: Array = Folders.found_in(work.path_join("out"))
	check(results[2]["copied"].size() == 2 and out.size() == 2 and out.any(func(o): return o.get_file() == "riffline-one"), "songs go out to a folder, named so anybody can read them")
	Folders.pretend_room = 0
	copier.send_out(mine, work.path_join("full"))
	await _until(func(): return results.size() == 4)
	Folders.pretend_room = -1
	check(results[3]["no_room"] and results[3]["copied"].is_empty() and Folders.found_in(work.path_join("full")).is_empty(), "a full disk is told, and nothing half copied stays")
	var files: Array = Folders._files(str(mine[0]["folder"]))
	check(files.back() == "chart.json", "a song's chart is copied last")
	check(not copier._copy(str(mine[0]["folder"]), work.path_join("cut"), files + ["not-there.ogg"]) and not DirAccess.dir_exists_absolute(work.path_join("cut"))
		and not DirAccess.dir_exists_absolute(work.path_join("cut.partial")), "a copy that fails leaves nothing behind")
	for name in added:
		Folders._remove(library.path_join(name))
	Folders._remove(work)
	DirAccess.remove_absolute(library.path_join("song-index.json"))


func _bin() -> void:
	## A removed song can come back (Undo, Ctrl+Z, Recently removed) for 30 days; a deleted setlist too.
	var make := func(name: String) -> Dictionary:
		var folder := Songs.library_override.path_join(name)
		DirAccess.make_dir_recursive_absolute(folder)
		var chart: Dictionary = Songs.load_song("res://songs/demo", "builtin")["chart"].duplicate(true)
		chart["song"]["title"] = name.capitalize()
		chart["audio"] = {}
		FileAccess.open(folder.path_join("chart.json"), FileAccess.WRITE).store_string(JSON.stringify(chart))
		return Songs.load_song(folder, "library")
	var press := func(code: int, ctrl := false) -> void:
		for down in [true, false]:
			var e := InputEventKey.new()
			e.keycode = code
			_with_ctrl(e, ctrl)
			e.pressed = down
			root.push_input(e, true)
	var song: Dictionary = make.call("binned")
	var folder: String = song["folder"]
	check(Songs.remove(song) and not DirAccess.dir_exists_absolute(folder) and Songs.removed().any(func(r): return r["name"] == "binned")
		and not Songs.list_songs().any(func(s): return s["id"] == "binned"), "a removed song goes to the bin, out of the song list")
	for w in main.get_viewport().get_embedded_subwindows():  # (a window left open takes the keys, as it should)
		w.hide()
	main.notify_undo("Removed", func(): Songs.restore("binned"))
	press.call(KEY_Z, true)
	await _wait(0.05)
	check(DirAccess.dir_exists_absolute(folder) and not FileAccess.file_exists(folder.path_join(Songs.REMOVED_AT))
		and not Songs.removed().any(func(r): return r["name"] == "binned"), "Ctrl+Z brings it back, under its own name")
	main.show_library("binned")
	await _wait(0.1)
	main.current._confirm_remove(Songs.load_song(folder, "library"))
	var ask: ConfirmationDialog = main.current.get_children().filter(func(c): return c is ConfirmationDialog).back()
	ask.confirmed.emit()
	await _wait(0.1)
	check(not DirAccess.dir_exists_absolute(folder) and main._undo_button.visible, "Remove in the song list: the message offers Undo")
	main._undo_button.pressed.emit()
	await _wait(0.1)
	check(DirAccess.dir_exists_absolute(folder) and main.current.select_id == "binned", "...which brings it back, chosen in the list")
	Songs.remove(Songs.load_song(folder, "library"))
	FileAccess.open(Songs.bin_dir().path_join("binned").path_join(Songs.REMOVED_AT), FileAccess.WRITE).store_string(
		str(int(Time.get_unix_time_from_system()) - 31 * 86400))
	var old := Songs.removed().size()
	check(Songs.empty_bin() >= 1 and Songs.removed().size() == old - 1 and not DirAccess.dir_exists_absolute(Songs.bin_dir().path_join("binned")),
		"after 30 days it's deleted for good")
	var lists: Array = main.setlists.lists
	var was := lists.size()
	main.setlists.create("Bin test")
	main.show_setlists()
	await _wait(0.1)
	main.current.pick = main.setlists.lists.size() - 1
	main.current._delete()
	var sure: ConfirmationDialog = main.current.get_children().filter(func(c): return c is ConfirmationDialog).back()
	sure.confirmed.emit()
	await _wait(0.05)
	var gone: bool = main.setlists.lists.size() == was
	main.undo_last()
	check(gone and main.setlists.lists.size() == was + 1 and main.setlists.lists.back()["name"] == "Bin test", "a deleted setlist comes back with Undo")
	main.setlists.remove(main.setlists.lists.size() - 1)
	Songs.remove_tree(Songs.bin_dir())
	main.show_menu()


func _older_review() -> void:
	## What a review of the batches before those found.
	var demo := Songs.load_song("res://songs/demo", "builtin")
	# The pause menu starts on Resume, not on its list of sections (a key press there would start a loop).
	var play: Control = main.show_play(demo, "drums")
	await _wait(0.3)
	play.toggle_pause()
	await _wait(0.1)
	var on: Control = get_root().gui_get_focus_owner()
	check(on != null and on.get_meta("primary", false) and play.loop == Vector2.ZERO, "the pause menu starts on Resume")
	play.toggle_pause()
	# On the results, Esc, B or Pause don't start the finished song again.
	play.judge.update(Songs.duration(play.song) + 5.0)
	main.transport.pause()
	play.results.show()
	await _wait(0.1)
	play.toggle_pause()
	await _wait(0.05)
	check(play._overlay != null and play._overlay.get_meta("results", false) and play._resume_at == 0, "the results stay up")
	# Listen, then play: what the game played while you listened isn't yours.
	play = main.show_play(demo, "drums")
	await _wait(0.2)
	var hits_before: int = play.judge.stats["perfect"]
	play.by_ear.start(0)
	play.judge.autoplay(play.loop.y)
	var played_by_game: int = play.judge.stats["perfect"]
	play._finish_loop()
	check(played_by_game > hits_before and play.judge.stats["perfect"] == hits_before and play.by_ear.phase == "play",
		"listen, then play: the bars the game played don't count as your hits")
	play.by_ear.stop()
	# A loop picked in the pause menu takes over from Listen, then play.
	play.by_ear.start(0)
	load("res://scripts/screens/play/pause_menu.gd")._own_loop(play)
	check(not play.by_ear.on and not main.settings.data["listen_first"], "a loop picked by hand ends listen, then play")
	main.show_menu()
	# The kit layout: Esc puts a piece that's being moved back; leaving with changes asks first.
	var kit: Control = main.show_kit_editor()
	await _wait(0.1)
	var piece: String = kit.selected
	var where: Array = kit.working[piece].duplicate()
	var key := func(action: String) -> void:
		var e := InputEventAction.new()
		e.action = action
		e.pressed = true
		kit._keys(e)
	key.call("ui_accept")
	key.call("ui_right")
	key.call("ui_right")
	var moved: bool = kit.working[piece] != where
	key.call("ui_cancel")
	check(moved and kit.working[piece] == where and not kit._carrying, "the kit layout: Esc puts the piece being moved back")
	key.call("ui_accept")
	key.call("ui_right")
	key.call("ui_accept")
	kit._back()
	await _wait(0.05)
	var asking: Array = kit.get_children().filter(func(c): return c is ConfirmationDialog and c.visible)
	check(main.current == kit and asking.size() == 1, "...and leaving with changes asks first")
	asking[0].custom_action.emit("leave")
	await _wait(0.1)
	check(main.current != kit, "...where Don't save leaves")
	# Bar tools on a song whose bars aren't known: nothing happens, and nothing counts as changed.
	main.show_editor(demo, "drums", 3.0)
	await _wait(0.1)
	var editor: Control = main.current
	editor.bars._bars = []
	editor.bars.first = -1
	editor.bars.empty()
	editor.bars.copy()
	check(not editor.dirty, "Whole bars without known bars: nothing happens, nothing to save")
	main.show_menu()
	await _wait(0.05)
	# Fixes kept from before the chart's notes were changed by other means: it's asked which of the two is wanted.
	var mine := _mine()
	var folder := str(mine["folder"])
	FileAccess.open(folder.path_join("chart.draft.json"), FileAccess.WRITE).store_string(FileAccess.get_file_as_string(folder.path_join("chart.json")))
	FileAccess.open(folder.path_join("chart.draft.base"), FileAccess.WRITE).store_string("1 1")
	main.show_editor(mine, "drums")
	await _wait(0.2)
	var which := _window()
	check(which != null and "changed after that" in which.dialog_text and FileAccess.file_exists(folder.path_join("chart.draft.json")),
		"fixes not saved, from before the chart's notes were changed: it says so, and asks")
	which.hide()
	which.get_cancel_button().pressed.emit()
	main.show_menu()
	await _wait(0.05)
	# Android's Back button goes back, as Esc does, instead of closing the game.
	main.show_library()
	await _wait(0.1)
	main._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _wait(0.1)
	check(main.current.get_script().resource_path == "res://scripts/screens/menu.gd", "Android's Back button goes back")


func _review_fixes() -> void:
	## What a review of the batches before found.
	var s: Dictionary = main.settings.data
	var was := [s["library_show"], s["difficulty"], s["play_as"]]
	# The song list: a change of difficulty doesn't move the details off the song being looked at, though it no longer
	# fits Show; choosing Show does apply.
	s["difficulty"] = 1
	s["play_as"] = "drums"
	s["library_show"] = "all"
	main.show_library()
	await _wait(0.1)
	var list: Control = main.current
	var easiest := {}
	for song in list.songs:
		if list._rating_of(song) > 0.0 and (easiest.is_empty() or list._rating_of(song) < list._rating_of(easiest)):
			easiest = song
	list.select_id = easiest["id"]
	list._fill_list(true)
	s["library_show"] = "hard"
	list._rate_again()
	await _wait(0.05)
	var in_it := func(): return list._shown.any(func(i): return list.songs[i]["id"] == easiest["id"])
	var kept: bool = in_it.call() and list._details_of == easiest["id"]
	list._fill_list()
	check(Ratings.dots(list._rating_of(easiest)) < 4 and kept and not in_it.call(),
		"Show: changing the difficulty keeps the song being looked at; choosing Show applies to it")
	s["library_show"] = was[0]
	s["difficulty"] = was[1]
	s["play_as"] = was[2]
	# The bin: Delete asks first; one with no note of when it came isn't deleted at the next start.
	var chart_text := FileAccess.get_file_as_string("res://songs/demo/chart.json")
	for name in ["ask-first", "no-note"]:
		DirAccess.make_dir_recursive_absolute(Songs.bin_dir().path_join(name))
		FileAccess.open(Songs.bin_dir().path_join(name).path_join("chart.json"), FileAccess.WRITE).store_string(chart_text)
	var noted: Array = Songs.removed().filter(func(r): return r["name"] == "no-note")
	var now := int(Time.get_unix_time_from_system())
	Songs.empty_bin()
	check(noted.size() == 1 and absi(int(noted[0]["when"]) - now) < 120 and DirAccess.dir_exists_absolute(Songs.bin_dir().path_join("no-note")),
		"a song in the bin with no note of when it came there gets one now, and isn't deleted at the next start")
	Songs.forget("no-note")
	list._show_removed()
	await _wait(0.1)
	var bin: AcceptDialog = list.get_children().filter(func(c): return c is AcceptDialog and c.visible).back()
	_find_button(bin, "Delete").pressed.emit()
	await _wait(0.05)
	var sure: Array = bin.get_children().filter(func(c): return c is ConfirmationDialog and c.visible)
	var asked: bool = sure.size() == 1 and DirAccess.dir_exists_absolute(Songs.bin_dir().path_join("ask-first"))
	sure[0].confirmed.emit()
	check(asked and not DirAccess.dir_exists_absolute(Songs.bin_dir().path_join("ask-first")),
		"Delete in Recently removed asks first, naming the song")
	bin.hide()
	# A song whose sound hasn't come yet (a cloud folder still syncing) isn't brought in.
	var syncing := "user://review-syncing/half"
	DirAccess.make_dir_recursive_absolute(syncing)
	var half: Dictionary = Songs.load_song("res://songs/demo", "builtin")["chart"].duplicate(true)
	half["song"]["title"] = "Half there"
	half["audio"] = {"mix": "mix.ogg"}
	FileAccess.open(syncing.path_join("chart.json"), FileAccess.WRITE).store_string(JSON.stringify(half))
	var results := []
	var copied := func(r): results.append(r)
	main.folders.finished.connect(copied)
	main.folders.bring_in(SongFolders.found_in(ProjectSettings.globalize_path("user://review-syncing")))
	await _until(func(): return results.size() == 1)
	main.folders.finished.disconnect(copied)
	check(results.size() == 1 and results[0]["copied"].is_empty() and results[0]["not_yet"] == 1,
		"a song whose sound hasn't come yet isn't brought in")
	SongFolders._remove(ProjectSettings.globalize_path(syncing))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://review-syncing"))
	# Ctrl+Z in the chart editor is the editor's.
	var undone := [false]
	main.notify_undo("Removed something", func(): undone[0] = true)
	main.show_editor(Songs.load_song("res://songs/demo", "builtin"), "drums", 3.0)
	await _wait(0.1)
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = KEY_Z
		e.pressed = down
		_with_ctrl(e, true)
		root.push_input(e, true)
	await _wait(0.05)
	check(not undone[0], "Ctrl+Z in the chart editor undoes there, not what the message offered")
	main.undo_last()
	# A key let go of with Ctrl down still ends its note.
	main.show_menu()
	await _wait(0.05)
	var hub: Node = main.input_hub
	var keys := [hub.keyboard_enabled, hub.keyboard_mode]
	hub.keyboard_enabled = true
	hub.keyboard_mode = "keys"
	var heard := []
	var note := func(_midi, _v, on, _t, _src): heard.append(on)
	hub.note.connect(note)
	for step in [[true, false], [false, true]]:
		var e := InputEventKey.new()
		e.keycode = KEY_A
		e.pressed = step[0]
		e.ctrl_pressed = step[1]
		root.push_input(e, true)
	await _wait(0.05)
	hub.note.disconnect(note)
	hub.keyboard_enabled = keys[0]
	hub.keyboard_mode = keys[1]
	check(heard == [true, false], "a note's key let go of with Ctrl down still ends it (%s)" % [heard])
	# Going away while it counts back in after Resume: the pause menu again.
	var play: Control = main.show_play(Songs.load_song("res://songs/demo", "builtin"), "drums")
	await _wait(0.3)
	play.toggle_pause()
	play._close_overlay()
	play._resume_at = Time.get_ticks_msec() + 2000
	play.pause_away()
	check(play._resume_at == 0 and play.paused and play._overlay != null, "going away while it counts back in pauses again")
	main.show_menu()


func _find_a_song() -> void:
	## Show: which songs; Surprise me picks one of them.
	var s: Dictionary = main.settings.data
	var was: String = s["library_show"]
	var favourites: Dictionary = main.scores.data["favourites"].duplicate()
	main.scores.data["favourites"].clear()
	s["library_show"] = "favourites"
	main.show_library("mine")
	await _wait(0.1)
	var list: Control = main.current
	list.surprise()
	check(list._shown.is_empty() and main._toast.visible, "with no favourites, Surprise me says why nothing comes")
	s["library_show"] = "all"
	list._fill_list()
	var before: String = list.select_id
	list.surprise()
	await _wait(0.05)
	check(list._shown.size() > 1 and list.select_id != before and list._details_of == list.select_id, "Surprise me chooses another song, and shows it")
	s["library_show"] = was
	main.scores.data["favourites"] = favourites
	main.show_menu()


func _delay_put_right() -> void:
	## Beside loudspeakers the microphone finds out how late it is; if it puts that right a few seconds on, the game
	## goes along, unless the player has set the delay.
	var s: Dictionary = main.settings.data
	var had := [s["input_delay"].duplicate(), s["input_delay_found"].duplicate(), s["input_delay_detail"].duplicate()]
	s["input_delay"]["guitar"] = 0.0
	s["input_delay_found"].erase("guitar")
	s["input_delay_detail"].erase("guitar")
	var play: Control = main.show_play(_mine(), "guitar")
	var audio: Node = main.live_audio
	audio.loop = load("res://scripts/loopback.gd").new()
	audio._since_mix = [0.0]
	var out_late: float = AudioServer.get_output_latency()
	audio.loop.seconds = 0.24 + 2.0 * out_late
	await _wait(0.2)
	var first: float = s["input_delay"]["guitar"]
	audio.loop.seconds = 0.29 + 2.0 * out_late
	await _wait(1.0)
	var then: float = s["input_delay"]["guitar"]
	s["input_delay_found"]["guitar"] = Calibration.BY_HAND
	audio.loop.seconds = 0.33 + 2.0 * out_late
	await _wait(1.0)
	check(first == 240.0 and then == 290.0 and s["input_delay"]["guitar"] == 290.0,
		"the delay found beside loudspeakers follows when it's put right, unless the player set it (%s, %s, %s)" % [first, then, s["input_delay"]["guitar"]])
	audio.loop = null
	audio._since_mix = []
	s["input_delay"] = had[0]
	s["input_delay_found"] = had[1]
	s["input_delay_detail"] = had[2]
	main.show_menu()


func _analyser_download() -> void:
	## The song analyser as a download, from a little server of this test's own: in pieces, again after a dropped piece,
	## on from where it stopped, checked, and found by the importer.
	var fetch: Node = main.engine_download
	var here := ProjectSettings.globalize_path("user://download-test-%d" % OS.get_process_id())
	Songs.remove_tree(here)
	DirAccess.make_dir_recursive_absolute(here)
	var zip_path := here.path_join("engine.zip")
	var packer := ZIPPacker.new()
	packer.open(zip_path)
	var exe := "riffline-engine.exe" if OS.get_name() == "Windows" else "riffline-engine"
	packer.start_file(exe)
	packer.write_file("not really an analyser".to_utf8_buffer())
	packer.close_file()
	packer.start_file("lib/weights.bin")
	var noise := RandomNumberGenerator.new()
	noise.seed = 11
	var weights := PackedByteArray()
	weights.resize(3 * 1024 * 1024 + 17)
	for i in weights.size():
		weights[i] = noise.randi() % 256  # (doesn't compress: a download in several pieces)
	packer.write_file(weights)
	packer.close_file()
	packer.close()
	var data := FileAccess.get_file_as_bytes(zip_path)
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(data)
	var sha := hash.finish().hex_encode()
	var files := {"/manifest.json": JSON.stringify({"version": "0.1.0", "builds": [
		{"platform": fetch.platform(), "gpu": "", "file": "engine.zip", "size": data.size(), "sha256": sha},
		{"platform": fetch.platform(), "gpu": "some-other-card", "file": "other.zip", "size": 1, "sha256": "x"}]}).to_utf8_buffer(),
		"/engine.zip": data}
	# A package of NVIDIA's, as pypi.org has them, and its terms.
	packer.open(here.path_join("lib.whl"))
	for entry in [["nvidia/bin/fake.dll", "a library"], ["nvidia/include/fake.h", "a header"], ["fake-1.0.dist-info/licenses/License.txt", "the licence"]]:
		packer.start_file(entry[0])
		packer.write_file(entry[1].to_utf8_buffer())
		packer.close_file()
	packer.close()
	files["/pypi/fake-1.0-win_amd64.whl"] = FileAccess.get_file_as_bytes(here.path_join("lib.whl"))
	files["/terms.txt"] = "NVIDIA's [terms]: line one".to_utf8_buffer()
	var server := TCPServer.new()
	server.listen(0, "127.0.0.1")  # (any port that's free: another run may be going on)
	var port := server.get_local_port()
	var served := {"drop": 1, "asked": 0}  # the second piece asked for fails once
	var serve := func() -> void:
		while server.is_connection_available():
			var peer := server.take_connection()
			var text := ""
			for wait in 200:
				peer.poll()
				if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:  # (a download that was stopped)
					break
				if peer.get_available_bytes() > 0:
					text += peer.get_utf8_string(peer.get_available_bytes())
				if "\r\n\r\n" in text:
					break
				OS.delay_msec(2)
			var path := text.get_slice(" ", 1)
			var body: PackedByteArray = files.get(path, PackedByteArray())
			var head := "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
			var m := RegEx.create_from_string("Range: bytes=(\\d+)-(\\d+)").search(text)
			if files.has(path) and m:
				served["asked"] += 1
				if served["asked"] == 2 and served["drop"] > 0:
					served["drop"] -= 1
					head = "HTTP/1.1 500 Oops\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
					body = PackedByteArray()
				else:
					var a := int(m.get_string(1))
					var b := mini(int(m.get_string(2)), body.size() - 1)
					head = "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes %d-%d/%d\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [a, b, body.size(), b - a + 1]
					body = body.slice(a, b + 1)
			elif files.has(path):
				head = "HTTP/1.1 200 OK\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % body.size()
			else:
				body = PackedByteArray()
			peer.put_data(head.to_utf8_buffer() + body)
			peer.poll()
			peer.disconnect_from_host()
	var serving := func(done: Callable, seconds := 20.0) -> void:
		var until := Time.get_ticks_msec() + int(seconds * 1000)
		while not done.call() and Time.get_ticks_msec() < until:
			serve.call()
			await process_frame
	var was := [fetch.source, fetch.piece, fetch.install_override, fetch.also_from, fetch.terms_accepted, main.settings.data["nvidia_terms"]]
	fetch.tries_out = false  # (they aren't programs)
	fetch.source = "http://127.0.0.1:%d" % port
	fetch.piece = 1024 * 1024
	fetch.install_override = here.path_join("riffline-engine")
	fetch.list()
	await serving.call(func(): return fetch.state != "listing")
	check(fetch.state == "failed" and fetch.builds.is_empty() and "wasn't right" in fetch.said, "the analyser's download: a list that isn't the one this game knows offers nothing")
	main.show_settings()  # (which asks by itself)
	await serving.call(func(): return fetch.state != "listing")
	await _wait(0.05)
	fetch.manifest_sum = fetch._sha256(files["/manifest.json"])
	_find_button(main.current._fetching, "Try again").pressed.emit()
	await serving.call(func(): return fetch.state != "listing")
	main.show_menu()
	check(fetch.builds.size() == 1 and fetch.builds[0]["file"] == "engine.zip", "the analyser's download: the build for this computer (%s)" % [fetch.builds])
	fetch.start(fetch.builds[0])
	await serving.call(func(): return fetch.got >= 2 * 1024 * 1024 or fetch.state != "fetching")
	fetch.cancel()
	var stopped_at: int = fetch.got
	check(fetch.state == "" and stopped_at >= 2 * 1024 * 1024 and stopped_at < data.size(), "...in pieces, a dropped one asked for again, and it can be stopped (%s, %d of %d, %s)" % [fetch.state, stopped_at, data.size(), served])
	fetch.start(fetch.builds[0])
	check(fetch.got == stopped_at, "...going on from where it stopped")
	var leftovers := [here.path_join("riffline-engine.new-1"), here.path_join("riffline-engine.new-2")]
	for folder in leftovers:
		DirAccess.make_dir_recursive_absolute(folder)
	fetch._write_note(leftovers[1], {})  # (another Riffline is unpacking into this one right now)
	await serving.call(func(): return fetch.state in ["done", "failed"], 30.0)
	check(not DirAccess.dir_exists_absolute(leftovers[0]) and DirAccess.dir_exists_absolute(leftovers[1]),
		"what a closed game had half unpacked goes, not what another is unpacking")
	Songs.remove_tree(leftovers[1])
	var exe_there := FileAccess.get_file_as_string(fetch.install_dir().path_join(exe)) == "not really an analyser"
	check(fetch.state == "done" and exe_there and FileAccess.get_file_as_bytes(fetch.install_dir().path_join("lib/weights.bin")) == weights
		and not FileAccess.file_exists(here.path_join("engine.zip.part")), "...checked, and unpacked where the game looks for it (%s)" % fetch.said)
	check(main.importer.bundled_engine_paths().has(fetch.install_dir().path_join(exe)), "...which the importer looks in")
	var spoilt := data.duplicate()
	spoilt[data.size() / 2] = spoilt[data.size() / 2] ^ 0xFF  # the same size, not the same
	files["/engine.zip"] = spoilt
	fetch.state = ""
	fetch.start(fetch.builds[0])
	await serving.call(func(): return fetch.state in ["done", "failed"], 30.0)
	check(fetch.state == "failed" and "wasn't right" in fetch.said and exe_there, "a download that isn't what was meant is thrown away, the one there kept (%s: %s)" % [fetch.state, fetch.said])
	# Another Riffline adds to the same file: the piece isn't put in the wrong place.
	files["/engine.zip"] = data
	fetch.state = ""
	fetch.start(fetch.builds[0])
	await serving.call(func(): return fetch.got >= 1024 * 1024 or fetch.state != "fetching")
	var part := FileAccess.open(here.path_join("engine.zip.part"), FileAccess.READ_WRITE)
	part.seek_end()
	part.store_8(1)
	part.close()
	await serving.call(func(): return fetch.state in ["done", "failed"], 30.0)
	check(fetch.state == "failed" and "another Riffline" in fetch.said, "two games fetching it at once: this one stops and says so (%s)" % fetch.said)
	DirAccess.remove_absolute(here.path_join("engine.zip.part"))
	# A new one that doesn't start doesn't take the place of the one that's there; Stop stays the same button meanwhile.
	fetch.tries_out = true
	fetch.state = ""
	fetch.said = ""
	main.show_settings()
	await _wait(0.05)
	fetch.start(fetch.builds[0])
	await _wait(0.05)
	var stop := _find_button(main.current._fetching, "Stop")
	stop.grab_focus()
	await serving.call(func(): return fetch.got >= 2 * 1024 * 1024 or fetch.state != "fetching")
	check(is_instance_valid(stop) and stop.has_focus() and main.current._bar.value > 0.4, "the Stop button keeps the focus while the download goes on")
	await serving.call(func(): return fetch.state in ["done", "failed"], 30.0)
	check(fetch.state == "failed" and "stays" in fetch.said and FileAccess.file_exists(fetch.install_dir().path_join(exe))
		and DirAccess.get_directories_at(here) == PackedStringArray(["riffline-engine"]), "a new analyser that doesn't start leaves the one there in place (%s)" % fetch.said)
	main.show_menu()
	fetch.tries_out = false
	# The build for a graphics card: NVIDIA's terms first, then its packages from where NVIDIA has them.
	files["/engine.zip"] = data
	Songs.remove_tree(fetch.install_dir())
	fetch.also_from = ["http://127.0.0.1:%d/pypi/" % port]
	var wheel: PackedByteArray = files["/pypi/fake-1.0-win_amd64.whl"]
	var gpu := {"platform": fetch.platform(), "gpu": "nvidia", "file": "engine.zip", "size": data.size(), "unpacked": 10, "sha256": sha,
		"terms": {"file": "terms.txt", "size": files["/terms.txt"].size(), "sha256": fetch._sha256(files["/terms.txt"])},
		"also": [{"name": "fake 1.0", "url": fetch.also_from[0] + "fake-1.0-win_amd64.whl", "size": wheel.size(), "sha256": fetch._sha256(wheel)}]}
	fetch.state = ""
	fetch.said = ""
	fetch.builds = fetch.choose({"builds": [gpu]}, fetch.platform(), "nvidia")
	main.settings.data["nvidia_terms"] = ""
	fetch.terms_accepted = ""
	main.show_settings()
	await _wait(0.05)
	var offer: Array = main.current._fetching.get_children().filter(func(c): return c is Button and not c.is_queued_for_deletion())
	check(offer.size() == 1 and "graphics card" in offer[0].text, "the build for the graphics card is offered in Settings (%s)" % [offer.map(func(b): return b.text)])
	offer[0].pressed.emit()
	await serving.call(func(): return fetch.state != "terms")
	await _wait(0.05)
	var shown: Array = main.current.get_children().filter(func(c): return c is ConfirmationDialog)
	check(shown.size() == 1 and shown[0].terms == "NVIDIA's [terms]: line one" and fetch.state == ""
		and shown[0].get_cancel_button().has_focus() and not FileAccess.file_exists(here.path_join("fake-1.0-win_amd64.whl.part")), "...NVIDIA's terms are shown first, nothing fetched yet")
	shown[0].hide()
	shown[0].canceled.emit()
	await _wait(0.05)
	check(fetch.state == "" and main.settings.data["nvidia_terms"] == "" and str(fetch.installed().get("gpu", "")) == "", "...not accepted: nothing is fetched")
	fetch.start(gpu)
	await serving.call(func(): return fetch.state != "terms")
	await _wait(0.05)
	shown = main.current.get_children().filter(func(c): return c is ConfirmationDialog and not c.is_queued_for_deletion())
	shown[0].get_ok_button().pressed.emit()
	await serving.call(func(): return fetch.state in ["done", "failed"], 30.0)
	var inside: String = fetch.install_dir().path_join("_internal/nvidia")
	check(fetch.state == "done" and FileAccess.get_file_as_string(inside.path_join("bin/fake.dll")) == "a library"
		and FileAccess.get_file_as_string(inside.path_join("licences/fake-1.0/License.txt")) == "the licence"
		and not FileAccess.file_exists(inside.path_join("include/fake.h")) and FileAccess.file_exists(fetch.install_dir().path_join(exe)),
		"...accepted: the build and NVIDIA's libraries are put together, its licence beside them (%s, %s)" % [fetch.state, fetch.said])
	check(main.settings.data["nvidia_terms"] == gpu["terms"]["sha256"] and main.importer.bundled_engine_paths()[0] == fetch.install_dir().path_join(exe),
		"...remembered, and used before an analyser that came with the game")
	var before_that: Array = main.importer.engine
	var known: Dictionary = main.importer.engine_info
	main.importer.engine = [fetch.install_dir().path_join(exe)]
	main.importer.engine_info = {"version": "0.1.0"}
	check(not fetch.outdated(main.importer.engine), "...and not called old")
	fetch.source = "http://127.0.0.1:1/a-newer-release"
	main.show_settings()
	await serving.call(func(): return not fetch.busy())  # (nobody answers: at once on Linux, after two seconds on Windows)
	fetch.builds = [{"platform": fetch.platform(), "gpu": "", "file": "engine.zip", "size": 1, "sha256": "newer"}]
	fetch._tell("", "")
	check(main.current._worth_asking() and fetch.outdated(main.importer.engine) and main.current._fetching.get_children().any(func(c): return c is Button and "Download the song analyser" in c.text),
		"a newer game offers the analyser that goes with it")
	main.importer.engine = before_that
	main.importer.engine_info = known
	check(main.importer.bundled_engine_paths()[0] != fetch.install_dir().path_join(exe), "...but not once the game is newer than the download")
	main.show_menu()
	server.stop()
	# A server that goes quiet (Wi-Fi out of reach): Stop works at once, and it gives up by itself. Neither holds up the game.
	var quiet := TCPServer.new()
	quiet.listen(0, "127.0.0.1")
	fetch.source = "http://127.0.0.1:%d" % quiet.get_local_port()
	fetch.state = ""
	fetch.start(fetch.builds[0])
	await _wait(0.5)
	var since := Time.get_ticks_msec()
	fetch.cancel()
	var took := Time.get_ticks_msec() - since
	check(fetch.state == "" and took < 500, "a download from a server gone quiet stops at once (%d ms)" % took)
	var patience: float = fetch._http.timeout
	fetch._http.timeout = 0.3
	fetch.list()
	await _until(func(): return fetch.state != "listing")
	check(fetch.state == "failed", "...and is given up when nothing comes (%s)" % fetch.state)
	fetch._http.timeout = patience
	quiet.stop()
	fetch.manifest_sum = fetch.MANIFEST
	fetch.tries_out = true
	fetch.source = was[0]
	fetch.piece = was[1]
	fetch.install_override = was[2]
	fetch.also_from = was[3]
	fetch.terms_accepted = was[4]
	main.settings.data["nvidia_terms"] = was[5]
	fetch.state = ""
	fetch.builds = []
	Songs.remove_tree(here)


func _away() -> void:
	## Another window in front: a song pauses (unless the player said not to), the editor stops; the song list opens on
	## the song chosen last.
	var s: Dictionary = main.settings.data
	var play: Control = main.show_play(_mine(), "drums")
	await _wait(0.3)
	s["pause_away"] = false
	main._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	var kept_going: bool = not play.paused
	s["pause_away"] = true
	main._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(kept_going and play.paused and play._overlay != null, "the song pauses when the game goes behind another window (if wanted)")
	main.show_editor(_mine(), "drums")
	await _wait(0.1)
	var editor: Control = main.current
	editor._toggle_play()
	main._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(not editor.playing, "...and the chart editor stops playing")
	main.show_library("demo")
	await _wait(0.1)
	main.show_menu()
	await _wait(0.05)
	main.show_library()
	await _wait(0.1)
	check(main.current.select_id == "demo" and s["last_song"] == "demo", "the song list opens on the song chosen last")
	main.show_menu()


func _pads_redrawn() -> void:
	## The pads' names stay as they were drawn until one changes; all of them are drawn again when they move.
	var pads: Control = load("res://scripts/pads.gd").new()
	root.add_child(pads)
	var drawn := [0]
	for name in pads.get_children():
		name.draw.connect(func(): drawn[0] += 1)
	var side := [40.0]
	var show := func(names: Array) -> int:
		drawn[0] = 0
		for picture in 3:
			pads.begin([side[0]], func(at: Vector2i) -> Rect2: return Rect2(Vector2(at.x, 7 - at.y) * side[0], Vector2(36, 36)), 5)
			for i in 64:
				pads.light(i, Color.RED, picture / 3.0, false)
				pads.label(i, names[i % names.size()], 15, Color.WHITE)
			pads.done()
			await process_frame
		return drawn[0]
	check(await show.call(["A", "B"]) == 64, "every pad's name is drawn")
	check(await show.call(["A", "B"]) == 0, "...and stays while only its light changes")
	check(await show.call(["A", "C"]) == 32, "a pad with another name is drawn again")
	side[0] = 50.0
	check(await show.call(["A", "C"]) == 64, "all of them are when they move")
	pads.queue_free()
	await process_frame


func _daily() -> void:
	var hard: Dictionary = main.scores.data["trouble"].get("mine|drums", {})
	check(not hard.is_empty() and hard["end"] > hard["start"], "a run leaves its hardest bars behind")
	main.show_daily()
	var steps: Array = main.settings.data["daily"]["steps"]
	check(steps.map(func(s): return s["kind"]) == ["lesson", "bars", "song"], "today: a lesson, those bars, a song")
	main.start_daily_step(0)
	await _wait(0.1)
	check(main.current.lesson.get("id", "") == steps[0]["lesson"], "the first step is the lesson")
	main.current._quit()
	await _wait(0.1)
	check(main.settings.data["daily"]["done"] == [false, false, false] and main.daily_step == -1, "leaving it early: not done")
	main.start_daily_step(0)
	await _wait(0.1)
	main.current.guide.finish()
	check(main.settings.data["daily"]["done"] == [true, false, false], "finishing it: done")
	main.current._quit()
	await _wait(0.1)
	main.start_daily_step(1)
	await _wait(0.1)
	var play: Control = main.current
	check(play.loop.is_equal_approx(Vector2(hard["start"], hard["end"])) and main.transport.speed < 1.0, "the second loops the hard bars, slower")
	for i in 4:
		check(not main.settings.data["daily"]["done"][1], "...not done after %d times" % i)
		play._finish_loop()
	check(main.settings.data["daily"]["done"][1], "...done after four")
	play._quit()
	check(main.todays_plan()["done"] == [true, true, false], "back on the day's list")
	main.start_daily_step(2)
	await _wait(0.1)
	main.current.results.show()
	await _wait(0.6)
	await _twice(CRASH)
	check(main.settings.data["daily"]["done"] == [true, true, true] and main.daily_step == -1, "the song finished, and two crashes lead back")
	main.settings.data["daily"] = {"day": Time.get_date_string_from_system(), "play_as": "drums", "done": [false],
		"steps": [{"kind": "song", "song": "deleted", "title": "Gone", "difficulty": 2, "why": ""}]}
	main.start_daily_step(0)
	check(main.settings.data["daily"]["done"] == [true] and main.daily_step == -1, "a song that's gone is skipped")


func _joy(device: int, index: int, down := true) -> void:
	var event := InputEventJoypadButton.new()
	event.device = device
	event.button_index = index
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _press_joy(device: int, index: int) -> void:
	## Pressed, and let go once the game has seen what it was.
	_joy(device, index)
	var until := Time.get_ticks_usec() + 120000  # by the clock, as the game counts: a timer would count a stall from before the press
	while Time.get_ticks_usec() < until:
		await process_frame
	await process_frame
	_joy(device, index, false)
	await process_frame


func _strum(play: Control, frets: Array, extra := []) -> void:
	## The right moment, by waiting for it (wait mode), then the frets and a strum.
	for i in 400:
		if play.waiting:
			break
		await process_frame
	for f in frets + extra:
		_joy(GUITAR, FRETS.find(f))
	_joy(GUITAR, 5)
	_joy(GUITAR, 5, false)
	await process_frame
	for f in frets + extra:
		_joy(GUITAR, FRETS.find(f), false)
	await process_frame


func _controllers() -> void:
	## Guitars and drum kits that are game controllers: shown what's what, then played.
	var s: Dictionary = main.settings.data
	var hub: Node = main.controllers
	main.show_menu()
	Controllers.pretend = {GUITAR: "Pretend Guitar"}
	hub.connected_changed.emit()
	check(main._toast_label.text.begins_with("Pretend Guitar"), "a guitar that's plugged in: where to set it up (%s)" % main._toast_label.text)
	main.settings.own("guitar", "7")
	main.settings.own("bass", "5")
	main.show_controller_setup()
	await _wait(0.1)
	var setup: Control = main.current
	check(_find_button(setup, "It's a guitar") != null, "it's in the list")
	setup.begin(GUITAR, "guitar")
	await _press_joy(GUITAR, 0)
	await _press_joy(GUITAR, 0)
	check(setup.step == 1 and "already" in setup._status.text, "the same button twice isn't two frets (%d, %s)" % [setup.step, setup._status.text])
	for b in [1, 2, 3, 4]:
		await _press_joy(GUITAR, b)
	setup.step_back()
	check(setup.step == 4, "one step back")
	for b in [4, 6, 5]:
		await _press_joy(GUITAR, b)
	setup.skip()
	check(setup.state == "try" and s["controllers"]["Pretend Guitar"]["map"] == {"green": "b0", "red": "b1", "yellow": "b2", "blue": "b3", "orange": "b4",
		"up": "b6", "down": "b5"}, "all of it learned (%s)" % [s["controllers"]])
	_joy(GUITAR, 0)
	var lit: Color = setup._tiles["green"].get_theme_stylebox("panel").bg_color
	_joy(GUITAR, 0, false)
	check(lit != setup._tiles["green"].get_theme_stylebox("panel").bg_color and main.current == setup, "it lights up, and doesn't press what's on screen")
	check(s["own_instrument"] == {"guitar": "buttons", "bass": "buttons"} and Instruments.on_buttons("guitar"), "guitar and bass come on five buttons")
	setup._songs_on_buttons(false)
	check(s["own_instrument"] == {"guitar": "7", "bass": "5"}, "...or stay on the player's own strings (%s)" % [s["own_instrument"]])
	setup._songs_on_buttons(true)
	setup._choose()
	setup.begin(GUITAR, "drums")
	await _press_joy(GUITAR, 0)
	for i in setup.PARTS["drums"].size() - 1:
		setup.skip()
	check(setup.state == "try" and s["own_instrument"] == {"guitar": "7", "bass": "5"}, "a drum kit after all: songs are on strings again")
	setup.begin(GUITAR, "guitar")
	for b in [0, 1, 2, 3, 4, 6, 5]:
		await _press_joy(GUITAR, b)
	setup.skip()
	setup.go_back()
	check(setup.state == "choose" and Instruments.on_buttons("guitar"), "Back instead of Done: set up all the same")
	Controllers.pretend = {GUITAR: "Pretend Guitar", KIT_PADS: "Pretend Guitar"}
	var twins: Array = hub.connected()
	check(twins[0]["id"] == "Pretend Guitar" and twins[1]["id"] == "Pretend Guitar#2" and twins[1]["name"] == "Pretend Guitar (2)" and twins[1]["kind"] == "",
		"two just alike are two controllers (%s)" % [twins])
	Controllers.pretend = {KIT_PADS: "Pretend Guitar"}
	check(Controllers.id_of(KIT_PADS) == "Pretend Guitar#2", "the second stays the second when the first is unplugged")
	Controllers.pretend = {GUITAR: "Pretend Guitar"}
	setup.finish()
	# In the menus: strumming moves, green chooses, red goes back.
	main.show_menu()
	await _wait(0.1)
	main.focus_first(main.current)
	var before: Control = root.gui_get_focus_owner()
	_joy(GUITAR, 5)
	await process_frame
	_joy(GUITAR, 5, false)
	await process_frame
	check(root.gui_get_focus_owner() != before, "a strum moves on in the menu")
	main.show_library("mine")
	await _wait(0.1)
	await _press_joy(GUITAR, 1)
	check(main.current.get_script().resource_path.ends_with("menu.gd"), "red goes back")
	# Playing.
	var mine := _mine()
	s["difficulty"] = 4
	s["seen_hint"]["buttons"] = true
	var play: Control = main.show_play(mine, "guitar")
	await _wait(0.1)
	check(play.on_buttons and play.playfield.layout["kind"] == "buttons" and play.playfield.layout["lanes"].size() == 5, "five lanes")
	play.judge.wait_mode = true
	var first: Dictionary = play.judge.next_pending()[0]
	await _strum(play, first["parts"].map(func(p): return p["lane"]))
	check(first["state"] == "hit" and is_nan(play.strummer.waiting), "the frets and a strum: a hit (%s)" % first["state"])
	var second: Dictionary = play.judge.next_pending()[0]
	var wrong: Array = FRETS.filter(func(f): return not second["parts"].any(func(p): return p["lane"] == f)).slice(-1)
	for i in 400:
		if play.waiting:
			break
		await process_frame
	await _strum(play, wrong)
	await _wait(0.12)
	check(second["state"] != "hit" and is_nan(play.strummer.waiting), "the wrong fret: no hit, and the strum isn't kept for later")
	_joy(GUITAR, 5)
	_joy(GUITAR, 5, false)
	for p in second["parts"]:
		_joy(GUITAR, FRETS.find(p["lane"]))
	await process_frame
	check(second["state"] == "hit", "a fret just after the strum still counts")
	for p in second["parts"]:
		_joy(GUITAR, FRETS.find(p["lane"]), false)
	play.judge.wait_mode = false
	play.waiting = false
	main.transport.play()
	await _wait(0.1)
	Controllers.pretend = {}
	hub.connected_changed.emit()
	check(play.paused and play._overlay.find_children("*", "Label", true, false).any(func(l): return "disconnected" in l.text), "unplugged: the song waits, and says why")
	Controllers.pretend = {GUITAR: "Pretend Guitar"}
	hub.connected_changed.emit()
	play.toggle_pause()
	play.results.show()
	await _wait(0.1)
	await _press_joy(GUITAR, 0)
	check(play._window_open() and main.current == play and is_instance_valid(play._overlay), "the song's last frets don't press a button in the results")
	play._still_playing_until = 0
	check(not play.takes_controller(), "...a moment later they're for the window")
	check(not main.scores.history("mine", "guitar-buttons").is_empty() or play.assisted, "kept apart from a real guitar's runs")
	check(main.scores.data["history"].keys().filter(func(k): return k == "mine|guitar").is_empty(), "...which stay as they were")
	play._quit()
	var lesson: Dictionary = Lessons.tutorials()["guitar"][0]
	var taught: Control = main.show_play(lesson["song"], "guitar", lesson)
	check(not taught.on_buttons and taught.playfield.layout["kind"] != "buttons", "lessons are about real strings")
	taught._quit()
	main.show_calibration("buttons")
	await _wait(0.1)
	check(main.current.inputs.size() == 2, "Tune asks for strums")
	# A drum kit without cymbals, whose pads play them.
	Controllers.pretend = {KIT_PADS: "Pretend Drum Kit"}
	hub.connected_changed.emit()
	s["controllers"]["Pretend Drum Kit"] = {"name": "Pretend Drum Kit", "kind": "drums", "map": {"kick": "b0", "snare": "b1", "tom1": "b2", "tom2": "b3", "tom3": "b4"}}
	play = main.show_play(mine, "drums")
	await _wait(0.1)
	play.judge.wait_mode = true
	var hats: Dictionary = {}
	for t in play.targets:
		if t["parts"][0]["lane"] == "hihat":
			hats = t
			break
	check(not hats.is_empty(), "(the song has a hi-hat)")
	play.restart_from(maxf(0.0, hats["t"] - 0.1))
	for i in 600:
		if play.waiting:
			break
		await process_frame
	while not hats["state"] == "hit" and play.waiting and play.wait_t < hats["t"] - 0.01:
		play.judge.autoplay(play.wait_t)
		await _wait(0.05)
	_joy(KIT_PADS, 2)
	_joy(KIT_PADS, 2, false)  # (a kit may let go at once)
	await process_frame
	await process_frame
	check(hats["state"] == "hit", "a kit without cymbals plays the hi-hat on the first tom (%s)" % hats["state"])
	play._quit()
	main.show_band(mine)
	await _wait(0.1)
	check(main.current.players[0]["input"] == "controller", "in band mode the drummer has the kit (%s)" % [main.current.players])
	main.show_controller_setup()
	main.current.forget("Pretend Guitar")
	check(s["own_instrument"] == {"guitar": "7", "bass": "5"} and s["controllers"].size() == 1, "forgotten: the player's own strings again")
	main.settings.own("guitar", "6")
	main.settings.own("bass", "4")
	s["controllers"] = {}
	Controllers.pretend = {}
	main.show_menu()


func _pickers(band: Control) -> Array:
	return band.find_children("*", "OptionButton", true, false).filter(func(b): return not b.is_queued_for_deletion())


func _band_on_controllers() -> void:
	## Band mode with guitars that are game controllers: each player's own frets and strums, and nobody else's.
	const MAP := {"green": "b0", "red": "b1", "yellow": "b2", "blue": "b3", "orange": "b4", "up": "b6", "down": "b5"}
	const MARKS := ["green", "red", "yellow", "blue", "orange"]
	var s: Dictionary = main.settings.data
	var mine := _mine()
	main.show_menu()
	Controllers.pretend = {GUITAR: "Pretend Guitar"}
	s["controllers"] = {"Pretend Guitar": {"name": "Pretend Guitar", "kind": "guitar", "map": MAP}}
	main.show_band(mine)
	await _wait(0.1)
	var band: Control = main.current
	check(band.players[0]["play_as"] == "guitar" and band.players[0]["input"] == "guitar:Pretend Guitar" and band.players.size() == 2 and not band.on_buttons(band.players[1]["input"]),
		"whoever has a guitar controller is in the band (%s)" % [band.players])
	# Another one, plugged in while choosing.
	Controllers.pretend = {GUITAR: "Pretend Guitar", KIT_PADS: "Pretend Guitar"}
	s["controllers"]["Pretend Guitar#2"] = {"name": "Pretend Guitar", "kind": "guitar", "map": MAP}
	main.controllers.connected_changed.emit()
	await _wait(0.1)
	var pickers := _pickers(band)
	var offered := range(pickers[0].item_count).map(func(j): return pickers[0].get_item_metadata(j))
	check("guitar:Pretend Guitar#2" in offered and not "controller" in offered and pickers[0].get_selected_metadata() == "guitar:Pretend Guitar", "both can be chosen by name (%s)" % [offered])
	band.players[0]["play_as"] = "drums"
	band._fill_inputs(pickers[0], band.players[0])
	check(not band.on_buttons(band.players[0]["input"]) and pickers[0].get_selected_metadata() == band.players[0]["input"], "a guitar controller plays no drums (%s)" % band.players[0]["input"])
	# The second one's battery runs out for a moment while they choose.
	band.players[0]["play_as"] = "guitar"
	band._fill_inputs(pickers[0], band.players[0])
	band.players[1]["play_as"] = "bass"
	band.players[1]["input"] = "guitar:Pretend Guitar#2"
	Controllers.pretend = {GUITAR: "Pretend Guitar"}
	main.controllers.connected_changed.emit()
	await _wait(0.1)
	check(band.players[0]["input"] == "guitar:Pretend Guitar" and band.players[1]["input"] == "audio1", "a guitar that's gone can't be chosen (%s)" % [band.players])
	Controllers.pretend = {GUITAR: "Pretend Guitar", KIT_PADS: "Pretend Guitar"}
	main.controllers.connected_changed.emit()
	await _wait(0.1)
	check(band.players[0]["input"] == "guitar:Pretend Guitar" and band.players[1]["input"] == "guitar:Pretend Guitar#2"
		and _pickers(band)[1].get_selected_metadata() == "guitar:Pretend Guitar#2", "back again: everybody has their own (%s)" % [band.players])
	# Two guitars play the same part.
	band = main.show_band(mine, [{"play_as": "guitar", "difficulty": 4, "input": "guitar:Pretend Guitar"}, {"play_as": "guitar", "difficulty": 4, "input": "guitar:Pretend Guitar#2"}])
	await _wait(0.1)
	var one: Dictionary = band.players[0]
	var two: Dictionary = band.players[1]
	check(one["field"].layout["kind"] == "buttons" and two["field"].layout["lanes"].size() == 5, "five lanes each")
	var due: Dictionary = one["targets"][2]
	var twin: Dictionary = two["targets"][2]
	var frets: Array = due["parts"].map(func(p): return p["lane"])
	for p in band.players:
		p["judge"].reset(due["t"] - 0.15)
	main.transport.seek(due["t"] - 0.15)
	for i in 400:
		if main.transport.now() >= due["t"] - 0.01:
			break
		await process_frame
	for f in frets:
		_joy(GUITAR, MARKS.find(f))
	_joy(GUITAR, 5)
	_joy(GUITAR, 5, false)
	check(due["state"] == "hit" and twin["state"] != "hit", "a strum is its own player's (%s, %s)" % [due["state"], twin["state"]])
	await process_frame
	await process_frame
	check(one["field"].scene["held"] == MARKS.filter(func(m): return m in frets) and two["field"].scene["held"] == [], "each highway shows its own player's frets")
	for f in frets:
		_joy(KIT_PADS, MARKS.find(f))
	_joy(KIT_PADS, 6)
	_joy(KIT_PADS, 6, false)
	check(twin["state"] == "hit", "...and the other's is the other's (%s)" % twin["state"])
	await _press_joy(GUITAR, 1)
	check(main.current == band and not band.paused, "red is a fret while the song plays")
	# One is unplugged.
	Controllers.pretend = {GUITAR: "Pretend Guitar"}
	main.controllers.connected_changed.emit()
	await _wait(0.1)
	check(band.paused and band._overlay.find_children("*", "Label", true, false).any(func(l): return "disconnected" in l.text), "a guitar that's unplugged pauses the song")
	for f in 5:
		_joy(GUITAR, f, false)
	_joy(GUITAR, 5)
	_joy(GUITAR, 5, false)
	await _press_joy(GUITAR, 0)
	await _press_joy(GUITAR, 1)
	check(main.current == band and band.paused, "the other player, still playing, presses nothing in the window")
	Controllers.pretend = {GUITAR: "Pretend Guitar", KIT_PADS: "Pretend Guitar"}
	main.controllers.connected_changed.emit()
	band._still_playing_until = 0
	await _press_joy(GUITAR, 0)
	check(not band.paused, "...a moment later, green goes on")
	# The end.
	main.scores.data["history"].erase(mine["id"] + "|guitar-buttons")
	band._show_results()
	await _wait(0.1)
	await _press_joy(GUITAR, 0)
	check(band.state == "results", "the last strums don't press a button in the results")
	check(main.scores.data["history"].get(mine["id"] + "|guitar-buttons", []).size() == 2, "kept apart from what's played on strings")
	band._still_playing_until = 0
	await _press_joy(GUITAR, 0)
	check(band.state == "playing", "...then green plays it again")
	band._show_results()
	band._still_playing_until = 0
	await _press_joy(GUITAR, 1)
	check(main.current.get_script().resource_path == main.LibraryScreen, "...and red goes back to the songs")
	s["controllers"] = {}
	Controllers.pretend = {}
	main.show_menu()


func _newest_review() -> void:
	## What a review of the batches before found.
	var demo := Songs.load_song("res://songs/demo", "builtin")
	var s: Dictionary = main.settings.data
	# Another difficulty, chosen in the pause menu while a loop is set: the song waits until the menu closes.
	var play: Control = main.show_play(demo, "drums")
	await _wait(0.3)
	play.loop = Vector2(2.0, 6.0)
	play.toggle_pause()
	play._set_difficulty(1)
	await _wait(0.1)
	check(play.paused and not main.transport.playing, "another difficulty in the pause menu, with a loop: the song doesn't start behind the menu")
	# Listen, then play, on another difficulty: that one's bars, and what the game plays still isn't the player's.
	play.loop = Vector2.ZERO
	play._close_overlay()
	play.paused = false
	play.by_ear.start(0)
	var bars: Array = play.by_ear._bars.duplicate(true)
	play._set_difficulty(3)
	check(play.by_ear._bars != bars, "listen, then play goes by the notes of a difficulty chosen meanwhile")
	play.judge.autoplay(play.loop.y)
	play._played_seconds = 30.0
	var runs: Dictionary = main.scores.data["history"].duplicate(true)
	var by_game: int = play.judge.stats["perfect"]
	main.show_menu()
	await _wait(0.05)
	check(by_game > 0 and main.scores.data["history"] == runs, "leaving while the game plays the part: that's no run of the player's")
	# Bars on a kit that's being moved about: choosing another drum puts the first one down.
	var kit: Control = main.show_kit_editor()
	await _wait(0.05)
	kit._carrying = true
	kit._choose(kit.working.keys().filter(func(p): return p != kit.selected)[0])
	check(not kit._carrying, "the kit layout: choosing another drum puts down the one being moved")
	# Back on a phone.
	play = main.show_play(demo, "drums")
	await _wait(0.2)
	main._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(play.paused and main.current == play, "a phone's Back pauses a song, once")
	main.show_band(demo)
	await _wait(0.05)
	main._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _wait(0.05)
	check(main.current.get_script().resource_path == main.LibraryScreen, "...goes back from choosing the band's players")
	main.show_editor(_mine(), "drums")
	await _wait(0.05)
	main._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _wait(0.05)
	check(main.current.get_script().resource_path == main.LibraryScreen, "...and from the chart editor")
	# Lyrics that came while the chart was open in the editor are still there after saving it.
	main.show_editor(_mine(), "drums")
	await _wait(0.05)
	var editor: Control = main.current
	var folder := String(editor.song["folder"])
	var meanwhile: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("chart.json")))
	var untouched := FileAccess.get_file_as_string(folder.path_join("chart.json"))
	meanwhile["tracks"]["vocals"]["lyrics"] = [{"t": 1.0, "d": 0.5, "text": "meanwhile", "line": 0}]
	meanwhile["song"]["title"] = "Another title"
	FileAccess.open(folder.path_join("chart.json"), FileAccess.WRITE).store_string(JSON.stringify(meanwhile))
	var count: int = editor._track()["notes"].size()
	editor._remember()
	editor._track()["notes"].remove_at(0)
	editor._changed()
	editor._save()
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("chart.json")))
	check(saved["tracks"]["vocals"]["lyrics"].map(func(w): return w["text"]) == ["meanwhile"] and saved["song"]["title"] == "Another title"
		and saved["tracks"]["drums"]["notes"].size() == count - 1, "saving a chart keeps the lyrics and title it was given meanwhile")
	FileAccess.open(folder.path_join("chart.json"), FileAccess.WRITE).store_string(untouched)
	main.show_menu()
	# Less motion and more contrast are two choices: making one keeps the other as the computer has it.
	var look := [s["reduce_motion"], s["high_contrast"], s["follow_system"]]
	s.merge({"reduce_motion": false, "high_contrast": false, "follow_system": true}, true)
	main.pretend_system = {"motion": true, "contrast": true}
	main.chosen_look("reduce_motion", false)
	check(not main.less_motion() and main.more_contrast(), "turning motion back on leaves the contrast the computer asks for")
	main.pretend_system = {}
	s.merge({"reduce_motion": look[0], "high_contrast": look[1], "follow_system": look[2]}, true)
	main.apply_look_and_sound()
	# Songs added while the analyser is being looked for: when there's none, that's said.
	main._toast_label.text = ""
	main.importer._queue.append("some-song.mp3")
	main.importer.engine_checked.emit({})
	main.importer._queue.clear()
	check("isn't set up" in main._toast_label.text, "songs wait for an analyser that isn't there: it says so")
	# The wrong command in Settings can open a program that never ends: another command is tried at once.
	var finder: Node = load("res://scripts/importer.gd").new()
	root.add_child(finder)
	finder.custom_command = "ping -n 90 127.0.0.1" if OS.get_name() == "Windows" else "sleep 90"
	finder.check_engine()
	await _until(func(): return finder._probe_pid > 0)
	var endless: int = finder._probe_pid
	finder.custom_command = ""
	finder.check_engine()
	await _until(func(): return finder._probe_pid != endless)
	check(endless > 0 and finder._probe_pid != endless and not OS.is_process_running(endless), "a command that never answers is given up for another one")
	finder.queue_free()
	# Deleting a part's last note in the chart editor doesn't have every chord in the song played.
	var chords: Dictionary = Songs.full(_mine()).duplicate(true)
	chords["chart"]["tracks"]["guitar"] = {"instrument": "guitar", "notes": [{"t": 1.0, "d": 0.5, "midi": 45, "string": 1, "fret": 0}],
		"chords": [{"t": 0.0, "d": 2.0, "name": "C", "root": "C", "quality": "maj"}]}
	main.show_editor(chords, "guitar")
	await _wait(0.05)
	var row: Control = main.current._note_row(main.current._track()["notes"][0])
	main.current.add_child(row)
	_find_button(row, "Delete").pressed.emit()
	check(main.current._track()["notes"].is_empty() and Songs.strummed(main.current._track()).is_empty(), "deleting a part's last note leaves its chords unplayed")
	main.current.dirty = false
	main.show_menu()
	# A phone's plugin that doesn't say which instrument a note is from: band mode offers only what works.
	var hub: Node = main.input_hub
	var plugin: Object = load(get_script().resource_path.get_base_dir().path_join("fake_midi.gd")).new()  # (the finished game has no tests in it)
	hub.plugin_midi = true
	hub._plugin = plugin
	main.show_band(demo)
	await _wait(0.05)
	var inputs: Array = main.current.players.map(func(p): return p["input"])
	hub.plugin_midi = false
	hub._plugin = null
	plugin.free()
	check(not inputs.any(func(i): return i in ["midi-drums", "midi-other"]), "band mode's players start with inputs that can be told apart (%s)" % [inputs])
	main.show_menu()


func _whole_sound() -> void:
	## What the test player plays reaches the game whole: a single sample missing is a click, and a click in a string that
	## rings is one more pluck.
	var live: Node = main.live_audio
	var player: AudioStreamGeneratorPlayback = live.start_virtual(load("res://scripts/playtest.gd").BUFFER_SECONDS)
	var most: float = live.mix_rate * 0.01
	var heard := [0, 0, INF]  # samples, short gaps (up to a hundredth of a second), samples since the last sound
	live.on_sound = func(buf, _at, _song):
		for v: Vector2 in buf:
			if v.x > 0.1:
				heard[1] += int(heard[2] > 0 and heard[2] < most)
				heard[2] = 0
			else:
				heard[2] += 1
		heard[0] += buf.size()
	# A second of sound, however long a busy machine takes over it (GitHub's Mac once made 0.37 s in a second).
	var until := Time.get_ticks_msec() + 15000
	while heard[0] < live.mix_rate and Time.get_ticks_msec() < until:
		var steady := PackedVector2Array()
		steady.resize(player.get_frames_available())
		steady.fill(Vector2(0.5, 0.5))
		player.push_buffer(steady)
		await process_frame
	check(heard[0] >= live.mix_rate and heard[2] < INF and heard[1] == 0, "the test player's sound has no clicks (%d in %d samples)" % [heard[1], heard[0]])
	live.on_sound = Callable()
	live.stop()


static func _with_ctrl(e: InputEventKey, held: bool) -> void:
	## The key that goes with a letter: Cmd on a Mac, Ctrl elsewhere.
	if OS.get_name() == "macOS":
		e.meta_pressed = held
	else:
		e.ctrl_pressed = held


func _lost_sound() -> void:
	## The game stands still for longer than the microphone's buffer: what comes after is still heard at its own time.
	var live: Node = main.live_audio
	var Live: GDScript = live.get_script()
	live.start_virtual()
	var frames := [0]
	live.on_sound = func(buf, _at, _song): frames[0] += buf.size()
	await _wait(0.3)
	frames[0] = 0
	var counter := AudioEffectCapture.new()  # (how much sound there was: without a sound card it can run behind the clock)
	AudioServer.add_bus_effect(0, counter)
	await _wait(0.2)
	OS.delay_msec(1200)
	await _wait(0.3)
	var heard: float = frames[0] / live.mix_rate
	var real: float = (counter.get_pushed_frames() + counter.get_discarded_frames()) / live.mix_rate
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	check(live._lost[0] > 0 and real > 0.55 and absf(heard - real) < 0.1, "sound missed while the game stood still leaves its gap (%.2f s of %.2f)" % [heard, real])
	live.on_sound = Callable()
	live.stop()
	# A phone that asks first: nothing is heard until the answer; allowed later, in its settings, the microphone starts then.
	Live.pretend_refused = true
	var told := [0]
	var refused := func(): told[0] += 1
	live.not_allowed.connect(refused)
	live.start()
	check(live._deaf and live.asking(), "a phone's player is asked whether the game may listen")
	main.settings.data["seen_hint"]["vocals"] = true
	var tune: Control = main.show_calibration("vocals")
	await _wait(0.05)
	tune.start_alone()
	await _wait(0.2)
	check(tune._player.stream_paused, "...and Tune waits for the answer before it plays its peeps")
	live._on_answer(Live.MAY_LISTEN, false)
	live.not_allowed.disconnect(refused)
	await _wait(0.1)
	check(told[0] == 1 and not live.asking() and live._deaf and not tune._player.stream_paused, "...no: that's said, and nothing waits any longer")
	Live.pretend_refused = false
	live._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	check(live.active and not live._deaf, "...allowed in the phone's settings after all: it listens when the game is back in front")
	live.stop()
	main.settings.data["audio_input"] = false
	main.show_menu()
