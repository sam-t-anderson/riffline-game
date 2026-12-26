## Headless tests:  godot --headless --path godot --script res://tests/run_tests.gd
## Mirrors tests/test_game_core.py so the Python and Godot versions agree.
extends SceneTree

const Instruments := preload("res://scripts/instruments.gd")
const SafeFile := preload("res://scripts/safe_file.gd")
const Shape := preload("res://scripts/shape.gd")
const ChartShape := preload("res://scripts/chart_shape.gd")
const Songs := preload("res://scripts/songs.gd")
const Targets := preload("res://scripts/targets.gd")
const Judge := preload("res://scripts/judge.gd")
const Pitch := preload("res://scripts/pitch.gd")
const KitGeometry := preload("res://scripts/kit_geometry.gd")
const InputHub := preload("res://scripts/input_hub.gd")
const FakeMidi := preload("res://tests/fake_midi.gd")
const Importer := preload("res://scripts/importer.gd")
const Lessons := preload("res://scripts/lessons.gd")
const Tuner := preload("res://scripts/tuner.gd")
const FanGeometry := preload("res://scripts/fan_geometry.gd")
const Editor := preload("res://scripts/screens/editor.gd")
const PadLights := preload("res://scripts/pad_lights.gd")
const LedOut := preload("res://scripts/led_out.gd")
const SongMedia := preload("res://scripts/song_media.gd")
const Playfield := preload("res://scripts/playfield.gd")
const Layer := preload("res://scripts/layer.gd")
const DeviceScale := preload("res://scripts/device_scale.gd")
const StageFx := preload("res://scripts/stage_fx.gd")
const Setlists := preload("res://scripts/setlists.gd")
const CountIn := preload("res://scripts/count_in.gd")
const BarStrip := preload("res://scripts/bar_strip.gd")
const Covers := preload("res://scripts/covers.gd")
const ChordShapes := preload("res://scripts/chord_shapes.gd")
const Ratings := preload("res://scripts/ratings.gd")
const Progress := preload("res://scripts/progress.gd")
const Backup := preload("res://scripts/backup.gd")
const HandsFree := preload("res://scripts/hands_free.gd")
const Daily := preload("res://scripts/daily.gd")
const Harmony := preload("res://scripts/harmony.gd")
const GuideTone := preload("res://scripts/guide_tone.gd")
const Passage := preload("res://scripts/passage.gd")
const NoteCheck := preload("res://scripts/note_check.gd")
const StringEar := preload("res://scripts/string_ear.gd")
const PartSound := preload("res://scripts/part_sound.gd")
const ByEar := preload("res://scripts/by_ear.gd")
const MidiExport := preload("res://scripts/midi_export.gd")
const MusicXmlExport := preload("res://scripts/musicxml_export.gd")
const Credits := preload("res://scripts/credits.gd")
const Follow := preload("res://scripts/follow.gd")
const Take := preload("res://scripts/take.gd")
const TakeFile := preload("res://scripts/take_file.gd")
const Words := preload("res://scripts/words.gd")
const Race := preload("res://scripts/race.gd")
const BeatFix := preload("res://scripts/beat_fix.gd")
const Levels := preload("res://scripts/levels.gd")
const UISounds := preload("res://scripts/ui_sounds.gd")
const UIKit := preload("res://scripts/ui.gd")
const SetlistsScreen := preload("res://scripts/screens/setlists_screen.gd")
const GradeBadge := preload("res://scripts/grade_badge.gd")
const Fretting := preload("res://scripts/fretting.gd")
const MelodicPads := preload("res://scripts/melodic_pads.gd")
const Achievements := preload("res://scripts/achievements.gd")
const FakeSteam := preload("res://tests/fake_steam.gd")
const SongShare := preload("res://scripts/song_share.gd")
const GetSongs := preload("res://scripts/screens/get_songs.gd")
const FakeMain := preload("res://tests/fake_main.gd")
const SettingsScript := preload("res://scripts/settings.gd")
const FiveButtons := preload("res://scripts/five_buttons.gd")
const Controllers := preload("res://scripts/controllers.gd")

var failures := 0
var passed := 0


func check(cond: bool, what: String) -> void:
	if cond:
		passed += 1
	else:
		failures += 1
		printerr("FAIL: ", what)


func _initialize() -> void:
	test_keyboards()
	test_five_buttons()
	test_controllers()
	test_targets()
	test_judge()
	test_pitch()
	test_kit()
	test_midi_plugin_contract()
	test_importer()
	test_alternative_tuning()
	test_natural_harmonic()
	test_lessons()
	test_learn_song()
	test_step_passing()
	test_fan()
	test_visible_notes()
	test_layers()
	test_device_scale()
	test_even_volume()
	test_count_in()
	test_bar_strip()
	test_covers()
	test_capo()
	test_ratings()
	test_progress()
	test_backup()
	test_song_index()
	test_hands_free()
	test_daily()
	test_ui_sounds()
	test_levels()
	test_beat_fix()
	test_race()
	test_take()
	test_saved_sound()
	test_saved_notes()
	test_languages()
	test_follow()
	test_kit_sounds()
	test_credits()
	test_harmony()
	test_guide_tone()
	test_part_sound()
	test_any_alphabet()
	test_edited_parts()
	test_passages()
	test_by_ear()
	test_string_ears()
	test_room()
	test_home_ears()
	test_loopback()
	test_open_hats()
	test_rename()
	test_setlists()
	test_rap_editing()
	test_stage_fx()
	test_editor_shapes()
	test_pad_mapping()
	test_pad_lights()
	test_led_messages()
	test_pad_combos()
	test_song_packs()
	test_safe_files()
	test_chord_timing()
	test_fail_meter()
	test_one_attack_one_note()
	test_calibration()
	test_quality_of_life()
	test_vocals()
	test_rap()
	test_practice_log()
	test_band_routing()
	test_touch()
	test_midi_export()
	test_hands()
	test_kit_layout()
	test_own_instruments()
	test_melodic_pads()
	test_musicxml_export()
	test_achievements()
	test_song_share()
	test_techniques()
	test_kept_apart()
	test_scripts_compile()
	print("%d passed, %d failed" % [passed, failures])
	quit(1 if failures else 0)


func demo() -> Dictionary:
	return Songs.load_song("res://songs/demo", "builtin")


func test_keyboards() -> void:
	check(Instruments.keyboard_range(88) == Vector2i(21, 108), "88 keys = A0..C8")
	check(Instruments.keyboard_range(61) == Vector2i(36, 96), "61 keys = C2..C7")
	check(Instruments.keyboard_range(25) == Vector2i(48, 72), "25 keys = C3..C5")
	check(Instruments.fit_to_keyboard([60, 64, 67], 48, 72) == [60, 64, 67], "chord already fits")
	check(Instruments.fit_to_keyboard([84, 88, 91], 48, 72) == [60, 64, 67], "chord down an octave")
	check(Instruments.fit_to_keyboard([24, 28, 31], 48, 72) == [48, 52, 55], "chord up two octaves")
	var wide := Instruments.fit_to_keyboard([36, 60, 64, 67, 84], 48, 72)
	wide.sort()
	check(wide == [48, 60, 64, 67, 72], "wide chord keeps its shape, loses no notes: %s" % [wide])
	var song := demo()
	for size in Instruments.KEYBOARD_SIZES:
		var kb := Instruments.keyboard_range(size)
		var ok := true
		for t in Targets.build(song, "keys", 4, kb)["targets"]:
			for p in t["parts"]:
				ok = ok and p["midi"] >= kb.x and p["midi"] <= kb.y
		check(ok, "keys fit a %d-key keyboard" % size)


func test_targets() -> void:
	var song := demo()
	check(not song.is_empty(), "demo song loads")
	check(Songs.playable(song) == ["guitar", "bass", "keys", "drums", "pads", "vocals"], "all instruments playable (the demo has a singer)")
	for play_as in Instruments.PLAY_AS:
		var easy: Array = Targets.build(song, play_as, 1)["targets"]
		var expert: Array = Targets.build(song, play_as, 4)["targets"]
		check(not easy.is_empty() and expert.size() >= easy.size(), "%s targets by difficulty" % play_as)
	var guitar: Array = Targets.build(song, "guitar", 1)["targets"]
	var labels := []
	for t in guitar.slice(0, 4):
		labels.append(t["label"])
	check(labels == ["Dm", "Bb", "F", "A"], "guitar chords %s" % [labels])
	var bass := Targets.build(song, "bass", 4)
	check(bass["tuning"]["id"] == "drop-d", "bass in Drop D")
	var first: Dictionary = bass["targets"][0]
	check(first["parts"][0]["string"] == 0 and first["parts"][0]["fret"] == 0, "first bass note: open low D")
	check(first["detail"] == "D string, fret 0", "bass detail text: " + first["detail"])


func _note(t: float, midis: Array, kind := "note") -> Dictionary:
	var parts := []
	for m in midis:
		parts.append({"midi": m, "string": -1, "fret": -1, "lane": ""})
	return {"id": 0, "t": t, "d": 0.2, "kind": kind, "parts": parts, "label": "x", "detail": "x",
		"state": "pending", "judgement": "", "hit_time": 0.0, "pressed": {}}


func test_judge() -> void:
	var targets := [_note(1.0, [60, 64, 67], "chord"), _note(2.0, [62])]
	var judge := Judge.new(targets)
	judge.note(60, 1.01)
	judge.note(64, 1.02)
	check(targets[0]["state"] == "pending", "chord waits for every note")
	judge.note(67, 1.03)
	check(targets[0]["state"] == "hit" and targets[0]["judgement"] == "perfect", "chord hit, perfect")
	judge.note(62, 2.08)
	check(targets[1]["judgement"] == "great", "80 ms late = great")

	targets = [_note(1.0, [60]), _note(1.5, [62])]
	judge = Judge.new(targets)
	judge.update(1.3)
	check(targets[0]["state"] == "missed", "late note missed")
	judge.wait_mode = true
	judge.update(5.0)
	check(targets[1]["state"] == "pending", "wait mode never misses")
	judge.note(62, 5.0)
	check(targets[1]["state"] == "hit", "wait mode takes the note whenever it comes")

	var kick := _note(1.0, [36], "drum")
	kick["parts"][0]["lane"] = "kick"
	judge = Judge.new([kick, _note(2.0, [64])])
	check(judge.drum("snare", 1.0).is_empty(), "wrong drum ignored")
	check(not judge.drum("kick", 1.04).is_empty(), "kick hit")
	judge.note(52, 2.0)
	check(judge.targets[1]["state"] == "pending", "wrong octave ignored")
	judge.octave_lenient = true
	judge.note(52, 2.0)
	check(judge.targets[1]["state"] == "hit", "any octave when lenient")

	judge = Judge.new([_note(1.0, [45]), _note(2.0, [50, 57, 62], "chord")])
	check(judge.audio(1.05, 1.0, 47.0, 0.95, []).is_empty(), "wrong pitch ignored")
	check(not judge.audio(1.05, 1.02, 45.2, 0.95, []).is_empty(), "right pitch hits")
	var chroma := []
	chroma.resize(12)
	chroma.fill(0.0)
	chroma[2] = 1.0
	chroma[9] = 1.0
	check(not judge.audio(2.1, 2.05, NAN, 0.0, chroma).is_empty(), "chord from chroma")


func _pluck(hz: float, sr: float, seconds := 0.2) -> PackedFloat32Array:
	var n := int(sr * seconds)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := i / sr
		var v := 0.0
		for k in range(1, 9):
			v += sin(TAU * k * hz * t) / k
		out[i] = v * exp(-t * 3.0)
	return out


func test_pitch() -> void:
	for case in [[41.2, 8, 28.0, 450.0], [82.41, 4, 70.0, 1400.0], [329.63, 4, 70.0, 1400.0]]:
		var sr := 48000.0
		var factor: int = case[1]
		var x := Pitch.decimate(_pluck(case[0], sr), factor)
		var n := mini(x.size(), int(ceil(sr / factor * 3.0 / case[2])))
		var found := Pitch.yin(x.slice(x.size() - n), sr / factor, case[2], case[3])
		var err := absf(Pitch.hz_to_midi(found.x) - Pitch.hz_to_midi(case[0]))
		check(err < 0.2 and found.y > 0.8, "YIN finds %.2f Hz (got %.2f, clarity %.2f)" % [case[0], found.x, found.y])
	# Strings below the usual range: the open lowest of Drop C sharp, Drop B, a 7-string and an 8-string guitar.
	var live: Node = load("res://scripts/live_audio.gd").new()
	check(is_equal_approx(live.lowest_hz(), 70.0), "a guitar is listened to from 70 Hz")
	live.listen_for([40, 45, 50, 55, 59, 64])
	check(is_equal_approx(live.lowest_hz(), 70.0), "...in standard tuning too, so nothing gets slower")
	for low in [37, 35, 30]:
		live.listen_for([low, 45, 50, 55, 59, 64])
		var hz := 440.0 * pow(2.0, (low - 69) / 12.0)
		var x := Pitch.decimate(_pluck(hz, 48000.0), 4)
		var n := mini(x.size(), int(ceil(12000.0 * 3.0 / live.lowest_hz())))
		var found := Pitch.yin(x.slice(x.size() - n), 12000.0, live.lowest_hz(), 1400.0)
		check(absf(Pitch.hz_to_midi(found.x) - low) < 0.2 and found.y > 0.8, "a guitar's low string at %.1f Hz is heard (%.1f)" % [hz, found.x])
	live.free()


func test_kit() -> void:
	var kv := KitGeometry.new(Rect2(0, 74, 1280, 660), 2.4)
	var pos := {}
	for piece in Instruments.KIT_MAP:
		var m: Array = Instruments.KIT_MAP[piece]
		pos[piece] = Vector2(kv.x(m[0], m[1]), kv.y(m[1]))
	check(pos["hihat"].x < pos["snare"].x and pos["snare"].x < pos["tom1"].x and pos["tom1"].x < pos["kick"].x
		and pos["kick"].x < pos["tom2"].x and pos["tom2"].x < pos["ride"].x, "kit left-to-right order")
	check(pos["crash"].y < pos["tom1"].y and pos["tom1"].y < pos["kick"].y and pos["kick"].y < pos["snare"].y,
		"kit back-to-front order")
	for piece in Instruments.KIT_MAP:
		var m: Array = Instruments.KIT_MAP[piece]
		check(Rect2(0, 74, 1280, 660).encloses(kv.disc(m[0], m[1], m[2])), "%s fully on screen" % piece)
		check(is_equal_approx(kv.depth_of(piece, 10.0, 10.0), m[1]), "%s note lands on time" % piece)
	var right_handed := kv.disc(0.2, 0.1, 0.08)
	KitGeometry.mirrored = true
	var left_handed := kv.disc(0.2, 0.1, 0.08)
	KitGeometry.mirrored = false
	check(is_equal_approx(left_handed.size.x, right_handed.size.x) and is_equal_approx(left_handed.get_center().x, 1280.0 - right_handed.get_center().x),
		"a left-handed kit's drums are as wide, on the other side (%s, %s)" % [right_handed, left_handed])


func test_midi_plugin_contract() -> void:
	## The phone MIDI plugins emit note_on(midi, velocity 1..127), note_off(midi),
	## devices_changed, and answer get_devices(). The input hub must turn those
	## into the same note events as desktop MIDI.
	var hub := InputHub.new()  # not in the tree: _ready (desktop MIDI) doesn't run
	var fake := FakeMidi.new()
	hub.attach_plugin(fake)
	fake.note_from.connect(hub._on_plugin_note_on)
	var got := []
	hub.note.connect(func(midi, velocity, on, _t, source): got.append([midi, snappedf(velocity, 0.01), on, source]))
	fake.note_on.emit(60, 127)
	fake.note_off.emit(60)
	fake.note_on.emit(36, 64)
	check(got == [[60, 1.0, true, "USB MIDI"], [60, 0.0, false, "USB MIDI"], [36, 0.5, true, "USB MIDI"]],
		"plugin notes reach the game: %s" % [got])
	got.clear()
	fake.note_from.emit(38, 127, 10, "Nitro Max")  # (Android's says where a note is from)
	check(got == [[38, 1.0, true, "MIDI|Nitro Max|10"]] and load("res://scripts/screens/band.gd").accepts("midi-drums", got[0][3]),
		"...and where they're from, when the plugin says so: %s" % [got])
	check(hub.midi_available(), "MIDI available with the plugin")
	check(hub.devices() == PackedStringArray(["GO:KEYS", "Nitro Max"]), "plugin device list: %s" % [hub.devices()])
	var changed := [0]
	hub.devices_changed.connect(func(): changed[0] += 1)
	fake.devices_changed.emit()
	check(changed[0] == 1, "hot-plug reaches the game")
	var learned := []
	hub.learn_next(func(midi, source): learned.append([midi, source]))
	fake.note_on.emit(42, 100)
	check(learned == [[42, "USB MIDI"]] and got.size() == 1, "MIDI learn takes the next plugin note")
	hub.free()
	fake.free()


func test_importer() -> void:
	check(Importer.split_command("riffline") == ["riffline"], "plain engine command")
	check(Importer.split_command("  py -m riffline ") == ["py", "-m", "riffline"], "engine command with arguments")
	check(Importer.split_command("\"C:/Program Files/Python/python.exe\" -m riffline")
		== ["C:/Program Files/Python/python.exe", "-m", "riffline"], "quoted engine path with spaces")
	check(Importer.split_command("C:/Program Files/Python/python.exe -m riffline")
		== ["C:/Program Files/Python/python.exe", "-m", "riffline"], "unquoted .exe path with spaces")
	check(Importer.split_command("") == [], "empty engine command")
	check(Importer.readable_error("riffline.engine.decode.DecodeError: Decoding .m4a needs ffmpeg.")
		== "Decoding .m4a needs ffmpeg.", "engine errors lose the Python class name")
	check(Importer.readable_error("error: There are no notes in x.mid") == "There are no notes in x.mid", "...and the word error")
	check(Importer.readable_error("Killed") == "Killed", "other error lines pass through")
	var paths := Importer.bundled_engine_paths()
	check(paths.any(func(p): return p.get_base_dir() == OS.get_executable_path().get_base_dir().path_join("riffline-engine")),
		"bundled engine looked for beside the game")
	check(Importer.slug("The Band - My Song!") == "the-band-my-song", "song folder name")
	check(Importer.slug("夜明け") == "song" and Importer.slug("Beyoncé – Żółć") == "beyonce-zolc", "song folder names in plain letters")
	check(Importer.file_name("Żółć: 夜明けの歌 (live) / ?*") == "żółć-夜明けの歌-live" and Importer.file_name("أغنية «الفجر»") == "أغنية-الفجر"
		and Importer.file_name("🎸?") == "song" and Importer.file_name("The Band - My Song!") == "the-band-my-song", "files to save, in any alphabet: %s" % Importer.file_name("Żółć: 夜明けの歌 (live) / ?*"))
	var imp := Importer.new()
	for f in ["a.mp3", "b.FLAC", "c.m4a", "d.dsf", "e.aiff", "f.wav", "g.opus"]:
		check(imp.is_audio(f), "%s counts as audio" % f)
	for f in ["notes.txt", "cover.jpg", "chart.json"]:
		check(not imp.is_audio(f), "%s is not audio" % f)
	check(Importer.is_notes("a/b.MID") and Importer.is_notes("x.musicxml") and Importer.is_notes("x.gp5") and not Importer.is_notes("x.mp3"), "MIDI files and scores count as notes")
	check(imp.add_files(PackedStringArray(["a/one.mp3", "a/one.mid", "a/two.mid", "b/one.mxl", "a/list.txt"])) == 3
		and imp._queue == ["a/one.mp3", "a/two.mid", "b/one.mxl"], "a score beside its recording isn't a song of its own (%s)" % [imp._queue])
	imp.add_notes("C:/songs/x", "a/two.mid", {"guitar": [2], "keys": [0, 1]})
	check(Importer.notes_args(imp._queue[-1]) == ["notes", "a/two.mid", "C:/songs/x", "--use", "guitar=2", "--use", "keys=0+1"],
		"the parts chosen go to the analyser (%s)" % [Importer.notes_args(imp._queue[-1])])
	imp.free()
	var source := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../src/riffline/engine/score.py"))
	for ending in Importer.NOTE_EXTENSIONS:
		check("\".%s\"" % ending in source, "the analyser reads .%s too" % ending)
	_test_notes_dialog()
	_test_hidden_files()
	_test_microphone_clock()
	_test_web_addresses()
	var demo := Songs.load_song("res://songs/demo", "builtin")
	var summary := Importer.summarize(demo)
	check(demo["chart"]["key"]["name"] in summary and "BPM" in summary, "import summary names key and tempo: " + summary)


func test_natural_harmonic() -> void:
	## Touched at the seventh fret it sounds an octave above the fretted note; on other strings it's fretted.
	var song := {"id": "t", "origin": "builtin", "folder": "", "chart": {"song": {"title": "T", "durationSec": 10.0},
		"key": {"name": "E minor", "tonic": "E", "mode": "minor"}, "tempo": {"bpm": 120.0, "beats": [], "downbeats": [], "beatsPerBar": 4},
		"sections": [], "audio": {"mix": "mix.ogg", "stems": {}}, "reference": {"a4Hz": 440.0}, "levels": 2,
		"tracks": {"guitar": {"instrument": "guitar", "chords": [], "tuning": {"id": "d-standard", "name": "D Standard", "strings": [38, 43, 48, 53, 57, 62],
			"alternatives": [{"id": "e-standard", "name": "E Standard", "strings": [40, 45, 50, 55, 59, 64], "octaveShifted": 0}]},
			"notes": [{"t": 1.0, "d": 0.5, "midi": 62, "string": 1, "fret": 7, "diff": 1, "tech": "harmonic", "alt": {"e-standard": [4, 3, 62]}}]}}}}
	var t: Dictionary = Targets.build(song, "guitar", 4)["targets"][0]
	check(t["parts"][0]["midi"] == 62 and t["parts"][0]["fret"] == 7 and "harmonic" in t["detail"] and Targets.tech_mark(t) == "harm.",
		"a natural harmonic: where to touch, what sounds and how (%s)" % t["detail"])
	t = Targets.build(song, "guitar", 4, Vector2i(-1, -1), "e-standard")["targets"][0]
	check(t["parts"][0]["midi"] == 62 and t["parts"][0]["fret"] == 3 and not t.has("tech"), "in another tuning it's fretted (%s)" % t["detail"])


func _test_hidden_files() -> void:
	## Files with a dot in front (a Mac's .DS_Store, the mark in a half-made copy) are hidden everywhere but on Windows:
	## a folder the game removes goes with them in it.
	var folder := ProjectSettings.globalize_path("user://hidden-files-test")
	DirAccess.make_dir_recursive_absolute(folder.path_join(".more"))
	for name in [".DS_Store", ".more/.riffline-copy", "chart.json"]:
		var f := FileAccess.open(folder.path_join(name), FileAccess.WRITE)
		f.store_string("x")
		f.close()
	Songs.remove_tree(folder)
	check(not DirAccess.dir_exists_absolute(folder), "a folder is removed with its hidden files")
func _test_web_addresses() -> void:
	var Fetcher := load("res://scripts/fetcher.gd")
	check(Fetcher.parts("https://example.org/a/b.zip?c=d#e") == ["https", "example.org", -1, "/a/b.zip?c=d"]
		and Fetcher.parts("http://127.0.0.1:8080") == ["http", "127.0.0.1", 8080, "/"] and Fetcher.parts("file:///etc/x").is_empty(),
		"a web address taken apart; anything else isn't one")
	check(Fetcher.next_place("https://a.org/x", "https://b.org/y") == "https://b.org/y" and Fetcher.next_place("http://a.org:81/x", "/y") == "http://a.org:81/y"
		and Fetcher.next_place("https://a.org/x", "http://b.org/y") == "" and Fetcher.next_place("https://a.org/x", "") == "",
		"a redirect is followed, but not from a safe connection to one that isn't")


func _test_microphone_clock() -> void:
	## When a sample was heard, from a sound card whose clock is 1 % slow and that hands over 93 ms at a time (as the
	## silent driver does on a busy computer): it stays close, however long the song.
	var audio: Node = load("res://scripts/live_audio.gd").new()
	audio.mix_rate = 44100.0
	var now := 5000000
	for k in 400:
		audio._written += 4096
		now += int(4096.0 / 44100.0 * 1.01 * 1e6)
		audio._keep_time(now)
	var off: int = now - audio.usec_of(audio._written)
	check(absi(off) < 12000, "the microphone's clock keeps up with a slow sound card (%.1f ms off)" % (off / 1000.0))
	audio.free()


func _test_notes_dialog() -> void:
	var NotesDialog := load("res://scripts/screens/notes_dialog.gd")
	var box: ConfirmationDialog = NotesDialog.new()
	box.song = demo()
	box.file = "C:/x/My song.musicxml"
	box.about = {"suggest": {"bass": [0.0], "keys": [1.0, 2.0]}, "parts": [  # (JSON has no whole numbers)
		{"name": "Bass", "notes": 3.0, "drums": false, "role": "bass"}, {"name": "RH", "notes": 5.0, "drums": false, "role": "keys"},
		{"name": "LH", "notes": 1.0, "drums": false, "role": "keys"}]}
	box._ready()
	check(box.use() == {"bass": [0], "keys": [1, 2]}, "the analyser's suggestions are chosen first (%s)" % box.use())
	check(box.picks["keys"].get_item_text(box.picks["keys"].selected) == "RH + LH (6 notes)", "both hands together: " + box.picks["keys"].text)
	check(box.picks["drums"].disabled and not box.picks["guitar"].disabled, "no drums in the file: nothing to choose for them")
	box.picks["bass"].select(0)
	check(box.use() == {"keys": [1, 2]}, "an instrument can be left as it is")
	box.free()
	check(NotesDialog.summary(demo()["chart"]) == "" and NotesDialog.summary({"analysis": {"from": {"bass": {"file": "a.mid"},
		"keys": {"file": "a.mid"}, "drums": {"file": "b.mid"}}}}) == "a.mid, b.mid", "where a song's notes come from")
	var said: String = NotesDialog.result_text({"shift": -1, "sure": false, "notes": {"bass": 3}})
	check("Bass" in said and "1 semitone " in said and "only drums" in said, "what happened, in words: " + said)


func test_alternative_tuning() -> void:
	## A player can pick one of a track's alternative tunings; positions come from "alt".
	var song := {"id": "t", "origin": "builtin", "folder": "", "chart": {
		"song": {"title": "T", "durationSec": 10.0}, "key": {"name": "E minor", "tonic": "E", "mode": "minor"},
		"tempo": {"bpm": 120.0, "beats": [], "downbeats": [], "beatsPerBar": 4}, "sections": [],
		"audio": {"mix": "mix.ogg", "stems": {}}, "reference": {"a4Hz": 440.0},
		"tracks": {"bass": {"instrument": "bass", "tuning": {"id": "drop-d", "name": "Drop D", "strings": [38, 45, 50, 55],
			"alternatives": [{"id": "e-standard", "name": "E Standard", "strings": [40, 45, 50, 55], "octaveShifted": 0}]},
			"notes": [{"t": 1.0, "d": 0.5, "midi": 38, "string": 0, "fret": 0, "diff": 1,
				"alt": {"e-standard": [0, 0, 40]}},
				{"t": 2.0, "d": 0.5, "midi": 45, "string": 1, "fret": 0, "diff": 1,
				"alt": {"e-standard": [1, 0, 45]}}]}}}}
	var recorded := Targets.build(song, "bass", 4)
	var alt := Targets.build(song, "bass", 4, Vector2i(-1, -1), "e-standard")
	check(recorded["tuning"]["id"] == "drop-d" and alt["tuning"]["id"] == "e-standard", "alternative tuning is used")
	check(recorded["targets"].size() == 2 and alt["targets"].size() == 2, "same notes in either tuning")
	check(alt["targets"][0]["parts"][0]["midi"] == 40 and alt["targets"][0]["parts"][0]["fret"] == 0,
		"the low D is played as the open E string in E standard")
	check(recorded["targets"][0]["parts"][0]["midi"] == 38, "the recorded tuning keeps the low D")


## [id, steps, targets at expert, duration] for every tutorial, from the Python lessons.
const PYTHON_LESSONS := {
	"guitar": [["guitar-tune", 1, 0, 6.857], ["guitar-open", 2, 24, 27.429], ["guitar-frets", 2, 16, 20.571], ["guitar-power", 2, 16, 18.0], ["guitar-chords", 2, 24, 27.429], ["guitar-four", 2, 32, 31.579], ["guitar-strum", 2, 48, 30.0], ["guitar-hammer", 2, 18, 27.429]],
	"bass": [["bass-tune", 1, 0, 6.857], ["bass-open", 2, 16, 20.571], ["bass-roots", 2, 16, 18.0], ["bass-eighths", 2, 64, 26.667], ["bass-fifths", 2, 32, 28.571], ["bass-hammer", 2, 18, 27.429]],
	"keys": [["keys-c", 2, 16, 20.571], ["keys-scale", 2, 16, 18.0], ["keys-triads", 2, 32, 34.286], ["keys-rhythm", 2, 34, 30.0]],
	"drums": [["drums-kicksnare", 2, 16, 18.0], ["drums-hats", 2, 32, 18.0], ["drums-rock", 2, 48, 16.0], ["drums-reading", 2, 36, 18.0], ["drums-fill", 2, 48, 17.857], ["drums-openhat", 2, 50, 17.857]],
	"pads": [["pads-find", 2, 12, 17.143], ["pads-kicksnare", 2, 16, 18.0], ["pads-hats", 2, 32, 18.0], ["pads-rock", 2, 48, 16.0], ["pads-reading", 2, 36, 18.0], ["pads-fill", 2, 48, 17.857], ["pads-openhat", 2, 50, 17.857]],
}


func test_lessons() -> void:
	var all := Lessons.tutorials()
	for inst in PYTHON_LESSONS:
		var want: Array = PYTHON_LESSONS[inst]
		var got: Array = all[inst].filter(func(l): return not l.has("tuning"))  # (no capo in the Python game)
		check(got.size() == want.size(), "%s has %d lessons like the Python game" % [inst, want.size()])
		for i in mini(got.size(), want.size()):
			var l: Dictionary = got[i]
			var n: int = Targets.build(l["song"], l["play_as"], 4)["targets"].size()
			var dur := snappedf(Songs.duration(l["song"]), 0.001)
			check(l["id"] == want[i][0] and l["steps"].size() == want[i][1] and n == want[i][2]
				and is_equal_approx(dur, want[i][3]),
				"lesson %s: %d steps, %d notes, %.3f s (Python: %s)" % [l["id"], l["steps"].size(), n, dur, want[i]])
	check(Lessons.next_lesson("guitar-open")["id"] == "guitar-frets", "next lesson follows on")
	check(Lessons.next_lesson("guitar-four")["id"] == "guitar-strum" and Lessons.next_lesson("guitar-capo").is_empty(),
		"no lesson after the last one")
	var capo: Dictionary = Lessons.find("guitar-capo")
	var played := Targets.build(capo["song"], "guitar", 4, Vector2i(-1, -1), capo["tuning"])
	check(played["targets"].slice(0, 16).map(func(t): return t["label"]) == ["G", "G", "G", "G", "D", "D", "D", "D", "Em", "Em", "Em", "Em", "C", "C", "C", "C"],
		"the capo lesson shows the shapes you finger: %s" % [played["targets"].slice(0, 16).map(func(t): return t["label"])])
	check(played["targets"][0]["parts"].map(func(p): return p["midi"]) == [45, 49, 52, 57, 61, 69]
		and played["targets"][0]["parts"].map(func(p): return p["fret"]) == [3, 2, 0, 0, 0, 3], "...and listens for what they sound like")
	var hammer: Array = Targets.build(Lessons.find("bass-hammer")["song"], "bass", 4)["targets"]
	check(hammer.slice(0, 3).map(func(t): return Targets.tech_mark(t)) == ["", "h", "p"], "pick, hammer, pull")
	check(Targets.build(Lessons.find("drums-openhat")["song"], "drums", 4)["targets"].filter(func(t): return t.has("open")).size() == 4, "an open hi-hat a bar")
	var rap: Array = Targets.build(Lessons.find("vocals-rap")["song"], "vocals", 4)["targets"]
	check(rap.size() == 24 and rap.all(func(t): return t["kind"] == "spoken") and rap[5]["detail"] == "and", "counting out loud, a word to a block")
	var duet: Dictionary = Lessons.find("vocals-harmony")
	var upper := Targets.build(duet["song"], "vocals", 4, Vector2i(-1, -1), duet["tuning"])
	check(upper["targets"].slice(0, 3).map(func(t): return int(t["parts"][0]["midi"])) == [64, 65, 67] and upper["other"].size() == 11,
		"the harmony lesson has you sing the upper voice, with the tune beside it")
	check(Songs.audio_files(all["keys"][0]["song"]).is_empty(), "lessons play a click, not a recording")


func test_learn_song() -> void:
	var demo := Songs.load_song("res://songs/demo", "builtin")
	var probe: Array = Targets.build(demo, "guitar", 2)["targets"]
	var l := Lessons.learn_song(demo, "guitar", probe)
	var titles := []
	for st in l["steps"]:
		titles.append(st["title"])
	check(l["steps"].size() == 15, "guitar walkthrough has 15 steps like Python (got %d)" % l["steps"].size())
	check(titles.slice(0, 4) == ["About this song", "Tune up", "Intro: slowly", "Intro: up to speed"],
		"walkthrough starts with info, tuning, then the first section: %s" % [titles.slice(0, 4)])
	check(l["steps"][0]["text"] == "This song is in D minor at about 99 BPM. It uses these chords: Dm, Bb, F, A.",
		"walkthrough intro matches Python: " + l["steps"][0]["text"])
	check(l["steps"][-1]["title"] == "The whole song" and l["steps"][-1]["start"] < 0.0, "ends with the whole song")
	var drums := Lessons.learn_song(demo, "drums", Targets.build(demo, "drums", 2)["targets"])
	check(drums["steps"].size() == 14 and drums["steps"][5]["title"] == "Intro + Bars 1–4",
		"drum walkthrough: no tuning step, sections joined in pairs")


func test_step_passing() -> void:
	check(Lessons.judge_pass(0.95, 0.9, true, 0.6) == {"action": "faster", "speed": 0.65}, "clean pass speeds up")
	check(Lessons.judge_pass(0.95, 0.9, true, 1.0)["action"] == "passed", "clean pass at full speed passes")
	check(Lessons.judge_pass(0.95, 0.9, false, 0.6)["action"] == "passed", "without the trainer, a clean pass passes")
	check(Lessons.judge_pass(0.5, 0.9, true, 0.6)["action"] == "again", "a poor pass goes again")
	check(Lessons.judge_pass(1.0, 1.0, false, 0.75)["action"] == "passed", "100 % needed and reached")
	check(Lessons.judge_pass(0.98, 0.95, true, 0.97)["speed"] == 1.0, "speed never goes past 100 %")
	check(Tuner.nearest_string([40, 45, 50, 55, 59, 64], 44.8) == 45, "tuner picks the nearest string")
	check(roundi(Tuner.cents_off(44.8, 45)) == -20 and Tuner.cents_off(47.0, 45) == 50.0, "tuner cents, clamped")


func test_fan() -> void:
	## The fan drum view on phone, tablet, laptop and ultrawide screens.
	var order: Array = Instruments.KIT_MAP.keys()
	order.sort_custom(func(a, b): return Instruments.KIT_MAP[a][0] < Instruments.KIT_MAP[b][0])
	for screen in [Vector2(1600, 900), Vector2(1280, 720), Vector2(2400, 1080), Vector2(1024, 768), Vector2(3440, 1440)]:
		var area := Rect2(0, 74, screen.x, screen.y - 100)
		var fan := FanGeometry.new(area, 2.4)
		var tag := "%dx%d" % [screen.x, screen.y]
		var inside := true
		var sectors_ok := true
		var lanes_ok := true
		var taps_ok := true
		for i in order.size():
			var p: String = order[i]
			if not area.grow(1.0).encloses(fan.disc(p)):
				inside = false
			if asin(fan.size[p] / fan.reach[p]) > fan.half_sector[p] + 0.001 or fan.lane_half_angle(p) > fan.half_sector[p] + 0.001:
				lanes_ok = false
			if i > 0:
				var q: String = order[i - 1]
				if fan.angle[q] + fan.half_sector[q] > fan.angle[p] - fan.half_sector[p] + 0.001:
					sectors_ok = false
			if fan.piece_at(fan.centre(p)) != p:
				taps_ok = false
		check(inside, "fan %s: every piece is on screen" % tag)
		check(sectors_ok, "fan %s: pieces keep the kit's left-to-right order, sectors never overlap" % tag)
		check(lanes_ok, "fan %s: each lane and piece stays inside its own sector" % tag)
		check(taps_ok, "fan %s: tapping a piece plays that piece" % tag)
		check(is_zero_approx(fan.angle["kick"]) and fan.centre("kick").y >= fan.centre("snare").y - 1.0,
			"fan %s: the kick is dead centre at the bottom" % tag)
		check(fan.reach["crash"] < fan.reach["snare"] and fan.reach["ride"] < fan.reach["tom3"],
			"fan %s: cymbals sit further back (higher) than drums" % tag)
		check(fan.size["snare"] > 30.0, "fan %s: pieces are big enough to read (snare %.0f px)" % [tag, fan.size["snare"]])
	var fan := FanGeometry.new(Rect2(0, 74, 1600, 800), 2.4)
	var landed := true
	for piece in order:
		landed = landed and is_equal_approx(fan.distance_at(piece, 0.0), fan.reach[piece]) \
			and is_equal_approx(fan.distance_at(piece, 2.4), fan.spawn[piece])
		# The lane ends at the rim: just inside it is the piece, just outside isn't.
		var disc := fan.disc(piece)
		var p := fan.along(piece, fan.gate(piece)) - disc.get_center()
		landed = landed and is_equal_approx(sqrt((p.x / disc.size.x) ** 2 + (p.y / disc.size.y) ** 2) * 2.0, 1.0)
	check(landed, "fan notes travel from the top and land on the middle of their piece; lanes end at its rim")


func test_visible_notes() -> void:
	## The highway looks only at the notes and beats near the playhead, wherever that is in the song,
	## and still finds a long note that started well before it.
	var field := Playfield.new()
	var notes := []
	for i in 4000:
		notes.append({"t": i * 0.1, "d": 6.0 if i == 1000 else 0.05})
	var beats := []
	for i in 800:
		beats.append(i * 0.5)
	field.scene = {"targets": notes, "beats": beats}
	var same := true
	for now in [-1.0, 0.0, 103.3, 105.97, 399.9, 500.0]:
		var slow := notes.filter(func(n): return n["t"] <= now + 2.0 and n["t"] + n["d"] >= now)
		same = same and field._visible(now, now + 2.0) == slow
		same = same and field._beats_between(now, now + 2.0) == beats.filter(func(b): return b >= now and b <= now + 2.0)
	check(same, "the highway finds the same notes and beats as a search of the whole song")
	check(field._visible(105.0, 105.01).has(notes[1000]), "a six-second note is still there five seconds in")
	field.scene["targets"] = [{"t": 0.0, "d": 30.0}]
	check(field._visible(29.0, 31.0).size() == 1, "a new list of notes is measured again")
	field.scene = {"now": 10.0, "targets": []}
	for i in 60:  # (two notes at a time, and some have been played)
		field.scene["targets"].append({"t": 9.0 + (i / 2) * 0.5, "d": 0.1, "state": "hit" if i / 2 == 3 else "pending", "label": str(i)})
	var next: Array = field._next_groups(4).map(func(g: Array) -> String: return "+".join(g.map(func(t: Dictionary) -> String: return t["label"])))
	check(next == ["4+5", "8+9", "10+11", "12+13"], "the next notes: together where they sound together, without the ones played")
	field.scene["targets"] = [{"t": 45.0, "d": 0.1, "state": "pending", "label": "far off"}]
	check(field._next_groups(4).is_empty(), "nothing to announce when the next note is over half a minute away")
	field.free()


func test_layers() -> void:
	## A part of the picture is drawn again when what it depends on has changed, and only then.
	var Look := load("res://scripts/draw.gd")
	var layer := Layer.new()
	var paint := func(_on: Control, _shapes: RefCounted, _name: String) -> void: pass
	var drawn := func(what: Array, name: String) -> String:
		layer.keep(what, paint.bind(name))
		layer.done()
		return layer._paint.get_bound_arguments()[0]
	check(drawn.call([1, {"a": 2}], "first") == "first" and layer.visible, "a layer is drawn")
	check(drawn.call([1, {"a": 2}], "the same") == "first", "and kept while it would look the same")
	check(drawn.call([1, {"a": 3}], "changed") == "changed", "and drawn again when something it depends on changes")
	Look.high_contrast = not Look.high_contrast
	check(drawn.call([1, {"a": 3}], "other colours") == "other colours", "or the colours do")
	Look.high_contrast = not Look.high_contrast
	layer.done()
	check(not layer.visible, "a layer nobody asked for is hidden")
	layer.free()


func test_progress() -> void:
	## The practice calendar, weekly accuracy, and songs close to a better grade.
	var cal := Progress.calendar({"2026-12-16": 1200.0, "2026-12-14": 60.0, "2026-12-06": 600.0}, "2026-12-16", 3)  # a Wednesday
	check(cal.size() == 3 and cal.all(func(w): return w.size() == 7), "three weeks of seven days")
	check(cal[2][0]["day"] == "2026-12-14" and cal[2][2]["day"] == "2026-12-16" and cal[2][3].is_empty(), "weeks start on Monday; tomorrow is blank")
	check(cal[2][2]["minutes"] == 20.0 and cal[0][6]["day"] == "2026-12-06" and cal[0][6]["minutes"] == 10.0, "minutes land on their days")
	var now := Progress.noon("2026-12-16")
	var run := func(days_ago: int, acc: float, done := true) -> Dictionary: return {"when": now - days_ago * 86400, "acc": acc, "done": done}
	var history := {"a|drums": [run.call(9, 0.6), run.call(1, 0.8)], "b|drums": [run.call(2, 0.9), run.call(0, 0.2, false)], "a|keys": [run.call(1, 0.5)]}
	var runs := Progress.runs_of(history, "drums")
	check(runs.map(func(r): return r["song"]) == ["a", "b", "a"], "finished runs on the instrument only")
	var weeks := Progress.weekly(runs, "2026-12-16", 4)
	check(is_equal_approx(weeks[3], 0.85) and is_equal_approx(weeks[2], 0.6) and weeks[0] == -1.0, "averages per week: %s" % [weeks])
	check(Progress.next_grade(0.88)[0] == "A" and Progress.next_grade(0.96).is_empty() and Progress.next_grade(0.1)[0] == "C", "the next grade up")
	var song := func(id: String) -> Dictionary: return {"id": id, "chart": {"tracks": {"drums": {"instrument": "drums", "notes": [{"t": 0.0}]}}}}
	var bests := {"a|drums|2": {"accuracy": 0.85}, "a|drums|3": {"accuracy": 0.89}, "b|drums|2": {"accuracy": 0.79}, "c|drums|2": {"accuracy": 0.4},
		"gone|drums|2": {"accuracy": 0.89}, "a|keys|2": {"accuracy": 0.899}}
	var close := Progress.within_reach(bests, [song.call("a"), song.call("b"), song.call("c")])
	check(close.map(func(o): return [o["song"]["id"], o["difficulty"], o["grade"]]) in [[["a", 3, "A"], ["b", 2, "B"]], [["b", 2, "B"], ["a", 3, "A"]]], "a nudge from the next grade, each song once: %s" % [close.map(func(o): return o["song"]["id"])])


func test_hands_free() -> void:
	## Two quick hits on one thing choose what's next; noodling doesn't.
	var did := []
	var listen := func(instrument: String, tuning := {}) -> Label:
		var h: Label = HandsFree.new()
		h.play_as = instrument
		h.spots = HandsFree.spots_for(instrument, Vector2i(36, 96), tuning)
		h.actions = [["Play again", func(): did.append("again")], ["Practise bars 3–4", func(): did.append("bars")], ["Songs", func(): did.append("songs")]].slice(0, h.spots.size())
		return h
	var played := func(h: Label, hits: Array) -> int:
		for x in hits:
			if h.settle(x[1]) >= 0:
				return -2  # too soon
			h.hit(x[0], x[1])
		return h.settle(hits[-1][1] + HandsFree.SETTLE + 0.01)
	var h: Label = listen.call("drums")
	check(h.legend() == "Crash twice: Play again   ·   Ride twice: practise bars 3–4   ·   Floor tom twice: songs", "the line under the buttons: %s" % h.legend())
	check(played.call(h, [["crash", 0.2], ["crash", 0.6]]) == -1, "the song's last crashes don't count")
	check(played.call(h, [["crash", 2.0], ["snare", 2.2], ["crash", 2.4]]) == -1, "something else in between: not twice")
	check(played.call(h, [["ride", 4.0], ["ride", 4.25], ["ride", 4.5], ["ride", 4.75]]) == -1, "a pattern on the ride: not a choice")
	check(played.call(h, [["tom3", 6.0], ["tom3", 7.0]]) == -1, "too slow: not twice")
	check(played.call(h, [["kick", 9.0], ["tom3", 9.3], ["tom3", 9.6]]) == -1, "straight out of playing: not a choice")
	check(played.call(h, [["tom3", 11.0], ["tom3", 11.4]]) == 2 and did == ["songs"], "a pause, then two on the floor tom: the third choice")
	check(played.call(h, [["crash", 14.0], ["crash", 14.2]]) == -1 and did.size() == 1, "one choice only")
	h.free()
	var keys: Label = listen.call("keys")
	check(played.call(keys, [[96, 2.0], [96, 2.3]]) == 0, "the keyboard's highest key")
	keys.free()
	var pads: Label = listen.call("pads")
	check(played.call(pads, [[Vector2i(0, 7), 2.0], [Vector2i(0, 7), 2.3]]) == 1, "a corner pad")
	pads.free()
	var bass: Label = listen.call("bass", {"strings": [28, 33, 38, 43]})
	check(played.call(bass, [[28, 2.0], [28, 2.5]]) == 0 and bass.spots[1][0] == 43, "an open string")
	bass.free()
	check(HandsFree.spots_for("vocals", Vector2i(0, 0), {}).is_empty(), "not for singers")


func test_race() -> void:
	## How far ahead of your best run you are, at the same moment of the song.
	var first := Race.new()
	first.start({})
	for i in 601:  # ten seconds at 60 frames a second, 10 points every half second
		first.at(i / 60.0, int(i / 30) * 10)
	check(first.curve.size() == 6 and first.curve[0] == 0 and first.curve[5] == 200, "the score every two seconds: %s" % [first.curve])
	var scores = load("res://scripts/scores.gd").new()
	scores.persist = false
	var stats := {"score": 200, "best_streak": 5, "miss": 0}
	scores.record("s", "drums", 2, stats, 0.9, first.curve)
	var second := Race.new()
	second.start(scores.best("s", "drums", 2))
	check(second.ahead(3.0, 75) == 15 and second.ahead(4.0, 50) == -30 and second.ahead(30.0, 250) == 50, "ahead, behind, and past the end")
	scores.record("s", "drums", 2, stats.merged({"score": 100}, true), 0.5, [0, 1, 2])
	check(scores.best("s", "drums", 2)["curve"] == first.curve, "a worse run doesn't replace what you race")
	second.start({"score": 5, "accuracy": 0.5})
	check(second.best.is_empty(), "a best from before this has nothing to race")


func test_harmony() -> void:
	## A second voice: the one found in the song, or one made up from its key and chords.
	var chord := func(t: float, root: int, minor := false) -> Dictionary:
		return {"t": t, "d": 2.0, "name": "", "midi": [root, root + (3 if minor else 4), root + 7]}
	var line := func(midis: Array) -> Array:
		return range(midis.size()).map(func(i): return {"t": 0.5 * i, "d": 0.45, "midi": midis[i]})
	var song := {"chart": {"song": {"title": "x", "durationSec": 8.0}, "key": {"tonic": "C", "mode": "major", "name": "C major"}, "tempo": {"beats": []},
		"tracks": {"vocals": {"instrument": "vocals", "notes": line.call([60, 62, 64, 65, 67, 65, 64, 62, 60, 60, 62, 59])},
			"guitar": {"instrument": "guitar", "notes": [], "chords": [chord.call(0.0, 48), chord.call(2.0, 48), chord.call(4.0, 55)]}}}}
	check(Harmony.available(song) == ["tune", "above", "below"], "a song without a second voice can still be sung in thirds")
	var above := Harmony.made_up(song, true)
	var tune: Array = song["chart"]["tracks"]["vocals"]["notes"]
	var sizes: Array = range(tune.size()).map(func(i): return int(above[i]["midi"]) - int(tune[i]["midi"]))
	check(sizes.all(func(s): return s >= 3 and s <= 9) and sizes.filter(func(s): return s in [3, 4, 5]).size() >= 10, "mostly thirds, always above: %s" % [sizes])
	check(above.all(func(n): return posmod(int(n["midi"]), 12) in [0, 2, 4, 5, 7, 9, 11]), "in the key")
	check(above[8]["midi"] == above[9]["midi"], "it stays put when the tune does")
	check(int(above[0]["midi"]) == 64 and int(above[2]["midi"]) == 67, "on the chord: C+E, E+G")
	var below := Harmony.made_up(song, false)
	check(range(tune.size()).all(func(i): return int(below[i]["midi"]) < int(tune[i]["midi"])), "and one below")
	var minor: Dictionary = song.duplicate(true)
	minor["chart"]["key"] = {"tonic": "A", "mode": "minor", "name": "A minor"}
	minor["chart"]["tracks"]["vocals"]["notes"] = [{"t": 0.0, "d": 1.5, "midi": 64}]
	minor["chart"]["tracks"]["guitar"]["chords"] = [chord.call(0.0, 52)]
	check(int(Harmony.made_up(minor, true)[0]["midi"]) == 68, "E major in A minor: the harmony sings its G sharp")
	check(Harmony.scale_of({"tonic": "Bb", "mode": "major"}) == [10, 0, 2, 3, 5, 7, 9] and Harmony.scale_of({"tonic": "F#", "mode": "minor"})[0] == 6, "flats and sharps")

	var duet: Dictionary = song.duplicate(true)
	duet["chart"]["tracks"]["vocals"]["harmony"] = [{"t": 2.0, "d": 0.95, "midi": 71}, {"t": 2.9, "d": 0.5, "midi": 69, "vib": 0.3}]
	check("harmony" in Harmony.available(duet), "a song with a harmony offers it")
	var sung := Targets.build(duet, "vocals", 2, Vector2i(-1, -1), "voice:harmony")
	var midis: Array = sung["targets"].map(func(t): return int(t["parts"][0]["midi"]))
	check(midis == [60, 62, 64, 65, 71, 69, 62, 60, 60, 62, 59], "you sing the harmony where there is one, the tune around it: %s" % [midis])
	check(sung["targets"].all(func(t): return true) and range(1, sung["targets"].size()).all(func(i):
		return float(sung["targets"][i]["t"]) >= float(sung["targets"][i - 1]["t"]) + float(sung["targets"][i - 1]["d"])), "one note at a time")
	check(sung["voice"] == "harmony" and sung["other"].size() == 12 and sung["targets"][5].get("vib", 0.0) == 0.3, "with the tune beside it")
	var lead := Targets.build(duet, "vocals", 2)
	check(lead["voice"] == "tune" and lead["targets"].size() == 12 and lead["other"].size() == 2, "singing the tune, the harmony is beside it")
	check(Harmony.voice_of("capo:2") == "tune" and Harmony.voice_of("voice:nonsense") == "tune" and Harmony.voice_of("") == "tune", "anything else is the tune")


func test_guide_tone() -> void:
	## A part sung by a steady tone: the right notes at the right times.
	var started := Time.get_ticks_msec()
	var wav := GuideTone.track([{"t": 0.5, "d": 0.5, "midi": 69}, {"t": 1.5, "d": 1.0, "midi": 57}])
	var pcm := wav.data
	var crossings := func(from: float, to: float) -> float:
		var n := 0
		for i in range(int(from * wav.mix_rate), int(to * wav.mix_rate)):
			n += int(pcm.decode_s16(i * 2) < 0 and pcm.decode_s16(i * 2 + 2) >= 0)
		return n / (to - from)
	check(absf(crossings.call(0.6, 0.9) - 440.0) < 8.0 and absf(crossings.call(1.6, 2.4) - 220.0) < 4.0, "A4, then A3")
	check(absi(pcm.decode_s16(int(1.2 * wav.mix_rate) * 2)) == 0 and absf(pcm.size() / 2.0 / wav.mix_rate - 2.5) < 0.01, "silent between, done at the end")
	var loud := func(t: float) -> int:
		return range(200).map(func(i): return absi(pcm.decode_s16((int(t * wav.mix_rate) + i) * 2))).max()
	check(loud.call(1.7) > 5000 and absf(loud.call(2.3) - loud.call(1.7)) < 400, "a held note holds")
	var long := []
	for i in 400:
		long.append({"t": i * 0.6, "d": 0.5, "midi": 55 + i % 14})
	var t0 := Time.get_ticks_msec()
	GuideTone.track(long)
	print("  (a four-minute guide track takes %d ms to make)" % (Time.get_ticks_msec() - t0))


func test_part_sound() -> void:
	## A part played by the game: in tune, on time, and quick enough to make.
	for case in [[40, false], [52, false], [64, false], [76, false], [86, false], [23, true], [28, true], [43, true], [60, true]]:
		var string: PackedFloat32Array = PartSound.pluck(case[0], case[1])
		var hz := 440.0 * pow(2.0, (case[0] - 69) / 12.0)
		var found := Pitch.yin(string.slice(2000, 2000 + int(22050.0 * 4.0 / hz) + 600), 22050.0, hz * 0.7, hz * 1.5)
		check(absf(Pitch.hz_to_midi(found.x) - case[0]) < 0.12, "a plucked %s%d is in tune (%.2f)" % ["bass " if case[1] else "", case[0], Pitch.hz_to_midi(found.x)])
	var start := func(wav: AudioStreamWAV, from: float) -> float:  # when it gets loud after a quiet moment
		for i in range(int(from * wav.mix_rate), wav.data.size() / 2):
			if absi(wav.data.decode_s16(i * 2)) > 1500:
				return float(i) / wav.mix_rate
		return -1.0
	var played: Array = PartSound.tracks([{"t": 0.5, "d": 0.4, "parts": [40, 47, 52], "soft": false}, {"t": 2.5, "d": 0.4, "parts": [43], "soft": true},
		{"t": 4.5, "d": 0.4, "parts": [45], "soft": false}], "guitar")
	check(played.size() == 2 and absf(start.call(played[0], 0.0) - 0.5) < 0.01 and absf(start.call(played[0], 2.0) - 4.5) < 0.01
		and absf(start.call(played[1], 0.0) - 2.5) < 0.01, "each pluck starts on time, on alternate tracks")
	var kit: Array = PartSound.tracks([{"t": 1.0, "d": 0.0, "parts": ["kick", "hihat"], "soft": false}, {"t": 1.5, "d": 0.0, "parts": ["snare"], "soft": false}], "drums")
	check(kit.size() == 3 and kit.all(func(w): return start.call(w, 0.0) > 0.9), "a drum part on its drums")
	check(PartSound.tracks([{"t": 1.0, "d": 0.5, "parts": [60, 64], "soft": false}], "keys").size() == 2 and PartSound.tracks([], "bass").is_empty(),
		"keys, and nothing for nothing")
	var song: Dictionary = demo()
	for what in PartSound.PLAYED:
		var t0 := Time.get_ticks_msec()
		var targets: Array = Targets.build(song, what, 4)["targets"]
		var notes: Array = PartSound.notes_of(targets, what)
		var out: Array = PartSound.tracks(notes, what)
		check(notes.size() == targets.size() and not out.is_empty(), "the demo's %s: %d notes, %d tracks, %d ms" % [what, notes.size(), out.size(), Time.get_ticks_msec() - t0])
		print("  (the demo's %s as sound: %d ms)" % [what, Time.get_ticks_msec() - t0])


func test_any_alphabet() -> void:
	## Lyrics with and without spaces, from left or right, and finding songs without their accents.
	var Lyrics := load("res://scripts/lyrics.gd")
	check(Lyrics.line(["夜", "明", "け\u3000", "の", "Shine", "on"]) == "夜明け\u3000の Shine on" and Lyrics.line(["солн-це", "встаёт"]) == "солн-це встаёт"
		and Lyrics.line(["새벽", "하늘에"]) == "새벽 하늘에" and Lyrics.line([]) == "", "spaces where the language has them")
	check(Lyrics.right_to_left("שיר") and Lyrics.right_to_left("42 «أغنية»") and not Lyrics.right_to_left("Dawn שיר") and not Lyrics.right_to_left("夜明け")
		and not Lyrics.right_to_left("1, 2!") and not Lyrics.right_to_left("Рассвет"), "which way a line runs")
	check(Songs.plain("Beyoncé") == "beyonce" and Songs.plain("ŻÓŁĆ Straße Øre") == "zolc strasse ore" and Songs.plain("ПЕСНЯ") == "песня" and Songs.plain("夜明け") == "夜明け", "plain letters")
	var LibraryScreen := load("res://scripts/screens/library.gd")
	var made := func(title: String) -> Dictionary: return {"id": title, "origin": "library", "chart": {"song": {"title": title, "artist": ""}}}
	var list := ["Zebra", "Élan", "echo", "Ångström", "夜"].map(made)
	check(LibraryScreen.sort_songs(list, "title", null, {}).map(func(i): return list[i]["id"]) == ["Ångström", "echo", "Élan", "Zebra", "夜"], "É sorts with E")


func _line(midis: Array, step := 0.5) -> Array:
	## Notes one after another, a beat apart.
	return range(midis.size()).map(func(i): return {"t": i * step, "d": step * 0.5, "midi": midis[i], "vel": 0.8, "diff": 1})


func test_edited_parts() -> void:
	## What the chart editor does to a part doesn't take the rest of it away.
	var chord := func(t: float, root: String) -> Dictionary:
		return {"t": t, "d": 2.0, "name": root, "root": root, "quality": "maj", "diff": 1, "midi": [40, 47], "frets": ChordShapes.on_strings({"root": root}, ChordShapes.STANDARD)}
	var guitar := {"instrument": "guitar", "tuning": {"id": "standard", "name": "E", "strings": ChordShapes.STANDARD, "alternatives": [{"id": "drop-d", "name": "Drop D", "strings": [38, 45, 50, 55, 59, 64]}]},
		"notes": [], "chords": [chord.call(0.0, "A"), chord.call(2.0, "D"), chord.call(4.0, "E")]}
	var song := {"id": "x", "chart": {"song": {"durationSec": 8.0}, "key": {"tonic": "A", "mode": "major"}, "tempo": {"bpm": 120.0, "beatsPerBar": 4,
		"beats": range(17).map(func(i): return i * 0.5), "downbeats": [0.0, 2.0, 4.0, 6.0]}, "tracks": {"guitar": guitar}}}
	var strums: int = Targets.build(song, "guitar", 4)["targets"].size()
	Passage.keep_strumming(guitar)
	guitar["notes"].append({"t": 2.25, "d": 0.3, "midi": 45, "string": 1, "fret": 0, "vel": 0.8, "diff": 1})
	check(strums == 12 and Targets.build(song, "guitar", 4)["targets"].size() == 13, "a note added to a part made of chords leaves its %d strums" % strums)
	guitar["notes"][0]["t"] = 2.5
	check(Targets.build(song, "guitar", 4)["targets"].size() == 12, "a note on a strum is played instead of it")
	var drop: Dictionary = Targets.build(song, "guitar", 4, Vector2i(-1, -1), "drop-d")
	check(drop["targets"].size() == 12 and drop["targets"].any(func(t): return t["kind"] == "note" and t["parts"][0]["midi"] == 45 and t["parts"][0]["string"] >= 0),
		"...and everything is there in another tuning too (%d)" % drop["targets"].size())
	var bass := {"instrument": "bass", "tuning": {"id": "e", "strings": [28, 33, 38, 43], "alternatives": [{"id": "drop-d", "name": "Drop D", "strings": [26, 33, 38, 43]}]},
		"notes": [{"t": 1.0, "d": 0.4, "midi": 31, "string": 0, "fret": 3, "diff": 1, "alt": {"drop-d": [0, 4, 30]}}]}
	song["chart"]["tracks"]["bass"] = bass
	song["chart"]["analysis"] = {"edited": true}
	var p: Dictionary = Targets.build(song, "bass", 4, Vector2i(-1, -1), "drop-d")["targets"][0]["parts"][0]
	check(p["midi"] == 31 and p["fret"] == 5, "a note corrected from F# to G is a G in drop D as well")
	check(Songs.strummed(guitar).size() == 3 and Songs.strummed({"notes": _line([40]), "chords": guitar["chords"].map(func(c): return {"t": c["t"]})}).is_empty(),
		"chords beside notes only name them, unless they say otherwise")
	var midi := MidiExport.build(song["chart"])
	check(midi.size() > 0 and MusicXmlExport.build(song["chart"]).count("<note") > 20, "both exports have the strums and the note")


func test_passages() -> void:
	## Whole bars copied, emptied, moved and written from playing.
	var beats := range(33).map(func(i): return i * 0.5 if i <= 16 else 8.0 + (i - 16) * 0.4)  # twice as many bars, quicker from bar 5 on
	check(is_equal_approx(Passage.beat_of(beats, 8.2), 16.5) and is_equal_approx(Passage.time_of(beats, 16.5), 8.2) and is_equal_approx(Passage.beat_of(beats, -1.0), -2.0)
		and is_equal_approx(Passage.time_of(beats, 34.0), 15.2), "places in beats and back, past both ends too")
	var track := {"instrument": "bass", "notes": _line([40, 41, 42, 43, 44, 45, 46, 47]), "chords": []}
	track["notes"][4]["t"] = 1.97  # a hair early: it's still the second bar's
	var clip := Passage.copy(track, beats, 2.0, 4.0)
	check(Passage.count(clip) == 4 and is_equal_approx(clip["beats"], 4.0) and track["notes"].size() == 8, "the second bar, with its early first note")
	check(Passage.paste(track, beats, clip, 8.0, 14.4) == 4 and track["notes"].slice(8).map(func(n): return n["midi"]) == [44, 45, 46, 47], "into the fifth")
	check(absf(track["notes"][9]["t"] - 8.4) < 0.001 and absf(track["notes"][9]["d"] - 0.2) < 0.001 and absf(track["notes"][8]["t"] - 7.97) < 0.001, "...at that bar's speed")
	Passage.paste(track, beats, clip, 0.0, 14.4)
	check(track["notes"].size() == 12 and track["notes"][0]["midi"] == 44 and track["notes"][0]["t"] >= 0.0, "pasted over the first, what was there is gone")
	check(Passage.silence(track, beats, 0.0, 4.0) == 8 and track["notes"].size() == 4 and Passage.silence(track, beats, 0.0, 4.0) == 0, "two bars emptied")
	var strings := [28, 33, 38, 43]
	check(Passage.by_octaves(track, beats, 8.0, 9.6, -1, strings) == 4 and track["notes"].all(func(n): return n["midi"] < 36 and strings[n["string"]] + n["fret"] == n["midi"]),
		"an octave lower, on the strings that have it")
	check(Passage.by_octaves(track, beats, 8.0, 9.6, -1, strings) == 0, "...but not lower than the bass goes")
	var kit := {"notes": [{"t": 0.0, "piece": "hihat", "midi": 42}, {"t": 0.5, "piece": "hihat-open", "midi": 46}, {"t": 0.5, "piece": "snare", "midi": 38}, {"t": 2.0, "piece": "hihat", "midi": 42}]}
	check(Passage.change_piece(kit, beats, 0.0, 2.0, "hihat", "ride", 51) == 2 and kit["notes"].map(func(n): return n["piece"]) == ["ride", "ride", "snare", "hihat"], "a bar's hi-hats are a ride")
	# Chords: cut where the bars end, and silent without losing their names.
	var chords := {"notes": [], "chords": [{"t": 0.0, "d": 6.0, "name": "A", "root": "A", "quality": "maj"}]}
	check(Passage.silence(chords, beats, 2.0, 4.0) == 1 and chords["chords"].map(func(c): return [c["t"], c["d"], c["strum"]]) == [[0.0, 2.0, true], [2.0, 2.0, false], [4.0, 2.0, true]],
		"a long chord silenced in the middle: %s" % [chords["chords"]])
	check(Passage.only_chords(chords, beats, 2.0, 4.0) == 1 and Songs.strummed(chords).size() == 3, "...and strummed again")
	var held := Passage.copy(chords, beats, 2.0, 4.0)
	Passage.silence(chords, beats, 0.0, 6.0)
	Passage.paste(chords, beats, held, 4.0, 14.4)
	check(Songs.strummed(chords).map(func(c): return c["t"]) == [4.0], "a chord pasted is played")
	# From playing: to the grid, or as it was.
	var played := [{"t": 1.9, "end": 2.2, "vel": 0.5, "midi": 33}, {"t": 2.01, "end": 2.4, "vel": 0.6, "midi": 36}, {"t": 2.03, "end": 2.2, "vel": 0.9, "midi": 36}, {"t": 2.64, "end": 2.9, "vel": 0.7, "midi": 38},
		{"t": 3.96, "end": 4.4, "vel": 0.7, "midi": 40}]
	var grid := Passage.written(played, beats, 2.0, 4.0, 4)
	check(grid.map(func(n): return [n["midi"], n["t"]]) == [[36, 2.0], [38, 2.625]] and grid[0]["vel"] == 0.9, "to the nearest sixteenth, once, and only these bars: %s" % [grid])
	check(is_equal_approx(Passage.written(played, beats, 2.0, 4.0, 3)[1]["t"], 2.6667), "to the nearest triplet")
	check(Passage.written(played, beats, 2.0, 4.0, 0).size() == 3 and Passage.written(played, beats, 2.0, 4.0, 0)[2]["t"] == 2.64, "as it was played")
	var chart := {"tempo": {"beats": beats, "downbeats": [0.0, 2.0, 4.0, 6.0, 8.0], "bpm": 120.0, "beatsPerBar": 4}, "tracks": {"bass": {"notes": _line([40, 41, 42, 43, 44, 45, 46, 47]), "chords": []}}}
	check(Passage.write(chart, "bass", played, 2.0, 4.0, 4, strings) == 2 and chart["tracks"]["bass"]["notes"].map(func(n): return n["midi"]) == [40, 41, 42, 43, 36, 38]
		and chart["tracks"]["bass"]["notes"][4].has("string") and chart["tracks"]["bass"]["notes"][4]["diff"] == 1, "in place of the old bar, with strings and a difficulty")
	check(Passage.write(chart, "bass", [], 0.0, 2.0, 4, strings) == 0 and chart["tracks"]["bass"]["notes"].size() == 6, "nothing played, nothing changed")
	chart["tracks"]["vocals"] = {"notes": _line([60, 62, 64, 65, 67, 69, 71, 72]), "harmony": _line([64, 65]), "lyrics": [{"t": 2.0, "d": 0.3, "text": "la", "line": 0}], "spoken": []}
	check(Passage.write(chart, "vocals", [{"t": 2.06, "end": 2.9, "vel": 0.6, "midi": 66}], 2.0, 4.0, 0) == 1, "a bar sung")
	var v: Dictionary = chart["tracks"]["vocals"]
	check(v["notes"].size() == 5 and v["notes"][4]["t"] == 2.06 and v["notes"][4]["diff"] == 1 and v["harmony"].size() == 2 and v["lyrics"].size() == 1, "its tune is new; the words and the other voice stay")
	# Strums: the chords that were played, and their names.
	var am := {"t": 0.0, "d": 4.0, "name": "Am", "root": "A", "quality": "min", "diff": 1, "frets": [null, 0, 2, 2, 1, 0]}
	var f := {"t": 4.0, "d": 4.0, "name": "F", "root": "F", "quality": "maj", "diff": 1, "frets": [1, 3, 3, 2, 1, 1]}
	chart["tracks"]["guitar"] = {"notes": _line([64, 64]), "chords": [am, f]}
	var strummed := [{"t": 2.0, "end": 2.4, "vel": 0.8, "chord": am}, {"t": 2.5, "end": 2.9, "vel": 0.8, "chord": am}, {"t": 3.0, "end": 3.9, "vel": 0.8, "chord": f}]
	check(Passage.write(chart, "guitar", strummed, 2.0, 4.0, 4, ChordShapes.STANDARD) == 3, "three strums")
	var g: Dictionary = chart["tracks"]["guitar"]
	check(g["notes"].size() == 2 + 5 + 5 + 6 and g["chords"].map(func(c): return [c["name"], c["t"], c["d"]]) == [["Am", 0.0, 2.0], ["Am", 2.0, 1.0], ["F", 3.0, 1.0], ["F", 4.0, 4.0]],
		"...on their strings, with their names above: %s" % [g["chords"].map(func(c): return [c["name"], c["t"], c["d"]])])
	var tone := func(pcs: Dictionary) -> Array:
		return range(12).map(func(pc): return pcs.get(pc, 0.02))
	check(ByEar.best_chord([am, f], tone.call({5: 1.0, 9: 0.8, 0: 0.7}), 1.0)["name"] == "F" and ByEar.best_chord([am, f], tone.call({9: 1.0, 0: 0.6, 4: 0.8}), 5.0)["name"] == "Am",
		"which of the song's chords, whatever is written there")


func test_by_ear() -> void:
	## A guitar and a bass written down from their sound: a line, notes that ring into each other, strums and a hammer-on.
	var rate := 22050.0
	var mix := func(events: Array, seconds: float, bass: bool) -> PackedFloat32Array:  # [time, MIDI, seconds it sounds, loudness]
		var pcm := PackedFloat32Array()
		pcm.resize(int(seconds * rate))
		for e in events:
			var string: PackedFloat32Array = PartSound.pluck(e[1], bass)
			var from := int(e[0] * rate)
			var n := mini(int(e[2] * rate), string.size())
			for i in mini(n, pcm.size() - from):
				pcm[from + i] += string[i] * e[3] * minf(1.0, (n - i) / 250.0)
		return pcm
	var names := func(list: Array) -> Array:
		return list.map(func(n): return n["chord"]["name"] if n.has("chord") else n["midi"])
	var line := [40, 43, 45, 52, 55, 64, 67, 45, 47, 76]
	var events := range(line.size()).map(func(i): return [0.3 + i * 0.16, line[i], 0.155, 0.3 if i % 3 else 0.12])
	var how := {"strings": ChordShapes.STANDARD}
	var heard: Array = ByEar.hear(mix.call(events, 2.4, false), rate, "guitar", how)
	check(names.call(heard) == line, "ten notes a sixteenth apart, some of them soft: %s" % [names.call(heard)])
	check(range(heard.size()).all(func(i): return absf(heard[i]["at"] - events[i][0]) < 0.012), "...each when it was played")
	events = range(6).map(func(i): return [0.3 + i * 0.25, [45, 52, 57, 60, 64, 57][i], 1.5, 0.2])
	heard = ByEar.hear(mix.call(events, 3.0, false), rate, "guitar", how)
	check(names.call(heard) == [45, 52, 57, 60, 64, 57], "a picked chord whose notes ring on: %s" % [names.call(heard)])
	var chords := []
	for c in [["Am", "A", "min"], ["F", "F", "maj"], ["C", "C", "maj"], ["G", "G", "maj"]]:
		chords.append({"t": 0.0, "d": 0.1, "name": c[0], "root": c[1], "quality": c[2]})
	events = []
	var order := [0, 0, 1, 2, 2, 3, 0]
	for i in order.size():
		var frets: Array = ChordShapes.on_strings(chords[order[i]], ChordShapes.STANDARD)
		for s in 6:
			if frets[s] != null:
				events.append([0.3 + i * 0.3 + s * 0.004, ChordShapes.STANDARD[s] + frets[s], 0.29, 0.15])
	how["chords"] = chords
	heard = ByEar.hear(mix.call(events, 2.8, false), rate, "guitar", how)
	check(names.call(heard) == ["Am", "Am", "F", "C", "C", "G", "Am"], "strums, as chords the part has: %s" % [names.call(heard)])
	how.erase("chords")
	events = [[0.3, 28, 0.4, 0.3], [0.7, 31, 0.19, 0.3], [0.9, 33, 0.19, 0.15], [1.1, 28, 0.5, 0.3]]
	heard = ByEar.hear(mix.call(events, 2.0, true), rate, "bass", {"strings": [28, 33, 38, 43]})
	check(names.call(heard) == [28, 31, 33, 28] and absf(heard[2]["until"] - 1.1) < 0.03, "a bass line down to the open E: %s" % [names.call(heard)])
	# A voice: steps of a semitone, one sliding up to its note, vibrato, the same note twice, a rest.
	var tune := [[0.3, 60, 0.4], [0.7, 61, 0.3], [1.0, 60, 0.3], [1.32, 60, 0.35], [1.9, 67, 0.9], [2.8, 65, 0.4]]
	var pcm := PackedFloat32Array()
	pcm.resize(int(3.6 * rate))
	var phase := 0.0
	for n in tune:
		for i in int(n[2] * rate):
			var t: float = i / rate
			var midi: float = n[1] - 1.5 * exp(-t / 0.025) * float(n[1] == 67) + 0.4 * sin(TAU * 5.5 * t) * float(t > 0.25)
			phase += TAU * 440.0 * pow(2.0, (midi - 69.0) / 12.0) / rate
			pcm[int(n[0] * rate) + i] = (sin(phase) + 0.5 * sin(2.0 * phase) + 0.3 * sin(3.0 * phase)) * 0.15 * minf(1.0, minf(t / 0.03, (n[2] - t) / 0.03))
	var sang: Array = ByEar.sung(pcm, rate, {})
	check(sang.map(func(n): return n["midi"]) == tune.map(func(n): return n[1]), "a tune that was sung: %s" % [sang.map(func(n): return n["midi"])])
	check(range(mini(sang.size(), tune.size())).all(func(i): return absf(sang[i]["at"] - tune[i][0]) < 0.06 and absf(sang[i]["until"] - tune[i][0] - tune[i][2]) < 0.08), "...each when it was")
	check(ByEar.sung(PackedFloat32Array(), rate, {}).is_empty(), "and nothing in silence")
	check(ByEar.hear(PackedFloat32Array(), rate, "bass", {}).is_empty() and ByEar.hear(mix.call([], 2.0, true), rate, "guitar", how).is_empty(), "nothing in silence")


func _played(events: Array, seconds: float, bass: bool, rate := 44100.0) -> PackedFloat32Array:
	## Plucked strings as sound: [time, MIDI, seconds it sounds, loudness].
	var pcm := PackedFloat32Array()
	pcm.resize(int(seconds * rate))
	for e in events:
		var string: PackedFloat32Array = PartSound.pluck(e[1], bass)
		var from := int(e[0] * rate)
		var each := rate / 22050.0
		var n := int(minf(e[2] * rate, (string.size() - 2) * each))
		for i in mini(n, pcm.size() - from):
			var at := i / each
			pcm[from + i] += lerpf(string[int(at)], string[int(at) + 1], at - int(at)) * e[3] * minf(1.0, (n - i) / 300.0)
	return pcm


func _judged(pcm: PackedFloat32Array, play_as: String, targets: Array, strings: Array, rate := 44100.0, song := PackedFloat32Array()) -> Array:
	## The game listening to that with these notes due: which were hit. `song`: what it was playing itself.
	var Live := load("res://scripts/live_audio.gd")
	var live: Node = Live.new()
	live.profile = play_as
	live.mix_rate = rate
	live._ring.resize(Live.RING)
	live.at_once = true
	live.active = true
	live.listen_for(strings)
	var judge = Judge.new(targets)
	judge.miss_delay = 0.25
	judge.pitch_tolerance = 0.5
	var sings := play_as == "vocals"
	var ears = load("res://scripts/voice_input.gd").new() if sings else load("res://scripts/string_input.gd").new(play_as)
	var settings: Dictionary = load("res://scripts/settings.gd").new().data
	var step := int(rate / 60.0)
	for at in range(step, pcm.size(), step):
		var block := PackedVector2Array()
		for i in range(at - step, at):
			block.append(Vector2(pcm[i], pcm[i]))
		var played := PackedVector2Array()
		for i in range(at - step, at) if at <= song.size() else []:
			played.append(Vector2(song[i], song[i]))
		live.hear(block, int(at / rate * 1e6), played)
		var clock := func(usec: int) -> float: return usec / 1e6
		if sings:
			ears.listen(live, judge, settings, 1.0, true, clock, 60.0)
		else:
			ears.listen(live, judge, settings, at / rate, 1.0, clock)
		judge.update(at / rate)
	live.free()
	return targets.map(func(t): return t["state"] == "hit")


func _sung(tune: Array, seconds: float, rate := 44100.0) -> PackedFloat32Array:
	## A voice as sound: [time, MIDI, seconds].
	var pcm := PackedFloat32Array()
	pcm.resize(int(seconds * rate))
	var phase := 0.0
	for n in tune:
		for i in int(n[2] * rate):
			var t: float = i / rate
			phase += TAU * 440.0 * pow(2.0, (n[1] + 0.2 * sin(TAU * 5.5 * t) - 69.0) / 12.0) / rate
			pcm[int(n[0] * rate) + i] = (sin(phase) + 0.6 * sin(2.0 * phase) + 0.4 * sin(3.0 * phase) + 0.2 * sin(4.0 * phase)) * 0.1 * minf(1.0, minf(t / 0.03, (n[2] - t) / 0.03))
	return pcm


static func _mixed(a: PackedFloat32Array, b: PackedFloat32Array, loud: float, late := 0) -> PackedFloat32Array:
	var out := a.duplicate()
	for i in range(late, a.size()):
		out[i] += b[i - late] * loud
	return out


func test_room() -> void:
	## What comes back from the loudspeakers is known where the song hasn't been for a while, and from its first seconds.
	var looks := func(room: RefCounted, seconds: float, at: Array) -> float:  # the song alone, late and softer; how much of it is left
		var most := 0.0
		for i in int(seconds * 30.0):
			var song := PackedFloat32Array()
			song.resize(512)
			for k in 512:
				song[k] = 1e-7
			if i % 15 < 12:
				for k in at:
					song[k] = 0.1 * (0.7 + 0.3 * sin(i * 0.9 + k))
			_songs_of_room.append(song)
			var mic := PackedFloat32Array()
			mic.resize(512)
			var then: PackedFloat32Array = _songs_of_room[-4] if _songs_of_room.size() > 3 else song
			var all := 1e-12
			for k in 512:
				mic[k] = then[k] * 0.4 * (1.3 if k % 3 == 0 else 0.8)
				all += mic[k] * mic[k]
			var left: PackedFloat32Array = room.look(mic, song)
			if i > seconds * 15.0 and all > 1e-6:
				var rest := 0.0
				for v in left:
					rest += v
				most = maxf(most, rest / all)
		return most
	var room: RefCounted = load("res://scripts/room.gd").new(30.0, 1, 512, 10.8, 3.0)
	_songs_of_room = []
	var clicks := range(5, 500)
	looks.call(room, 2.0, clicks)
	check(looks.call(room, 1.0, [41, 82, 123]) < 0.1, "a song's first note isn't the singer: the count-in has told how the room is")
	looks.call(room, 14.0, [41, 82, 123, 200, 300])
	looks.call(room, 14.0, [55, 110, 165, 200, 300])
	check(looks.call(room, 0.6, [41, 82, 123]) < 0.1, "nor is a note that hasn't come for 14 seconds")


var _songs_of_room: Array = []


func test_home_ears() -> void:
	## At home: the song out of loudspeakers beside the microphone, and sound cards that give very little.
	var rate := 44100.0
	var two := [PackedFloat32Array(), PackedFloat32Array()]
	for i in 256:
		two[0].append(cos(TAU * 8 * i / 256.0))
		two[1].append(0.5 * sin(TAU * 20 * i / 256.0))
	var apart: Array = load("res://scripts/fourier.gd").levels(two[0], two[1], 256)
	check(absf(apart[0][8] - 128.0) < 0.1 and apart[0][20] < 0.1 and absf(apart[1][20] - 64.0) < 0.1 and apart[1][8] < 0.1, "two sounds measured at once don't mix")
	# A band with its own singer (the same tune) and guitar (the same notes), and noise for drums.
	var tune := [[2.5, 60, 0.5], [3.0, 64, 0.5], [3.5, 62, 0.4], [4.0, 67, 0.9], [5.2, 65, 0.5], [5.8, 62, 0.4], [6.3, 60, 0.8], [7.3, 57, 0.6]]
	var chords := [[40, 47, 52, 56, 59, 64], [45, 52, 57, 60, 64], [43, 47, 50, 55, 59, 67], [40, 47, 52, 55, 59, 64]]
	var band := []
	for i in 16:
		for m in chords[i / 2 % 4]:
			band.append([0.5 * i, m - 12 if i % 2 else m, 0.5, 0.06])
	var backing := _played(band, 8.6, false)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for hit in 32:
		for i in 4000:
			backing[int(hit * 0.25 * rate) + i] += rng.randfn(0.0, 0.05) * exp(-i / 900.0)
	var singing := _sung(tune, 8.6)
	var due := func(shift: int) -> Array:
		return tune.map(func(n): return Targets._target(n[0], n[2], "sung", [Targets._part(n[1] + shift)], "", ""))
	var song := _mixed(backing, singing, 0.3)
	var late := int(0.06 * rate)
	var heard: Array = _judged(singing, "vocals", due.call(0), [], rate, song)
	check(heard.count(true) == 8, "a singer with headphones: %s" % [heard])
	check(_judged(_mixed(singing, song, 0.6, late), "vocals", due.call(0), [], rate, song).count(true) >= 7, "a singer beside loudspeakers")
	check(_judged(_mixed(singing, song, 0.6, late), "vocals", due.call(3), [], rate, song).count(true) <= 1, "...who has to be in tune")
	var silent := PackedFloat32Array()
	silent.resize(singing.size())
	check(_judged(_mixed(silent, song, 0.6, late), "vocals", due.call(0), [], rate, song).count(true) <= 2, "the singer in the song isn't the player")
	var quiet := PackedFloat32Array()
	for v in singing:
		quiet.append(v * 0.03)
	check(_judged(quiet, "vocals", due.call(0), []).count(true) >= 7, "a microphone that gives very little")
	# A guitar, with the song's own guitar playing the same.
	var notes := [52, 55, 59, 64, 62, 59, 55, 57, 60, 64, 67, 64]
	var mine := _played(range(12).map(func(i): return [2.2 + i * 0.45, notes[i], 0.8, 0.15]), 8.6, false)
	var picked := func() -> Array:
		return range(12).map(func(i): return Targets._target(2.2 + i * 0.45, 0.4, "note", [Targets._part(notes[i], 0, 0)], "", ""))
	song = _mixed(backing, mine, 0.25)
	check(_judged(_mixed(mine, song, 0.5, late), "guitar", picked.call(), ChordShapes.STANDARD, rate, song).count(true) >= 10, "a guitar beside loudspeakers")
	check(_judged(_mixed(silent, song, 0.5, late), "guitar", picked.call(), ChordShapes.STANDARD, rate, song).count(true) <= 2, "the guitar in the song isn't the player")
	check(_judged(mine, "guitar", picked.call(), ChordShapes.STANDARD, rate, song).count(true) >= 11, "through a cable, nothing is taken off")
	quiet.clear()
	for v in mine:
		quiet.append(v * 0.05)
	check(_judged(quiet, "guitar", picked.call(), ChordShapes.STANDARD).count(true) >= 10, "a sound card that gives very little")
	# Afterwards the song can be taken out of the recording itself.
	var WithoutSong := load("res://scripts/without_song.gd")
	song = _mixed(backing, _sung(tune.map(func(n): return [n[0] + 0.013, n[1] + 0.07, n[2] - 0.02]), 8.6), 0.3)  # (nobody sings just like the record)
	var beside := _mixed(singing, song, 1.0, late)
	var sung := ByEar.sung(beside, rate, {"song": song})
	check(sung.map(func(n): return n["midi"]) == tune.map(func(n): return n[1]), "sung in beside loudspeakers as loud as the singer: %s" % [sung.map(func(n): return n["midi"])])
	var apart_db := func(sound: PackedFloat32Array) -> float:  # how far the singer stands out
		var own := 0.0
		var rest := 1e-9
		for i in range(int(2.5 * rate), int(7.9 * rate), 3):
			own += singing[i] * singing[i]
			rest += pow(sound[i] - singing[i], 2.0)
		return 10.0 * log(own / rest) / log(10.0)
	var alone: PackedFloat32Array = WithoutSong.clean(beside, song, rate)
	check(alone.size() == beside.size() and apart_db.call(alone) > apart_db.call(beside) + 10.0, "the song is gone from it: %.1f dB, was %.1f" % [apart_db.call(alone), apart_db.call(beside)])
	check(WithoutSong.clean(singing, song, rate) == singing, "with headphones it stays as it was")
	var long := PackedFloat32Array()
	var long_song := PackedFloat32Array()
	for i in 4:
		long.append_array(beside)
		long_song.append_array(song)
	check(WithoutSong.clean(long, long_song, rate).size() == long.size(), "a long one, in pieces")
	var take = load("res://scripts/take.gd").new()
	take.beside = true
	for at in range(0, beside.size() - 735, 735):
		var mic := PackedVector2Array()
		var played := PackedVector2Array()
		for i in range(at, at + 735):
			mic.append(Vector2(beside[i], 0.0))
			played.append(Vector2(song[i], song[i]))
		take.sound(mic, 0, rate, at / rate + 0.08, 1.0, played)
	take.earlier(0.08)
	var track: AudioStreamWAV = take.microphone()
	var kept := PackedFloat32Array()
	for i in track.data.size() / 2:
		kept.append(track.data.decode_s16(i * 2) / 32768.0)
	kept.resize(beside.size())
	check(apart_db.call(kept) > apart_db.call(beside) + 10.0, "nor is it in what's listened back to, and moving that earlier worked: %.1f dB" % apart_db.call(kept))


func test_loopback() -> void:
	## How late the loudspeakers are, found out from a song; what that does to the settings, and to the next song.
	var rate := 44100.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var events := []
	for i in 32:
		for m in [[52, 59, 64], [57, 60, 64], [55, 59, 62], [50, 57, 62]][i / 4 % 4]:
			events.append([0.2 + i * 0.25, m, 0.4, 0.08])
	var song := _played(events, 9.0, false)
	for hit in 34:
		for i in 3000:
			song[int((0.2 + hit * 0.25) * rate) + i] += rng.randfn(0.0, 0.06) * exp(-i / 600.0)
	var mine := _sung([[1.0, 60, 2.0], [3.5, 64, 2.0], [6.0, 62, 2.0]], 9.0)
	var find := func(mic: PackedFloat32Array) -> RefCounted:
		var loop: RefCounted = load("res://scripts/loopback.gd").new()
		loop.start(rate)
		for at in range(0, mic.size() - 735, 735):
			var a := PackedVector2Array()
			var b := PackedVector2Array()
			for i in range(at, at + 735):
				a.append(Vector2(0.0, mic[i]))
				b.append(Vector2(song[i], song[i]))
			loop.feed(a, 1, b)
			loop.finish()
		return loop
	var late := int(0.1234 * rate)
	var found: RefCounted = find.call(_mixed(mine, song, 0.3, late))
	check(absf(found.seconds - 0.1234) < 0.001, "somebody sings beside loudspeakers: they're %.1f ms late" % (found.seconds * 1000.0))
	var between := (5440.0 + 4.0) / rate  # eight of these samples make one of the compared: this ends halfway between two
	found = find.call(_mixed(mine, song, 0.03, 5444))
	check(absf(found.seconds - between) < 0.001, "...far quieter than the singer, too: %.1f ms" % (found.seconds * 1000.0))
	var none: RefCounted = find.call(mine)
	check(is_nan(none.seconds) and none.height < 8.0, "with headphones there's nothing to find")
	var once := PackedFloat32Array()  # a quiet microphone, and a single sound in it that happens to be like one in the song
	once.resize(song.size())
	for i in 3000:
		once[int(2.75 * rate) + i] = song[int(2.2 * rate) + i] * 0.3
	var chance: RefCounted = find.call(once)
	check(is_nan(chance.seconds) and chance.compared > 20, "one sound that matches isn't a loudspeaker")
	var Calibration := load("res://scripts/calibration.gd")
	var s := {"input_delay": {"vocals": 0.0}, "input_delay_detail": {}, "input_delay_found": {}}
	check(Calibration.find_out(s, "vocals", 0.0844) and s["input_delay"]["vocals"] == 84.0, "the delay nobody has set is found out")
	check(not Calibration.find_out(s, "vocals", 0.087) and Calibration.find_out(s, "vocals", 0.12) and s["input_delay"]["vocals"] == 120.0, "and again when it's another")
	check(not Calibration.find_out(s, "vocals", NAN), "but not without loudspeakers")
	s["input_delay"]["vocals"] = 50.0
	check(not Calibration.find_out(s, "vocals", 0.12) and s["input_delay"]["vocals"] == 50.0, "one the player has set stays")
	s = {"input_delay": {"guitar": 0.0}, "input_delay_detail": {}, "input_delay_found": {"guitar": Calibration.BY_HAND}}
	check(not Calibration.find_out(s, "guitar", 0.12), "even if that's none at all")
	var Room := load("res://scripts/room.gd")
	var room: RefCounted = Room.new(30.0, 1, 128, 43.0, 3.0)
	check(not room.known(), "a room has to be heard for a while")
	for i in 300:
		var played := PackedFloat32Array()
		for k in 128:
			played.append(0.02 * rng.randf() * float(i / 10 % 2))
		var back := PackedFloat32Array()
		for v in played:
			back.append(v * 0.5)
		room.look(back, played)
	var next: RefCounted = Room.new(30.0, 1, 128, 43.0, 3.0)
	next.begin_with(room.memory())
	check(room.known() and next.comes_back and next.late == room.late and next.back[60] > 0.2, "the next song begins knowing it")
	var quiet := PackedFloat32Array()
	quiet.resize(128)
	for i in 60:  # the song is silent: what's heard now is all the player's
		var own := PackedFloat32Array()
		for k in 128:
			own.append(0.02 * rng.randf())
		room.look(own, quiet)
	check(room.own(20) > 0.9 and room.comes_back, "in a break of the song, what the microphone hears is the player's (%.2f)" % room.own(20))
	# A part played on a keyboard has the keyboard's delay, not the microphone's.
	s = {"audio_input": true, "input_delay_found": {}}
	check(Calibration.by_midi(s, "vocals") == "keys" and Calibration.by_midi(s, "drums") == "drums", "a voice sung on a keyboard: the keyboard's delay")
	s = {"audio_input": false, "input_delay_found": {"guitar": Calibration.BY_HAND}}
	check(Calibration.by_midi(s, "guitar") == "guitar" and Calibration.by_midi(s, "bass") == "keys", "...unless the player has set one for it")


func test_string_ears() -> void:
	## Notes that ring into each other, as real strings do: what's due is heard, what isn't doesn't count.
	var tune := [52, 55, 59, 64, 62, 59, 55, 57, 60, 64, 67, 64, 60, 57, 55, 52]
	var events := range(tune.size()).map(func(i): return [0.5 + i * 0.25, tune[i], 1.4, 0.18 if i % 3 else 0.09])
	var due := func(shift: int) -> Array:
		var out := []
		for i in tune.size():
			out.append(Targets._target(events[i][0], 0.25, "note", [Targets._part(tune[i] + shift, 0, 0)], "", ""))
		return out
	var pcm := _played(events, 5.5, false)
	var started := Time.get_ticks_msec()
	var right: Array = _judged(pcm, "guitar", due.call(0), ChordShapes.STANDARD)
	print("  (listening to %.1f s of guitar takes %d ms)" % [pcm.size() / 44100.0, Time.get_ticks_msec() - started])
	check(right.count(true) >= 15, "a tune whose notes ring on: %d of 16 heard" % right.count(true))
	for shift in [1, -2]:
		var wrong: Array = _judged(pcm, "guitar", due.call(shift), ChordShapes.STANDARD)
		check(wrong.count(true) <= 3, "the same %d semitones off: %d of 16 count" % [shift, wrong.count(true)])
	var chords := [[40, 47, 52, 56, 59, 64], [45, 52, 57, 60, 64], [43, 47, 50, 55, 59, 67], [40, 47, 52, 56, 59, 64]]
	events = []
	var strums := []
	for i in 8:
		var c: Array = chords[i / 2]
		for k in c.size():
			events.append([0.5 + i * 0.4 + k * 0.006, c[k], 0.8, 0.1])
		strums.append(Targets._target(0.5 + i * 0.4, 0.4, "chord", c.map(func(m): return Targets._part(m, 0, 0)), "", ""))
	pcm = _played(events, 4.5, false)
	var off: Array = strums.duplicate(true)
	for t in off:
		for part in t["parts"]:
			part["midi"] += 1
	check(_judged(pcm, "guitar", strums, ChordShapes.STANDARD).count(true) == 8, "strums over strums that still ring")
	check(_judged(pcm, "guitar", off, ChordShapes.STANDARD).count(true) <= 1, "...but not a fret too high")
	var line := [28, 28, 33, 35, 38, 33, 31, 28]
	events = range(8).map(func(i): return [0.5 + i * 0.3, line[i], 0.5, 0.2])
	var low := range(8).map(func(i): return Targets._target(events[i][0], 0.3, "note", [Targets._part(line[i], 0, 0)], "", ""))
	check(_judged(_played(events, 3.5, true), "bass", low, [28, 33, 38, 43]).count(true) >= 7, "a bass down to its open E")
	# A low D swings 37 times a second, slower than the ear looks: each swing mustn't sound like one more pluck.
	var plucked := []
	for i in 4:
		plucked.append(0.3 + i * 0.6)
	var ringing := PackedFloat32Array()
	ringing.resize(44100 * 3)
	for at in plucked:
		var d := _pluck(36.71, 44100.0, 0.9)
		for i in mini(d.size(), ringing.size() - int(at * 44100)):
			ringing[int(at * 44100) + i] += d[i] * 0.15 * minf(1.0, i / 130.0) * minf(1.0, (d.size() - i) / 900.0)
	var live: Node = load("res://scripts/live_audio.gd").new()
	live.profile = "bass"
	live.mix_rate = 44100.0
	live._ring.resize(live.RING)
	live.listen_for([26, 33, 38, 43])
	var ear := StringEar.new()
	live.listen_with(ear)
	var heard := {}
	for from in range(0, ringing.size() - 735, 735):
		live.hear(PackedVector2Array(Array(ringing.slice(from, from + 735)).map(func(v): return Vector2(v, v))), int((from + 735) / 44.1 * 1e3))
		for attack in ear.attacks:
			heard[snappedf(ear.sample_of(attack) / 44100.0, 0.01)] = true
	live.free()
	check(plucked.all(func(at): return heard.keys().any(func(h): return absf(h - at) < 0.03)) and heard.size() <= 5,
		"a low string that rings on is plucked 4 times, not at every swing (%d heard)" % heard.size())
	# One string plucked again and again, softer than before: what still rings leaves little that's new.
	var again := range(24).map(func(i): return [0.5 + i * 0.11, 45, 0.11, [0.2, 0.1, 0.1, 0.1][i % 4]])
	var repeated := func(up: int, kept: Callable) -> Array:
		return again.filter(kept).map(func(e): return Targets._target(e[0], 0.1, "note", [Targets._part(e[1] + up, 0, 0)], "", ""))
	var every := func(_e): return true
	var fast := _played(again, 3.8, false)
	var got: Array = _judged(fast, "guitar", repeated.call(0, every), ChordShapes.STANDARD)
	check(got.count(true) >= 22, "one note 9 times a second, some softer: %d of 24 heard" % got.count(true))
	got = _judged(fast, "guitar", repeated.call(1, every), ChordShapes.STANDARD)
	check(got.count(true) <= 3, "...but not a fret too high: %d of 24 count" % got.count(true))
	var shapes := []
	events = []
	for i in 16:
		for k in chords[0].size():
			events.append([0.5 + i * 0.125 + k * 0.006, chords[0][k], 0.125, 0.1 if i % 4 == 0 else 0.05])
		shapes.append(Targets._target(0.5 + i * 0.125, 0.12, "chord", chords[0].map(func(m): return Targets._part(m, 0, 0)), "", ""))
	got = _judged(_played(events, 3.2, false), "guitar", shapes, ChordShapes.STANDARD)
	check(got.count(true) >= 14, "one chord 8 times a second, some softer: %d of 16 heard" % got.count(true))
	# A sound card that can't keep up leaves moments out: the string goes on from elsewhere in its swing, with a click.
	for play_as in ["bass", "guitar"]:
		var rings := [[0.3, 33 if play_as == "bass" else 45, 5.0, 0.2]]
		var torn := _played(rings, 5.5, play_as == "bass")
		var spots := range(12).map(func(i): return 0.8 + i * 0.35)
		for i in 12:
			var lost := int(44100 * (0.003 + 0.0007 * i))
			for at in range(int(spots[i] * 44100), torn.size() - lost):
				torn[at] = torn[at + lost]
		var none := spots.map(func(at): return Targets._target(at, 0.2, "note", [Targets._part(rings[0][1], 0, 0)], "", ""))
		got = _judged(torn, play_as, none, [28, 33, 38, 43] if play_as == "bass" else ChordShapes.STANDARD)
		check(got.count(true) <= 1, "a %s note that rings on through 12 lost moments isn't played again (%d count)" % [play_as, got.count(true)])
	# The strings of a strum can count as several attacks. The last of them is looked at after the next strum has counted.
	var hears = load("res://scripts/string_input.gd").new("guitar")
	hears._count(1.0)
	hears._count(1.09)
	check(hears._has_counted(1.02) and hears._has_counted(1.1) and not hears._has_counted(1.2), "an attack that has counted doesn't count again after the next one")
	hears.ear.start(44100.0)
	hears.ear._first = 44100 * 2  # (two seconds of sound later)
	check(not hears._has_counted(1.02), "...but it does the next time round in a loop, even of one note")
	var noise := PackedFloat32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5  # (of 16 notes, bursts of noise hit 2 on average and never more than 4)
	for i in 44100 * 5:
		noise.append(rng.randfn(0.0, 0.05) * float(i / 11025 % 2))
	check(_judged(noise, "guitar", due.call(0), ChordShapes.STANDARD).count(true) <= 2 and _judged(PackedFloat32Array(range(100000).map(func(_i): return 0.0)), "guitar", due.call(0), ChordShapes.STANDARD).count(true) == 0,
		"noise isn't a tune, and neither is silence")
	for kind in NoteCheck.Weights.TREES:
		check(NoteCheck.Weights.TREES[kind].size() == 40 and NoteCheck.Weights.TREES[kind].all(func(tree): return tree.all(func(n): return n.size() == 1 or (n.size() == 4 and n[0] < 9 and maxi(n[2], n[3]) < tree.size()))),
			"the weights for a %s are whole" % kind)


func test_credits() -> void:
	## Every licence that has to be shown can be read in the game.
	var pages := Credits.pages()
	var titles: Array = pages.filter(func(p): return not p["part"]).map(func(p): return p["title"])
	check(titles == ["Riffline", "Fonts", "Godot Engine", "The game's ear for guitars", "Song analyser", "Drum detector", "Phones and Mac"], "the pages: %s" % [titles])
	check("MIT License" in pages[0]["text"] and "SIL OPEN FONT LICENSE" in pages[1]["text"] and "Permission is hereby granted" in pages[2]["text"],
		"our licence, the fonts' and Godot's")
	var parts := pages.filter(func(p): return p["part"])
	var bare := parts.filter(func(p): return p["text"].length() < 300 and not "Public" in p["text"] and not "public" in p["text"])
	check(parts.size() > 50 and bare.is_empty(), "every part of Godot with its licence text (%d, without: %s)" % [parts.size(), bare.map(func(p): return p["title"])])
	check("CC" in pages[-2]["text"] or "Creative Commons Attribution 4.0" in pages[-2]["text"], "the drum recordings' credit")
	var file := "\n".join([Credits.RULE, "numpy 2.5", "Licence: BSD-3-Clause", Credits.RULE, "", "Copyright NumPy", "====", "more [text]", "", "",
		Credits.RULE, "soxr 1.2", "Licence: LGPL-2.1-or-later", Credits.RULE, "", "GNU LESSER", ""])
	var packages := Credits.packages(file)
	check(packages.size() == 2 and packages[0]["title"] == "numpy 2.5" and packages[0]["text"] == "Copyright NumPy\n====\nmore [text]" and packages[1]["licence"] == "LGPL-2.1-or-later",
		"the analyser's packages are read from its file: %s" % [packages])
	var with := Credits.pages(file)
	check(with.size() == pages.size() + 2 and with.any(func(p): return p["part"] and p["title"] == "soxr 1.2"), "...and listed under it")
	check(Credits.find_third_party([]) == "" and Credits.find_third_party(["riffline"]) == "", "no shipped analyser, no file")


func test_kit_sounds() -> void:
	## The plain kit: every drum there is, short, not clipped, and silent at the end.
	var KitSounds := load("res://scripts/kit_sounds.gd")
	var started := Time.get_ticks_msec()
	for lane in Instruments.DRUM_LANES.map(func(l): return l["id"]) + ["hihat-open"]:
		check(KitSounds.PIECES.has(lane), "a sound for %s" % lane)
		var pcm: PackedByteArray = KitSounds.render(lane)
		var n := pcm.size() / 2
		var peak := 0
		var clipped := 0
		for i in n:
			var v := absi(pcm.decode_s16(i * 2))
			peak = maxi(peak, v)
			clipped += int(v >= 32000)
		check(peak > 5000 and clipped < n * 0.01 and absi(pcm.decode_s16((n - 1) * 2)) < 400, "%s: peak %d%%, %d clipped" % [lane, peak * 100 / 32767, clipped])
	print("  (the kit's sounds take %d ms to make)" % (Time.get_ticks_msec() - started))


func test_follow() -> void:
	## The difficulty that follows you: up after clean bars, down after rough ones, off screen.
	var song := Songs.load_song("res://songs/demo", "builtin")
	var levels := range(1, 5).map(func(l): return Targets.build(song, "drums", l)["targets"])
	var bars: Array = song["chart"]["tempo"]["downbeats"]
	var run := func(start: int, skill: Callable) -> Array:
		# Plays the demo: skill(level) is the share hit. Returns [follow, targets, the earliest a change came].
		var f := Follow.new(levels, start, bars)
		var targets: Array = levels[start - 1].duplicate(true)
		var rng := RandomNumberGenerator.new()
		rng.seed = 4
		var soonest := INF
		var now := 0.0
		var done := 0
		while now < Songs.duration(song):
			while done < targets.size() and targets[done]["t"] < now - 0.2:
				targets[done]["state"] = "hit" if rng.randf() < skill.call(f.level_at(targets[done]["t"])) else "missed"
				done += 1
			if f.update(targets, now, 2.5) > 0:
				soonest = minf(soonest, f.steps[-1][0] - now)
			now += 1.0 / 30.0
		return [f, targets, soonest]
	var ace: Array = run.call(1, func(_l): return 1.0)
	check(ace[0].level == 4 and ace[0].steps.map(func(s): return s[1]) == [1, 2, 3, 4], "playing clean climbs to Expert, a level at a time")
	check(ace[2] >= 2.4, "changes only notes that aren't on screen yet (%.1f s ahead)" % ace[2])
	var ids: Array = ace[1].map(func(t): return t["id"])
	var times: Array = ace[1].map(func(t): return t["t"])
	var sorted := times.duplicate()
	sorted.sort()
	check(ids == range(ace[1].size()) and times == sorted, "still one list of notes in order")
	check(ace[1].size() > levels[0].size() and ace[1].size() < levels[3].size(), "with more to play than Easy")
	var lost: Array = run.call(4, func(_l): return 0.3)
	check(lost[0].level == 1, "missing most eases off to Easy")
	var fits: Array = run.call(2, func(l): return 0.85 if l == 2 else 0.5)
	check(fits[0].mostly(fits[1]) == 2 and fits[0].steps.size() <= 3, "a level that suits mostly stays: %s" % [fits[0].steps])
	check(ace[0].level_at(0.0) == 1 and ace[0].level_at(Songs.duration(song)) == 4, "it knows what was played on which")


func test_take() -> void:
	## What was played, laid along the song: every sound at its own time.
	var first_loud := func(pcm: PackedByteArray, rate: int, from: float, to: float) -> float:
		for i in range(int(from * rate), mini(int(to * rate), pcm.size() / 2)):
			if absi(pcm.decode_s16(i * 2)) > 900:
				return i / float(rate)
		return -1.0
	var take := Take.new()
	check(not take.heard(), "nothing played, nothing to hear")
	for n in [[0.5, "kick", 1.0], [1.0, "snare", 0.5], [1.03, "hihat", 0.9], [1.5, "kick", 0.2], [2.0, "hihat-open", 0.9], [2.25, "hihat", 0.9]]:
		take.note(n[0], n[1], n[2])
	take.note(3.0, 60, 0.8)
	take.note(3.0, 64, 0.8)
	take.release(60, 3.4)
	var tracks := take.tracks()
	check(tracks.keys() == ["kick", "snare", "hats", "keys0", "keys1"], "a track for each drum, and for keys held together: %s" % [tracks.keys()])
	var kick: PackedByteArray = tracks["kick"][0].data
	check(absf(first_loud.call(kick, Take.RATE, 0.0, 1.2) - 0.5) < 0.003 and absf(first_loud.call(kick, Take.RATE, 1.2, 2.0) - 1.5) < 0.004, "kicks where they were played")
	check(absf(tracks["hats"][0].data.size() / 2.0 / Take.RATE - 2.33) < 0.002, "closing the hi-hat cuts the open one")
	check(tracks["keys0"][0].data.size() / 2.0 / Take.RATE < 3.5, "a key is heard for as long as it was held")
	take.rewind(1.2)
	check(take.notes.size() == 3, "going back drops what's about to be played again")

	# Sound: clicks every half second of playing, at 80% speed, with a pause in the middle.
	var sung := Take.new()
	var rate := 8000.0
	var speed := 0.8
	var chunk := 400
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for part in [[0, 0.0], [1, 4.0]]:  # 5 s of playing (4 s of song) each side of the pause
		for c in 100:
			var samples := PackedVector2Array()
			samples.resize(chunk)
			for i in chunk:
				samples[i] = Vector2(0.5 if (c * chunk + i) % 4000 < 40 else 0.0, 0.0)
			sung.sound(samples, 0, rate, part[1] + c * chunk / rate * speed + rng.randf_range(-0.008, 0.008), speed)
	var mic := sung.microphone()
	check(is_equal_approx(sung.speed(), 0.8) and mic.mix_rate == 10000 and absf(mic.data.size() / 2.0 / mic.mix_rate - 8.0) < 0.02, "ten seconds at 80%% are eight of the song")
	var worst := 0.0
	for k in 20:
		var at := k * 0.4
		worst = maxf(worst, absf(first_loud.call(mic.data, mic.mix_rate, maxf(0.0, at - 0.1), at + 0.1) - at))
	check(worst < 0.004, "every click at its time in the song, through jitter and a pause (worst %.1f ms)" % (worst * 1000.0))
	sung.sound(PackedVector2Array([Vector2.ZERO]), 0, rate, 9.0, 1.0)
	check(sung.microphone() == null, "a speed changed halfway: no sound (the notes still show)")


func _read_wav(path: String) -> Dictionary:
	## Every time the sound starts up after a quiet moment, and how loud it gets.
	var bytes := FileAccess.get_file_as_bytes(path)
	var rate := bytes.decode_u32(24)
	var frames := (bytes.size() - 44) / 4
	var starts := []
	var quiet := 1000
	var top := 0
	var same := true
	for i in frames:
		var v := absi(bytes.decode_s16(44 + i * 4))
		top = maxi(top, v)
		same = same and v == absi(bytes.decode_s16(46 + i * 4))
		if v > 1200:
			if quiet > 400:
				starts.append(i / float(rate))
			quiet = 0
		else:
			quiet += 1
	return {"rate": rate, "seconds": frames / float(rate), "starts": starts, "peak": top / 32768.0, "both": same,
		"honest": bytes.slice(0, 4).get_string_from_ascii() == "RIFF" and bytes.decode_u32(4) == bytes.size() - 8
			and bytes.decode_u32(40) == bytes.size() - 44 and bytes.decode_u16(20) == 1 and bytes.decode_u16(22) == 2 and bytes.decode_u16(34) == 16}


func test_saved_sound() -> void:
	## A performance mixed into a file: everything at its time, as loud as fits.
	var path := "user://saved-%d.wav" % OS.get_process_id()
	var blip := func(rate: int, level: float) -> PackedByteArray:  # 20 ms
		var pcm := PackedByteArray()
		pcm.resize(int(rate * 0.02) * 2)
		for i in pcm.size() / 2:
			pcm.encode_s16(i * 2, int(level * 32767.0 * (1.0 if i % 20 < 10 else -1.0)))
		return pcm
	var close := func(found: Array, wanted: Array) -> bool:
		return found.size() == wanted.size() and range(wanted.size()).all(func(i): return absf(found[i] - wanted[i]) < 0.0005)
	var bed: AudioStreamWAV = Take.lay([[0.5, blip.call(22050, 0.4)], [2.0, blip.call(22050, 0.4)], [12.5, blip.call(22050, 0.4)]])
	var pad: AudioStreamWAV = Take._wav(blip.call(32000, 0.5), 32000)
	var started := Time.get_ticks_msec()
	check(TakeFile.mix([[bed, 0.0, 1.0]], [[11.0, pad, -6.0, 1.0], [1.0, pad, 0.0, 1.0], [1.0333, pad, 0.0, 2.0]], 14.0, path) == "", "a file is made")
	var read := _read_wav(path)
	check(read["honest"] and is_equal_approx(read["seconds"], 14.0) and read["both"], "an ordinary stereo WAV, 14 seconds long")
	check(close.call(read["starts"], [0.5, 1.0, 1.0333, 2.0, 11.0, 12.5]), "every sound at its own time, to half a millisecond: %s" % [read["starts"]])
	check(absf(read["peak"] - TakeFile.PEAK) < 0.003, "as loud as it can be without distorting (%.3f)" % read["peak"])
	TakeFile.mix([[bed, 12.0, 1.0], [bed, 12.0, 1.0]], [], 3.0, path)
	check(absf(_read_wav(path)["peak"] - TakeFile.PEAK) < 0.003, "and turned down when it's too much")
	TakeFile.mix([[bed, -40.0, 1.0]], [], 3.0, path)
	check(absf(_read_wav(path)["peak"] - 0.4 * 0.01 * TakeFile.MOST_BOOST) < 0.002, "a whisper isn't made a shout")
	check(TakeFile.mix([], [], 1.0, path) != "" and TakeFile.mix([], [], 0.0, path) != "", "nothing to hear: it says so")
	check(not FileAccess.file_exists(TakeFile.SCRATCH + ".raw"), "nothing is left behind")

	# What goes into the mix.
	var take := Take.new()
	for n in [[-0.4, "kick", 1.0], [0.0, "kick", 1.0], [1.5, "pad-1", 0.5]]:
		take.note(n[0], n[1], n[2])
	var job := {"take": take, "you": 3.0, "music": -2.0, "effects": -6.0, "sounds": {"pad-1": [pad, 2.0]}}
	var alone := TakeFile.parts_of(job)
	check(alone["beds"].size() == 1 and is_equal_approx(alone["beds"][0][1], -3.0 + 3.0 - 2.0) and alone["hits"].size() == 1, "a track for the kick, and the pad when it was hit")
	check(absf(alone["hits"][0][2] - (linear_to_db(0.675) + 3.0 - 6.0)) < 0.01 and alone["hits"][0][3] == 2.0, "as loud as it's heard in the game")
	check(absf(alone["seconds"] - 1.51) < 0.001, "it ends with the last sound (%.3f)" % alone["seconds"])
	check(alone["beds"][0][0].get_length() < 0.4, "a hit during the count-in isn't in it")
	var both := TakeFile.parts_of(job.merged({"backing": [[bed, 1.0]], "length": 20.0}))
	check(both["beds"].size() == 2 and both["beds"][0] == [bed, -1.0, 1.0] and both["seconds"] == 20.0, "with the song, it's as long as the song")

	# Sung at 80% or 125%: alone it's saved as it sounded. (With the song, the game doesn't offer it.)
	var rate := 8000
	for speed in [0.8, 1.25]:
		var sung := Take.new()
		for c in 50:
			var samples := PackedVector2Array()
			samples.resize(400)
			if c % 10 == 0:
				for i in 100:
					samples[i] = Vector2(0.5, 0.0)
			sung.sound(samples, 0, rate, c * 0.05 * speed, speed)
		sung.note(1.0, 60, 0.8)  # (a key touched meanwhile would be out of tune)
		var parts := TakeFile.parts_of({"take": sung, "you": 0.0, "music": 0.0, "effects": 0.0})
		TakeFile.mix(parts["beds"], parts["hits"], parts["seconds"], path)
		read = _read_wav(path)
		check(parts["beds"].size() == 1 and absf(read["seconds"] - 2.5) < 0.01 and read["starts"].size() == 5 and absf(read["starts"][4] - 2.0) < 0.005,
			"two and a half seconds of singing at %d%% stay that long: %s" % [roundi(speed * 100.0), read["starts"]])
	print("  (the sound files take %d ms to make)" % (Time.get_ticks_msec() - started))
	DirAccess.remove_absolute(path)


func test_saved_notes() -> void:
	## A performance as MIDI: on the song's own tempo map, so it lines up with the chart's.
	var song := demo()
	var chart: Dictionary = song["chart"]
	var take := Take.new()
	var played := [[-0.5, "kick", 1.0], [2.013, "kick", 1.0], [2.5, "hihat-open", 0.5], [3.3, "tom3", 0.25]]
	for n in played:
		take.note(n[0], n[1], n[2])
	var job := {"take": take, "chart": chart, "play_as": "drums", "targets": []}
	var read := _read_midi(TakeFile.midi(job))
	var tempos: Array = read["tracks"][0]["tempos"]
	var ons: Array = read["tracks"][1]["ons"]
	check(read["tracks"].size() == 2 and read["tracks"][1]["name"] == "Drums" and tempos == _read_midi(load("res://scripts/midi_export.gd").build(chart))["tracks"][0]["tempos"],
		"the song's tempo map, and one track of drums")
	check(ons.map(func(o): return o[1]) == [36, 46, 43] and ons.all(func(o): return o[2] == 9) and ons.map(func(o): return o[3]) == [127, 64, 32],
		"General MIDI drums, as hard as they were hit, none from the count-in: %s" % [ons])
	check(range(3).all(func(i): return absf(_seconds(ons[i][0], tempos, 480) - played[i + 1][0]) < 0.002), "when they were played, not when they should have been")

	# Keys, with the pedal.
	take = Take.new()
	take.pedal(0.5, false)
	check(take.pedals.is_empty(), "a pedal that was never down isn't worth a mention")
	take.note(1.0, 60, 0.8)
	take.pedal(1.1, true)
	take.release(60, 1.2)
	take.note(1.5, 64, 0.8)
	take.release(64, 1.6)
	take.pedal(2.0, false)
	take.note(2.5, 67, 0.8)
	take.release(67, 2.7)
	check(absf(take.rings(take.notes[0]) - 1.0) < 0.001 and absf(take.rings(take.notes[1]) - 0.5) < 0.001 and absf(take.rings(take.notes[2]) - 0.2) < 0.001,
		"keys ring on until the pedal comes up")
	var track: Dictionary = _read_midi(TakeFile.midi(job.merged({"take": take, "play_as": "keys"}, true)))["tracks"][1]
	check(track["name"] == "Keys" and track["controls"].map(func(c): return [c[1], c[2]]) == [[64, 127], [64, 0]] and absf(_seconds(track["offs"][0][0], tempos, 480) - 1.2) < 0.002,
		"the pedal is in the file, and keys end when they were let go")
	var kept: RefCounted = take.copy()
	take.rewind(0.0)
	take.note(9.0, 72, 0.8)
	check(kept.notes.size() == 3 and kept.pedals.size() == 2, "a copy stays as it was")

	# Pads: drums, bass notes and chords, each on its own track.
	take = Take.new()
	var kit: Dictionary = chart["pads"]
	var first := func(group: String) -> Dictionary: return kit["sounds"].filter(func(s): return s["group"] == group)[0]
	for s in [first.call("drums"), first.call("bass"), first.call("chords")]:
		take.note(4.0, s["id"], 1.0)
	read = _read_midi(TakeFile.midi(job.merged({"take": take, "play_as": "pads", "kit": kit}, true)))
	check(read["tracks"].slice(1).map(func(t): return t["name"]) == ["Bass", "Keys", "Drums"] and read["tracks"][1]["ons"][0][1] == int(first.call("bass")["key"].get_slice(":", 1))
		and read["tracks"][2]["ons"].size() >= 3, "pads: a bass note, a whole chord and a drum")

	# A guitar heard through an audio input: the notes that were hit.
	var targets: Array = Targets.build(song, "guitar", 4)["targets"]
	take = Take.new()
	take.judged = [[1.0, 0, "perfect", 1.01], [2.0, 1, "miss", 0.0], [3.0, 2, "good", 3.04]]
	read = _read_midi(TakeFile.midi(job.merged({"take": take, "play_as": "guitar", "targets": targets}, true)))
	check(read["tracks"][1]["ons"].size() == targets[0]["parts"].size() + targets[2]["parts"].size() and absf(_seconds(read["tracks"][1]["ons"][0][0], tempos, 480) - 1.01) < 0.002,
		"a guitar: the notes hit, when they were hit")

	# A voice: steady notes with vibrato, a slide, a breath and a wobble too short to be a note.
	take = Take.new()
	var t := 1.0
	while t < 4.0:
		var m := NAN
		if t < 1.6:
			m = 60.1 + 0.4 * sin(t * 35.0)
		elif t < 1.75:
			m = lerpf(60.0, 64.0, (t - 1.6) / 0.15)
		elif t < 2.4:
			m = 64.0 + (2.0 if t > 2.1 and t < 2.14 else 0.0)
		elif t > 2.7 and t < 3.4:
			m = 63.9
		take.voice.append([t, m])
		t += 1.0 / 60.0
	var sung := TakeFile.sung_notes(take.voice)
	check(sung.map(func(n): return n[2]) == [60, 64, 64], "sung notes to the nearest semitone: %s" % [sung])
	check(absf(sung[0][0] - 1.0) < 0.02 and absf(sung[1][1] - 2.4) < 0.04 and absf(sung[2][0] - 2.7) < 0.03 and absf(sung[2][1] - 3.4) < 0.03, "from where each starts to where it ends")
	check(_read_midi(TakeFile.midi(job.merged({"take": take, "play_as": "vocals"}, true)))["tracks"][1]["name"] == "Vocals", "and as a track of its own")
	take.voice = [[1.0, NAN], [2.0, NAN]]
	check(TakeFile.notes_of(job.merged({"take": take, "play_as": "vocals"}, true)).is_empty(), "nothing sung, no notes")


func test_languages() -> void:
	## Translation files are read by the game itself.
	var po := "msgid \"\"\nmsgstr \"\"\n\"Language: es\\n\"\n\"X-Status: draft\\n\"\n\n" \
		+ "#: a.gd\n#, c-format\nmsgid \"Score %d\"\nmsgstr \"Puntos %d\"\n\n" \
		+ "msgid \"\"\n\"Two\\n\"\n\"lines \\\"quoted\\\"\"\nmsgstr \"\"\n\"Dos\\n\"\n\"líneas\"\n\n" \
		+ "msgid \"%d song\"\nmsgid_plural \"%d songs\"\nmsgstr[0] \"%d canción\"\nmsgstr[1] \"%d canciones\"\n\n" \
		+ "msgid \"Not yet\"\nmsgstr \"\"\n\n#, fuzzy\nmsgid \"Doubtful\"\nmsgstr \"Dudoso\"\n"
	var read := Words.entries(po)
	check(read.size() == 6 and read[0]["id"] == "" and read[2]["id"] == "Two\nlines \"quoted\"" and read[3]["texts"].size() == 2, "a translation file is read: %d texts" % read.size())
	var es := Words.read(po, "es")
	check(es.get_message("Score %d") == "Puntos %d" and es.get_message("Two\nlines \"quoted\"") == "Dos\nlíneas", "its texts, over several lines too")
	check(es.get_message("Not yet") == "" and es.get_message("Doubtful") == "", "what isn't translated, or is in doubt, stays in English")

	var known := Words.available()
	check(known[0] == ["en", "English", true] and known.any(func(l): return l[0] == "es" and l[1] == "Español"), "English first, then the files there are: %s" % [known])
	check(known.filter(func(l): return l[0] == "es")[0][2] == (Words.read_header("res://i18n/es.po").get("X-Status", "") != "draft"), "and whether each is finished")
	check(Words.choose("es") == "es" and Words.choose("tlh") == "en" and Words.choose("en") == "en", "a language that isn't there is English")
	Words.use("es")
	check(tr("Settings") == "Ajustes" and Words.t("Settings") == "Ajustes" and tr("Nobody wrote this") == "Nobody wrote this", "in Spanish")
	check(tr_n("%d song played.", "%d songs played.", 1) % 1 == "1 canción tocada." and tr_n("%d song played.", "%d songs played.", 3) % 3 == "3 canciones tocadas.", "one and many")
	check(Words.section("Pre-chorus 2 (part 1)") == "Preestribillo 2 (parte 1)" and Words.section("Bars 5–8") == "Compases 5–8" and Words.section("bar 12") == "compás 12"
		and Words.section("My own bit") == "My own bit", "parts of a song")
	check(Words.key("F# minor") == "F# menor" and Words.key("?") == "?", "keys")
	check(Instruments.name_of("drums") == "Batería" and Instruments.drum_name("snare") == "Caja" and Instruments.level_name(2) == "Difícil", "names kept in tables")
	var lesson := Lessons.find("guitar-capo")
	check(Songs.title(lesson["song"]) == "Cejilla 2" and Songs.title({"origin": "library", "chart": {"song": {"title": "Drums"}}}) == "Drums",
		"a lesson has a Spanish title; a song called \"Drums\" keeps its own")
	var made := {"day": "2026-12-19", "play_as": "drums", "steps": [{}], "done": [false], "language": "en"}
	check(Daily.today({"daily": made, "play_as": "drums"}, "2026-12-19").is_empty() and not Daily.today({"daily": made.merged({"done": [true]}, true), "play_as": "drums"}, "2026-12-19").is_empty(),
		"today's practice is made again in a new language, unless it's under way")
	Words.use("ru")
	var days := [1, 3, 5, 11, 21, 24].map(func(n): return tr_n("%d song played.", "%d songs played.", n) % n)
	check(days == ["Сыграна 1 песня.", "Сыграны 3 песни.", "Сыграно 5 песен.", "Сыграно 11 песен.", "Сыграна 21 песня.", "Сыграны 24 песни."], "Russian has three kinds of many: %s" % [days])
	var strummed: Array = Targets.build(Songs.load_song("res://songs/demo", "builtin"), "guitar", 1)["targets"].filter(func(t): return t["kind"] == "chord")
	check(not strummed.is_empty() and strummed[0]["detail"].begins_with("Аккорд ") and "chord" not in strummed[0]["detail"], "a chord is announced in Russian too: %s" % [strummed.slice(0, 1).map(func(t): return t["detail"])])
	Words.use("ja")
	check(tr_n("%d song played.", "%d songs played.", 1) % 1 == "1曲を演奏。" and tr_n("%d song played.", "%d songs played.", 5) % 5 == "5曲を演奏。", "and Japanese only one: %s" % (tr_n("%d song played.", "%d songs played.", 5) % 5))
	Words.use("xx")
	check(tr("Settings") == "Séttíñgs~~~" and (tr("%d of %d notes") % [3, 4]).begins_with("3 óf 4 ñótés~"), "the tryout: accents, a third longer, numbers in their places: %s" % (tr("%d of %d notes") % [3, 4]))
	Words.use("en")
	check(tr("Settings") == "Settings" and TranslationServer.get_locale().begins_with("en"), "and back")
	check(load("res://scripts/ui_sounds.gd").sound_for(load("res://scripts/ui.gd").button("Back", func(): pass)) == "back", "Back sounds like back")


func test_open_hats() -> void:
	var song := {"chart": {"song": {"title": "X", "durationSec": 4.0}, "key": {"tonic": "C", "mode": "major", "name": "C major"}, "tempo": {"beats": []},
		"tracks": {"drums": {"instrument": "drums", "notes": [{"t": 1.0, "piece": "hihat", "midi": 42, "diff": 1},
			{"t": 2.0, "piece": "hihat-open", "midi": 46, "diff": 1}]}}}}
	var t: Array = Targets.build(song, "drums", 4)["targets"]
	check(t[1].get("open", false) and t[1]["label"] == "Open hi-hat" and not t[0].has("open"), "an open hi-hat says so")
	check(t[1]["parts"][0]["lane"] == "hihat", "...on the hi-hat's own lane")


func test_rename() -> void:
	var library := "user://test_rename"
	var chart: Dictionary = Songs.load_song("res://songs/demo", "builtin")["chart"].duplicate(true)
	chart["song"]["title"] = "track_07_final(2)"
	_write(library.path_join("s/chart.json"), JSON.stringify(chart))
	var song := Songs.load_song(library.path_join("s"), "library")
	check(Songs.rename(song, "  A Real Name ", "Somebody"), "renamed")
	var again := Songs.load_song(library.path_join("s"), "library")
	check(Songs.title(again) == "A Real Name" and again["chart"]["song"]["artist"] == "Somebody" and again["id"] == song["id"], "...in its chart, the same song")
	check(not Songs.rename(song, "   ", "X") and not Songs.rename(Songs.load_song("res://songs/demo", "builtin"), "X", ""), "not to nothing, and not the demo")
	_remove(library)


func test_levels() -> void:
	## Every difficulty can be played by a person with two hands, whatever the analyser wrote down.
	var beats: Array = range(65).map(func(i): return i * 0.5)
	check(Levels.metric([0.5, 0.51, 0.75, 0.875, 0.93, 1.0, 1.04], beats) == [1, 1, 2, 3, 4, 1, 2], "on the beat, eighths, sixteenths, the rest: %s" %
		[Levels.metric([0.5, 0.51, 0.75, 0.875, 0.93, 1.0, 1.04], beats)])
	var song := func(part: String, notes: Array, beat := 0.5, extra := {}) -> Dictionary:
		var grid: Array = range(int(32.0 / beat) + 1).map(func(i): return i * beat)
		var chart := {"tempo": {"bpm": 60.0 / beat, "beats": grid, "downbeats": range(0, grid.size(), 4).map(func(i): return grid[i]), "beatsPerBar": 4},
			"tracks": {part: {"instrument": part, "notes": notes}}}
		chart.merge(extra)
		Levels.apply(chart)
		return chart
	var on := func(chart: Dictionary, part: String, level: int) -> Array:
		return chart["tracks"][part]["notes"].filter(func(n): return int(n["diff"]) <= level)

	# A strummed chord, smeared over 60 ms, with a faint scrape before it.
	var strum := []
	for bar in 8:
		var pitches := [43, 47, 50, 55, 59, 67]  # G
		for s in 6:
			strum.append({"t": bar * 2.0 + 0.012 * s, "d": 1.0, "midi": pitches[s], "string": s, "fret": [3, 2, 0, 0, 0, 3][s], "vel": 0.2 if s == 0 else 0.8})
	var strummed: Dictionary = song.call("guitar", strum)
	var counts: Array = range(1, 5).map(func(l): return on.call(strummed, "guitar", l).size())
	check(counts == [8, 16, 32, 48], "one string, the power chord, four strings, the whole chord: %s" % [counts])
	check(on.call(strummed, "guitar", 4).slice(0, 6).all(func(n): return is_equal_approx(n["t"], 0.012)) and on.call(strummed, "guitar", 1)[0]["midi"] == 43,
		"struck together, when the first real string sounds")
	var apart: Dictionary = song.call("guitar", [{"t": 2.0, "d": 1.0, "midi": 45, "string": 1, "fret": 0, "vel": 0.8},
		{"t": 2.01, "d": 1.0, "midi": 57, "string": 2, "fret": 7, "vel": 0.8}, {"t": 2.02, "d": 1.0, "midi": 60, "string": 3, "fret": 5, "vel": 0.8},
		{"t": 2.02, "d": 1.0, "midi": 69, "string": 3, "fret": 14, "vel": 0.8}, {"t": 2.03, "d": 1.0, "midi": 78, "string": 5, "fret": 14, "vel": 0.8}])
	check(on.call(apart, "guitar", 4).map(func(n): return n["midi"]) == [45, 57, 60], "a string sounds once, and fingers only reach so far")

	# Piano chords.
	var chord := func(midis: Array) -> Dictionary:
		return song.call("keys", midis.map(func(m): return {"t": 4.0 + 0.01 * midis.find(m), "d": 0.5, "midi": m, "vel": 0.8}))
	var both: Dictionary = chord.call([40, 47, 52, 64, 67, 72])
	check(range(1, 5).map(func(l): return on.call(both, "keys", l).map(func(n): return n["midi"])) == [[40, 72], [40, 67, 72], [40, 64, 67, 72], [40, 47, 52, 64, 67, 72]],
		"a finger a hand on Easy: the tune and the bass: %s" % [range(1, 5).map(func(l): return on.call(both, "keys", l).map(func(n): return n["midi"]))])
	check(on.call(chord.call([60, 64, 67]), "keys", 1).map(func(n): return n["midi"]) == [67] and on.call(chord.call([60, 64, 67]), "keys", 2).size() == 2, "one hand: the tune")
	check(on.call(chord.call([30, 57, 84]), "keys", 4).map(func(n): return n["midi"]) == [30, 84], "nothing that neither hand reaches")

	# Drums: everything at once, and a crash that's late.
	var crowd: Array = ["kick", "snare", "hihat", "hihat-open", "tom1", "crash"].map(func(p): return {"t": 8.0 + (0.04 if p == "crash" else 0.0), "piece": p, "midi": 1, "vel": 0.8})
	var kit: Dictionary = song.call("drums", crowd)
	var hit := func(level: int) -> Array:
		var names: Array = on.call(kit, "drums", level).map(func(n): return n["piece"])
		names.sort()
		return names
	check(hit.call(1) == ["kick", "snare"] and hit.call(4) == ["crash", "kick", "snare"], "two hands and a foot: %s %s" % [hit.call(1), hit.call(4)])
	check(on.call(kit, "drums", 4).all(func(n): return n["t"] == 8.0), "that land together")

	# How soon the next note may come, at a walking pace and at a run.
	for beat: float in [0.5, 0.3]:
		var run: Dictionary = song.call("bass", range(512).map(func(i): return {"t": i * beat / 4.0, "d": 0.05, "midi": 40, "vel": 0.8}), beat)
		for level in range(1, 5):
			var times: Array = on.call(run, "bass", level).map(func(n): return n["t"])
			var gap: float = range(1, times.size()).map(func(i): return times[i] - times[i - 1]).min()
			var expected: float = {0.5: [0.5, 0.25, 0.125, 0.125], 0.3: [0.6, 0.3, 0.15, 0.075]}[beat][level - 1]
			check(is_equal_approx(gap, expected), "sixteenths at %d BPM, level %d: %.3f s apart" % [60 / beat, level, gap])
	var offbeat: Dictionary = song.call("bass", range(64).map(func(i): return {"t": 0.25 + i * 0.5, "d": 0.2, "midi": 40, "vel": 0.8}))
	check(on.call(offbeat, "bass", 1).size() == 32 and on.call(offbeat, "bass", 2).size() == 64, "a part off the beat still plays on Easy (%d)" % on.call(offbeat, "bass", 1).size())

	# What somebody chose is left alone; what's been done isn't done again.
	var own: Dictionary = song.call("bass", [{"t": 0.0, "d": 1.0, "midi": 40, "diff": 3}, {"t": 0.03, "d": 1.0, "midi": 45, "diff": 2}], 0.5, {"levels": 2})
	check(own["tracks"]["bass"]["notes"].map(func(n): return [n["t"], n["diff"]]) == [[0.0, 3], [0.03, 2]], "a chart with its own levels keeps them")
	var again: Dictionary = strummed.duplicate(true)
	Levels.apply(again, true)
	check(again == strummed, "and a second time changes nothing")
	var demo: Dictionary = Songs.load_song("res://songs/demo", "builtin")["chart"]
	var lost: Array = demo["tracks"]["drums"]["notes"].filter(func(n): return int(n["diff"]) >= Levels.NEVER) + demo["tracks"]["bass"]["notes"].filter(func(n): return int(n["diff"]) >= Levels.NEVER)
	check(lost.is_empty(), "nothing is lost from a song that was written to be played: %s" % [lost])

	# A note chosen by hand stays, through a change of beat too; playing more of the song than asked is no mistake.
	var chosen: Dictionary = both.duplicate(true)
	Editor.choose_level(chosen["tracks"]["keys"]["notes"][1], 1)
	Editor.choose_level(chosen["tracks"]["keys"]["notes"][5], Levels.NEVER)
	BeatFix.apply(chosen.merged({"song": {"durationSec": 32.0}}), BeatFix.twice(chosen["tempo"]))
	check(on.call(chosen, "keys", 1).map(func(n): return n["midi"]) == [40, 47] and not 72 in on.call(chosen, "keys", 4).map(func(n): return n["midi"]),
		"the player's own choice stays: %s" % [on.call(chosen, "keys", 1).map(func(n): return n["midi"])])
	var there := Levels.times_of(both, "keys")
	check(Levels.has_near(there, 47 % 12, 4.1) and not Levels.has_near(there, 47 % 12, 4.4) and not Levels.has_near(there, 1, 4.0), "the rest of the chord belongs to the song")
	check(Levels.has_near(Levels.times_of(kit, "drums"), "hihat", 8.05) and not Levels.has_near(Levels.times_of(kit, "pads"), "ride", 8.0), "so does a hi-hat that was left out")

	# The pad kit keeps time with the drums.
	var pads := {"sounds": [{"id": "k", "group": "drums", "key": "kick"}, {"id": "c", "group": "chords", "key": "Am"}],
		"notes": [{"t": 2.0, "pad": "k", "diff": 1}, {"t": 2.03, "pad": "c", "diff": 4}, {"t": 3.03, "pad": "c", "diff": 4}, {"t": 3.0, "pad": "k", "diff": 1}, {"t": 2.06, "pad": "c", "diff": 4}]}
	var padded: Dictionary = song.call("drums", [{"t": 2.0, "piece": "kick", "vel": 0.8}, {"t": 3.0, "piece": "kick", "vel": 0.8}], 0.5, {"pads": pads})
	check(padded["pads"]["notes"].filter(func(n): return int(n["diff"]) <= 4).map(func(n): return [n["t"], n["pad"]]).all(func(n): return n[0] in [2.0, 3.0, 2.06]),
		"chord pads land with the drums: %s" % [padded["pads"]["notes"]])


func test_beat_fix() -> void:
	## The song's beat put right: speed, bar lines, meter, and from someone tapping along.
	var grid := func(n: int, gap: float, first := 0.5) -> Array:
		return range(n).map(func(i): return snappedf(first + i * gap, 0.0001))
	var beats: Array = grid.call(33, 0.5)
	var tempo := {"bpm": 120.0, "beats": beats, "downbeats": range(1, 33, 4).map(func(i): return beats[i]), "beatsPerBar": 4}
	var fast := BeatFix.twice(tempo)
	check(is_equal_approx(fast["bpm"], 240.0) and fast["beats"].size() == 65 and is_equal_approx(fast["downbeats"][1] - fast["downbeats"][0], 1.0)
		and is_equal_approx(fast["downbeats"][0], 1.0), "twice as fast: bars of four still, half as long")
	var slow := BeatFix.half(tempo)
	check(is_equal_approx(slow["bpm"], 60.0) and is_equal_approx(slow["downbeats"][0], 1.0) and is_equal_approx(slow["downbeats"][1], 5.0)
		and slow["downbeats"].all(func(d): return d in slow["beats"]), "half as fast: bars twice as long, on the same first beat")
	var back := BeatFix.half(fast)
	check(back["beats"].slice(0, 5) == beats.slice(0, 5) and back["beatsPerBar"] == 4, "there and back")
	var moved := BeatFix.bar_at(tempo, 7.04)
	check(7.0 in moved["downbeats"] and is_equal_approx(moved["downbeats"][0], 1.0) == (posmod(13 - 1, 4) == 0) and moved["downbeats"].size() >= 8, "a bar starts here, and so all through")
	moved = BeatFix.bar_at(tempo, 8.0, true)
	check(moved["downbeats"].slice(0, 5) == [1.0, 3.0, 5.0, 7.0, 8.0] and moved["downbeats"][5] == 10.0, "or only from here on, after an odd bar: %s" % [moved["downbeats"].slice(0, 6)])
	check(BeatFix.meter(tempo, 3)["downbeats"].slice(0, 3) == [1.0, 2.5, 4.0] and BeatFix.meter(tempo, 3)["beatsPerBar"] == 3, "three to the bar")
	check(is_equal_approx(BeatFix.shifted(tempo, -0.01)["beats"][3], 1.99) and is_equal_approx(BeatFix.shifted(tempo, -0.01)["downbeats"][0], 0.99), "a nudge moves beats and bars")

	# Into a chart: the same beat changes nothing, half the beat makes eighths of every other note.
	var demo: Dictionary = Songs.load_song("res://songs/demo", "builtin")["chart"]
	var same := demo.duplicate(true)
	BeatFix.apply(same, same["tempo"])
	var changed := 0
	var all := 0
	for p in demo["tracks"]:
		for kind in ["notes", "chords"]:
			for i in demo["tracks"][p].get(kind, []).size():
				all += 1
				changed += int(int(same["tracks"][p][kind][i]["diff"]) != int(demo["tracks"][p][kind][i]["diff"]))
	check(all > 200 and changed == 0, "the same beat, the same levels (%d of %d differ)" % [changed, all])
	var halved := demo.duplicate(true)
	BeatFix.apply(halved, BeatFix.half(halved["tempo"]))
	var easy := func(chart: Dictionary) -> int: return chart["tracks"]["bass"]["notes"].filter(func(n): return int(n["diff"]) == 1).size()
	check(easy.call(halved) < easy.call(demo) * 0.7, "half the beat, half as much on Easy (%d, %d)" % [easy.call(halved), easy.call(demo)])
	var parts := [{"name": "Verse 1", "start": 0.0, "end": 9.0, "unsure": ["drums"]}, {"name": "Chorus 1", "start": 9.0, "end": 17.0}]
	var fitted := BeatFix.sections(parts, [2.0, 4.0, 6.0, 8.0, 10.1, 12.0, 14.0], 17.0)
	check(fitted[1]["start"] == 8.0 and fitted[0]["end"] == 8.0 and fitted[0]["unsure"] == ["drums"] and fitted[1]["bars"] == [4, 7], "named parts start on a bar line: %s" % [fitted])
	var plain := BeatFix.sections([{"name": "Bars 1–4", "start": 1.0, "end": 9.0, "unsure": ["keys"]}, {"name": "Bars 5–8", "start": 9.0, "end": 17.0}], slow["downbeats"], 17.0)
	check(plain.map(func(x): return x["name"]) == ["Bars 1–4"] and plain[0]["end"] == 17.0, "plain ones are counted again: %s" % [plain])

	# Tapping along: a band that drifts from 118 to 127 BPM, a kick and snare on the beats, hats between.
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var truth := []
	var t := 1.3
	while t < 178.0:
		truth.append(t)
		t += 60.0 / (122.5 - 4.5 * cos(t / 178.0 * TAU * 1.5))
	var notes := []
	for i in truth.size() - 1:
		if rng.randf() < 0.85:  # some beats have nothing on them
			notes.append({"t": truth[i] + rng.randf_range(-0.012, 0.012), "piece": "kick" if i % 2 == 0 else "snare"})
		notes.append({"t": (truth[i] + truth[i + 1]) / 2.0 + rng.randf_range(-0.012, 0.012), "piece": "hihat"})
	var played := BeatFix.onsets({"tracks": {"drums": {"notes": notes}}})
	var taps := range(80, 100).filter(func(i): return i != 87).map(func(i): return truth[i] - 0.03 + rng.randf_range(-0.03, 0.03))
	var found := BeatFix.from_taps(taps, played, 180.0, 4)
	var worst := 0.0
	for b in truth:
		worst = maxf(worst, absf(float(found["beats"][BeatFix.nearest(found["beats"], b)]) - b))
	var within: int = found["beats"].filter(func(b): return b > truth[0] - 0.1 and b < truth[-1] + 0.1).size()
	check(worst < 0.045 and within == truth.size(), "twenty taps in the middle find every beat of a drifting song (worst %d ms, %d of %d)" %
		[roundi(worst * 1000.0), within, truth.size()])
	check(absf(float(found["downbeats"][BeatFix.nearest(found["downbeats"], truth[80])]) - truth[80]) < 0.045, "bars start where the first tap was")
	check(BeatFix.from_taps(taps.slice(0, 5), played, 180.0, 4).is_empty() and BeatFix.from_taps([1.0, 1.2, 3.0, 3.1, 5.0, 5.2, 6.9, 9.0], played, 180.0, 4).is_empty(),
		"too few or uneven taps: nothing")


func test_ui_sounds() -> void:
	## Menu sounds: soft, short, starting and ending in silence, and quiet while a song plays.
	for name in UISounds.SCORES:
		var pcm: PackedByteArray = UISounds.render(UISounds.SCORES[name]).data
		var n := pcm.size() / 2
		var peak := 0
		for i in n:
			peak = maxi(peak, absi(pcm.decode_s16(i * 2)))
		check(peak > 1500 and peak < 20000 and absi(pcm.decode_s16(0)) < 200 and absi(pcm.decode_s16((n - 1) * 2)) < 200
			and n < (0.25 if name in ["tap", "main", "back", "on", "off"] else 2.0) * UISounds.RATE,
			"%s: %.2f s, peak %d%%" % [name, n / float(UISounds.RATE), peak * 100 / 32767])
	for grade in ["S", "A", "B", "C", "D"]:
		check(UISounds.SCORES.has("grade_" + grade), "a sound for %s" % grade)
	var b := UIKit.button("Play", func(): pass, true)
	var back := UIKit.button("Back", func(): pass)
	var other := UIKit.button("Tutorials", func(): pass)
	check([b, back, other].map(func(x): return UISounds.sound_for(x)) == ["main", "back", "tap"], "main buttons, ways back, and the rest")
	for x in [b, back, other]:
		x.free()


func test_daily() -> void:
	## Today's practice: a lesson, the bars that went wrong, a song close to a better grade.
	var song := func(id: String, notes := 40) -> Dictionary:
		return {"id": id, "chart": {"song": {"title": id.to_upper(), "durationSec": 60.0}, "tempo": {"beats": []}, "tracks": {"drums": {"instrument": "drums",
			"notes": range(notes).map(func(i): return {"t": i * 60.0 / notes, "piece": "snare", "diff": 1})}}}}
	var songs := [song.call("a"), song.call("b"), song.call("c", 400)]
	var tutorials := {"drums": [{"id": "d1", "title": "First"}, {"id": "d2", "title": "Second"}]}
	var scores: Dictionary = load("res://scripts/scores.gd").new().data
	var plan := Daily.plan(scores, {}, tutorials, songs, "drums", 2)
	check(plan.map(func(p): return p["kind"]) == ["lesson", "song"] and plan[0]["title"] == "First" and plan[1]["title"] in ["A", "B"],
		"a new player: the first lesson and the gentlest song")
	scores["trouble"] = {"a|drums": {"name": "bars 5–8", "start": 8.0, "end": 16.0, "diff": 3, "when": 50}, "b|drums": {"name": "bar 2", "start": 2.0, "end": 4.0, "diff": 2, "when": 90},
		"gone|drums": {"name": "bar 1", "start": 0.0, "end": 2.0, "diff": 2, "when": 999}, "a|keys": {"name": "bar 1", "start": 0.0, "end": 2.0, "diff": 2, "when": 999}}
	scores["bests"] = {"a|drums|2": {"accuracy": 0.88}, "b|drums|2": {"accuracy": 0.895}}
	plan = Daily.plan(scores, {"d1": true}, tutorials, songs, "drums", 2)
	check(plan.map(func(p): return p["kind"]) == ["lesson", "bars", "song"] and plan[0]["title"] == "Second", "then all three, with the next lesson")
	check(plan[1]["song"] == "b" and plan[1]["name"] == "bar 2", "the bars that went wrong most recently, on this instrument")
	check(plan[2]["song"] == "a" and "grade A" in plan[2]["why"], "and another song that's nearly an A: %s" % plan[2]["why"])
	scores["bests"] = {}
	scores["played"] = {"a": 5, "b": 9, "c": 7}
	check(Daily.plan(scores, {"d1": true, "d2": true}, tutorials, songs, "drums", 2)[-1]["song"] == "a", "otherwise the one left longest")
	check(Daily.plan(scores, {}, {}, [], "drums", 2).is_empty(), "nothing to play: nothing planned")
	# A guitar with five buttons: what went wrong on those, not on strings.
	var was: Dictionary = Instruments.own_kind
	var hard := {"name": "bars 1–4", "start": 1.0, "end": 5.0, "diff": 2, "when": 10}
	var kept := {"trouble": {"demo|guitar": hard.merged({"name": "bars 5–8", "when": 20}, true), "demo|guitar-buttons": hard},
		"bests": {"demo|guitar|2": {"accuracy": 0.94}, "demo|guitar-buttons|3": {"accuracy": 0.79}}}
	for buttons in [false, true]:
		Instruments.own_kind = {"guitar": "buttons" if buttons else "6", "bass": "4"}
		var today := Daily.plan(kept, {}, {}, [demo()], "guitar", 2)
		check(today[0]["kind"] == "bars" and today[0]["name"] == ("bars 1–4" if buttons else "bars 5–8") and today[-1]["difficulty"] == (3 if buttons else 2),
			"on five buttons: %s (%s)" % [buttons, today])
	Instruments.own_kind = was
	var made := {"day": "2026-12-19", "play_as": "drums", "steps": plan, "done": [true, false, false]}
	check(Daily.today({"daily": made, "play_as": "keys"}, "2026-12-19") == made and Daily.next_step(made) == 1, "a started plan stays for the day")
	check(Daily.today({"daily": made, "play_as": "drums"}, "2026-12-20").is_empty(), "tomorrow there's a new one")
	made["done"] = [false, false, false]
	check(Daily.today({"daily": made, "play_as": "keys"}, "2026-12-19").is_empty(), "changing instrument before starting plans again")


func test_song_index() -> void:
	## Lists use summaries that say the same as the full charts, and notice what changes.
	var Index := load("res://scripts/song_index.gd")
	var library := "user://test_index"
	var demo := Songs.load_song("res://songs/demo", "builtin")
	var put := func(name: String, title: String, parts: Array) -> void:
		var chart: Dictionary = demo["chart"].duplicate(true)
		chart["song"]["title"] = title
		for p in chart["tracks"].keys():
			if not p in parts:
				chart["tracks"].erase(p)
		_write(library.path_join(name).path_join("chart.json"), JSON.stringify(chart))
	put.call("one", "One", ["drums", "guitar", "vocals"])
	put.call("two", "Two", ["keys"])
	DirAccess.make_dir_recursive_absolute(library.path_join("not-a-song"))
	_write(library.path_join("broken/chart.json"), "not json")
	var before: String = Songs.library_override
	Songs.library_override = library
	var list := Songs.list_songs().filter(func(s): return s["origin"] == "library")
	check(list.map(func(s): return Songs.title(s)) == ["One", "Two"], "the library's songs, and nothing that isn't one")
	for s in list:
		var full := Songs.full(s)
		check(Songs.playable(s) == Songs.playable(full) and Songs.duration(s) == Songs.duration(full) and s["chart"]["key"] == full["chart"]["key"],
			"%s: the summary has the same parts, length and key" % Songs.title(s))
		check(Instruments.PLAY_AS.all(func(p): return is_equal_approx(snappedf(Ratings.of(full, p, 3), 0.01), Ratings.of(s, p, 3))), "...and the same ratings")
		check(s["chart"]["tracks"].values().all(func(t): return t.get("notes", []).size() <= 1) and full["chart"]["tempo"]["beats"].size() > 20,
			"...but not the notes, which the full song has")
	Index._library = ""  # as if the game had been restarted
	var reads := [0]
	var counting := func(folder: String, origin: String) -> Dictionary:
		reads[0] += 1
		return Songs.load_song(folder, origin)
	check(Index.songs(library, counting).size() == 2 and reads[0] == 0, "next time nothing has to be read again (%d read)" % reads[0])
	check(SafeFile.trouble.size() == 1 and SafeFile.trouble[0]["song"] == "broken" and not SafeFile.trouble[0]["back"]
		and not FileAccess.file_exists(library.path_join("broken/chart.json")) and DirAccess.get_files_at(library.path_join("broken")).size() == 1,
		"the broken one is told about, and set aside")
	SafeFile.trouble = []
	put.call("two", "Two, renamed", ["keys", "bass"])
	_remove(library.path_join("one"))
	reads[0] = 0
	var now: Array = Index.songs(library, counting)
	check(now.size() == 1 and Songs.title(now[0]) == "Two, renamed" and "bass" in Songs.playable(now[0]), "a changed song is read again, a deleted one goes")
	_write(library.path_join("song-index.json"), "{\"version\": 1, \"songs\": {\"two\": 5}}")
	Index._library = ""
	check(Index.songs(library, counting).size() == 1, "a damaged index is rebuilt")
	Index._library = ""
	_write(library.path_join("song-index.json"), "{}")
	Index.warm(library, func(folder: String, origin: String) -> Dictionary:
		OS.delay_msec(60)
		return Songs.load_song(folder, origin))
	Index.finish(true)
	check(Index._entries.size() <= 1 and Index.songs(library, counting).size() == 1, "closing the game stops it early, and nothing is lost")
	Index.warm(library, counting)
	check(Songs.list_songs().size() == 2, "asking while it's being brought up to date waits for it")
	check(Songs.full(demo) == demo, "a full song stays as it is")
	_remove(library)
	Songs.library_override = before
	Index._library = ""


func _remove(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for f in dir.get_files():
		dir.remove(f)
	for d in dir.get_directories():
		_remove(path.path_join(d))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_backup() -> void:
	## A backup merges in: the best of both, nothing lost, nothing twice, and this device's own settings kept.
	var Settings := load("res://scripts/settings.gd")
	var person := func() -> Node:
		var m: Node = load("res://tests/fake_main.gd").new()
		m.scores = load("res://scripts/scores.gd").new()
		m.scores.persist = false
		m.achievements = load("res://scripts/achievements.gd").new()
		m.achievements.persist = false
		m.setlists = Setlists.new()
		m.setlists.persist = false
		m.settings = Settings.new()
		m.settings.persist = false
		return m
	var old: Node = person.call()
	old.scores.data["bests"] = {"a|drums|2": {"score": 900, "accuracy": 0.9, "plays": 5, "full_combo": true}, "b|keys|1": {"score": 50, "accuracy": 0.5, "plays": 1}}
	old.scores.data["days"] = {"2026-12-01": 600.0, "2026-12-02": 60.0}
	old.scores.data["history"] = {"a|drums": [{"when": 100, "acc": 0.5, "score": 1}, {"when": 300, "acc": 0.9, "score": 3}]}
	old.scores.set_favourite("a", true)
	old.achievements.data["unlocked"] = {"FIRST_SONG": 100, "NOT_A_REAL_ONE": 5}
	old.setlists.lists = [{"name": "Gig", "songs": ["a", "b"]}]
	old.settings.data["difficulty"] = 4
	old.settings.data["ui_scale"] = 1.4
	old.settings.data["input_delay"]["drums"] = 80.0
	var new: Node = person.call()
	new.scores.data["bests"] = {"a|drums|2": {"score": 1000, "accuracy": 0.95, "plays": 2, "full_combo": false}}
	new.scores.data["days"] = {"2026-12-02": 900.0}
	new.scores.data["history"] = {"a|drums": [{"when": 200, "acc": 0.7, "score": 2}]}
	new.achievements.data["unlocked"] = {"FIRST_SONG": 500}
	new.setlists.lists = [{"name": "Gig", "songs": ["z"]}]
	var backup := Backup.read(JSON.stringify(Backup.make(old)))
	check(not backup.is_empty() and not backup["settings"].has("ui_scale"), "a backup reads back, without this device's own settings")
	for time in 2:  # twice: the second changes nothing
		Backup.bring_in(new, backup, true)
	var best: Dictionary = new.scores.data["bests"]["a|drums|2"]
	check(best["score"] == 1000 and best["plays"] == 5 and best["full_combo"], "the better score stays; plays and full combos count from both")
	check(new.scores.data["bests"].has("b|keys|1") and new.scores.is_favourite("a"), "scores and favourites from the other device arrive")
	check(new.scores.data["days"] == {"2026-12-02": 900.0, "2026-12-01": 600.0}, "each day keeps its longer practice")
	check(new.scores.data["history"]["a|drums"].map(func(r): return int(r["when"])) == [100, 200, 300], "runs from both, in order, none twice")
	check(new.achievements.data["unlocked"] == {"FIRST_SONG": 100}, "the earlier unlock counts; unknown ones are ignored")
	check(new.setlists.lists.map(func(l): return l["name"]) == ["Gig", "Gig 2"], "its setlists join yours, once")
	check(new.settings.data["difficulty"] == 4 and typeof(new.settings.data["difficulty"]) == TYPE_INT and new.settings.data["ui_scale"] == 1.0
		and new.settings.data["input_delay"]["drums"] == 0.0, "preferences come along, this device's sound and screen don't change")
	for bad in ["", "[]", "{}", "{\"format\": \"riffline-backup\", \"version\": 2}"]:
		check(Backup.read(bad).is_empty(), "not a backup: %s" % bad)
	var odd := Backup.read('{"format": "riffline-backup", "version": 1, "scores": {"bests": {"x": 5}, "days": [], "history": {"q": 1}}, "setlists": [3]}')
	Backup.bring_in(new, odd, true)
	check(new.scores.data["bests"].size() == 2, "a damaged backup does no harm")
	old.free()
	new.free()


func test_ratings() -> void:
	var Library := load("res://scripts/screens/library.gd")
	## Faster, busier, wider parts rate harder; the scale covers beginners to experts.
	var song := func(tracks: Dictionary) -> Dictionary:
		return {"id": "r", "chart": {"tempo": {"beats": range(121).map(func(i): return i * 0.5)}, "tracks": tracks}}
	var drums := func(step: float, pieces: Array) -> Dictionary:
		var notes := []
		for i in int(60.0 / step):
			notes.append({"t": i * step, "piece": pieces[i % pieces.size()], "diff": 1})
		return song.call({"drums": {"instrument": "drums", "notes": notes}})
	var slow: float = Ratings.of(drums.call(1.0, ["kick", "snare"]), "drums", 1)
	var rock: float = Ratings.of(drums.call(0.25, ["hihat"]), "drums", 1)
	var blast: float = Ratings.of(drums.call(0.0625, ["hihat", "snare", "tom1", "kick"]), "drums", 1)
	check(slow == 1.0 and rock > 2.0 and rock < 3.5 and blast == 5.0, "drums: %.1f, %.1f, %.1f" % [slow, rock, blast])
	var once := drums.call(1.0, ["hihat"]) as Dictionary
	for i in 32:  # two seconds of madness in a minute of calm
		once["chart"]["tracks"]["drums"]["notes"].append({"t": 30.0 + i * 0.0625, "piece": "snare", "diff": 3})
	check(Ratings.of(once, "drums", 1) == 1.0, "harder notes only count where they're played")
	check(Ratings.of(once, "drums", 4) >= 3.0, "one busy passage makes a song hard")
	var strum := func(root: String) -> float:
		var chords := range(15).map(func(i): return {"t": i * 4.0, "d": 4.0, "name": root, "root": root, "quality": "maj", "diff": 1})
		return Ratings.of(song.call({"guitar": {"instrument": "guitar", "chords": chords}}), "guitar", 1)
	check(strum.call("G") < strum.call("F#"), "barre chords are harder than open ones (%.2f, %.2f)" % [strum.call("G"), strum.call("F#")])
	var sing := func(range_: int) -> float:
		var notes := range(30).map(func(i): return {"t": i * 1.0, "d": 0.9, "midi": 60 + (i * 5) % (range_ + 1)})
		return Ratings.of(song.call({"vocals": {"instrument": "vocals", "notes": notes}}), "vocals", 1)
	check(sing.call(24) > sing.call(7) + 0.5, "a wide range is harder to sing")
	check(Ratings.of(song.call({}), "keys", 2) == 0.0 and Ratings.dots(0.0) == 0 and Ratings.dots(3.4) == 3, "no part: no rating")
	var demo := Songs.load_song("res://songs/demo", "builtin")
	for p in Instruments.PLAY_AS:
		var by_level := range(1, 5).map(func(level): return Ratings.of(demo, p, level))
		check(by_level[0] >= 1.0 and by_level[0] <= by_level[3] + 0.01, "the demo on %s, Easy to Expert: %s" % [p, by_level.map(func(x): return snappedf(x, 0.1))])
	var list := [{"id": "a", "chart": {"song": {"title": "A"}}}, {"id": "b", "chart": {"song": {"title": "B"}}}, {"id": "c", "chart": {"song": {"title": "C"}}}]
	var rate := func(s: Dictionary) -> float: return {"a": 4.0, "b": 0.0, "c": 2.0}[s["id"]]
	check(Library.sort_songs(list, "easiest", null, {}, rate) == [2, 0, 1] and Library.sort_songs(list, "hardest", null, {}, rate) == [0, 2, 1],
		"easiest and hardest first; songs without the part last")


func test_capo() -> void:
	## Every open shape is the chord it says it is; a capo re-voices a song without changing what sounds.
	var wrong := []
	for suffix in ChordShapes.OPEN:
		var intervals: Array = ChordShapes.QUALITIES.filter(func(q): return q[0] == suffix)[0][2]
		for root in ChordShapes.OPEN[suffix]:
			var sounding := {}
			var frets: Array = ChordShapes.OPEN[suffix][root]
			for s in 6:
				if frets[s] != null:
					sounding[(ChordShapes.STANDARD[s] + int(frets[s])) % 12] = true
			var wanted := {}
			for i in intervals:
				wanted[(root + i) % 12] = true
			var lowest: int = range(6).filter(func(s): return frets[s] != null)[0]
			if intervals.size() > 3 and not sounding.has((root + 7) % 12):
				wanted.erase((root + 7) % 12)  # four-note chords are often played without the fifth (C7)
			if sounding.keys().any(func(pc): return not wanted.has(pc)) or sounding.size() < wanted.size() \
					or (ChordShapes.STANDARD[lowest] + int(frets[lowest])) % 12 != root:
				wrong.append("%s%s" % [Instruments.pc_name(root, false), suffix])
	check(wrong.is_empty(), "every open shape has the chord's notes, its root lowest (wrong: %s)" % [wrong])
	var chord := func(t: float, root: String, quality: String) -> Dictionary:
		return {"t": t, "d": 2.0, "name": root + {"maj": "", "min": "m"}.get(quality, quality), "root": root, "quality": quality, "diff": 1, "midi": [40, 47]}
	var eb := [chord.call(0.0, "Eb", "maj"), chord.call(2.0, "Bb", "maj"), chord.call(4.0, "C", "min"), chord.call(6.0, "Ab", "maj")]
	check(ChordShapes.open_share(eb, 0) == 0.0 and is_equal_approx(ChordShapes.open_share(eb, 1), 0.75) and ChordShapes.best_capo(eb) == 1,
		"E♭ B♭ Cm A♭ has no open chords; with a capo on 1 it's D A Bm G")
	check(ChordShapes.best_capo([chord.call(0.0, "G", "maj"), chord.call(2.0, "D", "maj"), chord.call(4.0, "E", "min")]) == 0,
		"a song that's open chords already needs none")
	var song := {"id": "x", "chart": {"song": {"durationSec": 8.0}, "key": {"tonic": "Eb", "mode": "major"}, "tempo": {"beats": range(17).map(func(i): return i * 0.5)},
		"tracks": {"guitar": {"instrument": "guitar", "tuning": {"id": "standard", "name": "E Standard", "strings": ChordShapes.STANDARD}, "chords": eb}}}}
	var plain: Array = Targets.build(song, "guitar", 1)["targets"]
	var built: Dictionary = Targets.build(song, "guitar", 1, Vector2i(-1, -1), "capo:3")
	var sounding := func(targets: Array) -> Array:  # the notes of each chord, whatever the octave
		return load("res://scripts/part_sound.gd").notes_of(targets, "guitar").map(func(n):
			var found := {}
			for midi in n["parts"]:
				found[midi % 12] = true
			var names := found.keys()
			names.sort()
			return names)
	check(sounding.call(built["targets"]) == [[3, 7, 10], [2, 5, 10], [0, 3, 7], [0, 3, 8]], "hearing the part, it's still E♭ B♭ Cm A♭")
	var first: Dictionary = built["targets"][0]
	check(first["label"] == "C" and first["detail"] == "C shape (sounds Eb)", "E♭ is a C shape with the capo on 3: %s, %s" % [first["label"], first["detail"]])
	check(first["parts"].map(func(p): return p["fret"]) == [3, 2, 0, 1, 0], "...in the open C shape")
	check(first["parts"].all(func(p): return int(p["midi"]) % 12 in [3, 7, 10]), "...and what sounds is still E♭")
	check(built["targets"].size() == plain.size() and built["tuning"]["strings"][0] == 43, "the same strums, on strings three frets up")
	check(Instruments.string_name(built["tuning"], 0, false) == "E", "the strings keep their names")
	var riff: Dictionary = song.duplicate(true)
	riff["chart"]["tracks"]["guitar"]["notes"] = [{"t": 0.0, "d": 0.4, "midi": 46, "string": 1, "fret": 1, "diff": 1},
		{"t": 0.5, "d": 0.4, "midi": 41, "string": 0, "fret": 1, "diff": 1}]
	var line: Array = Targets.build(riff, "guitar", 4, Vector2i(-1, -1), "capo:3")["targets"]
	check(line[0]["parts"][0]["fret"] >= 0 and line[0]["parts"][0]["midi"] % 12 == 10 and line[1]["parts"][0]["midi"] % 12 == 5,
		"a riff is re-fretted above the capo, low notes moving up an octave")


func test_covers() -> void:
	## The album's own cover when there is one, a made-up sleeve when there isn't.
	var folder := "user://test_cover_song"
	DirAccess.make_dir_recursive_absolute(folder)
	var song := {"id": "one", "folder": folder, "origin": "library", "chart": {}}
	Covers.remove(song)
	var sleeve := Covers.of(song, 40).get_image()
	check(Covers.path_of(song) == "" and sleeve.get_width() == 40, "no cover: a made-up one")
	check(Covers.of({"id": "two"}, 40).get_image().get_pixel(4, 20) != sleeve.get_pixel(4, 20), "similar names get different colours")
	var art := Image.create(1200, 600, false, Image.FORMAT_RGB8)  # wide: red with a green middle
	art.fill(Color.RED)
	art.fill_rect(Rect2i(400, 0, 400, 600), Color.GREEN)
	var source := ProjectSettings.globalize_path("user://test_cover_source.png")
	art.save_png(source)
	check(Covers.set_cover(song, source) == "" and Covers.path_of(song).ends_with("cover.jpg"), "a chosen picture becomes the cover")
	check(Image.load_from_file(Covers.path_of(song)).get_width() == 512, "...no bigger than it needs to be")
	var shown := Covers.of(song, 44).get_image()
	check(shown.get_size() == Vector2i(44, 44) and shown.get_pixel(22, 22).g > 0.8 and shown.get_pixel(2, 22).r > 0.8, "shown as its middle square")
	check(shown.get_pixel(0, 0).a < 0.2 and shown.get_pixel(22, 0).a > 0.9, "with rounded corners")
	check(Covers.set_cover(song, ProjectSettings.globalize_path("user://nothing.png")) != "", "a missing picture says so")
	Covers.remove(song)
	check(Covers.path_of(song) == "", "and it can be taken off again")
	DirAccess.remove_absolute(source)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(folder))


func test_bar_strip() -> void:
	## How each bar went, the hardest few in a row, and choosing bars to loop.
	var song := {"chart": {"song": {"durationSec": 40.0}, "tempo": {"beats": [], "downbeats": range(16).map(func(i): return 1.0 + i * 2.0)},
		"sections": [{"name": "Intro", "start": 0.0, "end": 9.0}, {"name": "Verse", "start": 9.0, "end": 40.0}]}}
	var targets := []
	for i in 60:  # four notes a bar for 15 bars, from bar 1; nothing in the last
		targets.append({"t": 1.0 + i * 0.5, "state": "hit"})
	targets[8]["t"] -= 0.02  # bar 3's first note, a hair before the line
	for i in [21, 22, 25, 26, 27, 33, 50]:  # bars 6, 7 and 9, and one in bar 13
		targets[i]["state"] = "missed"
	var bars := BarStrip.measure(song, targets)
	check(bars.size() == 16 and bars[2]["notes"] == 4 and bars[1]["notes"] == 4, "notes fall in their bars, a hair early included")
	check(bars[3]["section"] == "Intro" and bars[4]["section"] == "Verse", "bars know their section")
	check(bars[15]["notes"] == 0 and is_equal_approx(bars[15]["end"], 33.0), "the last bar is as long as the one before")
	check(BarStrip.hardest(bars) == Vector2i(5, 8), "the hardest bars in a row: %s" % BarStrip.hardest(bars))
	check(BarStrip.name_of(5, 8) == "bars 6–9" and BarStrip.name_of(2, 2) == "bar 3", "bars are counted from 1")
	for t in targets:
		t["state"] = "hit"
	targets[5]["state"] = "missed"
	check(BarStrip.hardest(BarStrip.measure(song, targets)).x == -1, "one slip isn't a trouble spot")
	check(BarStrip.measure({"chart": {"tempo": {"downbeats": []}}}, targets).is_empty(), "no bar lines: no strip")
	var strip := BarStrip.new()
	strip.bars = bars
	strip.size = Vector2(400, 60)
	var picks := []
	strip.picked.connect(func(a, b): picks.append(Vector2i(a, b)))
	for i in [6, 3, 10]:
		strip.choose(strip.bar_at(strip.cell(i).get_center()))
	check(picks == [Vector2i(6, 6), Vector2i(3, 6), Vector2i(10, 10)], "one click picks a bar, the next stretches, then it starts again")
	strip.free()


func test_count_in() -> void:
	## A bar of clicks at the song's tempo that lands on its first full bar, and the click tracks.
	var beats := range(40).map(func(i): return 0.6 + i * 0.5)  # 120 BPM, the first downbeat on 0.6
	var tempo := {"beats": beats, "downbeats": [0.6, 2.6, 4.6], "beatsPerBar": 4}
	var count := CountIn.clicks(tempo)
	check(count.map(func(c): return c[1]) == [1, 2, 3, 4], "one bar, counted 1 to 4")
	check(is_equal_approx(count[0][0], -1.4) and is_equal_approx(count[3][0] + 0.5, 0.6), "the next beat after 4 is the song's first downbeat")
	check(is_equal_approx(CountIn.lead_in(count, 2.0), 2.0), "a quick count fits the usual two seconds")
	tempo["downbeats"] = [8.6]  # a long way in: the bar lines run back to the start
	check(is_equal_approx(CountIn.clicks(tempo)[0][0], -1.4), "a late first downbeat is followed back to the start")
	var waltz := CountIn.clicks({"beats": range(30).map(func(i): return i * 1.0), "downbeats": [0.0], "beatsPerBar": 3})
	check(waltz.map(func(c): return c[0]) == [-3.0, -2.0, -1.0], "three clicks for a waltz")
	check(CountIn.lead_in(waltz, 2.0) > 3.5, "a slow count starts earlier, so all of it is heard")
	check(CountIn.clicks({"beats": []}).is_empty() and CountIn.lead_in([], 2.0) == 2.0, "no beat: no clicks")
	check(CountIn.current(waltz, -2.5) == [1, 0.5] and CountIn.current(waltz, -3.5).is_empty() and CountIn.current(waltz, 0.5).is_empty(),
		"each number shows from its click to the next")
	var wav := CountIn.track([[0.0, "stick1"], [0.5, "stick"], [0.51, "beat"]], 2.0)
	var pcm := wav.data
	var loud := func(from: float, to: float) -> int:
		var top := 0
		for i in range(int(from * CountIn.RATE), int(to * CountIn.RATE)):
			top = maxi(top, absi(pcm.decode_s16(i * 2)))
		return top
	check(is_equal_approx(pcm.size() / 2.0 / CountIn.RATE, 2.0), "the track is as long as asked")
	check(loud.call(0.0, 0.01) > 3000 and loud.call(0.1, 0.49) == 0 and loud.call(0.5, 0.505) > 3000 and loud.call(0.6, 1.9) == 0,
		"clicks exactly where they belong, silence between")


func test_setlists() -> void:
	## Making setlists, and playing one through.
	var sets := Setlists.new()
	sets.persist = false
	var a := sets.create("Gig")
	check(sets.create("Gig") == 1 and sets.lists[1]["name"] == "Gig 2", "two setlists never share a name")
	sets.rename(1, "  ")
	check(sets.lists[1]["name"] == "My setlist", "an empty name gets a default")
	sets.rename(a, "Gig")
	check(sets.lists[a]["name"] == "Gig", "a setlist can keep its own name")
	for id in ["one", "two", "three"]:
		sets.add_song(a, id)
	sets.move_song(a, 2, -1)
	check(sets.lists[a]["songs"] == ["one", "three", "two"], "songs move up")
	sets.move_song(a, 0, -1)
	sets.move_song(a, 2, 1)
	check(sets.lists[a]["songs"] == ["one", "three", "two"], "...but not off either end")
	sets.remove_song(a, 1)
	var again := Setlists.new()
	again.read(JSON.parse_string(JSON.stringify(sets.lists)))
	check(again.lists == sets.lists, "saved and read back")
	again.read("not json")
	check(again.lists.is_empty(), "a broken file is no setlists, not a crash")
	var song := func(id: String, parts: Array) -> Dictionary:
		var tracks := {}
		for p in parts:
			tracks[p] = {"instrument": p, "notes": [{"t": 0.0}]}
		return {"id": id, "chart": {"tracks": tracks}}
	var run = SetlistsScreen.playable_run("Gig", [song.call("one", ["drums", "bass"]), song.call("two", ["bass"]),
		song.call("three", ["drums"])], "drums")
	check(run.songs.map(func(s): return s["id"]) == ["one", "three"], "songs without the chosen part are skipped")
	check(run.upcoming()["id"] == "three", "the next song is known while one plays")
	run.record({"accuracy": 0.5, "notes": 10, "score": 100, "miss": 5})
	run.record({"accuracy": 1.0, "notes": 100, "score": 900, "miss": 0})  # played it again: better
	run.index = 1
	check(run.upcoming().is_empty(), "nothing after the last song")
	run.record({"accuracy": 0.7, "notes": 300, "score": 1000, "miss": 60, "failed": true})
	var total: Dictionary = run.total()
	check(is_equal_approx(total["accuracy"], 0.775) and total["score"] == 1900 and total["songs"] == 2 and not total["full_combo"],
		"the set's result counts every note the same, and a replay once")
	check(run.again().results.is_empty() and run.again().songs == run.songs, "playing the set again starts clean")
	check(GradeBadge.of(0.95) == "S" and GradeBadge.of(0.899) == "B" and GradeBadge.of(0.0) == "D", "grades")


func test_rap_editing() -> void:
	## The chart editor can turn sung notes into rapped syllables and back.
	var track := {"notes": [{"t": 1.0, "d": 0.2, "midi": 60}, {"t": 2.0, "d": 1.5, "midi": 64}, {"t": 9.0, "d": 0.5, "midi": 70}]}
	check(Editor.rap_between(track, 0.5, 5.0) == 2 and track["notes"].size() == 1, "a section becomes rap")
	check(track["spoken"].map(func(n): return [n["t"], n["d"]]) == [[1.0, 0.2], [2.0, 0.35]], "long notes become short syllables")
	Editor.to_sung(track, track["spoken"][0], 50)
	check(track["spoken"].size() == 1 and track["notes"][-1]["midi"] == 70, "a syllable becomes a note at the nearest pitch")
	var alone := {"notes": [], "spoken": [{"t": 1.0, "d": 0.1}]}
	Editor.to_sung(alone, alone["spoken"][0], 57)
	check(alone["notes"][0]["midi"] == 57, "...or at the last one used")


func test_even_volume() -> void:
	## Songs play at about the same loudness: loud ones come down, quiet ones up as far as their peaks allow.
	var gain := func(audio: Dictionary) -> float: return Songs.gain_db({"chart": {"audio": audio}})
	check(is_equal_approx(gain.call({"loudness": {"lufs": -8.0, "peakDb": 0.0}}), -6.0), "a loud song comes down")
	check(is_equal_approx(gain.call({"loudness": {"lufs": -20.0, "peakDb": -8.0}}), 6.0), "a quiet one comes up")
	check(is_equal_approx(gain.call({"loudness": {"lufs": -20.0, "peakDb": -2.0}}), 1.5), "...but never past its peaks")
	check(gain.call({"loudness": {"lufs": -20.0, "peakDb": 0.0}}) == 0.0, "...so not at all when they're at the top")
	check(gain.call({}) == 0.0 and gain.call({"loudness": null}) == 0.0, "unknown loudness: left alone")
	var demo := Songs.load_song("res://songs/demo", "builtin")
	check(demo["chart"]["audio"].get("loudness", {}).has("lufs"), "the demo's loudness is noted")


func test_device_scale() -> void:
	## Phones get bigger text and buttons; tablets and handheld PCs keep the normal canvas.
	for phone in [["big Android", Vector2(2400, 1080), 420.0], ["iPhone 15", Vector2(2556, 1179), 460.0],
			["iPhone SE", Vector2(1334, 750), 326.0], ["tall Android", Vector2(2340, 1080), 440.0]]:
		var window: Vector2 = phone[1]
		var f := DeviceScale.factor(window, phone[2])
		var stretch := minf(window.x / 1280.0, window.y / 760.0) * f
		var view := window / stretch
		check(f > 1.2 and view.x >= 899.0 and view.y >= 519.0, "%s: bigger than a monitor's, and every screen still fits (%.0fx%.0f)"
			% [phone[0], view.x, view.y])
		check(14.0 * stretch * 160.0 / phone[2] >= 9.5, "%s: the small text is readable (%.1f dp)"
			% [phone[0], 14.0 * stretch * 160.0 / phone[2]])
	check(DeviceScale.factor(Vector2(2388, 1668), 264.0) < 1.25, "an 11-inch tablet stays close to the normal size")
	check(is_equal_approx(DeviceScale.limit(Vector2(1280, 760), 1.5), 1280.0 / 900.0),
		"the size setting can't make the canvas smaller than the screens are made for")
	check(DeviceScale.factor(Vector2.ZERO, 0.0) == 1.0, "an unknown screen is left alone")
	var insets := DeviceScale.insets(Rect2(0, 0, 2400, 1080), Rect2(120, 0, 2220, 1040), Vector2(1200, 540))
	check(insets.is_equal_approx(Vector4(60, 0, 30, 20)), "notch and rounded corners become margins")
	check(DeviceScale.insets(Rect2(0, 0, 100, 100), Rect2(), Vector2(100, 100)) == Vector4.ZERO, "no safe area: no margins")


func test_stage_fx() -> void:
	## Callouts for multipliers, streaks and a full combo; lights that swell on the beat.
	var fx := StageFx.new()
	var stats := {"perfect": 0, "great": 0, "good": 0, "miss": 0, "streak": 0}
	var said := []
	for i in 120:
		stats["perfect"] += 1
		stats["streak"] += 1
		fx.callout = {}
		fx.judged("perfect", stats, mini(4, 1 + stats["streak"] / 10), 120)
		if not fx.callout.is_empty():
			said.append(fx.callout["text"])
	check(said == ["×2", "×3", "×4", "50 IN A ROW", "100 IN A ROW", "FULL COMBO"], "callouts as a perfect run climbs: %s" % [said])
	fx.reset()
	stats = {"perfect": 119, "great": 0, "good": 0, "miss": 1, "streak": 1}
	fx.judged("perfect", stats, 1, 120)
	check(fx.callout.is_empty(), "no full combo after a miss")
	check(StageFx.heat(1) == 0.0 and StageFx.heat(4) == 1.0, "the lights are up at x4")
	var beats := [0.0, 0.5, 1.0, 1.5, 2.0]
	var strong := {0.0: true, 2.0: true}
	check(is_equal_approx(StageFx.pulse(0.0, beats, strong), 1.0) and StageFx.pulse(0.5, beats, strong) < 0.7
		and StageFx.pulse(0.45, beats, strong) < 0.01, "the pulse lands on the beat, hardest on the downbeat")
	check(StageFx.pulse(-1.0, beats, strong) == 0.0 and StageFx.pulse(9.0, beats, strong) == 0.0, "no pulse outside the song")
	var fast := range(40).map(func(i): return i * 0.25)  # 240 BPM
	var flashes := 0
	for i in fast.size() - 1:
		flashes += int(StageFx.pulse(fast[i], fast, {}) > 0.1)
	check(flashes / (39 * 0.25) <= 3.0, "fast songs never flash more than three times a second")


func test_editor_shapes() -> void:
	## Renaming a guitar chord in the editor gives a real, playable shape in the song's tuning.
	var standard := [40, 45, 50, 55, 59, 64]
	check(Editor.guitar_shape(4, [0, 4, 7], standard) == [0, 2, 2, 1, 0, 0], "E major: the open E shape")
	check(Editor.guitar_shape(9, [0, 3, 7], standard) == [null, 0, 2, 2, 1, 0], "A minor: the open A-minor shape")
	check(Editor.guitar_shape(7, [0, 4, 7], standard) == [3, 5, 5, 4, 3, 3], "G major: E-shape barre at fret 3")
	var drop_d := [38, 45, 50, 55, 59, 64]
	var shape := Editor.guitar_shape(4, [0, 4, 7], drop_d)
	var pcs := {}
	for s in 6:
		if shape[s] != null:
			pcs[(drop_d[s] + int(shape[s])) % 12] = true
	check(pcs.keys().all(func(pc): return pc in [4, 8, 11]), "E major in Drop D only uses E, G# and B: %s" % [shape])


func test_pad_mapping() -> void:
	var ok := true
	for row in 8:
		for col in 8:
			var cell := Vector2i(col, row)
			ok = ok and Instruments.launchpad_pad(Instruments.drum_layout_note(cell)) == cell
			ok = ok and Instruments.programmer_cell((row + 1) * 10 + col + 1) == cell
	check(ok, "every pad maps to a note and back, in the Drum and Programmer layouts")
	check(Instruments.programmer_cell(19) == Vector2i(-1, -1) and Instruments.programmer_cell(91) == Vector2i(-1, -1),
		"the side and top buttons aren't pads")


func _cell(grid: Array, cell: Vector2i) -> Color:
	return grid[cell.y * 8 + cell.x]


func test_pad_lights() -> void:
	var l := PadLights.new()
	l.base[Vector2i(0, 0)] = Color(1, 0.5, 0)
	var g := l.frame(0.0, [])
	check(_cell(g, Vector2i(0, 0)).r > 0.1 and _cell(g, Vector2i(5, 5)) == Color.BLACK, "pads with a sound glow dimly")
	var far := l.frame(0.0, [[Vector2i(3, 3), 1.2]])
	var near := l.frame(0.0, [[Vector2i(3, 3), 0.1]])
	var to: Color = l.colors["ready_to"]
	check(_cell(near, Vector2i(3, 3)).g > _cell(far, Vector2i(3, 3)).g and
		Vector3(_cell(near, Vector2i(3, 3)).r, _cell(near, Vector2i(3, 3)).g, _cell(near, Vector2i(3, 3)).b).distance_to(Vector3(to.r, to.g, to.b)) < 0.25,
		"an upcoming pad has the 'now' colour when its moment comes")
	for dt in [-0.13, 0.13]:
		check(_cell(l.frame(0.0, [[Vector2i(3, 3), dt]]), Vector2i(3, 3)) == to, "a pad has the 'now' colour while a press counts (%.2f s)" % dt)
	var early := _cell(l.frame(0.0, [[Vector2i(3, 3), 0.16]]), Vector2i(3, 3))
	check(early.b > 2.0 * early.g, "...and not before, when a press would be too early")
	for speed in [0.5, 0.75, 1.5]:  # the judge goes by the song's own time, the lights by real time
		for off in [-0.13, 0.13, 0.15]:
			var j := Judge.new([{"id": 0, "kind": "pad", "t": 10.0, "d": 0.1, "parts": [{"lane": "a"}], "state": "pending", "judgement": "", "pressed": {}}])
			var green := _cell(l.frame(0.0, [[Vector2i(3, 3), off / speed]], PadLights.counting(speed)), Vector2i(3, 3)) == to
			check(green == not j.pad("a", 10.0 - off).is_empty(), "at %d%% speed a pad is green just when a press counts (%.2f s)" % [speed * 100, off])
	var again := l.frame(0.0, [[Vector2i(3, 3), 0.1], [Vector2i(3, 3), 0.6], [Vector2i(3, 3), 1.2]])
	check(_cell(again, Vector2i(3, 3)) == _cell(near, Vector2i(3, 3)), "a pad that's played again soon shows its next press, not a later one")
	var two := l.frame(0.0, [[Vector2i(3, 3), 0.3], [Vector2i(6, 6), 0.34], [Vector2i(5, 3), 0.6]])
	check(_cell(two, Vector2i(3, 3)).get_luminance() > 3.0 * _cell(two, Vector2i(5, 3)).get_luminance() and
		_cell(two, Vector2i(6, 6)).get_luminance() > 3.0 * _cell(two, Vector2i(5, 3)).get_luminance(),
		"the pads to press next (also two at once) stand out from the one after")
	l.miss(Vector2i(2, 2), 10.0)
	var missed := _cell(l.frame(10.05, []), Vector2i(2, 2))
	check(missed.r > 0.7 and missed.g < 0.3, "a missed pad shows red")
	for kind in PadLights.EFFECTS:
		l.reset()
		l.effect_set = [kind]
		l.hit(Vector2i(4, 4), 0.0, Color(0.3, 0.8, 1))
		var lit_away := false
		for age in [0.1, 0.25, 0.4, 0.6]:
			var grid := l.frame(age, [])
			for i in 64:
				if Vector2i(i % 8, i / 8).distance_to(Vector2i(4, 4)) >= 1.5 and grid[i].get_luminance() > 0.08:
					lit_away = true
		check(lit_away, "the %s effect spreads beyond the pressed pad" % kind)
		var everywhere := range(64).map(func(i): return [Vector2i(i % 8, i / 8), 0.5])
		var hidden := l.frame(0.25, everywhere)
		l.effects_on = false
		check(hidden == l.frame(0.25, everywhere), "the %s effect leaves the pads coming up alone" % kind)
		l.effects_on = true
	l.reset()
	l.base = {}  # no glowing pads: only the effect lights anything
	l.effect_set = ["drip"]
	l.hit(Vector2i(3, 2), 0.0)
	var bottom_lit := false
	for age in [0.3, 0.5, 0.7]:
		var grid := l.frame(age, [])
		for x in 8:
			bottom_lit = bottom_lit or grid[x].get_luminance() > 0.08
	check(bottom_lit and l.frame(2.0, []).all(func(c): return c.get_luminance() < 0.05), "the drip runs down and off the grid")
	l.effects_on = false
	l.hit(Vector2i(4, 4), 0.0)
	check(l.frame(0.3, []).filter(func(c): return c.get_luminance() > 0.08).size() == 0, "effects can be switched off")


func test_led_messages() -> void:
	check(LedOut.detect(PackedStringArray(["LPMiniMK3 MIDI", "MIDIIN2 (LPMiniMK3 MIDI)"]))["device"] == 0x0D,
		"Launchpad Mini MK3 found by its port name")
	check(LedOut.detect(PackedStringArray(["Launchpad Mini"]))["protocol"] == "palette", "older Launchpads use the palette")
	check(LedOut.detect(PackedStringArray(["Nitro Max"])).is_empty(), "drum kits get no lights")
	var msg := LedOut.rgb_message(0x0D, [[Vector2i(0, 0), Vector3i(127, 0, 0)], [Vector2i(7, 7), Vector3i(0, 64, 127)]])
	check(msg == PackedByteArray([0xF0, 0x00, 0x20, 0x29, 0x02, 0x0D, 0x03, 0x03, 11, 127, 0, 0, 0x03, 88, 0, 64, 127, 0xF7]),
		"RGB SysEx for the bottom-left and top-right pads")
	check(LedOut.level(0.0) == 0 and LedOut.level(1.0) == 127 and LedOut.level(0.5) < 64, "LED levels follow a gamma curve")
	check(LedOut.nearest_palette(Color(1, 0, 0)) == 5 and LedOut.nearest_palette(Color(0, 0, 0)) == 0,
		"palette fallback picks red, and off for black")
	# Phones: the MIDI plugin sends the same messages.
	var plugin = FakeMidi.new()
	var led = LedOut.new()
	check(led.start([], PackedStringArray(["LPMiniMK3 MIDI"]), plugin) and led.active(), "on a phone the plugin lights the pads")
	check(plugin.sent.size() == 1 and plugin.sent[0][0] == "LPMiniMK3|Launchpad Mini MK3"
		and plugin.sent[0][1] == PackedByteArray([0xF0, 0x00, 0x20, 0x29, 0x02, 0x0D, 0x0E, 0x01, 0xF7]),
		"Programmer mode first, to the Launchpad by name")
	var grid := []
	for i in 64:
		grid.append(Color.BLACK)
	grid[0] = Color(1, 0, 0)
	led.set("_last_send", 0)  # past the 30-a-second limit
	led.show(grid)
	var last: PackedByteArray = plugin.sent[-1][1]
	check(last[6] == 0x03 and last[8] == 11 and last[9] == 127, "a pad's colour goes out through the plugin (%s)" % [last])
	var before: int = plugin.sent.size()
	led.follow([], PackedStringArray(["LPMiniMK3 MIDI", "Nitro Max"]), plugin)
	check(plugin.sent.size() == before, "another instrument coming doesn't start the lights again")
	led.follow([], PackedStringArray(["Nitro Max"]), plugin)
	led.follow([], PackedStringArray(["LPMiniMK3 MIDI", "Nitro Max"]), plugin)
	check(led.active() and plugin.sent[-1][1][6] == 0x0E and plugin.sent[-1][1][7] == 0x01, "a Launchpad plugged in again gets Programmer mode again")
	led.stop()
	check(not led.active() and plugin.sent[-1][1][6] == 0x0E, "stopping sends Live mode back")
	led.free()
	plugin.free()


func test_pad_combos() -> void:
	var kit := {"sounds": [{"id": "drums-00", "label": "Kick", "pad": [0, 0], "color": "#ff8a3d"},
			{"id": "bass-01", "label": "E1", "pad": [2, 0], "color": "#3fc1ff"}],
		"notes": [{"t": 1.0, "pad": "drums-00", "diff": 1}, {"t": 1.01, "pad": "bass-01", "diff": 3},
			{"t": 2.0, "pad": "drums-00", "diff": 1}]}
	var song := {"id": "p", "folder": "", "origin": "library", "chart": {"song": {"title": "P", "durationSec": 4.0},
		"key": {"tonic": "E", "mode": "minor"}, "tracks": {}, "pads": kit}}
	var easy: Array = Targets.build(song, "pads", 1)["targets"]
	var hard: Array = Targets.build(song, "pads", 3)["targets"]
	check(easy.size() == 2 and easy[0]["parts"].size() == 1, "Easy: the kick alone")
	check(hard.size() == 2 and hard[0]["parts"].size() == 2 and hard[0]["label"] == "Kick + E1",
		"Hard: kick and bass together are one combination")
	var judge := Judge.new(hard)
	judge.pad("drums-00", 1.0)
	check(hard[0]["state"] == "pending", "half a combination isn't a hit yet")
	judge.pad("bass-01", 1.02)
	check(hard[0]["state"] == "hit", "the combination completes when both pads are down")


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func test_safe_files() -> void:
	## Whatever happens while something is being saved, and whatever a file has come to, as little as can be is lost.
	var path := "user://test_safe.json"
	var good := func(v: Variant) -> bool: return typeof(v) == TYPE_DICTIONARY
	var clear := func() -> void:
		for f in DirAccess.get_files_at("user://"):
			if f.begins_with("test_safe"):
				DirAccess.remove_absolute("user://".path_join(f))
		SafeFile.trouble = []
	clear.call()
	check(SafeFile.read_json(path, good) == null and SafeFile.trouble.is_empty(), "nothing there is nothing wrong")
	check(SafeFile.write(path, '{"n": 1}', true) and SafeFile.write(path, '{"n": 2}', true), "saved twice")
	check(SafeFile.read_json(path, good)["n"] == 2.0 and FileAccess.get_file_as_string(path + ".bak") == '{"n": 1}' and not FileAccess.file_exists(path + ".new"),
		"the latest counts, the one before is kept")
	SafeFile.full_disk = true
	check(not SafeFile.write(path, '{"n": 3}', true) and SafeFile.unsaved == "test_safe.json" and not FileAccess.file_exists(path + ".new"), "a full disk is noticed")
	SafeFile.full_disk = false
	SafeFile.unsaved = ""
	check(SafeFile.read_json(path, good)["n"] == 2.0, "...and costs nothing")
	_write(path + ".new", '{"n": 4')
	check(SafeFile.read_json(path, good)["n"] == 2.0 and SafeFile.trouble.is_empty(), "cut off while writing: the old one is still whole")
	_write(path + ".new", '{"n": 4}')
	DirAccess.remove_absolute(path)
	check(SafeFile.read_json(path, good)["n"] == 4.0 and FileAccess.file_exists(path) and SafeFile.trouble.is_empty(), "cut off between the two moves: the new one takes its place")
	_write(path, '{"n": 5, "m')
	check(SafeFile.read_json(path, good)["n"] == 1.0 and SafeFile.trouble.size() == 1 and SafeFile.trouble[0]["back"], "a damaged file: the one before is back")
	check(good.call(JSON.parse_string(FileAccess.get_file_as_string(path))) and SafeFile.trouble[0]["kept"].begins_with("test_safe.damaged-"), "and the damaged one set aside")
	clear.call()
	_write(path, "\u0000\u0000\u0000")
	check(SafeFile.read_json(path, good) == null and not SafeFile.trouble[0]["back"] and not FileAccess.file_exists(path), "damaged with no copy: told, and not written over")
	check("scores" in load("res://scripts/main.gd").trouble_text([{"file": "scores.json", "back": false, "kept": "x"}]), "in words")
	clear.call()
	# High contrast: the quieter colours brighten, and come back.
	var D := load("res://scripts/draw.gd")
	D.set_contrast(true)
	var bright: Color = D.MUTED
	D.set_contrast(false)
	check(bright.get_luminance() > D.MUTED_USUAL.get_luminance() + 0.15 and D.MUTED == D.MUTED_USUAL and D.LINE == D.LINE_USUAL
		and D.MULTIPLIER_COLORS[0] == D.MUTED_USUAL, "high contrast brightens the quieter words and edges, and comes back")
	# The computer-keyboard instrument leaves shortcuts alone (Ctrl+Z is Undo, not a drum and a Z).
	var hub: Node = load("res://scripts/input_hub.gd").new()
	hub.keyboard_enabled = true
	hub.keyboard_mode = "drums"
	var heard := []
	hub.note.connect(func(a, b, c, d = "", e = 0): heard.append(a))
	root.add_child(hub)
	var press := InputEventKey.new()
	press.keycode = KEY_Z
	press.pressed = true
	press.ctrl_pressed = true
	hub._input(press)
	var with_ctrl := heard.size()
	press.ctrl_pressed = false
	hub._input(press)
	check(with_ctrl == 0 and heard.size() == (1 if hub.handles_key(KEY_Z) else 0), "a key with Ctrl is a shortcut, not a note")
	hub.queue_free()
	# Which songs the listed list shows.
	var Library := load("res://scripts/screens/library.gd")
	var now_s := int(Time.get_unix_time_from_system())
	var listed := {"id": "x"}
	check(Library.shows("all", listed, false, false, 0, 0.0) and Library.shows("favourites", listed, true, false, 0, 0.0)
		and not Library.shows("favourites", listed, false, false, 0, 3.0), "favourites, or everything")
	check(Library.shows("mine", listed, false, false, 0, 2.0) and not Library.shows("mine", listed, false, false, 0, 0.0), "a listed with a part for the instrument")
	check(Library.shows("new", listed, false, false, 0, 2.0) and not Library.shows("new", listed, false, true, 0, 2.0)
		and not Library.shows("new", listed, false, false, 0, 0.0), "a listed not played yet on this instrument, that has a part")
	check(Library.shows("easy", listed, false, false, 0, 2.4) and not Library.shows("easy", listed, false, false, 0, 2.5)
		and not Library.shows("easy", listed, false, false, 0, 0.0), "easy: 2 dots or fewer, as shown")
	check(Library.shows("hard", listed, false, false, 0, 3.5) and not Library.shows("hard", listed, false, false, 0, 3.4), "a challenge: 4 dots or more, as shown")
	check(Library.shows("recent", listed, false, false, now_s - 86400, 0.0) and not Library.shows("recent", listed, false, false, now_s - 8 * 86400, 0.0)
		and not Library.shows("recent", listed, false, false, 0, 0.0), "added this week")
	var Index := load("res://scripts/song_index.gd")
	check(Index.added("my-song-1734700000", {"stamp": 1766000000, "first": 1765000000}) == 1734700000
		and Index.added("my-song", {"stamp": 1766000000, "first": 1765000000}) == 1765000000
		and Index.added("my-song", {"stamp": 1766000000}) == 1766000000 and Index.added("tour-2023", {"stamp": 5}) == 5,
		"a song came when its folder says, or when the index first saw it; not when its chart last changed")
	var Settings := load("res://scripts/settings.gd")
	var older: RefCounted = Settings.new()
	older.persist = false
	older.take({"favourites_only": true})
	check(older.data["library_show"] == "favourites", "favourites switched on before still show only favourites")
	# The song analyser as a download: the builds for this computer, the one for its graphics card first.
	var Fetch := load("res://scripts/engine_download.gd")
	var manifest_here := {"builds": [{"platform": "windows-x64", "gpu": "", "file": "a.zip", "size": 10, "sha256": "aa"},
		{"platform": "windows-x64", "gpu": "nvidia", "file": "b.zip", "size": 30, "sha256": "bb"},
		{"platform": "linux-x64", "gpu": "", "file": "c.zip", "size": 10, "sha256": "cc"},
		{"platform": "windows-x64", "gpu": "", "file": "../evil.zip", "size": 1, "sha256": "dd"}, {"platform": "windows-x64"}]}
	check(Fetch.choose(manifest_here, "windows-x64", "nvidia").map(func(b): return b["file"]) == ["b.zip", "a.zip"]
		and Fetch.choose(manifest_here, "windows-x64", "").map(func(b): return b["file"]) == ["a.zip"]
		and Fetch.choose(manifest_here, "macos", "").is_empty() and Fetch.choose("not a manifest", "windows-x64", "").is_empty(),
		"the analyser's download: this computer's builds, the graphics card's first, nothing that could land elsewhere")
	var gpu_build := func(changes: Dictionary) -> Dictionary:
		var b := {"platform": "windows-x64", "gpu": "nvidia", "file": "g.zip", "size": 100, "sha256": "aa",
			"terms": {"file": "nvidia-terms.txt", "size": 5, "sha256": "tt"},
			"also": [{"name": "nvidia-x 1.0", "url": "https://files.pythonhosted.org/packages/ab/x-1.0-win_amd64.whl", "size": 40, "sha256": "bb"},
				{"name": "nvidia-y 1.0", "url": "https://files.pythonhosted.org/packages/cd/y-1.0-win_amd64.whl", "size": 7, "sha256": "cc"}]}
		b.merge(changes, true)
		return b
	var offers := func(b: Dictionary) -> bool: return Fetch.choose({"builds": [b]}, "windows-x64", "nvidia").size() == 1
	var elsewhere: Dictionary = gpu_build.call({})
	elsewhere["also"][1]["url"] = "https://example.com/y-1.0-win_amd64.whl"
	var no_terms: Dictionary = gpu_build.call({})
	no_terms.erase("terms")
	check(offers.call(gpu_build.call({})) and Fetch.size_of(gpu_build.call({})) == 147 and not offers.call(elsewhere) and not offers.call(no_terms)
		and not offers.call(gpu_build.call({"terms": {"file": "../t.txt", "size": 5, "sha256": "tt"}})) and not offers.call(gpu_build.call({"also": "x"})),
		"NVIDIA's packages: only from pypi.org's files, and never without its terms")
	check(Fetch.where_it_goes("nvidia/cu13/bin/x86_64/cublas64_13.dll") == "_internal/nvidia/cu13/bin/x86_64/cublas64_13.dll"
		and Fetch.where_it_goes("nvidia/cu13/lib/libcublas.so.13") == "_internal/nvidia/cu13/lib/libcublas.so.13"
		and Fetch.where_it_goes("nvidia_cublas-13.4.1.3.dist-info/licenses/License.txt") == "_internal/nvidia/licences/nvidia_cublas-13.4.1.3/License.txt"
		and Fetch.where_it_goes("nvidia/cusparselt/LICENSE.txt") == "_internal/nvidia/cusparselt/LICENSE.txt"
		and Fetch.where_it_goes("nvidia/cu13/include/cublas.h") == "" and Fetch.where_it_goes("nvidia_cublas-13.4.1.3.dist-info/RECORD") == ""
		and Fetch.where_it_goes("evil.dll") == "", "...their libraries and licences are put in place, the rest left")
	var fetched := OS.get_user_data_dir().path_join("unpack-check-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(fetched)
	var packer := ZIPPacker.new()
	packer.open(fetched.path_join("a.zip"))
	for name in ["riffline-engine", "ffmpeg/bin/ffmpeg", "models/weights.bin"]:
		packer.start_file(name)
		packer.write_file(name.to_utf8_buffer())
		packer.close_file()
	packer.close()
	var went: String = Fetch._unpack(fetched.path_join("a.zip"), fetched.path_join("new"), false)
	var may_run := func(name: String) -> bool:
		return FileAccess.get_unix_permissions(fetched.path_join("new").path_join(name)) & FileAccess.UNIX_EXECUTE_OWNER != 0
	check(went == "" and FileAccess.get_file_as_string(fetched.path_join("new/ffmpeg/bin/ffmpeg")) == "ffmpeg/bin/ffmpeg", "a download is unpacked")
	if OS.get_name() != "Windows":
		check(may_run.call("riffline-engine") and may_run.call("ffmpeg/bin/ffmpeg") and not may_run.call("models/weights.bin"),
			"...and its programs may be run (Linux and macOS ask)")
	Fetch._remove_tree(fetched)

	# The window opens where it was, if that's still on a screen.
	var Main := load("res://scripts/main.gd")
	var screens := [Rect2(0, 0, 1920, 1040), Rect2(1920, 0, 2560, 1400)]
	check(Main.place_fits([100, 80, 1280, 760, 0], screens) and Main.place_fits([2100, 50, 1280, 760, 1], screens), "a window place on a screen is used")
	var laptop := [Rect2(0, 0, 1920, 1040)]
	check(Main.on_screen([100, 80, 1280, 760, 0], laptop) == Rect2(100, 80, 1280, 760) and Main.on_screen([100, 100, 2200, 1200, 0], laptop) == Rect2(0, 0, 1920, 1040)
		and Main.on_screen([1000, 500, 1280, 760, 0], laptop) == Rect2(640, 280, 1280, 760),
		"...no larger than that screen, and all of it on it (a larger screen unplugged since)")
	var Folders := load("res://scripts/song_folders.gd")
	var far_song := {"chart": {"song": {"title": "夜明けの歌", "artist": "Группа"}}}
	check(Folders.folder_name(far_song) == "группа-夜明けの歌" and Folders.folder_name(far_song, false) == "song",
		"a song copied out gets a folder name in its own alphabet (in the library, plain letters: it's the song's id)")
	check(not Main.place_fits([4600, 50, 1280, 760, 0], screens) and not Main.place_fits([100, -600, 1280, 760, 0], screens),
		"one off every screen (a screen unplugged since) isn't")
	check(not Main.place_fits([100, 80, 120, 90, 0], screens) and not Main.place_fits([], screens), "nor one too small, or none")
	# Menus in a language Barlow hasn't the letters for come out in the game's own Noto Sans, as heavy as the Barlow they
	# stand in for; in a language in Latin letters nothing changes (a fallback font makes every line as tall as it is).
	var Look := load("res://scripts/draw.gd")
	var noto := {}
	for font_path in Look.fallback_paths():
		noto[font_path] = load(font_path)
	var ts := TextServerManager.get_primary_interface()
	var from_fonts := func(font: Font, said: String) -> Array:  # [fonts used, letters missing]
		var line := TextLine.new()
		line.add_string(said, font, 24)
		var used := {}
		var missing := 0
		for g in ts.shaped_text_get_glyphs(line.get_rid()):
			if not RID(g["font_rid"]).is_valid() or int(g["index"]) == 0:
				missing += 1
			else:
				used[ts.font_get_name(g["font_rid"])] = true
		return [used.keys(), missing]
	var alphabets := {"ru": ["Ночная дорога", "Noto Sans"], "el": ["Νυχτερινός δρόμος", "Noto Sans"], "ja": ["夜明けの歌", "Noto Sans JP"],
		"ko": ["밤길의 노래", "Noto Sans KR"], "zh": ["夜晚的路", "Noto Sans SC"], "zh_TW": ["夜晚的路", "Noto Sans TC"],
		"ar": ["طريق الليل", "Noto Sans Arabic"], "he": ["דרך הלילה", "Noto Sans Hebrew"], "hi": ["रात की सड़क", "Noto Sans Devanagari"],
		"th": ["ถนนยามค่ำคืน", "Noto Sans Thai"]}
	var wrong := []
	for language in alphabets:
		Look.set_fallbacks(noto, language)
		for font in [Look.FONT_REGULAR, Look.FONT_DISPLAY]:
			var got: Array = from_fonts.call(font, alphabets[language][0])
			var want: String = alphabets[language][1]
			if got[1] > 0 or not got[0].any(func(n): return n == want or n.begins_with(want + " ") and not n.trim_prefix(want + " ") in ["JP", "KR", "SC", "TC", "Arabic", "Hebrew", "Devanagari", "Thai"]):
				wrong.append("%s %s" % [language, got])
	check(wrong.is_empty(), "menus in other alphabets: the game's own fonts, nothing missing: %s" % [wrong])
	var wide := func(font: Font) -> float:
		var line := TextLine.new()
		line.add_string("НАСТРОЙКИ", font, 40)
		return line.get_size().x
	Look.set_fallbacks(noto, "ru")
	check(wide.call(Look.FONT_BOLD) > wide.call(Look.FONT_REGULAR) * 1.03 and wide.call(Look.FONT_CONDENSED) < wide.call(Look.FONT_BOLD) * 0.92,
		"...as heavy and as narrow as the Barlow they stand in for")
	var regular: FontFile = Look.FONT_REGULAR
	var tall_before: float = regular.get_height(24)
	Look.set_fallbacks(noto, "es")
	check(regular.fallbacks.is_empty() and regular.get_height(24) < tall_before and Look.fonts_for("en").is_empty() and Look.fonts_for("pt_BR").is_empty(),
		"...and in Latin letters nothing is added (lines stay as tall as Barlow's)")

	var symbols: FontFile = load(Look.SYMBOLS)
	check(Array("◀▶⚠".split("")).all(func(c): return symbols.has_char(c.unicode_at(0))) and symbols.get_height(24) <= regular.get_height(24) + 1.0,
		"the symbols an iPad has only as emoji come with the game, and make no line taller")
	var shade := Control.new()
	var on_it := Control.new()
	load("res://scripts/ui.gd").to_the_edges(shade, on_it, Vector4(10, 0, 20, 15))
	check([shade.offset_left, shade.offset_right, shade.offset_bottom] == [-10.0, 20.0, 15.0] and
		[on_it.offset_left, on_it.offset_right, on_it.offset_bottom] == [10.0, -20.0, -15.0], "a shade reaches the display's edges, what's on it doesn't")
	shade.free()
	on_it.free()
	var near: Array = load("res://scripts/song_share.gd").Finder.neighbours(["192.168.1.20", "192.168.1.21", "10.0.0.5"])
	check(near.size() == 252 + 253 and "192.168.1.1" in near and "10.0.0.254" in near and not "192.168.1.20" in near and not "192.168.1.255" in near,
		"an iPad asks every other address of its own networks for a computer, once each")
	var places := [{"name": "en0", "addresses": ["fe80::1", "192.168.1.20"]}, {"name": "pdp_ip0", "addresses": ["10.44.3.2"]}, {"name": "bridge100", "addresses": ["172.20.10.1"]}]
	check(load("res://scripts/song_share.gd").Finder.at_home(["192.168.1.20", "10.44.3.2", "172.20.10.1"], places) == ["192.168.1.20", "172.20.10.1"],
		"...but nobody on an iPhone's mobile network")
	var SoundDelay := load("res://scripts/sound_delay.gd")
	check(SoundDelay.output() == AudioServer.get_output_latency() and SoundDelay.input() == AudioServer.get_output_latency(),
		"how late sound is: Godot's own word for it, except on iPhones and iPads")

	# Note cues: what's coming, a little before it comes.
	var Cues := load("res://scripts/note_cues.gd")
	var every_half := []
	for i in 13:
		every_half.append(i * 0.5)
	var drum_notes: Array = Cues.notes_of([{"t": 2.0, "d": 0.0, "parts": [{"lane": "hihat"}], "open": true},
		{"t": 1.0, "d": 0.0, "parts": [{"lane": "kick"}]}, {"t": 1.01, "d": 0.0, "parts": [{"lane": "hihat"}]}], "drums")
	check(drum_notes.map(func(n): return n["parts"]) == [["kick"], ["hihat"], ["hihat-open"]], "cues: the notes in time order, an open hi-hat its own")
	var drum_cues: Array = Cues.cues(drum_notes, every_half, 0.5, "drums")
	check(drum_cues.size() == 2 and is_equal_approx(drum_cues[0][0], 0.75) and drum_cues[0][1] == ["hihat", "kick"],
		"drums hit together are one cue, half a beat early: %s" % [drum_cues])
	check(is_equal_approx(drum_cues[1][0], 1.75) and is_equal_approx(drum_cues[1][2], 0.26), "an open hi-hat rings longer than a closed one")
	var slower: Array = every_half.slice(0, 5) + [3.0, 4.0, 5.0]
	check(is_equal_approx(Cues.cues([{"t": 3.5, "parts": [60]}], slower, 1.0, "keys")[0][0], 2.5), "a beat early is a beat of the tempo there")
	check(Cues.cues([{"t": 0.1, "parts": [60]}], every_half, 0.5, "keys").is_empty(), "a cue that would come before the song begins is left out")
	var quick: Array = Cues.cues([{"t": 2.0, "parts": [64]}, {"t": 2.125, "parts": [65]}, {"t": 2.25, "parts": [60, 64, 67]}], every_half, 0.25, "keys")
	check(quick.map(func(c): return snappedf(c[2], 0.01)) == [0.12, 0.12, 0.16] and quick[2][1] == [60, 64, 67],
		"each cue ends before the next; a chord is one: %s" % [quick])
	var sung: Array = Cues.notes_of([{"t": 1.0, "d": 0.5, "kind": "sung", "parts": [{"midi": 62}]},
		{"t": 1.6, "d": 0.5, "kind": "sung", "parts": [{"midi": 64}]}, {"t": 3.0, "d": 0.5, "kind": "sung", "parts": [{"midi": 67}]},
		{"t": 5.0, "d": 0.4, "kind": "spoken", "parts": [{"spoken": true}]}], "vocals")
	check(sung == [{"t": 1.0, "parts": [62]}, {"t": 3.0, "parts": [67]}, {"t": 5.0, "parts": [0]}], "a singer is cued the first note of each line: %s" % [sung])
	check(Cues.pitch_of(28, "bass") == 52 and Cues.pitch_of(40, "guitar") == 52 and Cues.pitch_of(108, "keys") == 96
		and Cues.pitch_of(45, "vocals") == 57 and Cues.pitch_of(0, "vocals") == Cues.SPOKEN, "low notes are cued where small loudspeakers play them, high ones lower")
	var kit_pans := {"hihat": -0.5, "kick": 0.0}
	var wav: AudioStreamWAV = Cues.track([[0.5, ["hihat"], 0.16], [1.0, ["kick"], 0.16]], "drums", kit_pans)
	var data := wav.data
	var first := -1
	for f in data.size() / 4:
		if data.decode_s16(f * 4) != 0 or data.decode_s16(f * 4 + 2) != 0:
			first = f
			break
	var sides := func(from: float):
		var l := 0.0
		var r := 0.0
		for f in range(int(from * Cues.RATE), int((from + 0.05) * Cues.RATE)):
			l += absf(data.decode_s16(f * 4))
			r += absf(data.decode_s16(f * 4 + 2))
		return [l, r]
	var hat: Array = sides.call(0.5)
	var kick: Array = sides.call(1.0)
	check(wav.stereo and wav.mix_rate == Cues.RATE and first - roundi(0.5 * Cues.RATE) in [0, 1] and data.size() == (roundi(1.0 * Cues.RATE) + int(0.16 * Cues.RATE)) * 4,
		"the cues as one stereo track, each at its time")
	check(hat[0] > 1.4 * hat[1] and absf(kick[0] - kick[1]) < 0.05 * kick[0], "a drum is heard from where it sits on the kit (%s, %s)" % [hat, kick])
	check(Cues.pans(true)["hihat"] > 0.3 and Cues.pans(false)["hihat"] < -0.3, "on a left-handed kit, from the other side")
	var loudest := func(pcm: PackedByteArray) -> int:
		var most := 0
		for f in pcm.size() / 2:
			most = maxi(most, absi(pcm.decode_s16(f * 2)))
		return most
	var one_note: int = loudest.call(Cues.sound([40], 0.16, "guitar", {}))
	var open_e: int = loudest.call(Cues.sound([40, 47, 52, 56, 59, 64], 0.16, "guitar", {}))
	var big: int = loudest.call(Cues.sound([36, 43, 48, 52, 55, 60, 64, 67], 0.16, "keys", {}))
	check(open_e <= one_note * 1.05 and big <= one_note * 1.05 and open_e > one_note * 0.8 and open_e < int(Cues.PEAK),
		"a chord's cue is about as loud as one note's, and nothing is cut off (%d, %d, %d)" % [one_note, open_e, big])

	# What a review of the batches before found.
	var half_beats := []
	for i in 33:
		half_beats.append(i * 0.5)
	var chords_part := {"notes": [{"t": 1.0, "d": 0.4, "midi": 60}],
		"chords": [{"t": 0.0, "d": 2.0, "name": "C"}, {"t": 4.0, "d": 2.0, "name": "F"}]}
	Passage.silence(chords_part, half_beats, 0.5, 2.0)
	check(chords_part["notes"].is_empty() and Songs.strummed(chords_part).is_empty(),
		"emptying the bars with a part's last notes doesn't have every chord in the song played")
	var power := {"notes": [{"t": 1.0, "d": 0.5, "midi": 40, "string": 0}, {"t": 1.0, "d": 0.5, "midi": 47, "string": 1},
		{"t": 1.0, "d": 0.5, "midi": 52, "string": 2}]}
	var moved_down: int = Passage.by_octaves(power, half_beats, 0.5, 2.0, -1, [40, 45, 50, 55, 59, 64])
	check(moved_down == 0 and power["notes"].map(func(n): return int(n["midi"])) == [40, 47, 52],
		"an octave lower moves a chord whole or not at all (no two notes on one string)")
	var full := {"notes": range(6).map(func(i): return {"t": 1.0, "d": 0.5, "midi": [40, 45, 50, 55, 59, 64][i] + 11, "string": i, "fret": 11})}
	var stayed: Array = full["notes"].duplicate(true)
	check(Passage.by_octaves(full, half_beats, 0.5, 2.0, 1, [40, 45, 50, 55, 59, 64]) in [0, 6] and (full["notes"] == stayed
		or full["notes"].map(func(n): return int(n["midi"]) - 12) == stayed.map(func(n): return int(n["midi"]))),
		"...up either, when there's no string for one of its notes")
	var feet := {"notes": [{"t": 1.0, "d": 0.0, "piece": "hihat", "midi": 42}, {"t": 1.5, "d": 0.0, "piece": "hihat-pedal", "midi": 44}]}
	Passage.change_piece(feet, half_beats, 0.5, 2.0, "hihat", "ride", 51)
	check(feet["notes"].map(func(n): return n["piece"]) == ["ride", "hihat-pedal"], "every hi-hat to the ride leaves the foot's alone")
	var Lines := load("res://scripts/lyrics.gd")
	check(Lines.right_to_left("“שלום עולם”") and Lines.right_to_left("♪ שיר") and Lines.right_to_left("…حبيبي") and not Lines.right_to_left("♪ song"),
		"a line's direction goes by its letters, not quotes, ♪ or dots")
	check(Lines.visual_order(["אני", "אומר", "hello", "world", "לך"], true) == [4, 2, 3, 1, 0]
		and Lines.visual_order(["I", "said", "שלום", "עולם", "today"], false) == [0, 1, 3, 2, 4],
		"a phrase in the other direction keeps its own order")
	check(Targets._words_on([{"t": 1.0, "text": "夜"}, {"t": 1.1, "text": "明"}, {"t": 1.2, "text": "け"}], {"t": 1.0, "d": 0.5}) == "夜明け",
		"Japanese words on a note without spaces between them")
	var Delays := load("res://scripts/calibration.gd")
	var found_here := {"input_delay": {"guitar": 250.0}, "input_delay_found": {"guitar": 250.0}, "input_delay_detail": {}}
	var set_here := {"input_delay": {"guitar": 120.0}, "input_delay_found": {"guitar": Delays.BY_HAND}, "input_delay_detail": {}}
	check(Delays.set_aside(found_here, "guitar") and found_here["input_delay"]["guitar"] == 0.0 and not found_here["input_delay_found"].has("guitar")
		and not Delays.set_aside(set_here, "guitar") and set_here["input_delay"]["guitar"] == 120.0,
		"no loudspeakers: a delay found beside them is set aside, one the player set stays")

	# Scores, settings.
	var Scores := load("res://scripts/scores.gd")
	var kept: RefCounted = Scores.new()
	kept.path = path
	for i in 4:
		kept.add_practice(10.0, "2026-12-2%d" % i)
	check(not FileAccess.file_exists(path) and kept._due, "asked four times in a row, the scores are saved once, a moment later")
	kept.write_now()
	var again: RefCounted = Scores.new()
	again.path = path
	again.load_file()
	check(again.data["days"].size() == 4 and not kept._due, "...or at once, when the game closes")
	clear.call()
	var saved: Dictionary = Shape.fit(Scores.FORM, {"bests": {"a|drums|1": {"score": 5.0, "accuracy": 0.5}, "b|drums|1": {"score": "many"}, "c": null}, "favourites": [],
		"history": {"a|drums": [{"when": 1.0, "acc": 0.5}, 7.0, {"when": 2.0}]}, "days": {"2026-12-20": "long"}})
	check(saved["bests"].keys() == ["a|drums|1"] and saved["bests"]["a|drums|1"]["plays"] == 1 and saved["favourites"] == {} and saved["history"]["a|drums"].size() == 1
		and saved["days"].is_empty() and saved["trouble"] == {}, "of damaged scores, what can be used")
	var s: RefCounted = load("res://scripts/settings.gd").new()
	s.take({"ui_scale": 40.0, "play_as": "kazoo", "difficulty": 99.0, "volume": {"music": "loud", "click": 0.3, "horn": 1.0}, "fullscreen": "yes", "drum_map": {"kick": [], "snare": [38.0, "x"]},
		"pad_colors": {"hit": "reddish"}, "seen_hint": {"keys": true, "bass": 3.0}, "note_speed": 1.4, "keyboard_size": 60.0})
	check(s.data["ui_scale"] == 1.5 and s.data["play_as"] == "drums" and s.data["difficulty"] == 4 and s.data["volume"] == {"master": 1.0, "music": 1.0, "click": 0.3, "effects": 0.9}
		and s.data["fullscreen"] == false and s.data["note_speed"] == 1.4 and s.data["keyboard_size"] == 61, "settings that make no sense are as they come; the others count")
	check(s.data["drum_map"]["kick"] == [36, 35] and s.data["drum_map"]["snare"] == [38.0] and s.data["pad_colors"]["hit"] == "ffffff" and s.data["seen_hint"] == {"keys": true}, "...in lists, too")
	# Songs. A healthy chart stays exactly as it is.
	var healthy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://songs/demo/chart.json"))
	healthy["tracks"]["guitar"]["tuning"].merge({"capo": 3.0, "named": [40.0, 45.0, 50.0, 55.0, 59.0, 64.0]}, true)
	healthy["tracks"]["bass"]["notes"][0].merge({"tech": "bend", "bend": 1.5, "own": true}, true)
	healthy["tracks"]["vocals"]["notes"][0].merge({"vib": 0.4, "from": -1.0, "to": 2.0}, true)
	healthy["unknown"] = {"a": 1.0}
	var mended := healthy.duplicate(true)
	check(load("res://scripts/chart_shape.gd").mend(mended) and JSON.stringify(mended) == JSON.stringify(healthy.merged({"version": 1}, true)), "nothing is mended that isn't broken")
	var library := "user://test_safe_songs"
	var folder := library.path_join("mine-123")
	_rmtree(ProjectSettings.globalize_path(library))
	var chart: Dictionary = Songs.load_song("res://songs/demo", "builtin")["chart"].duplicate(true)
	chart["song"]["title"] = "Mine"
	DirAccess.make_dir_recursive_absolute(folder)
	check(Songs.write_chart(folder, chart) and Songs.write_chart(folder, chart), "a song, saved twice")
	chart["tracks"]["drums"]["notes"][3] = {"t": "soon"}
	chart["tracks"]["bass"]["notes"][0]["t"] = 1e6
	chart["tracks"]["bass"]["notes"][5].erase("fret")
	chart["tracks"]["bass"]["notes"][6]["string"] = 9
	chart["tempo"].erase("beats")
	chart["tracks"]["keys"] = 7
	_write(folder.path_join("chart.json"), JSON.stringify(chart))
	var song := Songs.load_song(folder, "library")
	check(song["chart"]["tracks"]["drums"]["notes"].size() == 160 and song["chart"]["tempo"]["beats"].size() > 60 and not song["chart"]["tracks"].has("keys")
		and song["chart"]["tracks"]["bass"]["notes"].all(func(n): return n.has("fret") and n["string"] < 4)
		and SafeFile.trouble.is_empty(), "a chart with mistakes in it is used without them: %s" % [[song["chart"]["tracks"]["drums"]["notes"].size(), song["chart"]["tempo"]["beats"].size(), song["chart"]["tracks"].keys(), SafeFile.trouble]])
	_write(folder.path_join("chart.json"), "{")
	song = Songs.load_song(folder, "library")
	check(Songs.title(song) == "Mine" and SafeFile.trouble.size() == 1 and SafeFile.trouble[0]["back"] and not SafeFile.trouble[0]["original"], "one that can't be read: as it was saved before")
	SafeFile.trouble = []
	for f in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(f))
	_write(folder.path_join("chart.json"), "{")
	_write(folder.path_join("chart.original.json"), FileAccess.get_file_as_string("res://songs/demo/chart.json"))
	check(not Songs.load_song(folder, "library").is_empty() and SafeFile.trouble[0]["original"] and FileAccess.file_exists(folder.path_join("chart.json")), "or the analyser's version")
	_write(folder.path_join("chart.json"), JSON.stringify({"format": "riffline-chart", "version": 2.0}))
	SafeFile.trouble = []
	check(Songs.load_song(folder, "library").is_empty() and SafeFile.trouble.is_empty() and FileAccess.file_exists(folder.path_join("chart.json")), "one from a later Riffline is left alone")
	_rmtree(ProjectSettings.globalize_path(library))


func test_song_packs() -> void:
	var folder := "user://test_pack_song"
	var chart_text := FileAccess.get_file_as_string("res://songs/demo/chart.json")
	for name in ["chart.draft.json", "chart.json.bak", "chart.json", "mix.ogg", "stems/bass.ogg", "pads/drums-00.ogg", "background.png", "cover.jpg", "chart.original.json"]:
		_write(folder.path_join(name), chart_text if name.ends_with(".json") else "data")
	var song := {"id": "test_pack_song", "folder": folder, "origin": "library", "chart": {}}
	var bare := ProjectSettings.globalize_path("user://test_bare.riffline")
	var full := ProjectSettings.globalize_path("user://test_full.riffline")
	check(SongMedia.export_pack(song, bare, false) == "" and SongMedia.export_pack(song, full, true) == "", "packs export")
	var zip := ZIPReader.new()
	zip.open(bare)
	var bare_files := zip.get_files()
	zip.close()
	check("chart.json" in bare_files and "pads/drums-00.ogg" in bare_files and "background.png" in bare_files
		and not "mix.ogg" in bare_files and not "stems/bass.ogg" in bare_files and not "cover.jpg" in bare_files and not "chart.original.json" in bare_files
		and not "chart.draft.json" in bare_files and not "chart.json.bak" in bare_files,
		"a pack without audio keeps the chart, pads and background, but not the album's cover: %s" % [bare_files])
	zip.open(full)
	check("mix.ogg" in zip.get_files() and "stems/bass.ogg" in zip.get_files() and "cover.jpg" in zip.get_files(), "the audio is included only when asked")
	zip.close()
	var imported := SongMedia.import_pack(bare)
	check(imported["error"] == "" and imported["needs_audio"] and FileAccess.file_exists(String(imported["folder"]).path_join("pads/drums-00.ogg")),
		"importing a pack without audio asks for the song's audio")
	var evil := ProjectSettings.globalize_path("user://test_evil.riffline")
	var packer := ZIPPacker.new()
	packer.open(evil)
	var sly: Dictionary = JSON.parse_string(chart_text)
	sly["background"] = {"file": "../../scores.json", "kind": "image"}
	sly["audio"]["stems"]["bass"] = "C:/secret.ogg"
	for name in ["chart.json", "../escaped.txt", "C:\\escaped.txt"]:
		packer.start_file(name)
		packer.write_file((JSON.stringify(sly) if name == "chart.json" else "x").to_utf8_buffer())
		packer.close_file()
	packer.close()
	var result := SongMedia.import_pack(evil)
	check(not FileAccess.file_exists(Songs.library_dir().path_join("escaped.txt")) and result["error"] == "",
		"a pack can't write outside its song's folder")
	var caught: Dictionary = Songs.load_song(result["folder"], "library")["chart"]
	check(not caught.has("background") and not caught["audio"]["stems"].has("bass") and caught["audio"]["stems"].has("drums"),
		"nor name files outside it, which taking its background away would delete")
	for f in [bare, full, evil]:
		DirAccess.remove_absolute(f)
	for d in [folder, imported["folder"], result["folder"]]:
		_rmtree(ProjectSettings.globalize_path(d))


func _rmtree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for f in dir.get_files():
		DirAccess.remove_absolute(path.path_join(f))
	for d in dir.get_directories():
		_rmtree(path.path_join(d))
	DirAccess.remove_absolute(path)


func test_chord_timing() -> void:
	## Players spread a chord's notes over a few tens of ms: the chord counts from its first note.
	var chord := {"id": 0, "t": 1.0, "d": 0.5, "kind": "chord", "label": "C", "detail": "", "state": "pending",
		"judgement": "", "hit_time": 0.0, "pressed": {},
		"parts": [{"midi": 60, "string": -1, "fret": -1, "lane": ""}, {"midi": 64, "string": -1, "fret": -1, "lane": ""},
			{"midi": 67, "string": -1, "fret": -1, "lane": ""}]}
	var judge := Judge.new([chord])
	judge.note(60, 1.0)
	judge.note(64, 1.03)
	judge.note(67, 1.06)
	check(chord["state"] == "hit" and is_equal_approx(chord["hit_time"], 1.0) and chord["judgement"] == "perfect",
		"a chord rolled over 60 ms is judged from its first note (%.3f, %s)" % [chord["hit_time"], chord["judgement"]])


func test_fail_meter() -> void:
	var FailMeter := load("res://scripts/fail_meter.gd")
	for level in ["forgiving", "normal", "strict"]:
		var m = FailMeter.new(level)
		for i in 500:
			m.judged("good", i * 0.5)
		check(not m.failed and m.health == 1.0, "%s: all hits never fail and fill the meter" % level)
		var n := 0
		while not m.failed and n < 200:
			m.judged("miss", 250.0 + n)
			n += 1
		check(m.failed and m.failed_at == 250.0 + n - 1, "%s: a run of misses fails the song (after %d)" % [level, n])
		m.judged("perfect", 1000.0)
		check(m.failed and m.health == 0.0, "%s: nothing counts after failing" % level)
		m.reset()
		check(not m.failed and m.health == FailMeter.START, "%s: reset starts over" % level)
	# Each level's break-even hit rate: a steady 1-in-2 pattern survives Forgiving and fails Normal and Strict.
	for level in ["forgiving", "normal", "strict"]:
		var m = FailMeter.new(level)
		for i in 400:
			m.judged("great" if i % 2 == 0 else "miss", i)
		check(m.failed == (level != "forgiving"), "%s: half the notes %s" % [level, "fails" if m.failed else "gets through"])
	var two_thirds = FailMeter.new("normal")
	for i in 600:
		two_thirds.judged("perfect" if i % 3 != 0 else "miss", i)
	check(not two_thirds.failed, "normal: two notes in three get through")
	var strays = FailMeter.new("normal")
	for i in 40:
		strays.stray(i)
	check(strays.failed, "stray notes alone drain the meter")
	check(FailMeter.new("nonsense").level == "normal", "an unknown level falls back to Normal")


func test_one_attack_one_note() -> void:
	## A ringing bass note mustn't also tick off the next note of the same pitch.
	var make := func(id: int, t: float) -> Dictionary:
		return {"id": id, "t": t, "d": 0.1, "kind": "note", "label": "E", "detail": "", "state": "pending",
			"judgement": "", "hit_time": 0.0, "pressed": {},
			"parts": [{"midi": 40, "string": 3, "fret": 0, "lane": ""}]}
	var first: Dictionary = make.call(0, 1.0)
	var second: Dictionary = make.call(1, 1.12)
	var judge := Judge.new([first, second])
	var chroma := []
	chroma.resize(12)
	chroma.fill(0.0)
	for frame in 10:  # the same attack, heard over several frames
		judge.audio(1.0 + frame * 0.016, 1.0, 40.0, 0.95, chroma)
	check(first["state"] == "hit" and second["state"] == "pending", "one attack completes one note, not the next")
	judge.audio(1.13, 1.12, 40.0, 0.95, chroma)
	check(second["state"] == "hit" and is_equal_approx(second["hit_time"], 1.12), "the next attack completes the next note")


func test_calibration() -> void:
	var Calibration := load("res://scripts/calibration.gd")
	var Pitch := load("res://scripts/pitch.gd")
	check(Calibration.inputs("keys", Vector2i(36, 96)).size() == 61, "Tune asks for every key of a 61-key keyboard")
	check(Calibration.inputs("drums", Vector2i.ZERO).size() == 8, "Tune asks for every drum and cymbal")
	check(Calibration.inputs("pads", Vector2i.ZERO).size() == 64, "Tune asks for all 64 pads")
	check(Calibration.inputs("guitar", Vector2i.ZERO).size() == 6 and Calibration.inputs("bass", Vector2i.ZERO).size() == 4,
		"Tune asks for every open string")
	check(Calibration.pad_id(36) == "0,0" and Calibration.pad_id(11) == "0,0" and Calibration.pad_id(99) == "7,7",
		"pads are the same pad from the Drum layout or Programmer mode")
	check(Calibration.string_for_pitch("guitar", 38.0) == "string:40", "drop D still reads as the low E string")
	check(Calibration.string_for_pitch("guitar", 70.0) == "", "a note far from every open string isn't a reading")
	var readings := {"snare": [0.030, 0.032, 0.031, 0.029, 0.033], "kick": [0.042, 0.040, 0.044, 0.041, 0.043],
		"hihat": [0.030, 0.031, 0.300, 0.029, 0.030]}  # one wild reading: the median ignores it
	var r: Dictionary = Calibration.summarise(readings)
	check(r["delay_ms"] == 32.0 and r["detail"]["kick"] == 10.0 and r["detail"]["snare"] == -1.0
		and r["detail"]["hihat"] == -2.0 and r["count"] == 15, "Tune: the median delay, each drum's own difference (%s)" % [r])
	var settings := {"input_delay": {"drums": 32.0, "guitar": 20.0}, "input_delay_detail": {"drums": r["detail"],
		"guitar": {"string:40": 12.0, "string:45": 6.0, "string:64": 0.0}}}
	check(is_equal_approx(Calibration.delay_seconds(settings, "drums", "kick"), 0.042), "the kick's own delay is applied")
	check(is_equal_approx(Calibration.delay_seconds(settings, "drums", "ride"), 0.032), "an untuned drum gets the kit's delay")
	check(is_equal_approx(Calibration.audio_delay_seconds(settings, "guitar", 42.5), 0.029), "between two strings the delay follows the pitch")
	check(is_equal_approx(Calibration.audio_delay_seconds(settings, "guitar", 30.0), 0.032)
		and is_equal_approx(Calibration.audio_delay_seconds(settings, "guitar", 80.0), 0.020), "beyond the strings it holds the end values")
	check(is_equal_approx(Calibration.audio_delay_seconds(settings, "guitar", NAN), 0.020), "an unknown pitch gets the guitar's delay")
	var c_major := [1.0, 0.0, 0.1, 0.0, 0.8, 0.0, 0.05, 0.9, 0.0, 0.1, 0.0, 0.1]
	check(Pitch.chord_fit(c_major, [48, 52, 55]) >= Pitch.CHORD_FIT and Pitch.chord_fit(c_major, [49, 53, 56]) < Pitch.CHORD_FIT,
		"a chord's fit tells it from the one a semitone up")


func test_quality_of_life() -> void:
	var Scores := load("res://scripts/scores.gd")
	var TimingChart := load("res://scripts/timing_chart.gd")
	var Mixer := load("res://scripts/mixer.gd")
	var Library := load("res://scripts/screens/library.gd")
	var D := load("res://scripts/draw.gd")
	# Personal bests: the first run sets one, a worse run counts a play, a better one replaces it.
	var sc = Scores.new()
	sc.persist = false
	var first: Dictionary = sc.record("demo", "keys", 4, {"score": 5000, "best_streak": 20, "miss": 3}, 0.82)
	check(first["first"] and not first["new_best"], "the first run is recorded as the one to beat")
	var worse: Dictionary = sc.record("demo", "keys", 4, {"score": 4000, "best_streak": 12, "miss": 6}, 0.7)
	check(not worse["new_best"] and sc.best("demo", "keys", 4)["score"] == 5000 and sc.best("demo", "keys", 4)["plays"] == 2,
		"a worse run keeps the best and counts the play")
	var better: Dictionary = sc.record("demo", "keys", 4, {"score": 7000, "best_streak": 64, "miss": 0}, 0.97)
	check(better["new_best"] and better["previous"]["score"] == 5000 and sc.best("demo", "keys", 4)["full_combo"],
		"a better run is a new best, and a full combo is noted")
	check(sc.best("demo", "keys", 3).is_empty() and sc.best("demo", "drums", 4).is_empty(), "bests are per instrument and difficulty")
	sc.set_favourite("demo", true)
	check(sc.is_favourite("demo") and not sc.is_favourite("other"), "favourites")
	check(is_equal_approx(sc.best_any("demo")["accuracy"], 0.97), "a song's best on any instrument (for sorting)")
	# The timing chart.
	var bins: Array = TimingChart.bins([-0.2, -0.001, 0.0, 0.004, 0.139, 0.5])
	check(bins.size() == 28 and bins[0] == 1 and bins[13] == 1 and bins[14] == 2 and bins[27] == 2,
		"timing chart buckets, with far-off hits in the end buckets (%s)" % [bins])
	var late: Dictionary = TimingChart.summary([0.02, 0.03, 0.025, 0.035])
	check(late["tendency"] == "late" and is_equal_approx(late["mean_ms"], 27.5), "the timing summary says late")
	check(TimingChart.summary([0.005, -0.004, 0.001])["tendency"] == "on time", "...or on time")
	# Colour-blind colours change judgements, strings and drums; normal colours come back.
	var normal_perfect: Color = D.judgement_color("perfect")
	var normal_string: Color = Instruments.string_color(0)
	var normal_snare: Color = Instruments.drum_lane("snare")["color"]
	D.colour_blind = true
	Instruments.colour_blind = true
	check(D.judgement_color("perfect") != normal_perfect and Instruments.string_color(0) != normal_string
		and Instruments.drum_lane("snare")["color"] != normal_snare, "colour-blind colours are used when asked for")
	var safe := {}
	for i in 6:
		safe[Instruments.string_color(i).to_html()] = true
	check(safe.size() == 6, "six different colour-blind string colours")
	D.colour_blind = false
	Instruments.colour_blind = false
	check(D.judgement_color("perfect") == normal_perfect and Instruments.drum_lane("snare")["color"] == normal_snare,
		"normal colours are back")
	# Left-handed: strings and drum lanes mirror; a keyboard doesn't.
	var tuning := {"strings": [40, 45, 50, 55, 59, 64]}
	var right_handed: Dictionary = Playfield.make_layout("guitar", "names", [], tuning, Vector2i(36, 96), false, "fan")
	var left_handed: Dictionary = Playfield.make_layout("guitar", "names", [], tuning, Vector2i(36, 96), false, "fan", true)
	check(is_equal_approx(left_handed["lanes"][0]["x"], 1.0 - right_handed["lanes"][0]["x"] - right_handed["lanes"][0]["w"])
		and left_handed["lefty"], "left-handed: the low string is on the other side")
	var drums_l: Dictionary = Playfield.make_layout("drums", "names", [], {}, Vector2i(36, 96), false, "lanes", true)
	var drums_r: Dictionary = Playfield.make_layout("drums", "names", [], {}, Vector2i(36, 96), false, "lanes")
	check(drums_l["lanes"][0]["x"] > drums_r["lanes"][0]["x"], "left-handed: the hi-hat lane moves to the right")
	var notes := func(list): return [{"parts": list.map(func(m): return {"midi": m})}]
	var whole := Vector2i(36, 96)
	check(Playfield.keys_shown([], whole) == whole, "no notes: the whole keyboard shows")
	check(Playfield.keys_shown(notes.call([46, 74]), whole) == Vector2i(44, 76), "only the keys a song uses show, with a little room")
	check(Playfield.keys_shown(notes.call([60]), whole) == Vector2i(48, 72), "at least two octaves show")
	check(Playfield.keys_shown(notes.call([36]), whole) == Vector2i(36, 60) and Playfield.keys_shown(notes.call([96]), whole) == Vector2i(72, 96),
		"...also at the ends of the keyboard")
	check(Playfield.keys_shown(notes.call([36, 96]), whole) == whole, "a song that uses it all shows it all")
	check(Playfield.keys_shown(notes.call([50]), Vector2i(48, 60)) == Vector2i(48, 60), "never more than the player has")
	var keys_l: Dictionary = Playfield.make_layout("keys", "names", [], {}, Vector2i(36, 96), false, "fan", true)
	var keys_r: Dictionary = Playfield.make_layout("keys", "names", [], {}, Vector2i(36, 96), false, "fan")
	check(keys_l["lanes"][0]["x"] == keys_r["lanes"][0]["x"] and not keys_l["lefty"], "a keyboard is never mirrored")
	# Sorting the song list.
	var songs := [{"id": "b", "chart": {"song": {"title": "Beta", "artist": "Zed"}}},
		{"id": "a", "chart": {"song": {"title": "alpha", "artist": "Yan"}}},
		{"id": "c", "chart": {"song": {"title": "Gamma", "artist": "Abe"}}}]
	check(Library.sort_songs(songs, "title", sc, {}) == [1, 0, 2], "sort by title, ignoring case")
	check(Library.sort_songs(songs, "artist", sc, {}) == [2, 1, 0], "sort by artist")
	check(Library.sort_songs(songs, "added", sc, {"a": 10, "b": 30, "c": 20}) == [0, 2, 1], "sort by newest first")
	sc.record("c", "drums", 2, {"score": 100, "best_streak": 1, "miss": 9}, 0.5)
	check(Library.sort_songs(songs, "best", sc, {})[0] == 2, "sort by best score")
	Mixer.ensure_buses()
	check(AudioServer.get_bus_index("Click") >= 0 and AudioServer.get_bus_index("Effects") >= 0, "volume buses exist")


func test_rap() -> void:
	## Rapped syllables: drawn mid-track, judged on when they're said, not on pitch.
	var track := {"instrument": "vocals", "notes": [{"t": 1.0, "d": 0.5, "midi": 60}, {"t": 4.0, "d": 0.5, "midi": 72}],
		"spoken": [{"t": 2.0, "d": 0.15}, {"t": 2.3, "d": 0.15}, {"t": 2.6, "d": 0.15}, {"t": 2.9, "d": 0.15}],
		"lyrics": [{"t": 2.0, "d": 0.2, "text": "one", "line": 0}, {"t": 2.3, "d": 0.2, "text": "two", "line": 0}]}
	var song := {"chart": {"tracks": {"vocals": {"instrument": "vocals", "notes": [], "spoken": track["spoken"]}}}}
	check("vocals" in Songs.playable(song), "a song that's all rap has a vocals part")
	var targets: Array = Targets._vocal_targets(track, false)["targets"]
	check(targets.map(func(t): return t["kind"]) == ["sung", "spoken", "spoken", "spoken", "spoken", "sung"],
		"sung notes and rapped syllables in order")
	check(targets[1]["detail"] == "one" and targets[1]["parts"][0]["midi"] == 66, "a syllable has its word, and sits mid-track")
	var judge := Judge.new(targets)
	var now := 0.0
	var says := {2.02: true, 2.43: true}  # on time; 130 ms late; then droning on through the third; the fourth not at all
	while now < 5.0:
		var began: Array = says.keys().filter(func(at): return at > now - 0.01 and at <= now)
		var loud: bool = (now >= 2.02 and now < 2.2) or (now >= 2.43 and now < 2.8)
		judge.speak(now, [Vector2(now, now + 0.01)] if loud else [], began)
		judge.sing(now, 0.01, 60.0, 1.0 if now < 1.6 else 0.0)
		judge.update(now)
		now += 0.01
	check(targets.map(func(t): return t["judgement"] if t["state"] == "hit" else "miss")
		== ["perfect", "perfect", "great", "good", "miss", "miss"], "on time, late, only heard, silent: %s"
		% [targets.map(func(t): return t["judgement"])])
	judge.reset(0.0)
	judge.reset_stats()
	while now < 10.0:
		judge.update(now)
		now += 0.5
	check(judge.stats["miss"] == 6 and judge.stats["score"] == 0, "a silent replay scores nothing: last time's singing is forgotten")
	var waiting := Judge.new(Targets._vocal_targets(track, false)["targets"])
	waiting.wait_mode = true
	waiting.targets[0]["state"] = "hit"
	waiting.holding = true
	waiting.speak(2.0, [Vector2(2.0, 2.1)], [])
	check(waiting.targets[1]["state"] == "pending", "wait mode: the last syllable ringing on doesn't count for the next")
	waiting.speak(2.0, [], [2.4])
	check(waiting.targets[1]["state"] == "hit" and waiting.targets[2]["state"] == "pending", "wait mode: one syllable, one note")
	var rap_only := Playfield.make_layout("vocals", "names", Targets._vocal_targets({"notes": [], "spoken": track["spoken"]}, false)["targets"],
		{}, Vector2i(36, 96), false, "fan")
	# The microphone side: syllables 40 ms apart are told apart, however the sound arrives.
	var live: Node = load("res://scripts/live_audio.gd").new()
	live.profile = "vocals"
	live.gate = 0.004
	var began := []
	var at := 0.0
	while at < 3.0:
		live.level = 0.09 if at >= 1.0 and fposmod(at - 1.0, 0.15) < 0.11 and at < 2.0 else 0.0
		live._hear_syllable(int(at * 1e6))
		at += 256.0 / 48000.0
	for usec in live.take_syllables():
		began.append(usec / 1e6)
	check(began.size() == 7 and range(7).all(func(i): return absf(began[i] - (1.0 + 0.15 * i)) < 0.01),
		"quick syllables are all heard, on time: %s" % [began])
	live.free()
	check(not rap_only["pitched"] and rap_only["high"] - rap_only["low"] >= 12, "all rap: no pitch lines")


func test_vocals() -> void:
	var Calibration := load("res://scripts/calibration.gd")
	var demo := Songs.load_song("res://songs/demo", "builtin")
	check("vocals" in Songs.playable(demo), "the demo can be sung")
	var built: Dictionary = Targets.build(demo, "vocals", 1)
	var sung: Array = built["targets"]
	check(sung.size() == 40 and Targets.build(demo, "vocals", 4)["targets"].size() == 40,
		"every sung note at every difficulty (%d)" % sung.size())
	check(sung[0]["kind"] == "sung" and sung[0]["detail"] == "First" and sung[4]["detail"] == "water,",
		"each sung note carries its words ('%s', '%s')" % [sung[0]["detail"], sung[4]["detail"]])
	# Judging: time in tune builds up; the note is judged when it ends by the share sung in tune.
	var note := {"id": 0, "t": 1.0, "d": 1.0, "kind": "sung", "label": "C4", "detail": "la", "state": "pending",
		"judgement": "", "hit_time": 0.0, "pressed": {}, "sung": 0.0, "parts": [{"midi": 60, "string": -1, "fret": -1, "lane": ""}]}
	var other := note.duplicate(true)
	other["id"] = 1
	other["t"] = 3.0
	var judge := Judge.new([note, other])
	judge.pitch_tolerance = 0.5
	judge.octave_lenient = true
	var r: Dictionary = judge.sing(1.2, 0.5, 72.2, 0.9)  # an octave up, a little sharp
	check(r["on"] and is_equal_approx(r["shown"], 60.2) and is_equal_approx(note["sung"], 0.5),
		"any octave counts, and the voice is shown at the note's octave")
	judge.sing(1.7, 0.3, 61.0, 0.9)  # a semitone off: doesn't count on Expert
	check(is_equal_approx(note["sung"], 0.5), "a semitone off doesn't count on Expert")
	judge.pitch_tolerance = Instruments.VOCAL_TOLERANCE[0]
	judge.sing(1.8, 0.1, 61.0, 0.9)
	check(is_equal_approx(note["sung"], 0.6), "...but does on Easy")
	judge.update(2.05)
	check(note["state"] == "pending", "a sung note isn't judged until it ends")
	judge.update(2.2)
	check(note["state"] == "hit" and note["judgement"] == "great", "60%% sung in tune is Great (%s)" % note["judgement"])
	judge.update(4.5)
	check(other["state"] == "missed", "a note not sung is missed")
	judge.octave_lenient = false
	var r2: Dictionary = judge.sing(3.5, 0.1, 72.0, 0.9)
	check(not r2["on"], "without any-octave, the octave matters")
	# Wait mode: the song holds at a note until it's sung for a moment.
	var held := note.duplicate(true)
	held["state"] = "pending"
	held["sung"] = 0.0
	var wj := Judge.new([held])
	wj.wait_mode = true
	wj.pitch_tolerance = 0.5
	wj.sing(1.0, 0.2, 60.0, 0.9)
	check(held["state"] == "pending", "wait mode: not yet")
	wj.sing(1.0, 0.2, 60.0, 0.9)
	check(held["state"] == "hit", "wait mode: sung for a moment, the song moves on")
	var late := note.duplicate(true)
	late["state"] = "pending"
	late["sung"] = 0.0
	var lj := Judge.new([late])
	lj.wait_mode = true
	lj.holding = true
	lj.pitch_tolerance = 0.5
	for i in 3:
		lj.sing(1.0 - 0.15, 0.2, 60.0, 0.9)  # the mic is 150 ms late: heard time is before the note
	check(late["state"] == "hit", "wait mode works with a late microphone")
	# Lessons, Tune and sharing.
	var lessons: Array = Lessons.tutorials()["vocals"]
	check(lessons.size() == 7 and Targets.build(lessons[1]["song"], "vocals", 4)["targets"].size() == 16
		and lessons[1]["song"]["chart"]["tracks"]["vocals"]["lyrics"][2]["text"] == "mi", "seven singing lessons; the scale sings do re mi")
	check(Calibration.inputs("vocals", Vector2i.ZERO).size() == 3, "Tune asks for a low, middle and high note")
	var settings := {"input_delay": {"vocals": 40.0}, "input_delay_detail": {"vocals": {"pitch:50": 6.0, "pitch:64": -2.0}}}
	check(is_equal_approx(Calibration.audio_delay_seconds(settings, "vocals", 57.0), 0.042),
		"a sung note's delay follows its pitch between the Tune readings")
	var stripped = JSON.parse_string(SongMedia.without_lyrics(FileAccess.get_file_as_bytes("res://songs/demo/chart.json")).get_string_from_utf8())
	check(not stripped["tracks"]["vocals"].has("lyrics") and stripped["tracks"]["vocals"]["notes"].size() == 40,
		"a shared pack keeps the sung notes but not the lyrics")
	var with_heard: Dictionary = Songs.load_song("res://songs/demo", "builtin")["chart"].duplicate(true)
	with_heard["tracks"]["vocals"]["heard"] = [[1.0, "la"], [2.0, "li"]]
	check(ChartShape.mend(with_heard) and with_heard["tracks"]["vocals"]["heard"].size() == 2 and not JSON.parse_string(SongMedia.without_lyrics(
		JSON.stringify(with_heard).to_utf8_buffer()).get_string_from_utf8())["tracks"]["vocals"].has("heard"),
		"nor the words the analyser heard, which stay with the song at home")
	var layout: Dictionary = Playfield.make_layout("vocals", "names", sung, {}, Vector2i(36, 96), false, "fan")
	check(layout["kind"] == "vocals" and layout["low"] <= 60 and layout["high"] >= 72 and layout["high"] - layout["low"] >= 12,
		"the pitch track covers the song's range (%d-%d)" % [layout["low"], layout["high"]])


func test_practice_log() -> void:
	var Scores := load("res://scripts/scores.gd")
	var Library := load("res://scripts/screens/library.gd")
	var sc = Scores.new()
	sc.persist = false
	for i in 70:
		sc.log_run("demo", "drums", 3, 0.5 + i * 0.005, 1000 + i, 1.0 if i % 2 == 0 else 0.75, i % 3 != 0)
	var runs: Array = sc.history("demo", "drums")
	check(runs.size() == Scores.HISTORY_KEEP and runs[-1]["score"] == 1069 and sc.history("demo", "keys").is_empty(),
		"the practice log keeps the latest runs per song and instrument")
	check(Library._progress_text(runs).begins_with("Progress: 60 plays · first 55% · best 85% · last 85%"),
		"progress summary (%s)" % Library._progress_text(runs))
	for day in ["2026-12-14", "2026-12-15", "2026-12-16", "2026-12-18"]:
		sc.add_practice(600.0, day)
	check(sc.day_streak("2026-12-16") == 3, "three days in a row")
	check(sc.day_streak("2026-12-17") == 3, "today isn't over: the streak still counts yesterday")
	check(sc.day_streak("2026-12-18") == 1, "a missed day starts the streak again")
	check(is_equal_approx(sc.week_seconds("2026-12-18"), 2400.0), "minutes practised this week")


func test_band_routing() -> void:
	var Band := load("res://scripts/screens/band.gd")
	var kit := "MIDI|Alesis Nitro Max|10"
	var keys := "MIDI|Roland GO:KEYS|1"
	check(Band.accepts("midi-drums", kit) and not Band.accepts("midi-drums", keys), "the drum channel takes the e-kit only")
	check(Band.accepts("midi-other", keys) and not Band.accepts("midi-other", kit), "other channels take the keyboard only")
	check(Band.accepts("midi:Roland GO:KEYS", keys) and not Band.accepts("midi:Roland GO:KEYS", kit), "a device by name")
	check(Band.accepts("any-midi", kit) and Band.accepts("any-midi", "USB MIDI") and not Band.accepts("any-midi", "Computer keyboard"),
		"any MIDI, including phones' plugin, but not the computer keyboard")
	check(Band.accepts("keyboard", "Computer keyboard") and Band.accepts("bot:2", "Bot2") and not Band.accepts("bot:1", "Bot2"),
		"the computer keyboard; the test bot's players")
	var options: Array = Band.input_options(PackedStringArray(["Roland GO:KEYS"]))
	check(options.any(func(o): return o[0] == "midi:Roland GO:KEYS") and options.any(func(o): return o[0] == "audio2"),
		"the input list names connected devices and both audio inputs")
	options = Band.input_options(PackedStringArray(["Roland GO:KEYS"]), false)
	check(options[0][0] == "any-midi" and not options.any(func(o): return str(o[0]).begins_with("midi")),
		"...but not where a note doesn't say which device it's from")
	check(not options.any(func(o): return o[0] == "controller" or o[0].begins_with("guitar")), "no game controllers that aren't there")
	options = Band.input_options(PackedStringArray(), true, true, [{"id": "a", "name": "One"}]).map(func(o): return o[0])
	check("controller" in options and "guitar" in options and not "guitar:a" in options, "a kit and a guitar that are game controllers (%s)" % [options])
	options = Band.input_options(PackedStringArray(), true, false, [{"id": "a", "name": "One"}, {"id": "a#2", "name": "One (2)"}])
	check(options.any(func(o): return o == ["guitar:a#2", "Guitar: One (2)"]) and options.any(func(o): return o[0] == "guitar"), "two guitars: each by name (%s)" % [options])
	check(Band._short("A controller with a very long name (2)") == "A controller with a… (2)", "which of two alike stays readable")
	check(Band.fits("guitar", "bass") and Band.fits("guitar:a", "guitar") and not Band.fits("guitar", "drums") and Band.fits("controller", "pads")
		and not Band.fits("controller", "guitar") and Band.fits("audio1", "guitar") and Band.fits("any-midi", "bass"), "a game controller is one instrument only")
	check(not Band.accepts("guitar", kit) and not Band.accepts("guitar:a", "Game controller"), "and no notes come from a guitar's buttons")


func test_touch() -> void:
	# Touch keys: the key under a finger, black keys on top of white ones.
	var field: Control = Playfield.new()
	field.size = Vector2(1280, 720)
	field.layout = Playfield.make_layout("keys", "diagram", [], {}, Vector2i(48, 72), false, "fan")
	field.scene = {"mode": "diagram", "play_as": "keys", "perspective": false, "lookahead": 2.4}
	var inst: Rect2 = field.instrument_rect()
	var x: float = field.key_spot(49).x
	check(field.key_at(Vector2(x, inst.position.y + 20)) == 49, "the top of a black key plays it")
	check(field.key_at(Vector2(x, inst.end.y - 12)) in [48, 50], "below the black keys, the white key under the finger")
	var spots_ok := true
	for midi in range(48, 73):
		spots_ok = spots_ok and field.key_at(field.key_spot(midi)) == midi
	check(spots_ok, "every key's tap spot plays that key")
	check(field.key_at(Vector2(x, 40)) == -1, "the highway isn't a key")
	field.scene["mode"] = "names"
	check(field.key_at(Vector2(x, inst.position.y + 20)) == -1, "no keys to tap in names view")
	field.free()
	# A phone turns each tap into a touch and an emulated click: only the touch counts.
	var Play := load("res://scripts/screens/play.gd")
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	var emulated := click.duplicate()
	emulated.device = InputEvent.DEVICE_ID_EMULATION
	var right := click.duplicate()
	right.button_index = MOUSE_BUTTON_RIGHT
	check(Play.is_tap(touch) and Play.is_tap(click), "a finger and a left click are taps")
	check(not Play.is_tap(emulated) and not Play.is_tap(right), "a phone's emulated click and a right click aren't")


func test_midi_export() -> void:
	# The demo as a MIDI file, read back: every note at its song time, on its part's channel.
	var MidiExport := load("res://scripts/midi_export.gd")
	var chart: Dictionary = demo()["chart"]
	var bytes: PackedByteArray = MidiExport.build(chart, false)
	var read := _read_midi(bytes)
	check(read["format"] == 1 and read["ppq"] == 480 and read["tracks"].size() == 6,
		"format 1, a conductor track and five parts (%s tracks)" % read["tracks"].size())
	var names: Array = read["tracks"].map(func(t): return t["name"])
	check(names.slice(1) == ["Bass", "Guitar", "Keys", "Drums", "Vocals"], "parts named in order (%s)" % [names])
	var tempos: Array = read["tracks"][0]["tempos"]
	var worst := 0.0
	var counts := {}
	for part in ["bass", "drums", "vocals"]:
		var track: Dictionary = read["tracks"][1 + ["bass", "guitar", "keys", "drums", "vocals"].find(part)]
		var ons: Array = track["ons"]
		counts[part] = ons.size()
		var notes: Array = chart["tracks"][part]["notes"]
		for i in mini(ons.size(), notes.size()):
			worst = maxf(worst, absf(_seconds(ons[i][0], tempos, 480) - float(notes[i]["t"])))
		check(ons.size() == notes.size() and ons.all(func(o): return o[2] == MidiExport.CHANNEL[part]),
			"%s: %d notes of %d, on channel %d" % [part, ons.size(), notes.size(), MidiExport.CHANNEL[part] + 1])
	check(worst < 0.002, "every note within 2 ms of its song time (worst %.2f ms)" % (worst * 1000.0))
	var keys: Dictionary = read["tracks"][3]
	var chord_notes := 0
	for c in chart["tracks"]["keys"]["chords"]:
		chord_notes += c["midi"].size()
	check(keys["ons"].size() == chord_notes and keys["texts"].size() == chart["tracks"]["keys"]["chords"].size(),
		"keys: the chords as notes, and their names as text")
	var downbeat_tick := _tick_of(float(chart["tempo"]["downbeats"][0]), tempos, 480)
	check(downbeat_tick % (480 * 4) == 0, "the first downbeat starts a bar (tick %d)" % downbeat_tick)
	check(read["tracks"][0]["key"] == [255, 1], "D minor: one flat, minor")
	check(read["tracks"][5]["lyrics"].is_empty(), "no lyrics unless asked for")
	var with_words := _read_midi(MidiExport.build(chart, true))
	check(with_words["tracks"][5]["lyrics"].size() == chart["tracks"]["vocals"]["lyrics"].size(), "lyrics when asked for")
	# A first beat soon after the start, but not at it: the file still starts where the recording does.
	var early: Dictionary = chart.duplicate(true)
	for list in [early["tempo"]["beats"], early["tempo"]["downbeats"]]:
		for i in list.size():
			list[i] = float(list[i]) + 0.1 - float(chart["tempo"]["beats"][0])
	for n in early["tracks"]["bass"]["notes"]:
		n["t"] = float(n["t"]) + 0.1
	var soon := _read_midi(MidiExport.build(early, false))
	check(absf(_seconds(soon["tracks"][1]["ons"][0][0], soon["tracks"][0]["tempos"], 480) - float(early["tracks"]["bass"]["notes"][0]["t"])) < 0.002,
		"a first beat at 0.1 s is at 0.1 s in the file")
	check(read["tracks"][0]["meters"] == [[0, 4]], "4/4 from the start (%s)" % [read["tracks"][0]["meters"]])
	# 3/4, then a 2/4 bar, then 3/4 again: a time signature wherever the bar length changes.
	var waltz := _meter_chart([3, 3, 3, 2, 3, 3])
	var meters: Array = _read_midi(MidiExport.build(waltz))["tracks"][0]["meters"]
	check(meters.map(func(m): return m[1]) == [3, 2, 3], "time signatures follow the bars (%s)" % [meters])
	check(meters[1][0] == 9 * 480, "the 2/4 bar starts on beat 10 (tick %d)" % meters[1][0])
	var stray: Array = _read_midi(MidiExport.build(_meter_chart([4, 4, 1, 4, 4])))["tracks"][0]["meters"]
	check(stray.map(func(m): return m[1]) == [4, 5, 4], "a stray downbeat makes a longer bar, not a 1/4 bar (%s)" % [stray])


func _meter_chart(bar_lengths: Array) -> Dictionary:
	## A chart whose bars have these lengths (in beats) at 120 BPM, with one note per beat.
	var beats := []
	var downs := []
	var t := 0.0
	for n in bar_lengths:
		downs.append(t)
		for k in n:
			beats.append(t)
			t += 0.5
	var notes := beats.map(func(b): return {"t": b, "d": 0.4, "midi": 60})
	return {"song": {"title": "Meter", "durationSec": t + 0.5}, "key": {"tonic": "C", "mode": "major"},
		"tempo": {"bpm": 120.0, "beats": beats, "downbeats": downs, "beatsPerBar": int(bar_lengths[0])},
		"sections": [{"name": "Verse 1", "start": 0.0, "end": t}],
		"tracks": {"keys": {"instrument": "keys", "notes": notes}}}


func test_musicxml_export() -> void:
	var MusicXmlExport := load("res://scripts/musicxml_export.gd")
	var chart: Dictionary = demo()["chart"]
	var text: String = MusicXmlExport.build(chart, false)
	var read := _read_musicxml(text)
	check(read["ok"], "the score is well-formed XML")
	check(read["parts"] == ["Vocals", "Guitar", "Bass", "Keys", "Drums"], "every part (%s)" % [read["parts"]])
	check(read["short"].is_empty(), "every voice fills every bar exactly (%s)" % [read["short"].slice(0, 3)])
	check(read["frets"] > 0 and read["tab"], "guitar and bass carry a tab staff with strings and frets")
	check(read["notes"]["Drums"] == chart["tracks"]["drums"]["notes"].size(), "every drum hit is written (%d of %d)"
		% [read["notes"]["Drums"], chart["tracks"]["drums"]["notes"].size()])
	check(read["notes"]["Bass"] == chart["tracks"]["bass"]["notes"].size(), "every bass note is written")
	check(read["harmonies"] == chart["tracks"]["guitar"]["chords"].size(), "a chord symbol for every chord")
	check(read["lyrics"] == 0 and _read_musicxml(MusicXmlExport.build(chart, true))["lyrics"] > 0,
		"lyrics only when asked for")
	var waltz := _read_musicxml(MusicXmlExport.build(_meter_chart([3, 3, 3, 2, 3, 3])))
	check(waltz["short"].is_empty() and waltz["times"] == [3, 2, 3], "3/4 with a 2/4 bar (%s)" % [waltz["times"]])
	check(waltz["rehearsals"] == ["Verse 1"], "sections are marked")


func _read_musicxml(text: String) -> Dictionary:
	## Parse the score: part names, notes per part (not counting chord tones twice), and any
	## voice in any bar whose durations don't add up to the time signature.
	var out := {"ok": true, "parts": [], "notes": {}, "short": [], "frets": 0, "tab": false, "harmonies": 0,
		"lyrics": 0, "times": [], "rehearsals": []}
	var xml := XMLParser.new()
	if xml.open_buffer(text.to_utf8_buffer()) != OK:
		out["ok"] = false
		return out
	var names := []
	var stack := []
	var part := -1
	var measure_len := 0
	var pos := 0
	var ends := {}
	var cur := {}
	var leaf := ""
	var divisions := 4
	var beats := 4
	while true:
		var err := xml.read()
		if err == ERR_FILE_EOF:
			break
		if err != OK:
			out["ok"] = false
			break
		match xml.get_node_type():
			XMLParser.NODE_ELEMENT:
				var tag := xml.get_node_name()
				leaf = tag
				if not xml.is_empty():
					stack.append(tag)
				match tag:
					"part":
						part += 1
						out["notes"][names[part]] = 0
					"measure":
						pos = 0
						ends = {}
					"note":
						cur = {"chord": false, "rest": false, "dur": 0, "voice": "1"}
					"chord":
						cur["chord"] = true
					"rest":
						cur["rest"] = true
					"harmony":
						if part == 1:
							out["harmonies"] += 1
					"lyric":
						out["lyrics"] += 1
					"clef":
						pass
				if tag == "note" and xml.is_empty():
					pass
			XMLParser.NODE_TEXT:
				var value := xml.get_node_data().strip_edges()
				if value == "" or stack.is_empty():
					continue
				match stack[-1]:
					"part-name": names.append(value)
					"divisions": divisions = int(value)
					"beats":
						beats = int(value)
						if part == 0:
							out["times"].append(beats)
					"duration":
						if stack.size() >= 2 and stack[-2] == "note":
							cur["dur"] = int(value)
						elif stack.size() >= 2 and stack[-2] == "backup":
							pos -= int(value)
					"voice": cur["voice"] = value
					"fret": out["frets"] += 1
					"sign":
						if value == "TAB":
							out["tab"] = true
					"rehearsal":
						if part == 0:
							out["rehearsals"].append(value)
			XMLParser.NODE_ELEMENT_END:
				var tag := xml.get_node_name()
				if not stack.is_empty():
					stack.pop_back()
				if tag == "note" and not cur["chord"]:
					pos += int(cur["dur"])
					ends[cur["voice"]] = maxi(ends.get(cur["voice"], 0), pos)
					if not cur["rest"] and cur.get("staff2", false) == false:
						pass
				if tag == "note" and not cur["rest"] and part >= 0 and cur["voice"] == "1":
					out["notes"][names[part]] += 1
				if tag == "measure":
					for v in ends:
						if ends[v] != beats * divisions:
							out["short"].append("%s bar voice %s: %d of %d" % [names[part], v, ends[v], beats * divisions])
	out["parts"] = names
	return out


func _read_midi(bytes: PackedByteArray) -> Dictionary:
	## A small Standard MIDI File reader for the test: notes on, names, texts, tempos.
	var out := {"format": bytes.decode_u16(8), "tracks": []}
	out["format"] = (bytes[8] << 8) | bytes[9]
	out["ppq"] = (bytes[12] << 8) | bytes[13]
	var at := 14
	while at < bytes.size():
		var length := (bytes[at + 4] << 24) | (bytes[at + 5] << 16) | (bytes[at + 6] << 8) | bytes[at + 7]
		var i := at + 8
		var end := i + length
		var tick := 0
		var track := {"name": "", "ons": [], "offs": [], "controls": [], "texts": [], "lyrics": [], "tempos": [], "key": [], "meters": []}
		while i < end:
			var delta := 0
			while true:
				delta = (delta << 7) | (bytes[i] & 0x7F)
				i += 1
				if bytes[i - 1] & 0x80 == 0:
					break
			tick += delta
			var status := bytes[i]
			if status == 0xFF:
				var kind := bytes[i + 1]
				var n := 0
				i += 2
				while true:
					n = (n << 7) | (bytes[i] & 0x7F)
					i += 1
					if bytes[i - 1] & 0x80 == 0:
						break
				var data := bytes.slice(i, i + n)
				i += n
				match kind:
					0x03: track["name"] = data.get_string_from_utf8()
					0x01: track["texts"].append([tick, data.get_string_from_utf8()])
					0x05: track["lyrics"].append([tick, data.get_string_from_utf8()])
					0x51: track["tempos"].append([tick, (data[0] << 16) | (data[1] << 8) | data[2]])
					0x59: track["key"] = [data[0], data[1]]
					0x58: track["meters"].append([tick, data[0]])
			elif status & 0xF0 == 0xC0:
				i += 2
			else:
				if status & 0xF0 == 0x90 and bytes[i + 2] > 0:
					track["ons"].append([tick, bytes[i + 1], status & 0x0F, bytes[i + 2]])
				elif status & 0xF0 == 0x80:
					track["offs"].append([tick, bytes[i + 1]])
				elif status & 0xF0 == 0xB0:
					track["controls"].append([tick, bytes[i + 1], bytes[i + 2]])
				i += 3
		out["tracks"].append(track)
		at = end
	return out


func _seconds(tick: int, tempos: Array, ppq: int) -> float:
	var t := 0.0
	for k in tempos.size():
		var from: int = tempos[k][0]
		var to: int = tempos[k + 1][0] if k + 1 < tempos.size() else 1 << 40
		if tick <= from:
			break
		t += (mini(tick, to) - from) / float(ppq) * tempos[k][1] / 1e6
	return t


func _tick_of(seconds: float, tempos: Array, ppq: int) -> int:
	var lo := 0
	var hi := 1 << 24
	while hi - lo > 1:
		var mid := (lo + hi) / 2
		if _seconds(mid, tempos, ppq) <= seconds + 1e-6:
			lo = mid
		else:
			hi = mid
	return lo


func _hand_targets(groups: Array) -> Array:
	var out := []
	for i in groups.size():
		out.append({"t": float(i), "kind": "chord" if groups[i].size() > 1 else "note", "label": "",
			"parts": groups[i].map(func(m): return {"midi": m})})
	return out


func _hands_of(t: Dictionary) -> String:
	var parts: Array = t["parts"].duplicate()
	parts.sort_custom(func(a, b): return a["midi"] < b["midi"])
	return "".join(parts.map(func(p): return p["hand"]))


func test_hands() -> void:
	var Hands := load("res://scripts/hands.gd")
	var chord := _hand_targets([[50, 62, 65, 69]])
	Hands.assign(chord)
	check(_hands_of(chord[0]) == "LRRR", "a spread chord: the low note left, the triad right (%s)" % _hands_of(chord[0]))
	# A bass line climbing over middle C under a right-hand part stays in the left hand.
	var climb := _hand_targets([[48, 67, 72], [52, 69, 74], [55, 71, 76], [59, 72, 77], [62, 74, 79], [64, 76, 81]])
	Hands.assign(climb)
	check(climb.all(func(t): return _hands_of(t) == "LRR"), "a rising bass line stays left (%s)" % [climb.map(_hands_of)])
	# A melody on its own dipping below middle C stays in the right hand.
	var melody := _hand_targets([[67], [65], [64], [62], [60], [59], [57], [60], [64]])
	Hands.assign(melody)
	check(melody.all(func(t): return t["parts"][0]["hand"] == "R"), "a melody dipping under middle C stays right")
	var wide := _hand_targets([[36, 48, 60, 64, 67, 72]])
	Hands.assign(wide)
	check(_hands_of(wide[0]) == "LLRRRR", "octaves in the left hand, the chord in the right (%s)" % _hands_of(wide[0]))
	var never_crossed := true
	for t in climb + chord + wide:
		var lows: Array = t["parts"].filter(func(p): return p["hand"] == "L").map(func(p): return p["midi"])
		var highs: Array = t["parts"].filter(func(p): return p["hand"] == "R").map(func(p): return p["midi"])
		never_crossed = never_crossed and (lows.is_empty() or highs.is_empty() or lows.max() < highs.min())
	check(never_crossed, "the hands never cross within a chord")
	# Practising one hand: only its notes, numbered afresh; a lone note is a note.
	var both: Array = Targets.build(demo(), "keys", 4, Vector2i(36, 96))["targets"]
	var left: Array = Targets.build(demo(), "keys", 4, Vector2i(36, 96), "", "L")["targets"]
	var right: Array = Targets.build(demo(), "keys", 4, Vector2i(36, 96), "", "R")["targets"]
	check(both.all(func(t): return t["parts"].all(func(p): return p.has("hand"))), "every keys note has a hand")
	var parts_both := 0
	for t in both:
		parts_both += t["parts"].size()
	var parts_split := 0
	for t in left + right:
		parts_split += t["parts"].size()
	check(parts_split == parts_both, "left and right together are every note (%d of %d)" % [parts_split, parts_both])
	check(left.all(func(t): return t["parts"].all(func(p): return p["hand"] == "L")) and
		right.all(func(t): return t["parts"].all(func(p): return p["hand"] == "R")), "each hand gets its own notes")
	check(range(left.size()).all(func(i): return left[i]["id"] == i), "one hand's targets are numbered afresh")
	check(left.filter(func(t): return t["parts"].size() == 1).all(func(t): return t["kind"] == "note"),
		"a single left-hand note is a note, not a chord")


func test_kit_layout() -> void:
	for id in Instruments.KIT_PRESETS:
		var m: Dictionary = Instruments.KIT_PRESETS[id]["map"]
		check(m.keys().size() == Instruments.KIT_MAP.size() and m.keys().all(func(k): return Instruments.KIT_MAP.has(k)),
			"the %s preset has every piece" % id)
	var cleaned: Dictionary = Instruments.clean_kit_layout({"snare": [0.5, 0.2, 0.1], "ride": [5.0, -1.0, 9.0],
		"tom1": "nonsense", "cowbell": [0.5, 0.5, 0.1]})
	check(cleaned["snare"] == [0.5, 0.2, 0.1, "drum"], "a saved piece keeps its place and its kind")
	check(cleaned["ride"][0] == Instruments.KIT_LIMITS["u"].y and cleaned["ride"][1] == 0.0
		and cleaned["ride"][2] == Instruments.KIT_LIMITS["r"].y, "out-of-range values are kept on the kit")
	check(cleaned["tom1"] == Instruments.KIT_MAP["tom1"] and not cleaned.has("cowbell"),
		"bad entries fall back to the default; unknown pieces are ignored")
	# The fan view follows the layout: move the ride to the far left and it's the first wedge.
	Instruments.apply_kit_layout({"ride": [0.05, 0.4, 0.1]})
	var fan := FanGeometry.new(Rect2(0, 0, 1280, 720), 2.4)
	var first: String = ""
	var least := INF
	for piece in Instruments.kit_map:
		if piece == "kick":
			continue
		var x: float = fan.centre(piece).x
		if x < least:
			least = x
			first = piece
	check(first == "ride", "the views follow a moved piece (%s is leftmost)" % first)
	Instruments.apply_kit_layout({})
	check(Instruments.kit_map == Instruments.KIT_MAP, "an empty layout is the default kit")


func _placed_right(targets: Array, tuning: Dictionary) -> bool:
	## Every part sits on a real string and fret of `tuning` and sounds its pitch.
	for t in targets:
		for p in t["parts"]:
			if p["string"] < 0 or p["string"] >= tuning["strings"].size() or p["fret"] < 0 \
					or p["fret"] > int(tuning.get("max_fret", 24)) \
					or int(tuning["strings"][p["string"]]) + int(p["fret"]) != int(p["midi"]):
				return false
	return true


func test_own_instruments() -> void:
	var song := demo()
	var recorded: Dictionary = Targets.build(song, "guitar", 4)
	# A 7-string guitar: the demo (Drop D) needs no retuning; every note keeps its pitch.
	Instruments.own_kind = {"guitar": "7", "bass": "5"}
	var seven: Dictionary = Targets.build(song, "guitar", 4, Vector2i(-1, -1), "own")
	check(seven["tuning"]["strings"].size() == 7 and seven["tuning"]["id"] == "own", "the part is on 7 strings")
	check(_placed_right(seven["targets"], seven["tuning"]), "every 7-string note is on a real string and fret")
	var same: bool = recorded["targets"].size() == seven["targets"].size()
	for i in mini(recorded["targets"].size(), seven["targets"].size()):
		var a: Array = recorded["targets"][i]["parts"].map(func(p): return p["midi"])
		var b: Array = seven["targets"][i]["parts"].map(func(p): return p["midi"])
		a.sort()
		b.sort()
		same = same and a == b
	check(same, "a 7-string plays the recorded notes, not octave-moved ones")
	var walk := Lessons.learn_song(song, "guitar", seven["targets"], seven["tuning"])
	var tune_steps: Array = walk["steps"].filter(func(st): return st["title"] == "Tune up")
	check(not tune_steps.is_empty() and "7-string" in tune_steps[0]["text"] and "B E A D G B E" in tune_steps[0]["text"],
		"Learn this song tunes you to your own instrument")
	# A 5-string bass reaches the Drop D bass's low D on its B string (fret 3).
	var bass: Dictionary = Targets.build(song, "bass", 4, Vector2i(-1, -1), "own")
	check(_placed_right(bass["targets"], bass["tuning"]), "every 5-string bass note is on a real string and fret")
	var low_d: Array = bass["targets"].filter(func(t): return t["parts"][0]["midi"] == 26)
	check(not low_d.is_empty() and low_d.all(func(t): return t["parts"][0]["string"] == 0 and t["parts"][0]["fret"] == 3),
		"the low D is on the B string, fret 3")
	# Ukulele: everything in its range, chords on all four strings with their chord tones.
	Instruments.own_kind = {"guitar": "ukulele", "bass": "4"}
	var uke: Dictionary = Targets.build(song, "guitar", 1, Vector2i(-1, -1), "own")
	check(_placed_right(uke["targets"], uke["tuning"]), "every ukulele note is on a real string and fret")
	var chords: Array = uke["targets"].filter(func(t): return t["kind"] == "chord")
	check(not chords.is_empty() and chords.all(func(t): return t["parts"].size() == 4), "ukulele chords use all four strings")
	check(Fretting.voice_all_strings([0, 4, 7], [67, 60, 64, 69], 15) == [0, 0, 0, 3], "C on ukulele is 0-0-0-3")
	check(Fretting.voice_all_strings([7, 11, 2], [67, 60, 64, 69], 15) == [0, 2, 3, 2], "G on ukulele is 0-2-3-2")
	check(Fretting.voice_all_strings([9, 0, 4], [67, 60, 64, 69], 15) == [2, 0, 0, 0], "Am on ukulele is 2-0-0-0")
	# A melody keeps its shape: the whole part moves by an octave before single notes do.
	var line := []
	for m in [48, 52, 55, 60, 64]:
		line.append({"t": line.size() * 0.5, "kind": "note", "parts": [{"midi": m, "string": -1, "fret": -1, "lane": ""}]})
	Fretting.refret(line, [67, 60, 64, 69], 15)
	check(line.map(func(t): return t["parts"][0]["midi"]) == [60, 64, 67, 72, 76], "the melody moved up one octave whole")
	# Settings: a player with a 7-string gets their instrument unless they picked a tuning.
	Instruments.own_kind = {"guitar": "7", "bass": "4"}
	var settings := SettingsScript.new()
	settings.persist = false
	check(settings.tuning_for("song", "guitar") == "own" and settings.tuning_for("song", "bass") == "",
		"your own instrument by default, only where it isn't the standard one")
	settings.data["tuning_choice"]["song:guitar"] = "drop-d"
	check(settings.tuning_for("song", "guitar") == "drop-d", "a tuning picked for a song wins")
	# Colours: the six standard strings keep theirs; the extra low string has its own.
	check(Instruments.string_color(1, 1) == Instruments.string_color(0) and
		Instruments.string_color(0, 1) == Instruments.EXTRA_STRING_COLORS[0], "extra strings get their own colour")
	Instruments.own_kind = Instruments.OWN_DEFAULT.duplicate()


func test_melodic_pads() -> void:
	var song := demo()
	check(MelodicPads.available(song), "the demo's keys part can be played on pads")
	var kit := MelodicPads.kit(song, false)
	var base: int = kit["base"]
	check(posmod(base, 12) == 0 or posmod(base, 12) == 5, "the bottom-left pad is a C (or an F)")
	check(kit["by_cell"].size() == 64, "every pad plays a note")
	check(kit["by_cell"]["1,0"] == "n%d" % (base + 1) and kit["by_cell"]["0,1"] == "n%d" % (base + 5),
		"a semitone to the right, a fourth up")
	check(kit["by_cell"]["5,0"] == kit["by_cell"]["0,1"], "the same note on two pads is one sound")
	var built := MelodicPads.build(song, 4)
	var right := true
	for t in built["targets"]:
		for p in t["parts"]:
			var cell: Vector2i = p["cell"]
			right = right and MelodicPads.pitch_at(base, cell) == int(p["midi"]) and p["lane"] == "n%d" % int(p["midi"])
	check(right and not built["targets"].is_empty(), "every note lights a pad that plays it")
	# A C major triad is a compact shape under one hand, not spread over the grid.
	var triad := [{"t": 0.0, "kind": "chord", "parts": [{"midi": 60}, {"midi": 64}, {"midi": 67}]}]
	MelodicPads.place(triad, 60)
	var cols: Array = triad[0]["parts"].map(func(p): return p["cell"].x)
	var rows: Array = triad[0]["parts"].map(func(p): return p["cell"].y)
	check(cols.max() - cols.min() <= 4 and rows.max() - rows.min() <= 1, "C E G under one hand (%s, %s)" % [cols, rows])
	# Any pad that plays the note answers it.
	var judge := Judge.new([{"id": 0, "t": 1.0, "d": 0.0, "kind": "note", "parts": [{"midi": 65, "lane": "n65",
		"cell": Vector2i(0, 1)}], "label": "F", "detail": "", "state": "pending", "judgement": "", "hit_time": 0.0,
		"pressed": {}}])
	var layout := Playfield.make_pad_layout(kit, "names", false)
	check(layout["by_cell"].size() == 64 and layout["by_cell"][Vector2i(5, 0)]["id"] == layout["by_cell"][Vector2i(0, 1)]["id"],
		"both pads of a note press the same sound")
	check(not judge.pad("n65", 1.0).is_empty(), "the other F on the grid counts")


func test_achievements() -> void:
	var a := Achievements.new()
	a.persist = false
	var steam := FakeSteam.new()
	a.backend = steam
	var ids := {}
	for x in Achievements.LIST:
		ids[x["id"]] = true
	check(ids.size() == Achievements.LIST.size() and ids.keys().all(func(id): return id == id.to_upper()),
		"achievement ids are unique Steam-style API names")
	var run := {"finished": true, "counted": true, "accuracy": 1.0, "perfect": 40, "miss": 0, "total": 40,
		"best_streak": 120, "difficulty": 4, "play_as": "drums"}
	var got: Array = a.on_run(run)
	got.sort()
	check(got == ["EXPERT", "FIRST_SONG", "FLAWLESS", "FULL_COMBO", "STREAK_100"], "a perfect Expert run (%s)" % [got])
	check(a.on_run(run).is_empty(), "each achievement unlocks once")
	check(steam.set_ids.size() >= 5 and steam.stored >= 5, "Steam hears about every unlock")
	var practice := run.duplicate()
	practice["counted"] = false  # slowed down or looped: a finished song, but no combo or Expert
	var b := Achievements.new()
	b.persist = false
	var practised: Array = b.on_run(practice)
	check(practised == ["FIRST_SONG", "STREAK_100"], "practice runs don't count for combos (%s)" % [practised])
	var bot := run.duplicate()
	bot["autoplay"] = true
	check(Achievements.new().on_run(bot).is_empty(), "autoplay earns nothing")
	var failed := run.duplicate()
	failed["failed"] = true
	var c := Achievements.new()
	c.persist = false
	check(not c.on_run(failed).has("FIRST_SONG"), "a failed song isn't finished")
	for instrument in Achievements.INSTRUMENTS:
		var r := {"finished": true, "play_as": instrument, "meter_lowest": 0.05}
		got = c.on_run(r)
	check(c.is_unlocked("ALL_INSTRUMENTS") and c.is_unlocked("COMEBACK"), "every instrument, and a comeback")
	var tutorials := {"keys": [{"id": "k1"}, {"id": "k2"}], "drums": [{"id": "d1"}]}
	check(c.on_lesson("k1", {"k1": true}, tutorials) == ["FIRST_LESSON"], "a first lesson")
	check(c.on_lesson("k2", {"k1": true, "k2": true}, tutorials) == ["GRADUATE"], "every keys lesson: graduate")
	check(c.on_lesson("learn-demo-keys", {}, tutorials) == ["LEARNED_SONG"], "a walkthrough")
	check(c.on_practice(7, 3600.0) == ["DAYS_7"] and c.on_practice(1, 36000.0) == ["HOURS_10"], "practice habits")
	check(c.on_library(true, 3) == ["FIRST_IMPORT"] and c.on_library(false, 10) == ["SONGS_10"], "the library")


func _pump(server, fetch, ms := 5000) -> void:
	## Drive both ends until the request finishes (or time runs out).
	var until := Time.get_ticks_msec() + ms
	while fetch.state == "busy" and Time.get_ticks_msec() < until:
		server.step()
		fetch.step()
		OS.delay_msec(1)


func test_song_share() -> void:
	var song := demo()
	var server := SongShare.Server.new()
	var code := SongShare.new_code()
	check(code.length() == 6 and code.is_valid_int(), "a six-digit code (%s)" % code)
	var port := 47890
	check(server.start([song], code, port, true) == "", "the computer starts sending")
	var fetch := SongShare.Fetch.new()
	fetch.host = "127.0.0.1"
	fetch.port = port
	fetch.code = "000000" if code != "000000" else "111111"
	fetch.get_path("/riffline/songs")
	_pump(server, fetch)
	check(fetch.state == "failed" and fetch.error == "Wrong code." and server.wrong == 1, "a wrong code gets nothing")
	fetch.code = code
	fetch.get_path("/riffline/songs")
	_pump(server, fetch)
	var list = JSON.parse_string(fetch.body.get_string_from_utf8())
	check(fetch.state == "done" and list is Array and list.size() == 1 and list[0]["title"] == Songs.title(song),
		"the right code lists the songs (%s)" % fetch.error)
	fetch.get_path("/riffline/pack/%s" % str(song["id"]).uri_encode())
	_pump(server, fetch, 15000)
	var path := "user://test-share.riffline"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(fetch.body)
	f.close()
	var zip := ZIPReader.new()
	var names: PackedStringArray = zip.get_files() if zip.open(path) == OK else PackedStringArray()
	zip.close()
	DirAccess.remove_absolute(path)
	check(fetch.state == "done" and "chart.json" in names and "mix.ogg" in names,
		"a whole song arrives, audio included (%d KB)" % (fetch.body.size() / 1024))
	check(fetch.expected == fetch.body.size() and fetch.progress() == 1.0, "progress reaches 100 %")
	fetch.get_path("/riffline/pack/..%2F..%2Fsettings.json")
	_pump(server, fetch)
	check(fetch.state == "failed" and fetch.status == 404, "only songs in the library are served")
	# A phone finds the computer by asking on the network.
	var finder := SongShare.Finder.new()
	finder.start(1.0, "127.0.0.1")
	var until := Time.get_ticks_msec() + 1500
	while finder.searching() and Time.get_ticks_msec() < until:
		server.step()
		finder.step()
		OS.delay_msec(2)
	finder.step()
	check(finder.found.values().any(func(c): return c["port"] == port), "the phone finds the computer (%s)" % [finder.found])
	# Someone guessing codes: the computer stops sending.
	fetch.code = "999999" if code != "999999" else "888888"
	for i in SongShare.MAX_WRONG:
		fetch.get_path("/riffline/songs")
		_pump(server, fetch)
	server.step()
	check(not server.listening() and server.stopped_reason.contains("wrong codes"), "it stops after repeated wrong codes")
	server.stop()
	_test_get_songs_window(song)


func _test_get_songs_window(song: Dictionary) -> void:
	## The phone's window, start to finish, against a computer on this machine (into a test library).
	Songs.library_override = "user://test-library"
	var server := SongShare.Server.new()
	server.start([song], "246810", 47891, false)
	var fake := FakeMain.new()
	root.add_child(fake)
	var window: AcceptDialog = GetSongs.new()
	window.set("main", fake)
	root.add_child(window)
	window.call("build")
	window.get("_address").text = "127.0.0.1:47891"
	window.get("_code").text = "246 810"
	window.call("_connect")
	var until := Time.get_ticks_msec() + 5000
	while window.get("_get").disabled and Time.get_ticks_msec() < until:
		server.step()
		window.call("_process", 0.0)
		OS.delay_msec(1)
	var boxes: Array = window.get("_songs").get_children().filter(func(c): return c is CheckBox)
	check(boxes.size() == 1 and "(already here)" in boxes[0].text and not boxes[0].button_pressed,
		"the computer's songs are listed; ones already here start unticked")
	boxes[0].button_pressed = true
	window.call("_get_ticked")
	until = Time.get_ticks_msec() + 15000
	while not str(window.get("_status").text).begins_with("Added") and Time.get_ticks_msec() < until:
		server.step()
		window.call("_process", 0.0)
		OS.delay_msec(1)
	var arrived := DirAccess.get_directories_at(Songs.library_dir())
	check(str(window.get("_status").text) == "Added 1 song." and arrived.size() == 1, "the song is added (%s)" % window.get("_status").text)
	var added := Songs.load_song(Songs.library_dir().path_join(arrived[0]), "library") if arrived.size() == 1 else {}
	check(not added.is_empty() and Songs.title(added) == Songs.title(song) and FileAccess.file_exists(added["folder"].path_join("mix.ogg")),
		"it plays like the original, audio and all")
	check(fake.notes.size() == 1, "and the player is told (%s)" % [fake.notes])
	window.free()
	fake.free()
	server.stop()
	_remove_tree(Songs.library_dir())
	Songs.library_override = ""


func _remove_tree(path: String) -> void:
	for d in DirAccess.get_directories_at(path):
		_remove_tree(path.path_join(d))
	for f in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)


func test_techniques() -> void:
	var n := func(t: float, midi: int, fret: int, tech := "", bend := 0.0) -> Dictionary:
		var d := {"t": t, "d": 0.35, "midi": midi, "string": 0 if midi < 45 else 1, "fret": fret, "diff": 1}
		if tech != "":
			d["tech"] = tech
		if bend > 0.0:
			d["bend"] = bend
		return d
	var notes := [n.call(1.0, 40, 0), n.call(1.4, 42, 2, "hammer"), n.call(1.8, 40, 0, "pull"),
		n.call(2.4, 45, 0), n.call(2.8, 52, 7, "slide"), n.call(3.2, 45, 0, "slide"), n.call(4.0, 50, 5, "bend", 2.0)]
	var song := {"id": "tech", "chart": {"song": {"title": "Tech", "durationSec": 6.0}, "key": {"tonic": "E", "mode": "minor"},
		"tempo": {"bpm": 120.0, "beats": [], "downbeats": [], "beatsPerBar": 4}, "sections": [],
		"tracks": {"bass": {"instrument": "bass", "tuning": {"id": "e-standard", "name": "E Standard",
			"strings": [28, 33, 38, 43]}, "notes": notes}}}}
	var targets: Array = Targets.build(song, "bass", 4)["targets"]
	var marks: Array = targets.map(func(t): return t.get("mark", ""))
	check(marks == ["", "h", "p", "", "/", "\\", "b1"], "technique marks on the notes (%s)" % [marks])
	check(targets[6]["detail"].ends_with("(bend full)") and targets[1]["detail"].ends_with("(hammer-on)"),
		"the names say how to play it (%s)" % targets[6]["detail"])
	check(Targets.bend_size(1.0) == "½" and Targets.bend_size(2.0) == "full" and Targets.bend_size(3.0) == "1½",
		"bends in steps")
	var judge := Judge.new(targets)
	check(judge.legato(1.0, 40.0, 0.95).is_empty(), "a picked note isn't played by pitch alone")
	check(judge.legato(1.41, 42.02, 0.95) == targets[1] and targets[1]["state"] == "hit", "a hammer-on counts by its pitch")
	check(judge.legato(1.8, 43.0, 0.95).is_empty(), "a wrong pitch doesn't")
	check(not judge.legato(2.82, 52.1, 0.9).is_empty(), "a slide counts when it arrives")


func test_scripts_compile() -> void:
	# Every script of the game loads (the screens aren't all reached by the other tests).
	var broken := []
	var folders := ["res://scripts"]
	while not folders.is_empty():
		var folder: String = folders.pop_back()
		for sub in DirAccess.get_directories_at(folder):
			folders.append(folder.path_join(sub))
		for file in DirAccess.get_files_at(folder):
			if file.ends_with(".gd"):
				var script := load(folder.path_join(file)) as GDScript
				if script == null or not script.can_instantiate():
					broken.append(file)
	check(broken.is_empty(), "every script compiles (broken: %s)" % [broken])


func test_kept_apart() -> void:
	## A chart fixed in two places at once, and a download that comes out damaged.
	# Fixes made on a chart that has changed since.
	var Media := load("res://scripts/song_media.gd")
	var now := {"song": {"title": "New"}, "tempo": {"bpm": 120.0}, "tracks": {"bass": {"notes": [{"t": 1.0, "midi": 40}]},
		"vocals": {"notes": [], "lyrics": [{"t": 1.0, "text": "new"}], "lyricsSource": "provided"}, "keys": {"notes": []}}}
	var fixed := {"song": {"title": "Old"}, "tempo": {"bpm": 60.0}, "tracks": {"bass": {"notes": []},
		"vocals": {"notes": [{"t": 2.0, "midi": 60}], "lyrics": [], "lyricsSource": "lrc file", "lyricsTimed": true}}}
	var stamp: String = Media.stamp(now)
	var read_again: Dictionary = JSON.parse_string(JSON.stringify(now))
	read_again["tracks"]["vocals"]["lyrics"] = []
	read_again["song"]["title"] = "Renamed"
	check(Media.stamp(read_again) == stamp, "a chart's stamp is about its notes, not its lyrics or title")
	read_again["tracks"]["bass"]["notes"][0]["midi"] = 41
	check(Media.stamp(read_again) != stamp, "...and says when one has changed")
	var both: Dictionary = Media.with_fixes(now, fixed)
	check(both["song"]["title"] == "New" and both["tempo"]["bpm"] == 60.0 and both["tracks"]["bass"]["notes"].is_empty() and both["tracks"].has("keys")
		and both["tracks"]["vocals"]["notes"].size() == 1 and both["tracks"]["vocals"]["lyrics"][0]["text"] == "new"
		and not both["tracks"]["vocals"].has("lyricsTimed"), "fixes keep the title, lyrics and parts that came meanwhile")
	# A zip whose file can't be read whole.
	var Fetch := load("res://scripts/engine_download.gd")
	check(Fetch._never_empty("a/model.onnx") and Fetch._never_empty("lib/libx.so.3") and not Fetch._never_empty("a/__init__.py")
		and not Fetch._never_empty("x/REQUESTED"), "an analyser's programs and models are never empty files; some others are")
	var broken := ProjectSettings.globalize_path("user://empty-file-test")
	DirAccess.make_dir_recursive_absolute(broken)
	var packer := ZIPPacker.new()
	packer.open(broken.path_join("a.zip"))
	packer.start_file("model.onnx")
	packer.close_file()
	packer.close()
	check(Fetch._unpack(broken.path_join("a.zip"), broken.path_join("out"), false) != "", "...so one that comes out empty isn't put in place")
	Songs.remove_tree(broken)


func _on_buttons(targets: Array) -> Array:
	return targets.map(func(t): return "".join(t["parts"].map(func(p): return str(FiveButtons.BUTTONS.find(p["lane"])))))


func _strummed_and_tapped() -> void:
	## A quick run on Expert, by somebody who strums every note of it: green, then red (which its fret plays), red, a chord.
	var run := func(): return [[1.0, ["green"], false], [1.12, ["red"], true], [1.24, ["red"], false], [1.4, ["green", "yellow"], false]].map(func(n):
		return {"t": n[0], "d": 0.1, "kind": "buttons", "label": "", "parts": n[1].map(func(l): return {"lane": l, "midi": 40}), "state": "pending",
			"judgement": "", "pressed": {}}.merged({"tap": true} if n[2] else {}))
	for waits in [false, true]:
		var notes: Array = run.call()
		for i in notes.size():
			notes[i]["id"] = i
		var judge := Judge.new(notes)
		judge.wait_mode = waits
		judge.strum(["green"], 1.0)
		check(judge.tap(["red"], 1.1) == notes[1], "its fret plays the red one")
		check(judge.strum(["red"], 1.125) == notes[1] and notes[2]["state"] == "pending", "the strum for it isn't taken for the next red one (waits: %s)" % waits)
		check(judge.strum(["red"], 1.23) == notes[2] and notes[2]["judgement"] == "perfect", "...which has its own strum, on time")
		check(judge.strum(["green", "yellow"], 1.4) == notes[3], "and the chord after them")
		judge.reset(0.0)
		judge.strum(["green"], 1.0)
		judge.tap(["red"], 1.12)
		check(judge.strum(["red"], 1.23) == notes[2], "a red one that's only tapped: the next strum is the next note's (waits: %s)" % waits)
	# The chord's strum a little before its frets, right after a tapped note; and a strum for the tapped note, then the chord's frets.
	var late: Array = run.call()
	late.remove_at(2)
	late[2]["t"] = 1.26
	for i in late.size():
		late[i]["id"] = i
	var second := Judge.new(late)
	second.strum(["green"], 1.0)
	second.tap(["red"], 1.12)
	check(second.strum(["green", "yellow"], 1.15, true) == late[1] and late[2]["state"] == "pending", "a strum for the tapped note isn't the chord's")
	check(second.strum(["green", "yellow"], 1.23, true) == late[2], "one just before the chord is, though its frets came after it")


func test_five_buttons() -> void:
	## A real guitar part on a game controller's five buttons.
	var tune := []
	var number := func(list: Array) -> Array:
		for i in list.size():
			list[i]["id"] = i
		return list
	for i in 8:  # up a scale of eight notes and down again
		tune.append(_note(1.0 + i * 0.3, [40 + i * 2]))
	for i in 8:
		tune.append(_note(3.4 + i * 0.3, [54 - i * 2]))
	number.call(tune)
	for level in range(1, 5):
		var made := FiveButtons.build(tune, level)
		var at := made.map(func(t): return FiveButtons.BUTTONS.find(t["parts"][0]["lane"]))
		var moves := true
		var ways := 0
		for i in range(1, at.size()):
			var up: int = signi(int(tune[i]["parts"][0]["midi"]) - int(tune[i - 1]["parts"][0]["midi"]))
			moves = moves and ((at[i] == at[i - 1]) == (up == 0))
			ways += 1 if signi(at[i] - at[i - 1]) == up else 0
		check(made.size() == tune.size() and at.max() == FiveButtons.USED[level - 1] - 1 and at.min() == 0, "level %d uses its buttons (%s)" % [level, at])
		check(moves, "different notes in a row are different buttons, and the same note stays (%s)" % [at])
		check(ways >= [11, 13, 13, 13][level - 1], "the buttons go the way the tune does: %d of 15 (%s)" % [ways, at])
		check(made.all(func(t): return t["kind"] == "buttons" and t["state"] == "pending"), "ready to be played")
	check(tune[0]["parts"][0]["lane"] == "" and tune[0]["kind"] == "note", "the real part is left as it was")
	var riff := number.call([0, 3, 5, 0, 3, 6, 5, 0, 3, 5, 3, 0].map(func(step): return _note(1.0, [45 + step]))) as Array
	for i in riff.size():
		riff[i]["t"] = 1.0 + i * 0.4
	var again := riff.duplicate(true)
	for t in again:
		t["t"] += 20.0
	var both := _on_buttons(FiveButtons.build(number.call(riff + again), 4))
	check(both.slice(0, 12) == both.slice(12), "a riff played again is on the same buttons (%s)" % [both])
	check(both[0] < both[1] and both[1] < both[2] and both[2] < both[5] and both[0] == both[3], "four notes side by side, in order (%s)" % [both.slice(0, 7)])
	# Chords: the same one is always the same shape.
	var chords := []
	for i in 3:
		for name in [[40, 47, 52, 56], [45, 52, 57, 61], [50, 57, 62, 66], [43, 50]]:
			chords.append(_note(1.0 + chords.size() * 0.5, name, "chord"))
	number.call(chords)
	var easy := _on_buttons(FiveButtons.build(chords, 1))
	var medium := _on_buttons(FiveButtons.build(chords, 2))
	var expert := _on_buttons(FiveButtons.build(chords, 4))
	check(easy.all(func(b): return b.length() == 1), "Easy: one button at a time (%s)" % [easy])
	check(medium.all(func(b): return b.length() == 2 and not b.contains("4")), "Medium: two of four buttons (%s)" % [medium])
	check(expert[0].length() == 3 and expert[3].length() == 2, "Expert: three buttons for a full chord, two for a power chord (%s)" % [expert])
	for made in [easy, medium, expert]:
		check(made.slice(0, 4) == made.slice(4, 8) and made.slice(0, 4) == made.slice(8), "the same chord, the same shape (%s)" % [made])
	check(expert[0] != expert[1] and expert[1] != expert[2], "different chords, different shapes (%s)" % [expert])
	# Every song: nothing lost, nothing out of range.
	var song := demo()
	var was: Dictionary = Instruments.own_kind
	Instruments.own_kind = {"guitar": "buttons", "bass": "buttons"}
	for play_as in ["guitar", "bass"]:
		for level in range(1, 5):
			var real: Array = Targets.build(song, play_as, level)["targets"]
			var result := Targets.build(song, play_as, level, Vector2i(-1, -1), "own")
			check(result["targets"].size() == real.size() and result["tuning"]["buttons"] and result["targets"].all(func(t):
				return t["parts"].size() in [1, 2, 3] and t["parts"].all(func(p): return p["lane"] in FiveButtons.BUTTONS.slice(0, FiveButtons.USED[level - 1]))),
				"%s, level %d: every note is on a button" % [play_as, level])
	Instruments.own_kind = was
	# Judging: frets held, then a strum.
	var play := number.call([_note(1.0, [40]), _note(1.5, [42]), _note(2.0, [44]), _note(2.12, [45]), _note(3.0, [40, 47], "chord")]) as Array
	var lanes := [["green"], ["red"], ["yellow"], ["red"], ["green", "yellow"]]
	for i in play.size():
		play[i]["kind"] = "buttons"
		play[i]["parts"] = lanes[i].map(func(l): return {"midi": 40, "string": -1, "fret": -1, "lane": l})
	play[3]["tap"] = true
	var judge := Judge.new(play)
	check(judge.strum([], 1.0).is_empty() and judge.strum(["red"], 1.0).is_empty(), "no fret, or the wrong one: nothing")
	check(judge.strum(["green"], 1.02) == play[0] and play[0]["judgement"] == "perfect", "the right one, strummed")
	check(judge.strum(["green", "red"], 1.5) == play[1], "a lower fret may stay down")
	check(judge.tap(["yellow"], 2.0).is_empty(), "a note that has to be strummed isn't played by its fret alone")
	check(judge.tap(["red"], 2.1).is_empty(), "a tapped note needs the one before it")
	check(judge.strum(["yellow"], 2.0) == play[2] and judge.tap(["red"], 2.12) == play[3], "...then its fret is enough")
	check(judge.just_tapped(2.15) and not judge.just_tapped(2.9), "a strum for it as well is forgiven")
	_strummed_and_tapped()
	check(judge.strum(["green"], 3.0).is_empty() and judge.strum(["green", "red", "yellow"], 3.0).is_empty(), "a chord wants its buttons and no others")
	check(judge.strum(["green", "yellow"], 3.0) == play[4], "...and then it counts")


func test_controllers() -> void:
	## Guitars and drum kits that are game controllers, whatever they send.
	check(Controllers.is_code("b3") and Controllers.is_code("b3+b10") and Controllers.is_code("a5>0.50") and Controllers.is_code("a2<-0.40+b1")
		and not Controllers.is_code("") and not Controllers.is_code("x") and not Controllers.is_code("b") and not Controllers.is_code("b1+"), "what a part may be")
	var hub := InputHub.new()
	var pads := Controllers.new()
	pads.hub = hub
	pads.drum_map = Instruments.DEFAULT_DRUM_MAP
	var id := Controllers.id_of(0)  # (nothing is plugged in here: the id of nothing)
	# Learning: what comes within a moment belongs together.
	var learned := []
	pads.learn(func(device, code): learned.append([device, code]))
	pads.take_button(0, 10, true, 1000)
	pads.take_button(0, 3, true, 2000)
	pads.flush(50000)
	check(learned.is_empty(), "one hit's buttons come one after another: wait for them all")
	pads.flush(90000)
	check(learned == [[0, "b10+b3"]], "a cymbal's two buttons are one part (%s)" % [learned])
	pads.take_button(0, 10, false, 100000)
	pads.take_button(0, 3, false, 100000)
	pads.take_axis(0, 5, -1.0, 100000)  # a pedal that rests at one end
	pads.learn(func(device, code): learned.append([device, code]))
	pads.take_axis(0, 5, -0.8, 110000)
	pads.flush(300000)
	check(learned.size() == 1, "a pedal that trembles isn't pressed")
	pads.take_axis(0, 5, 0.2, 400000)
	pads.take_axis(0, 5, 1.0, 410000)
	pads.flush(500000)
	check(learned.size() == 2 and learned[1][1] == "a5>-0.40", "a pedal on an axis (%s)" % [learned])
	# A strum bar on an axis jumps from the middle: the first value it ever sends isn't where it rests. A whammy bar's is.
	learned.clear()
	pads.learn(func(device, code): learned.append([device, code]))
	pads.take_axis(0, 7, -1.0, 600000)
	pads.take_axis(0, 7, 0.0, 640000)
	pads.flush(700000)
	check(learned == [[0, "a7<-0.50"]], "a strum on an axis (%s)" % [learned])
	learned.clear()
	pads.learn(func(device, code): learned.append([device, code]))
	pads.take_axis(0, 8, -1.0, 800000)
	pads.take_axis(0, 8, -0.96, 800000)
	pads.flush(900000)
	check(learned.is_empty(), "the computer saying where a whammy bar rests isn't a press (%s)" % [learned])
	pads.take_axis(0, 8, 1.0, 950000)
	pads.take_button(0, 6, true, 960000)
	pads.flush(1050000)
	check(learned == [[0, "b6"]], "a button beside an axis is the button (%s)" % [learned])
	learned.clear()
	pads.learn(func(device, code): learned.append([device, code]))
	pads.take_axis(0, 8, 0.8, 1100000)
	pads.flush(1200000)
	check(learned.is_empty(), "what's still pressed from before isn't the next part")
	pads.learn(Callable())
	# A drum kit whose pads and cymbals share colours.
	var map := {"snare": "b1+b9", "tom1": "b3+b9", "hihat": "b10+b3", "tom2": "b2+b9", "ride": "b10+b2", "kick": "a5>-0.40"}
	pads.known = {id: {"name": "Kit", "kind": "drums", "map": map}}
	pads._down.clear()
	var heard := []
	hub.note.connect(func(midi, _v, on, usec, _s): if on: heard.append([Instruments.lane_for_note(Instruments.DEFAULT_DRUM_MAP, midi), usec]))
	var hit := func(buttons: Array, usec: int) -> Array:
		heard.clear()
		for b in buttons:
			pads.take_button(0, b, true, usec)
		pads.flush(usec + 1000)
		for b in buttons:
			pads.take_button(0, b, false, usec + 2000)
		var lanes := heard.map(func(h): return h[0])
		lanes.sort()
		return lanes
	check(hit.call([3, 9], 1000000) == ["tom1"] and hit.call([3, 10], 2000000) == ["hihat"], "a pad and a cymbal of the same colour are told apart")
	check(heard[0][1] == 2000000, "a hit counts from the moment it came")
	check(hit.call([1, 3, 9], 3000000) == ["snare", "tom1"], "two pads at once")
	check(hit.call([1, 9, 10, 3], 4000000) == ["hihat", "snare"], "a pad and a cymbal at once")
	check(hit.call([7], 5000000) == [], "a button that's no drum")
	heard.clear()
	pads.take_axis(0, 5, -0.2, 6000000)
	pads.take_axis(0, 5, 0.9, 6010000)
	pads.flush(6020000)
	pads.take_axis(0, 5, -1.0, 6030000)
	pads.take_axis(0, 5, 0.9, 6100000)
	pads.flush(6110000)
	check(heard.map(func(h): return h[0]) == ["kick", "kick"], "the pedal: once each time it goes down (%s)" % [heard])
	check(pads.stand_in("tom3") == "crash" and pads.stand_in("tom1") == "" and pads.stand_in("snare") == "", "a kit without a crash plays it on the floor tom")
	# ...which counts for whichever is due.
	var due := [_note(1.0, [49], "drum"), _note(1.1, [43], "drum")]
	due[0]["parts"][0]["lane"] = "crash"
	due[1]["parts"][0]["lane"] = "tom3"
	var judge := Judge.new(due)
	check(judge.drum_either("tom3", "crash", 1.0) == due[0] and judge.drum_either("tom3", "crash", 1.1) == due[1], "the one due nearest is played")
	# A guitar.
	pads.known = {id: {"name": "Guitar", "kind": "guitar", "map": {"green": "b0", "red": "b1", "yellow": "b3", "blue": "b2", "orange": "b4", "up": "b11", "down": "b12"}}}
	pads._down.clear()
	var told := []
	pads.button.connect(func(part, down, usec, device): told.append([part, down, usec, pads.held(device)]))
	pads.take_button(0, 3, true, 7000000)
	pads.take_button(0, 0, true, 7010000)
	pads.take_button(0, 12, true, 7020000)
	pads.take_button(0, 12, false, 7030000)
	pads.take_button(0, 3, false, 7040000)
	check(told.map(func(e): return e[0]) == ["yellow", "green", "down", "down", "yellow"] and told[2][3] == ["green", "yellow"] and pads.held() == ["green"],
		"frets held and strums (%s)" % [told])
	check(heard.size() == 2, "a guitar plays no drums")
	pads.free()
	hub.free()
	# In the settings: what makes no sense is left out.
	var settings := SettingsScript.new()
	settings.take({"controllers": {"a": {"name": "Kit", "kind": "drums", "map": {"snare": "b1", "kick": "nonsense"}}, "b": {"name": "?", "kind": "toaster", "map": {"snare": "b1"}},
		"c": {"name": "Empty", "kind": "guitar", "map": {}}, "d": 5}})
	check(settings.data["controllers"] == {"a": {"name": "Kit", "kind": "drums", "map": {"snare": "b1"}}}, "saved controllers are checked (%s)" % [settings.data["controllers"]])
