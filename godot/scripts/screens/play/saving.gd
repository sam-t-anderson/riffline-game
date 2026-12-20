## "Save it…" on the results: what you played as a sound file or as MIDI (take_file.gd).
extends RefCounted

const D := preload("res://scripts/draw.gd")
const Importer := preload("res://scripts/importer.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Songs := preload("res://scripts/songs.gd")
const TakeFile := preload("res://scripts/take_file.gd")
const UI := preload("res://scripts/ui.gd")
const Words := preload("res://scripts/words.gd")

var play: Control  ## screens/play.gd
var as_midi := false
var with_song := false
var as_mp3 := false
var _about: Label
var _rights: Label


func _init(screen: Control) -> void:
	play = screen


func has_sound() -> bool:
	var take = play.listening.take
	return take.has_sound() or not take.notes.is_empty()


func has_notes() -> bool:
	return not TakeFile.notes_of(_job("")).is_empty()


func song_fits() -> bool:
	## Sound recorded at another speed can't have the song behind it (TakeFile.parts_of).
	return is_equal_approx(play.listening.take.speed(), 1.0) and not play.main.transport.backing().is_empty()


func open() -> void:
	var main: Node = play.main
	if TakeFile.worker:
		main.notify(tr("Still saving the last one."))
		return
	var sound := has_sound()
	var notes := has_notes()
	if not sound and not notes:
		main.notify(tr("There's no sound to save: the speed changed along the way."))
		return
	as_midi = not sound
	with_song = false
	var box := ConfirmationDialog.new()
	box.cancel_button_text = tr("Cancel")
	box.title = tr("Save what you played")
	box.ok_button_text = tr("Save…")
	var column := UI.dialog_column(520.0)
	var changed := func():
		_describe()
		box.reset_size.call_deferred()  # as tall as it needs to be
	var only_sound := VBoxContainer.new()
	only_sound.add_theme_constant_override("separation", 10)
	if sound and notes:
		column.add_child(UI.segmented([[false, tr("Sound"), true], [true, tr("MIDI notes"), true]], as_midi, func(v):
			as_midi = v
			only_sound.visible = not v
			changed.call()))
	_about = UI.label("", 15, D.TEXT, false, true)
	column.add_child(_about)
	if song_fits():
		only_sound.add_child(UI.toggle(tr("Put the song behind it"), with_song, func(on):
			with_song = on
			changed.call()))
	_rights = UI.label(tr("The file will then have the song's recording in it. Share it only if you have the right to."), 14, D.MUTED, false, true)
	_rights.custom_minimum_size.x = column.custom_minimum_size.x
	only_sound.add_child(_rights)
	if not main.importer.engine.is_empty():
		only_sound.add_child(UI.segmented([[false, tr("WAV: full quality"), true], [true, tr("MP3: a small file"), true]], as_mp3, func(v): as_mp3 = v))
	only_sound.visible = sound
	column.add_child(only_sound)
	box.add_child(column)
	_describe()
	_hold(true)
	box.canceled.connect(func():
		_hold(false)
		box.queue_free())
	box.confirmed.connect(func():
		box.queue_free()
		_choose_file())
	play.add_child(box)
	box.popup_centered()


func _hold(on: bool) -> void:
	## The results wait: a setlist's countdown, and choices made from the instrument.
	if play._overlay:
		play._overlay.process_mode = Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT


func _describe() -> void:
	_rights.visible = with_song and not as_midi
	_about.text = about()


func about() -> String:
	## What the file will hold, and what it can't.
	var take = play.listening.take
	var speed: float = take.speed() if take.has_sound() else play.main.transport.speed
	var changed := not is_equal_approx(speed, 1.0)
	var percent := "%d%%" % roundi(speed * 100.0)
	if as_midi:
		var what: String = {"vocals": tr("The notes you sang, to the nearest semitone."), "guitar": tr("The notes you hit, when you hit them (not the extra or wrong ones)."),
			"bass": tr("The notes you hit, when you hit them (not the extra or wrong ones).")}.get(play.play_as, "")
		if what == "" or not take.notes.is_empty():
			what = tr("The notes you played, when you played them and how hard.")
		return what + " " + tr("It has the song's tempo, bars and sections, for a music program.") + (tr(" You played at %s: the file is at the song's own speed.") % percent if changed else "")
	var out := tr("Just you, from where the song starts, so it lines up with the recording.")
	if with_song:
		out = tr("You and the song.") if play.main.transport.part_stem == "" else tr("The song, with you in place of the original %s.") % \
			{"vocals": tr("singer"), "pads": tr("parts")}.get(play.play_as, Words.in_sentence(Instruments.name_of(play.play_as)))
	if take.has_sound():
		if changed:
			out += tr(" You played at %s, so the song can't go behind it.") % percent
	else:
		if play.play_as in ["keys", "drums"]:
			out += tr(" You'll hear the game's piano sound, not your keyboard's.") if play.play_as == "keys" else tr(" You'll hear the game's drum sounds, not your kit's.")
		if changed:
			out += tr(" You played at %s: the file is at the song's own speed.") % percent
	return out


func _choose_file() -> void:
	var ending := ".mid" if as_midi else (".mp3" if as_mp3 else ".wav")
	var dialog := UI.file_dialog(play, FileDialog.FILE_MODE_SAVE_FILE,
		[{".mid": "*.mid ; MIDI files", ".mp3": "*.mp3 ; MP3 sound", ".wav": "*.wav ; WAV sound"}[ending]])
	dialog.current_file = "%s-%s-%s%s" % [Importer.file_name(Songs.title(play.song)), play.play_as, Time.get_date_string_from_system(), ending]
	dialog.canceled.connect(func():
		_hold(false)
		dialog.queue_free())
	dialog.file_selected.connect(func(path: String):
		_hold(false)
		dialog.queue_free()
		save(UI.with_ending(path, ending)))
	dialog.popup_centered_ratio(0.7)


func _job(path: String) -> Dictionary:
	var transport: Node = play.main.transport
	var loudness := func(bus: String) -> float:  # as loud against each other as they're heard
		var i := AudioServer.get_bus_index(bus)
		return AudioServer.get_bus_volume_db(i) if i >= 0 and not AudioServer.is_bus_mute(i) else 0.0
	return {"take": play.listening.take, "path": path, "chart": play.song["chart"], "play_as": play.play_as, "targets": play.targets,
		"kit": play.pad_kit, "sounds": play.sampler.sounds() if play.sampler else {}, "backing": transport.backing() if with_song else [],
		"length": transport.duration, "you": play.main.settings.data["take_level"], "music": loudness.call("Music"), "effects": loudness.call("Effects"),
		"engine": play.main.importer.engine if as_mp3 else [], "title": "%s (%s)" % [Songs.title(play.song), play.play_as]}


func save(path: String) -> void:
	var host: Node = play.main
	var job := _job(path)
	if as_midi:
		_finished(host, TakeFile.save_midi(job), path.get_file())
		return
	job["take"] = job["take"].copy()  # the next run may begin before this is done
	host.notify(tr("Saving %s…") % path.get_file(), 60.0)
	TakeFile.worker = Thread.new()
	TakeFile.worker.start(func():
		var error := TakeFile.save_sound(job)
		_sound_saved.call_deferred(host, error, path.get_file()))


static func _sound_saved(host: Node, error: String, name: String) -> void:
	## By now the player may be in the middle of something else.
	TakeFile.finish()
	_finished(host, error, name)


static func _finished(host: Node, error: String, name: String) -> void:
	host.notify(error if error != "" else Words.t("Saved %s") % name)
	if error == "":
		host.award(host.achievements.on_saved_take())
