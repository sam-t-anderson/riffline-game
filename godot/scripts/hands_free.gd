## Choosing what happens next without putting the instrument down: after a song, hit the crash
## twice to play it again, the floor tom twice for the song list... A line under the buttons says
## what does what. It takes a pause, two quick hits on the same thing and a moment of nothing
## else, so playing on after the song doesn't set it off.
extends Label

const Ahead := preload("res://scripts/ahead.gd")
const D := preload("res://scripts/draw.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Words := preload("res://scripts/words.gd")

const TWICE := 0.7  ## seconds between the two hits, at most
const QUIET := 0.8  ## seconds without playing before them, at least...
const SETTLE := 0.45  ## ...and after them, before it happens
const GRACE := 1.5  ## seconds after a window opens that don't count: the song's last hits

var main: Node
var play_as := ""
var actions: Array = []  ## [[what it does, Callable]], the main one first
var spots: Array = []  ## [[what to hit, the name of it]], as many as there are actions
var _opened := 0
var _last := -1  ## which spot was hit last...
var _last_at := -1.0e9  ## ...and when (s)
var _first := false  ## the last hit came after a pause
var _onset := -1
var _unclear := 0.0  ## seconds since a picked note whose pitch isn't clear yet
var _chosen := -1  ## the action about to happen, unless you play on
var _done := false


static func create(main_node: Node, instrument: String, tuning: Dictionary, choices: Array) -> Label:
	var out: Label = Ahead.script("res://scripts/hands_free.gd").new()
	out.main = main_node
	out.play_as = instrument
	out.spots = spots_for(instrument, main_node.settings.keyboard(), tuning)
	out.actions = choices.slice(0, out.spots.size())
	return out


static func spots_for(instrument: String, keyboard: Vector2i, tuning: Dictionary) -> Array:
	## The three easiest things to hit on purpose on each instrument.
	match instrument:
		"drums":
			return [["crash", Words.t("Crash")], ["ride", Words.t("Ride")], ["tom3", Words.t("Floor tom")]]
		"keys":
			return [[keyboard.y, Words.t("Highest key")], [keyboard.x, Words.t("Lowest key")]]
		"pads":
			return [[Vector2i(7, 7), Words.t("Top right pad")], [Vector2i(0, 7), Words.t("Top left pad")], [Vector2i(7, 0), Words.t("Bottom right pad")]]
		"guitar", "bass":
			var strings: Array = tuning.get("strings", [])
			return [[int(strings.min()), Words.t("Lowest string, open")], [int(strings.max()), Words.t("Highest string, open")]] if not strings.is_empty() else []
	return []


func _ready() -> void:
	autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_theme_font_size_override("font_size", 14)
	add_theme_color_override("font_color", D.MUTED)
	_opened = Time.get_ticks_msec()
	text = legend()
	visible = text != "" and listening()
	main.input_hub.note.connect(_on_note)
	if main.live_audio.active:
		_onset = main.live_audio.last_onset_usec


func _exit_tree() -> void:
	if main.input_hub.note.is_connected(_on_note):
		main.input_hub.note.disconnect(_on_note)


func listening() -> bool:
	## Only worth mentioning when there's an instrument to hear.
	return main.live_audio.active if play_as in ["guitar", "bass"] and main.input_hub.devices().is_empty() \
		else not main.input_hub.devices().is_empty()


func legend() -> String:
	var out := []
	for i in actions.size():
		out.append(tr("%s twice: %s") % [spots[i][1], Words.in_sentence(str(actions[i][0])) if i else actions[i][0]])
	return "   ·   ".join(out)


func _on_note(midi: int, _velocity: float, on: bool, _time: int, source: String) -> void:
	if not on or source == "Computer keyboard" or source == "Touch" or not can_process():  # (put aside while listening back)
		return
	match play_as:
		"drums":
			hit(Instruments.lane_for_note(main.settings.data["drum_map"], midi), _now())
		"pads":
			hit(Instruments.launchpad_pad(midi), _now())
		_:
			hit(midi, _now())


func _process(delta: float) -> void:
	settle(_now())
	# Guitar and bass through an audio input: an open string picked twice.
	if not play_as in ["guitar", "bass"] or not main.live_audio.active or main.live_audio.last_onset_usec == _onset:
		return
	var heard: Dictionary = main.live_audio.analyse(440.0)
	var clear: bool = heard["clarity"] >= 0.85 and not is_nan(heard["midi"])
	_unclear += delta
	if clear or _unclear > 0.15:  # (a chord or a muted string is still playing on)
		_onset = main.live_audio.last_onset_usec
		_unclear = 0.0
		hit(roundi(heard["midi"]) if clear else -1, _now())


func _now() -> float:
	return (Time.get_ticks_msec() - _opened) / 1000.0


func hit(what, at: float) -> void:
	## Something was played `at` seconds after the window opened.
	var which := -1
	for i in actions.size():
		if typeof(spots[i][0]) == typeof(what) and spots[i][0] == what:
			which = i
	var pause := at - _last_at
	_choose(which if at >= GRACE and which >= 0 and which == _last and _first and pause <= TWICE else -1)
	_first = at >= GRACE and pause >= QUIET  # hitting anything else in between starts over
	_last = which
	_last_at = at


func settle(at: float) -> int:
	## Runs the chosen action once nothing else has been played for a moment. Its number, or -1.
	if _done or _chosen < 0 or at - _last_at < SETTLE:
		return -1
	_done = true
	actions[_chosen][1].call()
	return _chosen


func _choose(which: int) -> void:
	if which == _chosen:
		return
	_chosen = which
	text = legend() if which < 0 else str(actions[which][0])
	add_theme_color_override("font_color", D.MUTED if which < 0 else D.GOOD)
