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
	"latency_ms": 0.0,
	"keyboard_size": 61,
	"keyboard_low": 36,
	"drum_style": "kit",  ## "kit" | "lanes" | "lanes-bar"
	"computer_keyboard": false,
	"audio_input": false,
	"audio_input_device": "Default",
	"audio_channel": 0,
	"input_gate": 0.008,
	"drum_map": Instruments.DEFAULT_DRUM_MAP.duplicate(true),
	"onboarded": false,  ## the welcome flow has been completed (or skipped)
	"seen_hint": {},  ## instrument -> true once its how-to-play hint was shown
	"tuning_choice": {},  ## "song id:instrument" -> tuning id the player switched to
	"engine_command": "",  ## e.g. "C:/Python/python.exe -m riffline"; empty = find it
	"lessons_done": {},  ## lesson id -> true once finished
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


func keyboard() -> Vector2i:
	return Instruments.keyboard_range(int(data["keyboard_size"]), int(data["keyboard_low"]))
