## A finished build tries itself out: everything that can go missing between the project and a release
## (sounds, fonts, licences, the song analyser beside the game) and one song through all of it.
## scripts/package_game.py runs it after every export, with nothing of this computer's to lean on:
##
##   Riffline.exe --headless --audio-driver Dummy -- --self-check=OUT.json [--self-check-song=FILE]
##
## On a phone (scripts/try_android.sh) there's no analyser to try: it plays the demo song, and with
## --self-check-midi it waits for a note from a MIDI device. --self-check-undrawn leaves the demo song undrawn: a
## simulated iPad draws about one picture a second (scripts/try_ios.sh).
##
## The report is {"ok", "version", "checks": [{"name", "ok", "detail"}]}. Nothing of the player's is
## read or changed: songs go into a folder of their own, removed afterwards.
extends Node

const Credits := preload("res://scripts/credits.gd")
const D := preload("res://scripts/draw.gd")
const LedOut := preload("res://scripts/led_out.gd")
const PadSampler := preload("res://scripts/pad_sampler.gd")
const Songs := preload("res://scripts/songs.gd")
const SoundDelay := preload("res://scripts/sound_delay.gd")
const Take := preload("res://scripts/take.gd")
const TakeFile := preload("res://scripts/take_file.gd")
const Words := preload("res://scripts/words.gd")

const ANALYSER_SECONDS := 60.0
const IMPORT_SECONDS := 900.0
const MIDI_SECONDS := 20.0
const ASKING_SECONDS := 60.0

var main: Node
var checks: Array = []
var _done := {}  ## what the importer said last


func check(name: String, ok: bool, detail := "") -> bool:
	checks.append({"name": name, "ok": ok, "detail": detail})
	print("%s %s%s" % ["ok  " if ok else "FAIL", name, ": " + detail if detail != "" else ""])
	return ok


func run(out_path: String, song_path: String) -> void:
	for kept in [main.settings, main.scores, main.achievements, main.setlists]:
		kept.persist = false
	Songs.library_override = "user://self-check-%d" % OS.get_process_id()
	AudioServer.set_bus_mute(0, true)
	_inside()
	if main.importer.supported():
		var engine := await _analyser()
		if song_path != "" and engine:
			await _song(song_path)
	else:
		await _on_a_phone("--self-check-midi" in OS.get_cmdline_user_args())
	_remove(Songs.library_dir())
	var ok := checks.all(func(c): return c["ok"])
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"ok": ok, "version": ProjectSettings.get_setting("application/config/version", ""), "checks": checks}, "  "))
		f.close()
	get_tree().quit(0 if ok and f else 1)


func _inside() -> void:
	## What the export must carry.
	var demo := Songs.load_song("res://songs/demo", "builtin")
	if check("demo song", not demo.is_empty()):
		var files := Songs.audio_files(demo)
		var seconds := []
		for name in files:
			seconds.append(_length(files[name]))
		var wanted: int = demo["chart"]["audio"]["stems"].size()
		check("demo song's sound", files.size() == wanted and seconds.all(func(s): return s > 30.0), "%d of %d tracks" % [files.size(), wanted])
		var sampler := PadSampler.new()
		add_child(sampler)
		var pads: Array = demo["chart"]["pads"]["sounds"]
		var loaded := sampler.load_kit(demo["folder"], demo["chart"]["pads"])
		check("pad sounds", loaded == pads.size(), "%d of %d" % [loaded, pads.size()])
		sampler.queue_free()
	var names := [D.FONT_REGULAR, D.FONT_SEMIBOLD, D.FONT_BOLD, D.FONT_CONDENSED, D.FONT_DISPLAY].map(func(font): return font.get_font_name())
	check("fonts", names.all(func(n): return n.begins_with("Barlow")), ", ".join(names))
	var others := D.fallback_paths().filter(func(p): return ResourceLoader.exists(p))
	check("fonts for other alphabets", others.size() == D.fallback_paths().size(), "%d of %d Noto Sans" % [others.size(), D.fallback_paths().size()])
	var languages := Words.available().map(func(l): return l[0])
	Words.use("es")
	var said := Words.t("Settings")
	Words.use(Words.ENGLISH)
	check("languages", languages.size() > 1 and said != "Settings" and FileAccess.file_exists("res://i18n/riffline.pot"), ", ".join(languages))
	var pages := Credits.pages()
	check("licences", "Permission is hereby granted" in pages[0]["text"] and "SIL OPEN FONT LICENSE" in pages[1]["text"].to_upper() and pages.size() > 20,
		"%d pages" % pages.size())


func _length(path: String) -> float:
	var stream := AudioStreamOggVorbis.load_from_buffer(FileAccess.get_file_as_bytes(path))
	return stream.get_length() if stream else 0.0


func _analyser() -> bool:
	## The one shipped with the game, not one that happens to be on this computer.
	var importer: Node = main.importer
	importer.custom_command = ""
	importer.engine_checked.connect(func(info): _done = {"info": info})
	var since := Time.get_ticks_msec()
	importer.check_engine()
	while _done.is_empty() and Time.get_ticks_msec() - since < ANALYSER_SECONDS * 1000.0:
		await get_tree().process_frame
	var command: String = importer.engine[0] if not importer.engine.is_empty() else ""
	var ok := check("song analyser", command in importer.bundled_engine_paths(), "%s after %.1f s: %s" % [command if command != "" else "none",
		(Time.get_ticks_msec() - since) / 1000.0, JSON.stringify(_done.get("info", {}))])
	if ok:
		var packages := Credits.packages(Credits.find_third_party(importer.engine))
		check("its licences", packages.size() > 10, "%d packages" % packages.size())
	return ok


func _song(path: String) -> void:
	## Import a song, start playing it, and save what was played as an MP3.
	var importer: Node = main.importer
	_done = {}
	importer.imported.connect(func(id, summary): _done = {"id": id, "said": summary})
	importer.failed.connect(func(_file, message): _done = {"said": message})
	var since := Time.get_ticks_msec()
	importer.add_files(PackedStringArray([path]))
	while _done.is_empty() and Time.get_ticks_msec() - since < IMPORT_SECONDS * 1000.0:
		await get_tree().process_frame
	if not check("importing a song", _done.has("id"), "%s (%.0f s)" % [_done.get("said", "it never finished"), (Time.get_ticks_msec() - since) / 1000.0]):
		return
	var song := Songs.load_song(Songs.library_dir().path_join(_done["id"]), "library")
	var files := Songs.audio_files(song)
	check("the song's sound", not files.is_empty() and files.values().all(func(p): return _length(p) > 1.0), ", ".join(files.keys()))
	var play: Control = main.show_play(song, "drums")
	main.transport.seek(0.0)
	main.transport.play()
	await get_tree().create_timer(1.0).timeout
	check("playing it", play.targets.size() > 0 and main.transport.now() > 0.5, "%d drum notes, at %.1f s after a second" % [play.targets.size(), main.transport.now()])
	main.transport.pause()
	var take := Take.new()
	for i in 4:
		take.note(i * 0.5, "kick", 1.0)
	var mp3 := ProjectSettings.globalize_path(Songs.library_dir().path_join("played.mp3"))
	var error := TakeFile.save_sound({"take": take, "path": mp3, "you": 0.0, "music": 0.0, "effects": 0.0, "engine": importer.engine, "title": "Self-check"})
	var size := FileAccess.get_file_as_bytes(mp3).size()
	check("saving an MP3", error == "" and size > 5000, error if error != "" else "%d KB" % (size / 1000))
	main.show_menu()
	await get_tree().process_frame


func _on_a_phone(midi: bool) -> void:
	check("sound", AudioServer.get_driver_name() != "Dummy" and AudioServer.get_mix_rate() > 8000.0, "%s, %d Hz, %d ms late" % [
		AudioServer.get_driver_name(), AudioServer.get_mix_rate(), roundi(SoundDelay.output() * 1000.0)])
	var play: Control = main.show_play(Songs.load_song("res://songs/demo", "builtin"), "drums")
	var drawn := not "--self-check-undrawn" in OS.get_cmdline_user_args()
	RenderingServer.render_loop_enabled = drawn
	main.transport.seek(0.0)
	main.transport.play()
	# The song's time has to go with the sound that's made. That can fall behind the clock itself: a simulated phone draws
	# with the same processor that makes its sound, and loses up to an eighth of it.
	var counter := AudioEffectCapture.new()
	AudioServer.add_bus_effect(0, counter)
	var made := func() -> float: return (counter.get_pushed_frames() + counter.get_discarded_frames()) / AudioServer.get_mix_rate()
	await get_tree().create_timer(1.0).timeout
	var frames := Engine.get_frames_drawn()
	var from: float = main.transport.now()
	var sound: float = made.call()
	var since := Time.get_ticks_usec()  # (a timer runs behind on a phone too slow to draw)
	await get_tree().create_timer(3.0).timeout
	var took := (Time.get_ticks_usec() - since) / 1e6
	var moved: float = main.transport.now() - from
	sound = made.call() - sound
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	check("playing the demo", play.targets.size() > 0 and absf(moved - sound) < 0.3 and sound > took * 0.8,
		"%d drum notes, %.2f s of the song and %.2f s of sound in %.2f s, %s" % [play.targets.size(), moved, sound, took,
		"%d pictures a second" % roundi((Engine.get_frames_drawn() - frames) / took) if drawn else "not drawn"])
	RenderingServer.render_loop_enabled = false  # how long the game itself works on a picture, whatever draws it
	await get_tree().create_timer(2.5).timeout
	check("the game's own work", true, "at most %.1f ms a picture on drums" % (Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0))
	RenderingServer.render_loop_enabled = true
	main.show_menu()
	check("MIDI", main.input_hub.midi_available(), "" if main.input_hub.midi_available() else "the plugin isn't in this build, or the phone has no MIDI")
	if midi:
		# A Launchpad sends its pads only once it's in Programmer mode (as the pads' screen puts it). Green: press now.
		var lights := LedOut.new()
		add_child(lights)
		var lit := false
		var green := []
		green.resize(64)
		green.fill(Color.GREEN)
		var heard := []
		main.input_hub.note.connect(func(note, velocity, on, _at, source): heard.append([note, snappedf(velocity, 0.01), on, source]))
		var until := Time.get_ticks_msec() + MIDI_SECONDS * 1000.0
		var look := 0
		while heard.size() < 4 and Time.get_ticks_msec() < until:
			if not lit and Time.get_ticks_msec() >= look:  # (the phone's list of devices can take a few seconds)
				look = Time.get_ticks_msec() + 500
				lit = lights.start([], main.input_hub.devices(), main.input_hub.midi_plugin())
				if lit:
					lights.show(green)
			await get_tree().process_frame
		check("a note from a MIDI device", heard.any(func(n): return n[2] and n[1] > 0.0) and heard.any(func(n): return not n[2]), str(heard.slice(0, 4)))
		var names: PackedStringArray = main.input_hub.devices()
		check("the MIDI devices' names", not names.is_empty(), ", ".join(names))
		check("...and which one a note came from", heard.all(func(n): return n[3].get_slice("|", 1) in names), "")
		if not LedOut.detect(names).is_empty():  # (a keyboard or drum kit has none)
			check("a Launchpad's lights", lit or lights.start([], names, main.input_hub.midi_plugin()), lights.protocol)
		lights.stop()
	main.live_audio.start()  # (the first time, the phone asks the player: scripts/try_android.sh says yes)
	var asked: bool = main.live_audio._asked
	var ends := Time.get_ticks_msec() + ASKING_SECONDS * 1000.0
	while main.live_audio._deaf and Time.get_ticks_msec() < ends:  # (silence comes in all the while: it doesn't count)
		await get_tree().process_frame
	var before: int = main.live_audio._written
	var loudest := 0.0
	while main.live_audio._written - before < AudioServer.get_mix_rate() and Time.get_ticks_msec() < ends:
		loudest = maxf(loudest, main.live_audio.level)
		await get_tree().process_frame
	check("the microphone", not main.live_audio._deaf and main.live_audio._written - before >= AudioServer.get_mix_rate(), "%.1f s of sound%s, the loudest %.4f" % [
		(main.live_audio._written - before) / AudioServer.get_mix_rate(), ", after asking" if asked else "", loudest])
	main.live_audio.stop()


func _remove(folder: String) -> void:
	var dir := DirAccess.open(folder)
	if dir == null or not "self-check-" in folder:
		return
	dir.include_hidden = true
	for name in dir.get_files():
		dir.remove(name)
	for name in dir.get_directories():
		_remove(folder.path_join(name))
	DirAccess.remove_absolute(folder)
