## Headless tests:  godot --headless --path godot --script res://tests/run_tests.gd
## Mirrors tests/test_game_core.py so the Python and Godot versions agree.
extends SceneTree

const Instruments := preload("res://scripts/instruments.gd")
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
	test_targets()
	test_judge()
	test_pitch()
	test_kit()
	test_midi_plugin_contract()
	test_importer()
	test_alternative_tuning()
	test_lessons()
	test_learn_song()
	test_step_passing()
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
	check(Songs.playable(song) == ["guitar", "bass", "keys", "drums", "pads"], "all instruments playable")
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


func test_midi_plugin_contract() -> void:
	## The phone MIDI plugins emit note_on(midi, velocity 1..127), note_off(midi),
	## devices_changed, and answer get_devices(). The input hub must turn those
	## into the same note events as desktop MIDI.
	var hub := InputHub.new()  # not in the tree: _ready (desktop MIDI) doesn't run
	var fake := FakeMidi.new()
	hub.attach_plugin(fake)
	var got := []
	hub.note.connect(func(midi, velocity, on, _t, source): got.append([midi, snappedf(velocity, 0.01), on, source]))
	fake.note_on.emit(60, 127)
	fake.note_off.emit(60)
	fake.note_on.emit(36, 64)
	check(got == [[60, 1.0, true, "USB MIDI"], [60, 0.0, false, "USB MIDI"], [36, 0.5, true, "USB MIDI"]],
		"plugin notes reach the game: %s" % [got])
	check(hub.midi_available(), "MIDI available with the plugin")
	check(hub.devices() == PackedStringArray(["GO:KEYS", "Nitro Max"]), "plugin device list: %s" % [hub.devices()])
	var changed := [0]
	hub.devices_changed.connect(func(): changed[0] += 1)
	fake.devices_changed.emit()
	check(changed[0] == 1, "hot-plug reaches the game")
	var learned := []
	hub.learn_next(func(midi, source): learned.append([midi, source]))
	fake.note_on.emit(42, 100)
	check(learned == [[42, "USB MIDI"]] and got.size() == 3, "MIDI learn takes the next plugin note")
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
	check(Importer.readable_error("Killed") == "Killed", "other error lines pass through")
	var paths := Importer.bundled_engine_paths()
	check(paths.any(func(p): return p.get_base_dir() == OS.get_executable_path().get_base_dir().path_join("riffline-engine")),
		"bundled engine looked for beside the game")
	check(Importer.slug("The Band - My Song!") == "the-band-my-song", "song folder name")
	check(Importer.slug("ÆØÅ") == "song", "song folder name without latin letters")
	var imp := Importer.new()
	for f in ["a.mp3", "b.FLAC", "c.m4a", "d.dsf", "e.aiff", "f.wav", "g.opus"]:
		check(imp.is_audio(f), "%s counts as audio" % f)
	for f in ["notes.txt", "cover.jpg", "chart.json"]:
		check(not imp.is_audio(f), "%s is not audio" % f)
	check(imp._title_from_name("The Band - My Song") == ["The Band", "My Song"], "artist and title from file name")
	check(imp._title_from_name("my riff") == ["", ""], "no artist in a plain file name")
	imp.free()
	var demo := Songs.load_song("res://songs/demo", "builtin")
	var summary := Importer.summarize(demo)
	check(demo["chart"]["key"]["name"] in summary and "BPM" in summary, "import summary names key and tempo: " + summary)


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
	"guitar": [["guitar-tune", 1, 0, 6.857], ["guitar-open", 2, 24, 27.429], ["guitar-frets", 2, 16, 20.571],
		["guitar-power", 2, 16, 18.0], ["guitar-chords", 2, 24, 27.429], ["guitar-four", 2, 32, 31.579]],
	"bass": [["bass-tune", 1, 0, 6.857], ["bass-open", 2, 16, 20.571], ["bass-roots", 2, 16, 18.0],
		["bass-eighths", 2, 64, 26.667]],
	"keys": [["keys-c", 2, 16, 20.571], ["keys-scale", 2, 16, 18.0], ["keys-triads", 2, 32, 34.286]],
	"drums": [["drums-kicksnare", 2, 16, 18.0], ["drums-hats", 2, 32, 18.0], ["drums-rock", 2, 48, 16.0]],
	"pads": [["pads-find", 2, 12, 17.143], ["pads-kicksnare", 2, 16, 18.0], ["pads-hats", 2, 32, 18.0],
		["pads-rock", 2, 48, 16.0]],
}


func test_lessons() -> void:
	var all := Lessons.tutorials()
	for inst in PYTHON_LESSONS:
		var want: Array = PYTHON_LESSONS[inst]
		var got: Array = all[inst]
		check(got.size() == want.size(), "%s has %d lessons like the Python game" % [inst, want.size()])
		for i in mini(got.size(), want.size()):
			var l: Dictionary = got[i]
			var n: int = Targets.build(l["song"], l["play_as"], 4)["targets"].size()
			var dur := snappedf(Songs.duration(l["song"]), 0.001)
			check(l["id"] == want[i][0] and l["steps"].size() == want[i][1] and n == want[i][2]
				and is_equal_approx(dur, want[i][3]),
				"lesson %s: %d steps, %d notes, %.3f s (Python: %s)" % [l["id"], l["steps"].size(), n, dur, want[i]])
	check(Lessons.next_lesson("guitar-open")["id"] == "guitar-frets", "next lesson follows on")
	check(Lessons.next_lesson("guitar-four").is_empty(), "no lesson after the last one")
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
