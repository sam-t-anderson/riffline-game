## Player settings, saved as JSON in user://settings.json.
extends RefCounted

const Instruments := preload("res://scripts/instruments.gd")
const SafeFile := preload("res://scripts/safe_file.gd")
const Shape := preload("res://scripts/shape.gd")
const Controllers := preload("res://scripts/controllers.gd")
const PATH := "user://settings.json"

var data := {
	"play_as": "drums",
	"difficulty": 2,
	"mode": "names",  ## "names" | "diagram"
	"perspective": true,
	"speed": 1.0,
	"wait_mode": false,
	"listen_first": false,  ## listen, then play: the song two bars at a time (screens/play/by_ear.gd)
	"octave_lenient": false,
	"part_volume": 0.25,
	## How late each instrument's notes reach the game, in ms (set by hand, or measured by Tune).
	"input_delay": {"keys": 0.0, "drums": 0.0, "pads": 0.0, "guitar": 0.0, "bass": 0.0, "vocals": 0.0, "buttons": 0.0},
	"vocals_any_octave": true,  ## sing in your own octave: any octave of the note counts
	"input_delay_detail": {},  ## instrument -> {input id: ms more or less than its delay}, from Tune
	"input_delay_found": {},  ## instrument -> its delay as the game found it out by itself (Calibration.find_out)
	"fail_mode": "off",
	"note_speed": 1.0,  ## how fast notes travel: 1.0 shows 2.4 s of the song
	"colour_blind": false,  ## Okabe-Ito colours for judgements and lanes
	"left_handed": false,  ## mirror the guitar/bass neck and the drum kit
	"language": "",  ## a code such as "es"; "": the computer's, when the game has it (words.gd)
	"previews": true,
	"daily": {},  ## today's practice: the plan and what's done (main.gd todays_plan)
	"menu_sounds": true,
	"tap_sounds": true,  ## drums and keys on the screen or the computer keyboard make a sound
	"guide_tone": false,  ## vocals: a soft tone sings your part with you
	"hear_part": false,
	"note_cues": false,  ## a short sound just before each note, saying what's coming (note_cues.gd)
	"cue_lead": 0.5,  ## how early, in beats  ## guitar, bass, keys and drums: the game plays your part too (part_sound.gd)
	"follow_me": false,  ## the difficulty goes up and down with how you play (follow.gd)
	"listen_back": true,  ## keep each run (in memory) until the next, to hear it after the song
	"take_level": 0.0,  ## listening back: how much louder (dB) you are than usual against the song
	"race_best": true,  ## while playing, how far ahead of your best run you are
	"hands_free": true,  ## after a song, two quick hits on your instrument choose what's next
	"count_in": true,  ## a bar of clicks at the song's tempo before it starts
	"metronome": false,  ## clicks on every beat while playing
	"even_volume": true,  ## play every song at about the same loudness
	"reduce_motion": false,  ## a still backdrop and quick screen changes
	"high_contrast": false,  ## brighter quieter words and edges (draw.gd set_contrast)
	"follow_system": true,  ## the two above come on when the computer asks for them, until the player chooses
	"ui_scale": 1.0,  ## size of menus and text: 0.75 to 1.5
	"fullscreen": false,
	"window_place": [],  ## [x, y, width, height, maximised (0 or 1)] where the window was last, on a computer
	"pause_away": true,  ## a song pauses when the game is no longer in front (another window, a call on a phone)
	"last_song": "",  ## the song chosen last in the song list, to open it on
	"vsync": true,  ## play a snippet of the selected song in the song list
	"library_sort": "title",  ## title | artist | added | played | best
	"library_show": "all",  ## which songs the song list shows (library.gd SHOWS)
	"volume": {"master": 1.0, "music": 1.0, "click": 0.8, "effects": 0.9},  ## "off" | "forgiving" | "normal" | "strict": songs stop when the meter runs out
	"keyboard_size": 61,
	"keyboard_low": 36,
	"drum_style": "fan",  ## "fan" | "kit" (laid out like the photo) | "lanes" | "lanes-bar"
	"key_labels": false,  ## note names on every key of the keyboard view
	"keys_hand": "both",  ## keys: "both", or practise "left" or "right" alone
	"kit_layout": {},  ## piece -> [across, depth, radius] from the kit layout editor ({}: the default kit)
	"computer_keyboard": false,
	"audio_input": false,
	"audio_input_device": "Default",
	"audio_channel": 0,
	"input_gate": 0.008,
	"drum_map": Instruments.DEFAULT_DRUM_MAP.duplicate(true),
	"onboarded": false,  ## the welcome flow has been completed (or skipped)
	"seen_hint": {},  ## instrument -> true once its how-to-play hint was shown
	"tuning_choice": {},  ## "song id:instrument" -> tuning id the player switched to
	"own_instrument": {"guitar": "6", "bass": "4"},  ## 6/7/8-string or ukulele; 4/5/6-string bass; "buttons": a game controller
	"own_strings": {"guitar": "6", "bass": "4"},  ## what they were before "buttons", to go back to
	"controllers": {},  ## guitars and drum kits that are game controllers, as the player set them up (controllers.gd)
	"nvidia_terms": "",  ## the NVIDIA terms the player accepted (engine_download.gd): the text's SHA-256
	"engine_command": "",  ## e.g. "C:/Python/python.exe -m riffline"; empty = find it
	"lessons_done": {},  ## lesson id -> true once finished
	"backgrounds": true,  ## show songs' background pictures and videos while playing
	"background_dim": 0.6,  ## how much a background is darkened behind the highway
	"pads_layout": "kit",  ## what the pads play: "kit" (the song's pad kit or drums) or "melodic" (the keys part)
	"pad_lights": true,  ## light a Launchpad's pads (desktop, through the engine's MIDI bridge)
	"pad_effects": true,  ## light effects when pads are hit (on the pads and on screen)
	"pad_effect_set": ["burst", "ripple", "spiral", "drip", "sparkle"],
	"pad_colors": {"ready_from": "2846ff", "ready_to": "3cff8c", "hit": "ffffff", "miss": "ff2828"},
}
var persist := true  ## off for screenshots and tests

## What's in the settings that are lists of things, as shape.gd wants it.
const FORMS := {"controllers": {"*": {"name!": "", "kind!": "", "map!": {"*": ""}}},
	"input_delay_detail": {"*": {"*": 0.0}}, "input_delay_found": {"*": 0.0}, "seen_hint": {"*": true}, "lessons_done": {"*": true},
	"tuning_choice": {"*": ""}, "kit_layout": {"*": [0.0]}, "pad_effect_set": [""], "window_place": [0.0],
	"daily": {"day!": "", "play_as!": "", "steps!": [{"kind!": "", "title!": "", "why": "", "lesson?": "", "song?": "", "name?": "", "start?": 0.0, "end?": 0.0,
		"difficulty?": 1.0}], "done!": [true], "language?": ""}}
const CHOICES := {"mode": ["names", "diagram"], "fail_mode": ["off", "forgiving", "normal", "strict"], "drum_style": ["fan", "kit", "lanes", "lanes-bar"],
	"keys_hand": ["both", "left", "right"], "pads_layout": ["kit", "melodic"], "library_sort": ["title", "artist", "added", "played", "best", "easiest", "hardest"],
	"library_show": ["all", "favourites", "mine", "new", "easy", "hard", "recent"], "cue_lead": [0.25, 0.5, 1.0],
	"play_as": Instruments.PLAY_AS, "keyboard_size": [25, 32, 37, 49, 61, 76, 88], "audio_channel": [0, 1]}
const RANGES := {"difficulty": [1, 4], "speed": [0.25, 1.5], "part_volume": [0.0, 1.0], "note_speed": [0.5, 2.5], "ui_scale": [0.75, 1.5],
	"background_dim": [0.0, 1.0], "input_gate": [0.0005, 0.1], "take_level": [-12.0, 12.0], "keyboard_low": [0, 103]}


func load_file() -> void:
	var saved: Variant = SafeFile.read_json(PATH, func(v): return typeof(v) == TYPE_DICTIONARY)
	if saved != null:
		take(saved)


func take(saved: Dictionary) -> void:
	## Saved settings, as far as they make sense.
	for key in saved:
		if data.has(key):
			data[key] = Shape.like(data[key], saved[key])
	if saved.has("latency_ms") and not saved.has("input_delay"):  # the old single offset
		for instrument in data["input_delay"]:
			data["input_delay"][instrument] = float(Shape.like(0.0, saved["latency_ms"]))
	if saved.get("favourites_only", false) == true and not saved.has("library_show"):
		data["library_show"] = "favourites"  # the switch that was there before
	if not saved.has("key_labels") and data["drum_style"] == "kit":
		data["drum_style"] = "fan"  # settings from before the fan view: start with it once
	repair()


func repair() -> void:
	## Fill in what older settings (or a backup) lack or have wrong.
	for key in FORMS:
		var right: Variant = Shape.fit(FORMS[key], data[key])
		data[key] = right if right != null else _default(key)
	for key in CHOICES:
		if not data[key] in CHOICES[key]:
			data[key] = _default(key)
	for key in RANGES:
		data[key] = clamp(data[key], RANGES[key][0], RANGES[key][1])
	for name in data["volume"]:
		data["volume"][name] = clampf(data["volume"][name], 0.0, 1.0)
	for name in data["pad_colors"]:
		if not Color.html_is_valid(data["pad_colors"][name]):
			data["pad_colors"][name] = _default("pad_colors")[name]
	for instrument in ["keys", "drums", "pads", "guitar", "bass", "vocals", "buttons"]:
		if not data["input_delay"].has(instrument):
			data["input_delay"][instrument] = 0.0
	for instrument in Instruments.OWN_DEFAULT:
		var kind = data["own_instrument"].get(instrument)
		if not (kind is String) or not Instruments.OWN_INSTRUMENTS[instrument].has(kind):
			data["own_instrument"][instrument] = Instruments.OWN_DEFAULT[instrument]
		var strings = data["own_strings"].get(instrument)
		if not (strings is String) or strings == "buttons" or not Instruments.OWN_INSTRUMENTS[instrument].has(strings):
			data["own_strings"][instrument] = Instruments.OWN_DEFAULT[instrument]
	for id in data["controllers"].keys():
		var map: Dictionary = data["controllers"][id]["map"]
		for part in map.keys():
			if not Controllers.is_code(map[part]):
				map.erase(part)
		if not data["controllers"][id]["kind"] in ["guitar", "drums"] or map.is_empty():
			data["controllers"].erase(id)
	for lane in Instruments.DEFAULT_DRUM_MAP:
		if not data["drum_map"].has(lane) or data["drum_map"][lane].is_empty():
			data["drum_map"][lane] = Instruments.DEFAULT_DRUM_MAP[lane].duplicate()


func own(instrument: String, kind: String) -> void:
	## What the player's guitar or bass is from now on: OWN_INSTRUMENTS, or "strings": what it was before five buttons.
	var now: Dictionary = data["own_instrument"]
	if kind == "strings":
		kind = data["own_strings"][instrument] if now[instrument] == "buttons" else now[instrument]
	elif kind == "buttons" and now[instrument] != "buttons":
		data["own_strings"][instrument] = now[instrument]
	now[instrument] = kind
	Instruments.own_kind = now.duplicate()


func save() -> void:
	if not persist:
		return
	SafeFile.write(PATH, JSON.stringify(data, " "), true)


func _default(key: String) -> Variant:
	return get_script().new().data[key]


func get_value(key: String):
	return data[key]


func set_value(key: String, value) -> void:
	data[key] = value


func tuning_for(song_id: String, play_as: String) -> String:
	## The tuning a song's part is played in: the one the player chose for it, else
	## their own instrument when it isn't a standard 6-string guitar or 4-string bass.
	if Instruments.on_buttons(play_as):
		return "own"  # (a tuning makes no difference to five buttons)
	var chosen: String = data["tuning_choice"].get("%s:%s" % [song_id, play_as], "")
	if chosen.is_empty() and play_as in ["guitar", "bass"] and not Instruments.owns_standard(play_as):
		return "own"
	return chosen


func keyboard() -> Vector2i:
	return Instruments.keyboard_range(int(data["keyboard_size"]), int(data["keyboard_low"]))
