## Test play: a simulated player plays whole songs through the game's real input paths
## and the report says how the game judged it and how it ran.
##
##   godot --path godot -- --playtest=keys,drums,pads,guitar,bass,drums-keyboard
##       [--playtest-skill=perfect,good,half,poor,bad,silent] [--playtest-fail=off|forgiving|normal|strict]
##       [--playtest-delay=MS] [--playtest-out=FILE] [--playtest-song=FOLDER] [--playtest-level=1..4]
##       [--playtest-cues=BEATS] [--playtest-undrawn]
##   vocals: a synthesized voice (with vibrato) sings into the audio input.
##   guitar-capo: the guitar with a capo on the fifth fret, in open shapes.
##   vocals-harmony: the same voice, singing a third above the tune.
##   vocals-rap: the same, with a rapped verse in the middle (syllables in time, any pitch).
##   guitar-room, vocals-room: the song comes out of loudspeakers beside the microphone.
##   guitar-late, vocals-late: the same, as late as somebody is who plays along with the loudspeakers; the game finds out.
##   tune-vocals-alone, tune-guitar-alone: the game measures by itself, with loudspeakers beside the microphone.
##   tune-keys, tune-drums, tune-pads, tune-guitar, tune-bass, tune-vocals: run Tune and save it.
##
## --playtest-delay makes the bot's instrument that much late (drums and pads also have some
## pieces later than others, as real kits do), in Tune and in songs alike: run tune-keys,keys
## to check that Tune measures the delay and that songs are then judged on time.
##
## --playtest-undrawn puts nothing on the screen, for a simulated phone without a graphics chip: it can only draw about
## five pictures a second, and nobody could play in time by those.
##
## * keys, drums, pads: MIDI notes, exactly as a controller's arrive (InputHub.inject);
##   drums-keyboard: the computer-keyboard drum keys, as real key events.
##   keys-touch: taps on the on-screen keyboard, as real touch events (one finger per note).
## * guitar, bass: synthesized plucked strings played into the audio input bus, so the
##   real chain listens: capture, attack detection, YIN pitch, chord chroma, judge.
## Skill levels go from perfect to mostly missing (and silent, where nobody plays): timing scattered around a slight lateness,
## notes skipped, wrong notes and stray presses. With --playtest-fail the game's fail meter
## is on, so weaker players get failed. The bot keeps its intentions, so the report can say
## whether the game agreed with what really happened.
extends Node

const Controllers := preload("res://scripts/controllers.gd")
const Songs := preload("res://scripts/songs.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Calibration := preload("res://scripts/calibration.gd")

const SKILLS := {
	"perfect": {"label": "perfect", "bias": 0.0, "spread": 0.0, "miss": 0.0, "wrong": 0.0, "extra": 0.0, "chord_spread": 0.0},
	"good": {"label": "mostly good", "bias": 0.008, "spread": 0.022, "miss": 0.05, "wrong": 0.03, "extra": 0.02, "chord_spread": 0.012},
	"half": {"label": "about half", "bias": 0.012, "spread": 0.04, "miss": 0.35, "wrong": 0.1, "extra": 0.06, "chord_spread": 0.02},
	"poor": {"label": "more missed than hit", "bias": 0.02, "spread": 0.06, "miss": 0.55, "wrong": 0.12, "extra": 0.1, "chord_spread": 0.025},
	"bad": {"label": "mostly misses", "bias": 0.03, "spread": 0.08, "miss": 0.8, "wrong": 0.1, "extra": 0.15, "chord_spread": 0.03},
	"silent": {"label": "nobody playing", "bias": 0.0, "spread": 0.0, "miss": 1.0, "wrong": 0.0, "extra": 0.0, "chord_spread": 0.0},
}
## The bot's strings and voice mustn't have gaps: a click in a ringing string is heard as a new one. The silent audio
## driver takes 4096 samples at once, and a buffer that's any shorter than 93 ms holds 4095.
const BUFFER_SECONDS := 0.15
const BUFFER_LATER := 0.143  ## how much later than it's written something sounds
const ROOM_DELAY := 0.285  ## how late the song comes back beside loudspeakers, all told
const ROOM := 0.25  ## how loud the loudspeakers are in the microphone
const VOICE_AHEAD := 0.15  ## a voice is scheduled this far ahead, so it can start at an exact sample
## Pieces that are later than the rest of the instrument, in seconds (e.g. a slow cymbal pad).
const EXTRA_DELAY := {"drums": {"kick": 0.012, "crash": 0.008, "ride": -0.006}, "pads": {"0,7": 0.01, "7,7": 0.01}}
const KEYBOARD_DRUMS := {36: KEY_SPACE, 38: KEY_F, 42: KEY_J, 48: KEY_G, 45: KEY_H, 43: KEY_V, 49: KEY_K, 51: KEY_L}

var main: Node
var report := {}
var _touch := false  ## keys-touch: tap the screen's keyboard
var _finger := 0
var _voices: Array = []  ## [start sample, cached sound, samples to play (optional)]
var _heads: Array = []  ## song time of sample 0, as each frame sees it
var _sung := {}  ## midi -> a long sustained sung note (vocals), cut to each note's length
var _plucks := {}  ## midi -> PackedFloat32Array
var _sample := 0
var _playback: AudioStreamGeneratorPlayback
var _loudspeakers: AudioEffectCapture  ## what the game plays, when that gets into the microphone...
var _air := PackedFloat32Array()  ## ...a moment later
var _cone := Vector2.ZERO  ## the latest sample that went into the loudspeakers, and what came out
var _shot_dir := ""
var song_folder := ""  ## a song to play in place of the demo (--playtest-song)
var level := 4  ## Easy (1) to Expert (--playtest-level)
var cues := 0.0  ## note cues this many beats early, or 0 for none (--playtest-cues)
const CONTROLLER := 950  ## the bot's pretend game controller, a guitar or a drum kit whose cymbals share the pads' colours
const GUITAR_CONTROLLER := {"green": "b0", "red": "b1", "yellow": "b3", "blue": "b2", "orange": "b9", "up": "b11", "down": "b12"}
const KIT_CONTROLLER := {"kick": "b9", "snare": "b1+b8", "tom1": "b3+b8", "tom2": "b2+b8", "tom3": "b0+b8", "hihat": "b10+b3", "ride": "b10+b2", "crash": "b0+b10"}
var given_delay := 0.0  ## seconds the bot's instrument is late (--playtest-delay)...
var delay := 0.0  ## ...in what's being played now


func run(instruments: Array, skills: Array, fail_mode: String, out_path: String) -> void:
	# Screenshots need a screen: none when headless (CI).
	_shot_dir = out_path.get_base_dir() if out_path != "" and DisplayServer.get_name() != "headless" else ""
	var s: Dictionary = main.settings.data
	main.settings.persist = false
	main.scores.persist = false
	main.achievements.persist = false
	for k in Instruments.PLAY_AS:
		s["seen_hint"][k] = true
	s["seen_hint"]["buttons"] = true
	s["difficulty"] = level
	s["wait_mode"] = false
	s["octave_lenient"] = false
	for k in s["input_delay"]:
		s["input_delay"][k] = 0.0
	s["input_delay_detail"] = {}
	s["input_delay_found"] = {}
	s["computer_keyboard"] = true
	s["pad_lights"] = false
	s["fail_mode"] = fail_mode
	AudioServer.set_bus_mute(0, true)  # silent; the clock still runs from the audio driver
	delay = given_delay
	for name in instruments:
		if name.begins_with("band:"):
			await _band(name.trim_prefix("band:").split("+"))
			continue
		if name.ends_with("-alone"):
			await _tune_alone(name.trim_prefix("tune-").trim_suffix("-alone"))
			continue
		if name.begins_with("tune-"):
			await _tune(name.trim_prefix("tune-"))
			continue
		for skill in skills:
			await _play(name, skill)
	var text := JSON.stringify(report, "  ")
	print(text)
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		f.store_string(text)
		f.close()
	main.get_tree().quit()


func _song_for(name: String) -> Dictionary:
	if song_folder != "":
		return Songs.load_song(song_folder, "library")
	if name == "pads":
		var pad_song := Songs.load_song(OS.get_environment("RIFFLINE_PAD_SONG"), "library")
		if not pad_song.is_empty() and pad_song["chart"].has("pads"):
			return pad_song
	return Songs.load_song("res://songs/demo", "builtin")


func _play(name: String, skill_name: String) -> void:
	var skill: Dictionary = SKILLS[skill_name]
	var key := "%s/%s" % [name, skill_name]
	var play_as: String = {"drums-keyboard": "drums", "keys-touch": "keys", "pads-melodic": "pads",
		"bass-legato": "bass", "vocals-rap": "vocals", "guitar-capo": "guitar", "vocals-harmony": "vocals",
		"guitar-room": "guitar", "vocals-room": "vocals", "guitar-late": "guitar", "vocals-late": "vocals",
		"guitar-buttons": "guitar", "bass-buttons": "bass", "drums-controller": "drums"}.get(name, name)
	var buttons := name.ends_with("-buttons")
	_hold_controller({"guitar": GUITAR_CONTROLLER} if buttons else ({"drums": KIT_CONTROLLER} if name == "drums-controller" else {}))
	var song := _song_for(name)
	if name == "bass-legato":
		song = _with_legato(song)
	elif name == "vocals-rap":
		song = _with_rap(song)
	main.settings.data["tuning_choice"] = {"guitar-capo": {"%s:guitar" % song["id"]: "capo:5"},
		"vocals-harmony": {"%s:vocals" % song["id"]: "voice:above"}}.get(name, {})
	main.input_hub.keyboard_enabled = name == "drums-keyboard"
	main.settings.data["pads_layout"] = "melodic" if name == "pads-melodic" else "kit"
	main.settings.data["note_cues"] = cues > 0.0
	main.settings.data["cue_lead"] = cues if cues > 0.0 else 0.5
	_touch = name == "keys-touch"
	if _touch:
		main.settings.data["mode"] = "diagram"  # the keyboard is drawn (and tappable) in Diagram view
	delay = given_delay
	if name.ends_with("-late"):
		delay = ROOM_DELAY
		main.settings.data["input_delay"][play_as] = 0.0
		main.settings.data["input_delay_found"].erase(play_as)
	elif name.ends_with("-room"):  # (this bot isn't late, unlike anybody who plays along with what they hear)
		main.settings.data["input_delay_found"][play_as] = Calibration.BY_HAND
	var play: Control = main.show_play(song, play_as)
	for i in 3:
		await get_tree().process_frame
	# After the screen change: leaving Settings re-applies the input settings (the real microphone).
	if play_as in ["guitar", "bass", "vocals"] and not buttons:
		var room := name.ends_with("-room") or name.ends_with("-late")
		_playback = main.live_audio.start_virtual(BUFFER_SECONDS)
		main.live_audio.gate = 0.004
		_voices.clear()
		_sample = 0
		_in_the_room(room)
	else:
		main.live_audio.stop()
		_playback = null
	var targets: Array = play.targets
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key)
	var events := []  # [song time, kind, payload]
	var intents := {}  # target id -> {"intent", "offset"}
	for t in targets:
		var r := rng.randf()
		if r < skill["miss"]:
			intents[t["id"]] = {"intent": "miss"}
			continue
		var offset: float = rng.randfn(skill["bias"], skill["spread"])
		var wrong: bool = r < skill["miss"] + skill["wrong"]
		intents[t["id"]] = {"intent": "wrong" if wrong else "hit", "offset": offset}
		if buttons:  # one movement of the hands, however many frets
			events.append([float(t["t"]) + offset + delay, "press", ["buttons", t, wrong, t["id"]]])
			continue
		var k := 0
		for p in t["parts"]:
			var spread: float = k * skill["chord_spread"] if t["parts"].size() > 1 else 0.0
			var late: float = delay + EXTRA_DELAY.get(play_as, {}).get(_piece(play_as, p, play), 0.0)
			var part: Dictionary = p
			if play_as == "vocals":  # sung from its start (give or take) to the note's end
				part = p.duplicate()
				part["d"] = maxf(0.08, float(t["d"]) - offset)
			if str(t.get("tech", "")) in ["hammer", "pull", "slide"]:
				part = p.duplicate()
				part["legato"] = true
			events.append([float(t["t"]) + offset + spread + late, "press", [play_as, part, wrong, t["id"]]])
			k += 1
	for i in int(targets.size() * skill["extra"]):
		var t: Dictionary = targets[rng.randi_range(0, targets.size() - 1)]
		var stray: Dictionary = t["parts"][0].duplicate()
		stray["d"] = 0.3  # (a sung stray lasts this long)
		events.append([float(t["t"]) + rng.randf_range(0.3, 0.6), "press", ["buttons", t, true, -1] if buttons else [play_as, stray, true, -1]])
	var lead := 0.0
	_heads.clear()
	if _playback:
		if play_as == "vocals":  # render each pitch (and a whole tone up, for wrong notes) before the song
			_voices.clear()
			_sample = 0
			for t in targets:
				if t["kind"] == "spoken":
					_sung_note(int(t["parts"][0]["midi"]), 0.012)
					continue
				_sung_note(int(t["parts"][0]["midi"]))
				_sung_note(int(t["parts"][0]["midi"]) + 2)
		else:
			_prepare_plucks(targets, play_as == "bass")
		# The generator is topped up every frame, so a new string sounds about one buffer later.
		lead = BUFFER_LATER
	events.sort_custom(func(a, b): return a[0] < b[0])
	var fired := {}  # target id -> actual song-time offset of the first press
	var frame_ms: Array = []
	var fps: Array = []
	var clock_checks: Array = []
	var start_usec := Time.get_ticks_usec()
	var start_song: float = main.transport.now()
	var duration := Songs.duration(song)
	var next := 0
	var last_usec := Time.get_ticks_usec()
	var shot_taken := false
	var started := false
	var meter_min := 1.0
	var plucks: Array = []  # song times the bot's strings sounded
	var onsets: Array = []  # song times the game heard an attack
	var seen_onset: int = main.live_audio.last_onset_usec
	while is_instance_valid(play) and main.current == play:
		if play.meter:
			meter_min = minf(meter_min, play.meter.health)
			if play.meter.failed:
				break
		# The clock holds at the song's length once it ends: stop when playback stops.
		started = started or main.transport.playing
		if started and not main.transport.playing and main.transport.now() >= duration - 0.05:
			break
		var now: float = main.transport.now()
		if _playback:
			_heads.append(now - _sample / AudioServer.get_mix_rate())
			if _heads.size() > 90:
				_heads.pop_front()
		var early := VOICE_AHEAD if play_as == "vocals" else 0.0
		while next < events.size() and events[next][0] - lead - early <= now:
			var payload: Array = events[next][2]
			if early > 0.0:
				payload[1]["sample"] = _sample_for(events[next][0] - lead)
			if payload[3] >= 0 and not fired.has(payload[3]):
				fired[payload[3]] = (events[next][0] if early > 0.0 else now + lead) - _target_time(targets, payload[3])
			if _playback:
				plucks.append(now + lead)
			_press(payload[0], payload[1], payload[2], play)
			next += 1
		if _playback:
			_feed_audio()
			if main.live_audio.last_onset_usec != seen_onset:
				seen_onset = main.live_audio.last_onset_usec
				onsets.append(play._song_time(seen_onset))
		var tick := Time.get_ticks_usec()
		if now > 0.5:  # after the song has loaded and started
			frame_ms.append((tick - last_usec) / 1000.0)
		last_usec = tick
		if frame_ms.size() % 30 == 0 and not frame_ms.is_empty():
			fps.append(Engine.get_frames_per_second())
			if frame_ms.size() % 3000 == 0:
				print("  %s: %.1f s of %.1f" % [key, now, duration])
			clock_checks.append([(tick - start_usec) / 1e6, now - start_song])
		if not shot_taken and now > 12.0 and _shot_dir != "" and skill_name == "good" and _fresh_early_late(play):
			shot_taken = true
			get_viewport().get_texture().get_image().save_png(_shot_dir.path_join("playtest-%s.png" % name))
		await get_tree().process_frame
	if _shot_dir != "" and skill_name == "good" and not (play.meter and play.meter.failed):
		for i in 4:  # the results screen
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(_shot_dir.path_join("playtest-%s-results.png" % name))
	var failed_at := -1.0
	if play.meter and play.meter.failed:
		failed_at = play.meter.failed_at
		if _shot_dir != "" and skill_name == "poor":
			for i in 3:
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png(_shot_dir.path_join("playtest-%s-failed.png" % name))
	var result := _summarise(play, targets, intents, fired, frame_ms, fps, clock_checks, failed_at)
	if _playback and play_as != "vocals":
		result["attacks"] = _attack_report(plucks, onsets, failed_at)
	result["skill"] = skill["label"]
	result["fail_mode"] = main.settings.data["fail_mode"]
	result["failed"] = failed_at >= 0.0
	result["failed_at_%"] = snappedf(100.0 * failed_at / duration, 0.1) if failed_at >= 0.0 else -1.0
	result["meter_lowest"] = snappedf(meter_min, 0.01) if play.meter else -1.0
	var legato := {"intended": 0, "hit": 0}  # hammer-ons, pull-offs and slides the bot meant to play
	for t in targets:
		if str(t.get("tech", "")) in ["hammer", "pull", "slide"] and intents.get(t["id"], {}).get("intent", "") == "hit" \
				and (failed_at < 0.0 or float(t["t"]) < failed_at - 0.2):
			legato["intended"] += 1
			legato["hit"] += int(t["state"] == "hit")
			if not legato.has("notes"):
				legato["notes"] = []
			legato["notes"].append([t["tech"], int(t["parts"][0]["midi"]), t["state"],
				snappedf((float(t["hit_time"]) - float(t["t"])) * 1000.0, 1.0) if t["state"] == "hit" else 0.0])
	if legato["intended"] > 0:
		result["legato"] = legato
	var rap := {"intended": 0, "timed": 0}  # rapped syllables the bot said, and those heard in time
	for t in targets:
		if t["kind"] == "spoken" and intents.get(t["id"], {}).get("intent", "") == "hit" \
				and (failed_at < 0.0 or float(t["t"]) < failed_at - 0.5):
			rap["intended"] += 1
			rap["timed"] += int(t["judgement"] in ["perfect", "great"])
			if not t["judgement"] in ["perfect", "great"]:
				if not rap.has("not_timed"):
					rap["not_timed"] = []  # [time, how late the bot said it, how long a voice was heard]
				rap["not_timed"].append([snappedf(t["t"], 0.001), snappedf(fired.get(t["id"], NAN), 0.001), snappedf(t["voiced"], 0.001)])
	if rap["intended"] > 0:
		result["rap"] = rap
	report[key] = result
	print("  %s: done%s" % [key, " (failed at %.0f%%)" % result["failed_at_%"] if result["failed"] else ""])
	main.live_audio.stop()


func _attack_report(plucks: Array, onsets: Array, failed_at: float) -> Dictionary:
	## How well the game hears attacks: strums (plucks within 90 ms) are one attack.
	var attacks: Array = []
	for p in plucks:
		if failed_at >= 0.0 and p > failed_at:
			break
		if attacks.is_empty() or p - attacks[-1] > 0.09:
			attacks.append(p)
	var offsets: Array = []
	var used := {}
	for a in attacks:
		var best := -1
		for i in onsets.size():
			if not used.has(i) and absf(onsets[i] - a) <= 0.1 and (best < 0 or absf(onsets[i] - a) < absf(onsets[best] - a)):
				best = i
		if best >= 0:
			used[best] = true
			offsets.append(onsets[best] - a)
	var heard := 0
	for o in onsets:
		if failed_at < 0.0 or o <= failed_at:
			heard += 1
	return {"played": attacks.size(), "detected": offsets.size(), "false_attacks": heard - offsets.size(),
		"offset_ms": _stats(offsets)}


func _piece(play_as: String, part: Dictionary, play: Control) -> String:
	## The input id of a part, as Tune names it (for EXTRA_DELAY).
	if play_as == "pads" and play.playfield.layout.has("cells"):  # a song with its own pad kit
		var cell: Vector2i = part.get("cell", play.playfield.layout["cells"].get(part["lane"], Vector2i(-1, -1)))
		return "%d,%d" % [cell.x, cell.y]
	return part.get("lane", "")


func _band(instruments: PackedStringArray) -> void:
	## Band mode: each player plays perfectly on their own (bot) input, except their first six
	## notes, which come from an input no player listens to: those must not count. (Not from
	## another player's input: a pads player's notes are real drum notes on a drummer's input.)
	## "guitar-buttons", "bass-buttons" and "drums-controller" are game controllers, one each; there's one more guitar
	## that nobody plays, for the wrong notes.
	var song := Songs.load_song("res://songs/demo", "builtin")
	var setup := []
	var known := {}
	Controllers.pretend = {}
	for i in instruments.size() + 1:
		var name: String = instruments[i] if i < instruments.size() else "guitar-buttons"
		var input := "bot:%d" % (i + 1)
		if name.ends_with("-buttons") or name == "drums-controller":
			var id := "Bot %d" % (i + 1)
			Controllers.pretend[CONTROLLER + i] = id
			known[id] = {"name": id, "kind": "guitar", "map": GUITAR_CONTROLLER} if name != "drums-controller" else {"name": id, "kind": "drums", "map": KIT_CONTROLLER}
			input = "guitar:" + id if name != "drums-controller" else "controller"
		if i < instruments.size():
			setup.append({"play_as": name.get_slice("-", 0), "difficulty": 4, "input": input})
	main.settings.data["controllers"] = known
	var band: Control = main.show_band(song, setup)
	for i in 3:
		await get_tree().process_frame
	var events := []  # [time, midi, source]
	for i in band.players.size():
		var p: Dictionary = band.players[i]
		var wrong := "Bot%d" % (band.players.size() + 1)  # nobody's input
		for k in p["targets"].size():
			var t: Dictionary = p["targets"][k]
			if p["buttons"]:
				events.append([float(t["t"]), t, CONTROLLER + (band.players.size() if k < 6 else i), k <= 6 or not t.has("tap") or k % 2 == 0])
				continue
			for part in t["parts"]:
				var midi: int
				if p.has("kit"):
					midi = Instruments.drum_layout_note(p["field"].layout["cells"].get(part["lane"], Vector2i(-1, -1)))
				elif p["play_as"] in ["drums", "pads"]:
					midi = int(main.settings.data["drum_map"][part["lane"]][0])
				else:
					midi = int(part["midi"])
				if p["input"] == "controller" and k >= 6:
					events.append([float(t["t"]), part["lane"], CONTROLLER + i, true])
					continue
				# The first six come only from another player's input: they must be missed.
				events.append([float(t["t"]), midi, wrong if k < 6 else "Bot%d" % (i + 1)])
	events.sort_custom(func(a, b): return a[0] < b[0])
	var duration := Songs.duration(song)
	var next := 0
	var started := false
	while is_instance_valid(band) and main.current == band and band.state == "playing":
		var now: float = main.transport.now()
		started = started or main.transport.playing
		while next < events.size() and events[next][0] <= now:
			var e: Array = events[next]
			next += 1
			if e[1] is Dictionary:
				_strum(e[2], e[1]["parts"].map(func(p): return p["lane"]), e[3])
			elif e[1] is String:
				_hit_kit(e[2], e[1])
			else:
				main.input_hub.inject(e[1], true, e[2])
		if _shot_dir != "" and now > 12.0 and not band.has_meta("shot"):
			band.set_meta("shot", true)
			get_viewport().get_texture().get_image().save_png(_shot_dir.path_join("playtest-band.png"))
		await get_tree().process_frame
	for i in band.players.size():
		var p: Dictionary = band.players[i]
		var hits := 0
		var decoyed := 0
		for k in p["targets"].size():
			var hit: bool = p["targets"][k]["state"] == "hit"
			hits += int(hit)
			decoyed += int(hit and k < 6)
		var key := "band:%s/player%d" % ["+".join(instruments), i + 1]
		report[key] = {"play_as": p["play_as"], "targets": p["targets"].size(), "hit": hits,
			"expected_hits": p["targets"].size() - 6, "decoys_counted": decoyed,
			"accuracy_%": snappedf(p["judge"].accuracy() * 100.0, 0.1), "score": p["judge"].stats["score"],
			"results_shown": band.state == "results"}
		print("  %s: %d of %d hit" % [key, hits, p["targets"].size()])


func _tune(instrument: String) -> void:
	## Run Tune with the bot's (known) delay, save it, and report what it measured.
	var key := "tune-" + instrument
	var s: Dictionary = main.settings.data
	if instrument == "keys":
		s["keyboard_size"] = 25  # every key gets five readings: keep the bot's run short
		s["keyboard_low"] = Instruments.KEYBOARD_SIZES[25]
	if instrument in ["guitar", "bass", "vocals"]:
		_playback = main.live_audio.start_virtual(BUFFER_SECONDS)
		main.live_audio.gate = 0.004
		_voices.clear()
		_sample = 0
	else:
		main.live_audio.stop()
		_playback = null
	var screen: Control = main.show_calibration(instrument)
	for i in 3:
		await get_tree().process_frame
	screen.start()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key)
	var lead := BUFFER_LATER if _playback else 0.0
	var seen := 0
	var events: Array = []  # [time, input, wrong]
	var missed := 0
	var wrong_count := 0
	var started_usec := Time.get_ticks_usec()
	var shot_taken := false
	while is_instance_valid(screen) and screen.state == "running":
		var now: float = screen.clock()
		if not shot_taken and now > 7.0 and _shot_dir != "":
			shot_taken = true
			get_viewport().get_texture().get_image().save_png(_shot_dir.path_join("playtest-tune-%s-running.png" % instrument))
		while seen < screen.notes.size():  # a note just appeared on the track: decide how to play it
			var n: Dictionary = screen.notes[seen]
			seen += 1
			var r := rng.randf()
			if r < 0.08:
				missed += 1
				continue
			var wrong := r < 0.11
			wrong_count += int(wrong)
			var late: float = delay + EXTRA_DELAY.get(instrument, {}).get(n["input"]["id"], 0.0)
			events.append([float(n["t"]) + late + rng.randfn(0.0, 0.004), n["input"], wrong])
			events.sort_custom(func(a, b): return a[0] < b[0])
		while not events.is_empty() and events[0][0] - lead <= now:
			_tune_press(instrument, events[0][1], events[0][2])
			events.pop_front()
		if _playback:
			_feed_audio()
		await get_tree().process_frame
	var result: Dictionary = screen.result
	var detail_error := {}
	for id in result.get("detail", {}):
		var injected: float = EXTRA_DELAY.get(instrument, {}).get(id, 0.0) * 1000.0
		if absf(result["detail"][id] - injected) >= 3.0:
			detail_error[id] = result["detail"][id] - injected
	var short := []
	for input in screen.inputs:
		if screen.readings.get(input["id"], []).size() < 5:
			short.append(input["id"])
	report[key] = {"injected_ms": delay * 1000.0, "measured_ms": result.get("delay_ms", 0.0),
		"spread_ms": result.get("spread_ms", 0.0), "readings": result.get("count", 0), "inputs": screen.inputs.size(),
		"under_5_readings": short, "repeats": screen.groups.size() - screen.inputs.size(),
		"notes_skipped_by_bot": missed, "wrong_inputs_by_bot": wrong_count,
		"per_input_off_by_3ms_or_more": detail_error, "minutes": snappedf((Time.get_ticks_usec() - started_usec) / 6e7, 0.1)}
	if _shot_dir != "":
		get_viewport().get_texture().get_image().save_png(_shot_dir.path_join("playtest-tune-%s.png" % instrument))
	if result.get("count", 0) > 0:
		screen.save()
		report[key]["saved_ms"] = s["input_delay"][instrument]
	print("  %s: measured %s ms (bot is %d ms late)" % [key, result.get("delay_ms", 0.0), roundi(delay * 1000.0)])
	main.live_audio.stop()


func _tune_alone(instrument: String) -> void:
	## Tune by itself, beside loudspeakers. What it finds has to be when the microphone hears each peep, as Tune would time it
	## if a player struck with it.
	_playback = main.live_audio.start_virtual(BUFFER_SECONDS)
	main.live_audio.gate = 0.004
	_voices.clear()
	_sample = 0
	_in_the_room(true)
	var screen: Control = main.show_calibration(instrument)
	for i in 3:
		await get_tree().process_frame
	screen.start_alone()
	var heard := []
	var seen := -1
	while is_instance_valid(screen) and screen.state == "alone":
		_feed_audio()
		for attack in screen._ear.attacks:
			if attack[0] > seen:
				seen = attack[0]
				var t: float = screen._time_of(main.live_audio.usec_of(screen._ear.sample_of(attack)))
				var late := fposmod(t - screen.peep_at(0), screen.PEEP_EVERY)
				heard.append(late)
		await get_tree().process_frame
	var key := "tune-%s-alone" % instrument
	heard.sort()
	report[key] = {"measured_ms": screen.result["delay_ms"], "injected_ms": roundf(1000.0 * heard[heard.size() / 2]) if not heard.is_empty() else -1.0,
		"readings": screen.result["count"], "under_5_readings": [] if screen.result["count"] > 3 else ["peeps"]}
	print("  %s: %s" % [key, report[key]])
	_in_the_room(false)
	main.live_audio.stop()


func _tune_press(instrument: String, input: Dictionary, wrong: bool) -> void:
	match instrument:
		"keys":
			main.input_hub.inject(int(input["midi"]) + (1 if wrong else 0), true, "Bot")
		"drums":
			var lane: String = input["id"]
			if wrong:
				lane = "snare" if lane != "snare" else "kick"
			main.input_hub.inject(int(main.settings.data["drum_map"][lane][0]), true, "Bot")
		"pads":
			var cell: Vector2i = input["cell"]
			if wrong:
				cell = Vector2i((cell.x + 1) % 8, cell.y)
			main.input_hub.inject(Instruments.drum_layout_note(cell), true, "Bot")
		"vocals":
			_voices.append([_sample, _sung_note(int(input["midi"]), 0.004), int(0.25 * AudioServer.get_mix_rate())])
		"guitar", "bass":
			var midi := int(input["midi"]) + (5 if wrong else 0)  # the next string up instead
			if not _plucks.has(midi):
				_plucks[midi] = _render_pluck(midi)
			_voices.append([_sample, _plucks[midi]])


func _fresh_early_late(play: Control) -> bool:
	## True just after a Great or Good, so the screenshot shows its early/late label.
	for b in play.bursts:
		if b["judgement"] in ["great", "good"] and (Time.get_ticks_usec() - b["born"]) < 120000:
			return true
	return false


func _target_time(targets: Array, id: int) -> float:
	for t in targets:
		if t["id"] == id:
			return float(t["t"])
	return 0.0


func _tap(play: Control, midi: int) -> void:
	## A finger down and up on a key of the on-screen keyboard (each note its own finger).
	var field: Control = play.playfield
	var spot: Vector2 = field.key_spot(midi)
	if spot.x < 0:
		return
	_finger = (_finger + 1) % 10
	var down := InputEventScreenTouch.new()
	down.index = _finger
	down.position = field.get_global_transform() * spot
	down.pressed = true
	# Straight into the view, in its own coordinates (headless, the window is tiny and scaled up).
	get_viewport().push_input(down, true)
	var up := down.duplicate()
	up.pressed = false
	get_viewport().push_input(up, true)


func _hold_controller(map: Dictionary) -> void:
	## A pretend game controller, {kind: what its parts send}, or none.
	Controllers.pretend = {} if map.is_empty() else {CONTROLLER: "Bot"}
	main.settings.data["controllers"] = {} if map.is_empty() else {"Bot": {"name": "Bot", "kind": map.keys()[0], "map": map.values()[0]}}
	for instrument in Instruments.OWN_DEFAULT:
		main.settings.data["own_instrument"][instrument] = "buttons" if map.has("guitar") else Instruments.OWN_DEFAULT[instrument]
	Instruments.own_kind = main.settings.data["own_instrument"].duplicate()


func _joy(index: int, down: bool, device := CONTROLLER) -> void:
	var event := InputEventJoypadButton.new()
	event.device = device
	event.button_index = index
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _hit_kit(device: int, lane: String) -> void:
	for down in [true, false]:
		for c in KIT_CONTROLLER[lane].split("+"):
			_joy(int(c.trim_prefix("b")), down, device)
		main.controllers.flush(Time.get_ticks_usec())


func _strum(device: int, frets: Array, strum := true) -> void:
	## These frets and no others (they stay down until the next note), and a strum.
	for held in [false, true]:
		for f in Controllers.FRETS:
			if (f in frets) == held and (f in main.controllers.held(device)) != held:
				_joy(int(GUITAR_CONTROLLER[f].trim_prefix("b")), held, device)
	if strum:
		_joy(12, true, device)
		_joy(12, false, device)


func _press(play_as: String, part: Dictionary, wrong: bool, play: Control) -> void:
	match play_as:
		"buttons":  # the frets of a note (they stay down until the next), and a strum: only every other time where it needs none
			var frets: Array = part["parts"].map(func(p): return p["lane"])
			if wrong:
				frets = [Controllers.FRETS.filter(func(f): return not f in frets)[-1]]
			_strum(CONTROLLER, frets, wrong or not part.has("tap") or int(part["id"]) % 2 == 0)
		"keys":
			if _touch:
				_tap(play, int(part["midi"]) + (1 if wrong else 0))
			else:
				main.input_hub.inject(int(part["midi"]) + (1 if wrong else 0), true, "Bot")
		"drums":
			var lane: String = part["lane"]
			if wrong:
				lane = "snare" if lane != "snare" else "kick"
			var midi := int(main.settings.data["drum_map"][lane][0])
			if main.controllers.has("drums"):
				_hit_kit(CONTROLLER, lane)
			elif main.input_hub.keyboard_enabled and KEYBOARD_DRUMS.has(midi):
				var ev := InputEventKey.new()
				ev.keycode = KEYBOARD_DRUMS[midi]
				ev.pressed = true
				Input.parse_input_event(ev)
				var up := ev.duplicate()
				up.pressed = false
				Input.parse_input_event(up)
			else:
				main.input_hub.inject(midi, true, "Bot")
		"pads":
			if not play.playfield.layout.has("cells"):  # no pad kit: the pads play the drum part's lanes
				var lane: String = part["lane"]
				if wrong:
					lane = "snare" if lane != "snare" else "kick"
				main.input_hub.inject(int(main.settings.data["drum_map"][lane][0]), true, "Bot")
				return
			var cell: Vector2i = part.get("cell", play.playfield.layout["cells"].get(part["lane"], Vector2i(-1, -1)))
			if wrong:  # the pad beside it (on the melodic layout, a semitone off)
				cell = Vector2i(cell.x + 1 if cell.x < 7 else cell.x - 1, cell.y)
			main.input_hub.inject(Instruments.drum_layout_note(cell), true, "Bot")
		"guitar", "bass":
			var midi := int(part["midi"]) + (1 if wrong else 0)
			if part.get("legato", false) and not _voices.is_empty():
				# A hammer-on, pull-off or slide: the string stops at the old pitch and goes on at the
				# new one, about as loud as it was, with no pick attack.
				var last: Array = _voices[-1]
				var ringing := maxi(0, _sample - int(last[0]))
				last.resize(3)
				last[2] = ringing
				_voices.append([_sample, _render_legato(midi, 0.18 * exp(-4.0 * ringing / AudioServer.get_mix_rate()))])
				return
			if not _plucks.has(midi):
				_plucks[midi] = _render_pluck(midi)
			_voices.append([_sample, _plucks[midi]])  # the next sample written: it sounds a buffer later
		"vocals" when part.get("spoken", false):
			if not wrong:  # a rapped syllable can't be out of tune: a wrong one isn't said at all
				_voices.append([part.get("sample", _sample), _sung_note(int(part["midi"]), 0.012), int(float(part["d"]) * AudioServer.get_mix_rate())])
		"vocals":
			var midi := int(part["midi"]) + (2 if wrong else 0)  # a wrong note: a whole tone off
			_voices.append([part.get("sample", _sample), _sung_note(midi), int(float(part["d"]) * AudioServer.get_mix_rate())])


# ---- the virtual instrument ---------------------------------------------------------------------

func _prepare_plucks(targets: Array, bass: bool) -> void:
	_voices.clear()
	_sample = 0
	for t in targets:
		for p in t["parts"]:
			for m in [int(p["midi"]), int(p["midi"]) + 1]:
				if not _plucks.has(m):
					_plucks[m] = _render_pluck(m)


func _sung_note(midi: int, attack := 0.03, seconds := 2.2) -> PackedFloat32Array:
	## A voice-like "ah" (harmonics under two formants) with vibrato, cached per pitch.
	var key := midi * 1000 + int(attack * 1000.0)
	if _sung.has(key):
		return _sung[key]
	var rate := AudioServer.get_mix_rate()
	var n := int(rate * seconds)
	var out := PackedFloat32Array()
	out.resize(n)
	var base := 440.0 * pow(2.0, (midi - 69) / 12.0)
	var gains := []
	for h in range(1, 13):
		var f := base * h
		if f > 4500.0:
			break
		gains.append((exp(-pow((f - 700.0) / 260.0, 2.0)) + 0.7 * exp(-pow((f - 1150.0) / 300.0, 2.0)) + 0.15) / h)
	var phase := 0.0
	for i in n:
		var t := i / rate
		var depth := 0.22 * clampf((t - 0.15) / 0.2, 0.0, 1.0)
		phase += TAU * base * pow(2.0, depth * sin(TAU * 5.4 * t) / 12.0) / rate
		var v := 0.0
		for h in gains.size():
			v += gains[h] * sin((h + 1) * phase)
		out[i] = v * 0.12 * minf(1.0, t / attack)
	_sung[key] = out
	return out


func _with_legato(song: Dictionary) -> Dictionary:
	## The demo with its bass line's moves to a new chord played legato: a hammer-on or
	## pull-off for a move of up to four semitones, a slide for wider ones.
	var copy := song.duplicate(true)
	var notes: Array = copy["chart"]["tracks"]["bass"]["notes"]
	for i in range(1, notes.size()):
		var a: Dictionary = notes[i - 1]
		var b: Dictionary = notes[i]
		var gap := float(b["t"]) - (float(a["t"]) + float(a["d"]))
		var step := int(b["midi"]) - int(a["midi"])
		if step != 0 and gap < 0.1:
			b["tech"] = "slide" if absi(step) >= 5 else ("hammer" if step > 0 else "pull")
	return copy


func _with_rap(song: Dictionary) -> Dictionary:
	## The demo with its vocals from 12 s to 24 s rapped: eighths, with a sixteenth on every other beat.
	var copy := song.duplicate(true)
	var track: Dictionary = copy["chart"]["tracks"]["vocals"]
	track["notes"] = track["notes"].filter(func(n): return float(n["t"]) + float(n["d"]) < 11.8 or float(n["t"]) > 24.2)
	var spoken := []
	var beats: Array = copy["chart"]["tempo"]["beats"]
	for i in beats.size() - 1:
		if beats[i] < 12.0 or beats[i + 1] > 24.0:
			continue
		var gap: float = beats[i + 1] - beats[i]
		for at in ([0.0, 0.5] if i % 2 else [0.0, 0.25, 0.5]):
			spoken.append({"t": float(beats[i]) + gap * at, "d": 0.11 if gap * 0.25 < 0.2 else 0.15, "vel": 0.8})
	track["spoken"] = spoken
	return copy


func _render_legato(midi: int, level: float) -> PackedFloat32Array:
	## The string going on at a new pitch: no attack, the same decay.
	var rate := AudioServer.get_mix_rate()
	var hz := 440.0 * pow(2.0, (midi - 69) / 12.0)
	var n := int(rate * 0.6)
	var out := PackedFloat32Array()
	out.resize(n)
	var harmonics := mini(6, int(5000.0 / hz))
	for i in n:
		var t := i / rate
		var v := 0.0
		for h in range(1, harmonics + 1):
			v += sin(TAU * hz * h * t) / h
		out[i] = v * level * exp(-t * 4.0) * minf(1.0, t / 0.004)  # 4 ms in: just enough not to click
	return out


func _render_pluck(midi: int) -> PackedFloat32Array:
	## A plucked string: harmonics falling off as 1/n, a quick attack and a decay.
	var rate := AudioServer.get_mix_rate()
	var hz := 440.0 * pow(2.0, (midi - 69) / 12.0)
	var n := int(rate * 0.9)
	var out := PackedFloat32Array()
	out.resize(n)
	var harmonics := mini(6, int(5000.0 / hz))
	for i in n:
		var t := i / rate
		var v := 0.0
		for h in range(1, harmonics + 1):
			v += sin(TAU * hz * h * t) / h
		out[i] = v * 0.18 * exp(-t * 4.0) * minf(1.0, t / 0.003)
	return out


func _sample_for(song_time: float) -> int:
	## The sample to write for something to sound at `song_time`. The audio driver takes samples a
	## chunk at a time (93 ms on the silent one CI uses), so "the next sample" can be most of a
	## chunk late; the middle of the recent readings of where the writing is at is exact enough.
	var sorted := _heads.duplicate()
	sorted.sort()
	var zero: float = sorted[sorted.size() / 2]
	return maxi(_sample, roundi((song_time - zero) * AudioServer.get_mix_rate()))


func _in_the_room(on: bool) -> void:
	if _loudspeakers:
		for i in AudioServer.get_bus_effect_count(0):
			if AudioServer.get_bus_effect(0, i) == _loudspeakers:
				AudioServer.remove_bus_effect(0, i)
				break
		_loudspeakers = null
	_air.clear()
	if on:
		_loudspeakers = AudioEffectCapture.new()
		_loudspeakers.buffer_length = 0.5
		AudioServer.add_bus_effect(0, _loudspeakers)


func _add_the_song(buf: PackedVector2Array) -> void:
	## What the game plays, some 100 ms later, with an echo and as little bass as small loudspeakers have.
	var keep := exp(-TAU * 120.0 / AudioServer.get_mix_rate())
	for v in _loudspeakers.get_buffer(_loudspeakers.get_frames_available()):
		var x := (v.x + v.y) * 0.5 * ROOM
		_cone = Vector2(x, keep * (_cone.y + x - _cone.x))
		_air.append(_cone.y)
	var late := int(0.1 * AudioServer.get_mix_rate())
	var echo := int(0.013 * AudioServer.get_mix_rate())
	if _air.size() > late + buf.size():  # (always as late: else the start can leave up to a buffer more, for good)
		_air = _air.slice(-late - buf.size())
	for i in mini(buf.size(), _air.size() - late):
		var x := _air[i + echo] + 0.4 * _air[i]
		buf[i] += Vector2(x, x)
	if _air.size() > late:
		_air = _air.slice(mini(buf.size(), _air.size() - late))


func _feed_audio() -> void:
	var frames := _playback.get_frames_available()
	if frames <= 0:
		return
	var buf := PackedVector2Array()
	buf.resize(frames)
	for i in frames:
		buf[i] = Vector2.ZERO
	var keep := []
	for v in _voices:
		var start: int = v[0]
		var data: PackedFloat32Array = v[1]
		var length: int = mini(data.size(), v[2]) if v.size() > 2 else data.size()
		var from := maxi(0, _sample - start)
		var to := mini(length, _sample + frames - start)
		for j in range(from, to):
			var x := data[j]
			buf[start + j - _sample] += Vector2(x, x)
		if to < length:
			keep.append(v)
	_voices = keep
	if _loudspeakers:
		_add_the_song(buf)
	_playback.push_buffer(buf)
	_sample += frames


# ---- the report ------------------------------------------------------------------------------------

func _summarise(play: Control, targets: Array, intents: Dictionary, fired: Dictionary, frame_ms: Array,
		fps: Array, clock: Array, failed_at: float) -> Dictionary:
	var counts := {"targets": targets.size(), "intended_hits": 0, "judged_hit_of_intended": 0,
		"intended_misses": 0, "judged_hit_of_intended_miss": 0, "wrong_notes": 0, "judged_hit_of_wrong": 0}
	var judgements := {"perfect": 0, "great": 0, "good": 0}
	var lateness := []  # judged time - target time, for intended hits
	var pipeline := []  # judged time - when the bot actually pressed
	for t in targets:
		if failed_at >= 0.0 and float(t["t"]) > failed_at - 0.2:
			break  # the song stopped here
		var intent: Dictionary = intents.get(t["id"], {})
		var hit: bool = t["state"] == "hit"
		match intent.get("intent", ""):
			"hit":
				counts["intended_hits"] += 1
				if hit:
					counts["judged_hit_of_intended"] += 1
					judgements[t["judgement"]] += 1
					lateness.append(float(t["hit_time"]) - float(t["t"]))
					if fired.has(t["id"]):
						pipeline.append(float(t["hit_time"]) - float(t["t"]) - float(fired[t["id"]]))
			"miss":
				counts["intended_misses"] += 1
				counts["judged_hit_of_intended_miss"] += int(hit)
			"wrong":
				counts["wrong_notes"] += 1
				counts["judged_hit_of_wrong"] += int(hit)
	var stats: Dictionary = play.judge.stats
	frame_ms.sort()
	var drift := 0.0
	if clock.size() >= 2:
		var a: Array = clock[0]
		var b: Array = clock[-1]
		drift = (b[1] - a[1]) - (b[0] - a[0]) * float(main.transport.speed)
	return {
		"counts": counts,
		"recognised_%": snappedf(100.0 * counts["judged_hit_of_intended"] / maxf(1.0, counts["intended_hits"]), 0.1),
		"judgements": judgements,
		"timing_ms": _stats(lateness),
		"input_pipeline_delay_ms": _stats(pipeline),
		"score": stats["score"], "accuracy_%": snappedf(play.judge.accuracy() * 100.0, 0.1),
		"best_streak": stats["best_streak"],
		"listen_back_ms": _heard_back(play, targets, fired),
		"fps": {"median": _median(fps), "min": fps.min() if not fps.is_empty() else 0},
		"frame_ms": {"median": snappedf(_median(frame_ms), 0.1),
			"p99": snappedf(frame_ms[int(frame_ms.size() * 0.99)] if not frame_ms.is_empty() else 0.0, 0.1),
			"max": snappedf(frame_ms.max() if not frame_ms.is_empty() else 0.0, 0.1)},
		"clock_drift_ms": snappedf(drift * 1000.0, 0.1),
	}


func _heard_back(play: Control, targets: Array, fired: Dictionary) -> Dictionary:
	## Listening back: how far each note in the recording is from when it was judged to be played
	## (sung notes, which are judged on pitch: from when the bot sang them).
	var tracks: Dictionary = play.listening.take.tracks()
	var offsets := []
	if tracks.has("sound"):
		var wav: AudioStreamWAV = tracks["sound"][0]
		var pcm := wav.data  # once: asking for it copies it
		var step := int(wav.mix_rate * 0.004)
		for t in targets:
			if t["state"] != "hit" or not fired.has(t["id"]):
				continue
			var at: float = float(t["t"]) + float(fired[t["id"]]) - play._delay() if t["kind"] == "sung" else float(t["hit_time"])
			var levels := []  # the sound's level every 4 ms around then
			for k in range(-40, 41):
				var from := int(at * wav.mix_rate) + k * step
				var top := 0.0
				for i in range(from, from + step, 3):
					if i >= 0 and i * 2 + 1 < pcm.size():
						top = maxf(top, absf(pcm.decode_s16(i * 2)))
				levels.append(top)
			var most := 600.0
			var found := NAN
			for k in range(6, levels.size() - 3):  # the steepest rise: louder than just before
				var rise: float = maxf(levels[k], levels[k + 1]) - levels.slice(k - 6, k).max()
				if rise > most:
					most = rise
					found = (k - 40) * 0.004
			if not is_nan(found):
				offsets.append(found)
	else:
		for t in targets:  # a chord is judged by its first key: the note closest to that
			var nearest := INF
			for n in play.listening.take.notes if t["state"] == "hit" else []:
				if absf(float(n[0]) - float(t["hit_time"])) < absf(nearest):
					nearest = float(n[0]) - float(t["hit_time"])
			if absf(nearest) < 0.1:
				offsets.append(nearest)
	return _stats(offsets)


static func _median(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var v := values.duplicate()
	v.sort()
	return float(v[v.size() / 2])


static func _stats(values: Array) -> Dictionary:
	if values.is_empty():
		return {}
	var mean := 0.0
	for v in values:
		mean += v
	mean /= values.size()
	var sd := 0.0
	for v in values:
		sd += (v - mean) * (v - mean)
	sd = sqrt(sd / values.size())
	return {"mean": snappedf(mean * 1000.0, 0.1), "sd": snappedf(sd * 1000.0, 0.1),
		"median": snappedf(_median(values) * 1000.0, 0.1), "n": values.size()}
