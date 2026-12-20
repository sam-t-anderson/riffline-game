## Player settings, saved as JSON in user://settings.json.
extends RefCounted

const Instruments := preload("res://scripts/instruments.gd")
const PATH := "user://settings.json"

var data := {
	"play_as": "drums",
	"difficulty": 2,
	"mode": "names",  ## "names" | "diagram"
	"perspective": true,
	"speed": 1.0,
	"wait_mode": false,
	"octave_lenient": false,
	"part_volume": 0.25,
	## How late each instrument's notes reach the game, in ms (set by hand, or measured by Tune).
	"input_delay": {"keys": 0.0, "drums": 0.0, "pads": 0.0, "guitar": 0.0, "bass": 0.0, "vocals": 0.0},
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
	"hear_part": false,  ## guitar, bass, keys and drums: the game plays your part too (part_sound.gd)
	"follow_me": false,  ## the difficulty goes up and down with how you play (follow.gd)
	"listen_back": true,  ## keep each run (in memory) until the next, to hear it after the song
	"take_level": 0.0,  ## listening back: how much louder (dB) you are than usual against the song
	"race_best": true,  ## while playing, how far ahead of your best run you are
	"hands_free": true,  ## after a song, two quick hits on your instrument choose what's next
	"count_in": true,  ## a bar of clicks at the song's tempo before it starts
	"metronome": false,  ## clicks on every beat while playing
	"even_volume": true,  ## play every song at about the same loudness
	"reduce_motion": false,  ## a still backdrop and quick screen changes
	"ui_scale": 1.0,  ## size of menus and text: 0.75 to 1.5
	"fullscreen": false,
	"vsync": true,  ## play a snippet of the selected song in the song list
	"library_sort": "title",  ## title | artist | added | played | best
	"favourites_only": false,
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
	"own_instrument": {"guitar": "6", "bass": "4"},  ## 6/7/8-string or ukulele; 4/5/6-string bass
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


func load_file() -> void:
	var text := FileAccess.get_file_as_string(PATH)
	if text.is_empty():
		return
	var saved = JSON.parse_string(text)
	if typeof(saved) != TYPE_DICTIONARY:
		return
	for key in saved:
		if data.has(key):
			data[key] = saved[key]
	if saved.has("latency_ms") and not saved.has("input_delay"):  # the old single offset
		for instrument in data["input_delay"]:
			data["input_delay"][instrument] = float(saved["latency_ms"])
	if not saved.has("key_labels") and data["drum_style"] == "kit":
		data["drum_style"] = "fan"  # settings from before the fan view: start with it once
	repair()


func repair() -> void:
	## Fill in what older settings (or a backup) lack or have wrong.
	for instrument in ["keys", "drums", "pads", "guitar", "bass", "vocals"]:
		if not data["input_delay"].has(instrument):
			data["input_delay"][instrument] = 0.0
	for instrument in Instruments.OWN_DEFAULT:
		var kind = data["own_instrument"].get(instrument)
		if not (kind is String) or not Instruments.OWN_INSTRUMENTS[instrument].has(kind):
			data["own_instrument"][instrument] = Instruments.OWN_DEFAULT[instrument]
	for lane in Instruments.DEFAULT_DRUM_MAP:
		if not data["drum_map"].has(lane):
			data["drum_map"][lane] = Instruments.DEFAULT_DRUM_MAP[lane].duplicate()


func save() -> void:
	if not persist:
		return
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(data, " "))


func get_value(key: String):
	return data[key]


func set_value(key: String, value) -> void:
	data[key] = value


func tuning_for(song_id: String, play_as: String) -> String:
	## The tuning a song's part is played in: the one the player chose for it, else
	## their own instrument when it isn't a standard 6-string guitar or 4-string bass.
	var chosen: String = data["tuning_choice"].get("%s:%s" % [song_id, play_as], "")
	if chosen.is_empty() and play_as in ["guitar", "bass"] and not Instruments.owns_standard(play_as):
		return "own"
	return chosen


func keyboard() -> Vector2i:
	return Instruments.keyboard_range(int(data["keyboard_size"]), int(data["keyboard_low"]))
