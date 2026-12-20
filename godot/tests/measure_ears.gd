extends SceneTree
## Recordings of real playing through the game's own listening, faster than they were played. scripts/measure_ears.py
## prepares them, runs this and works out the results.
##   godot --headless --path godot --script res://tests/measure_ears.gd -- judge|write|signs FOLDER NAME...
##
## judge: the game judging it live, against what was really played ("right") and against a chart that's wrong.
## write: played or sung into the chart editor. signs: what note_check.gd sees for right and wrong notes, to learn from.

const ByEar := preload("res://scripts/by_ear.gd")
const ChordShapes := preload("res://scripts/chord_shapes.gd")
const Fretting := preload("res://scripts/fretting.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Judge := preload("res://scripts/judge.gd")
const Levels := preload("res://scripts/levels.gd")
const Live := preload("res://scripts/live_audio.gd")
const NoteCheck := preload("res://scripts/note_check.gd")
const StringEar := preload("res://scripts/string_ear.gd")
const StringInput := preload("res://scripts/string_input.gd")
const Targets := preload("res://scripts/targets.gd")
const VoiceInput := preload("res://scripts/voice_input.gd")

const STRINGS := {"guitar": [40, 45, 50, 55, 59, 64], "bass": [28, 33, 38, 43], "vocals": []}
const SHIFTS := [0, 1, -1, 2, -2, 3, -3, 4, -4, 5, -5, 7, -7, 12, -12]  ## semitones off, to learn what wrong notes are like
const FRAME := 1.0 / 60.0

var settings: Dictionary = load("res://scripts/settings.gd").new().data


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var mode := args[0]
	var folder := args[1]
	for name in args.slice(2):
		var about: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join(name + ".json")))
		var pcm := FileAccess.get_file_as_bytes(folder.path_join(name + ".f32")).to_float32_array()
		var song := PackedFloat32Array()  # what came out of the loudspeakers, if there were any
		if FileAccess.file_exists(folder.path_join(name + ".song")):
			song = FileAccess.get_file_as_bytes(folder.path_join(name + ".song")).to_float32_array()
		var limit := float(OS.get_environment("MEASURE_SECONDS")) * (2.0 if about["part"] == "bass" else 1.0)
		if limit > 0.0 and limit < about["seconds"]:  # only the beginning, for a quick look
			pcm = pcm.slice(0, int(limit * about["rate"]))
			about["seconds"] = limit
			about["notes"] = about["notes"].filter(func(n): return n[0] < limit - 0.6)
			about["chords"] = about["chords"].filter(func(c): return c[0] < limit - 0.6)
		if mode == "signs":
			var f := FileAccess.open(folder.path_join(name + ".signs"), FileAccess.WRITE)
			f.store_buffer(_signs(about, pcm, song).to_byte_array())
		else:
			var out := _write(about, pcm, song) if mode == "write" else _judge(about, pcm, song)
			var f := FileAccess.open(folder.path_join("%s.%s" % [name, mode]), FileAccess.WRITE)
			f.store_string(JSON.stringify(out))
		print("done ", name)
	quit()


func _targets(about: Dictionary) -> Array:
	## What was played, as a chart on Expert.
	var part: String = about["part"]
	var notes := []
	for n in about["notes"]:
		notes.append({"t": n[0], "d": n[1], "midi": roundi(n[2]), "vel": 0.8, "diff": 1})
	var track := {"instrument": part, "notes": notes, "chords": _chords(about)}
	if part != "vocals":
		track["tuning"] = {"id": "standard", "name": "", "strings": STRINGS[part]}
		Fretting.place(notes, STRINGS[part], 24)
	var beats: Array = about["beats"] if about["beats"].size() > 4 else range(int(about["seconds"] * 2.0) + 2).map(func(i): return i * 0.5)
	var chart := {"song": {"title": "", "durationSec": about["seconds"]}, "key": {"tonic": "C", "mode": "major"},
		"tempo": {"bpm": 120.0, "beats": beats, "downbeats": [], "beatsPerBar": 4}, "sections": [], "tracks": {part: track}}
	Levels.apply(chart)
	return Targets.build({"id": "", "chart": chart}, part, 4)["targets"]


func _chords(about: Dictionary) -> Array:
	return about["chords"].map(func(c):
		var chord := {"t": c[0], "d": c[1], "root": c[2], "quality": c[3], "name": "%s %s" % [c[2], c[3]], "diff": 1}
		chord["frets"] = ChordShapes.on_strings(chord, STRINGS["guitar"])
		return chord)


func _play(live: Node, pcm: PackedFloat32Array, rate: float, frame: Callable, song := PackedFloat32Array()) -> void:
	## `song`: what the game was playing meanwhile, where the recording has loudspeakers in it.
	var step := int(rate * FRAME)
	for at in range(step, pcm.size() + 1, step):
		var block := PackedVector2Array()
		for i in range(at - step, at):
			block.append(Vector2(pcm[i], pcm[i]))
		var played := PackedVector2Array()
		for i in range(at - step, at) if at <= song.size() else []:
			played.append(Vector2(song[i], song[i]))
		live.hear(block, int(at / rate * 1e6), played)
		frame.call(at / rate)


func _listener(about: Dictionary) -> Node:
	var live: Node = Live.new()
	live.profile = about["part"]
	live.mix_rate = about["rate"]
	live._ring.resize(Live.RING)
	live.active = true
	live.at_once = true
	live.listen_for(STRINGS[about["part"]])
	return live


func _judge(about: Dictionary, pcm: PackedFloat32Array, song: PackedFloat32Array) -> Dictionary:
	## {"right", "wrong": [[time, length, pitches, hit, when]]}, for singing at two difficulties.
	var out := {}
	var part: String = about["part"]
	var clock := func(usec: int) -> float: return usec / 1e6
	var all := _targets(about)
	for level in [1, 4] if part == "vocals" else [4]:
		for off in [0, 3 if part == "vocals" else 1]:
			var targets: Array = all.duplicate(true)
			for t in targets:
				for p in t["parts"]:
					p["midi"] = int(p["midi"]) + off
			var live := _listener(about)
			var judge = Judge.new(targets)
			if part == "vocals":
				judge.pitch_tolerance = Instruments.VOCAL_TOLERANCE[level - 1]
				judge.miss_delay = VoiceInput.LATE
				var singer := VoiceInput.new()
				_play(live, pcm, about["rate"], func(now: float) -> void:
					singer.listen(live, judge, settings, 1.0, true, clock, 60.0)
					judge.update(now), song)
			else:
				judge.miss_delay = 0.25
				var ears := StringInput.new(part)
				_play(live, pcm, about["rate"], func(now: float) -> void:
					ears.listen(live, judge, settings, now, 1.0, clock)
					judge.update(now), song)
			judge.update(about["seconds"] + 2.0)
			live.free()
			out["%s%s" % ["wrong" if off else "right", str(level) if part == "vocals" else ""]] = targets.map(func(t):
				return [t["t"], t["d"], t["parts"].map(func(p): return p["midi"]), t["state"] == "hit", t.get("hit_time", -1.0)])
	return out


func _write(about: Dictionary, pcm: PackedFloat32Array, song: PackedFloat32Array) -> Dictionary:
	## {"notes": [[from, to, pitch]], "strums": [[from, to, root of the chord]]}
	song = song.slice(0, pcm.size())
	if about["part"] == "vocals":
		return {"notes": ByEar.sung(pcm, about["rate"], {"song": song}).map(func(n): return [n["at"], n["until"], n["midi"]])}
	var how := {"strings": STRINGS[about["part"]], "song": song}
	var out := {"notes": ByEar.hear(pcm, about["rate"], about["part"], how).map(func(n): return [n["at"], n["until"], n["midi"]])}
	if not about["chords"].is_empty():
		how["chords"] = _chords(about)
		out["strums"] = ByEar.hear(pcm, about["rate"], about["part"], how).map(func(n): return [n["at"], n["until"], n["chord"]["root"]])
	return out


func _signs(about: Dictionary, pcm: PackedFloat32Array, song: PackedFloat32Array) -> PackedFloat32Array:
	## Rows of fifteen: which target, how many semitones off, how many pitches, seconds from it to the attack, 0,
	## seconds listened, and note_check.gd's nine signs. For every attack near a target; a wrong note only where
	## nobody played it.
	var rows := PackedFloat32Array()
	var targets := _targets(about)
	var ear := StringEar.new()
	var live := _listener(about)
	live.listen_with(ear)
	var last := [-1]
	_play(live, pcm, about["rate"], func(_now: float) -> void:
		for attack in ear.attacks.duplicate():
			if int(attack[0]) <= last[0] or not ear.ready_for(attack, StringInput.LATE):
				continue
			last[0] = attack[0]
			var time: float = attack[0] / ear.rate
			for seconds in [StringInput.EARLY, StringInput.LATE]:
				var brought := ear.brought(attack, seconds)
				var every := NoteCheck.all_strings(brought["new"])
				for i in targets.size():
					var t: Dictionary = targets[i]
					if absf(float(t["t"]) - time) > 0.13:
						continue
					var near := {}
					for n in about["notes"]:
						if absf(n[0] - t["t"]) < 0.3:
							near[roundi(n[2])] = true
					for off in SHIFTS:
						var pitches: Array = t["parts"].map(func(p): return int(p["midi"]) + off)
						if off != 0 and _was_played(pitches, near):
							continue
						rows.append_array(PackedFloat32Array([i, off, pitches.size(), time - t["t"], 0.0, seconds]))
						rows.append_array(NoteCheck.signs(brought, pitches, every)), song)
	live.free()
	return rows


static func _was_played(pitches: Array, near: Dictionary) -> bool:
	if pitches.size() == 1:
		return near.has(pitches[0])
	var classes := {}
	for p in near:
		classes[p % 12] = true
	var mine := {}
	for p in pitches:
		mine[posmod(p, 12)] = true
	return mine.keys().filter(func(c): return not classes.has(c)).size() < maxf(1.0, mine.size() * 0.34)
