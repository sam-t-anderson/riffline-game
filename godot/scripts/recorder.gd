## Somebody plays along with the song, and this keeps it, to be written into the chart (passage.gd): the notes of a
## MIDI instrument or the computer keyboard; for guitar, bass and a voice also the sound of a microphone or audio input,
## which by_ear.gd makes notes of once it's all there.
extends RefCounted

const ByEar := preload("res://scripts/by_ear.gd")
const Calibration := preload("res://scripts/calibration.gd")
const Instruments := preload("res://scripts/instruments.gd")

var play_as: String
var strums := false  ## guitar, by its sound: chords are strummed, not single notes picked
var notes: Array = []  ## from MIDI: {"t", "end", "vel" and "midi" or "piece"}, in song time
var strokes := 0  ## heard so far, for the player to see that something is
var _main: Node
var _track: Dictionary
var _cents: float  ## how far the recording is off A = 440
var _held := {}  ## MIDI note -> the note that's still down
var _hub_mode: String
var _onset := -1
var _pcm := PackedFloat32Array()
var _song := PackedFloat32Array()  ## what the game played meanwhile: the microphone may have heard that too
var _starts: Array = []  ## song time of the first sample, as each piece of sound tells it


func _init(main: Node, part: String, track: Dictionary, reference_cents := 0.0) -> void:
	_main = main
	play_as = part
	_track = track
	_cents = reference_cents
	_hub_mode = main.input_hub.keyboard_mode
	main.input_hub.keyboard_mode = "drums" if part == "drums" else "keys"  # a bass line can be played on keys
	main.input_hub.keyboard_enabled = main.settings.data["computer_keyboard"]
	main.input_hub.note.connect(_on_note)
	if hears_sound():
		main.live_audio.profile = part
		main.live_audio.take_syllables()  # what was sung before doesn't count
		main.live_audio.on_sound = _on_sound
		main.live_audio.keep_song(true)
		_onset = main.live_audio.last_onset_usec


func leave() -> void:
	_main.input_hub.note.disconnect(_on_note)
	_main.input_hub.keyboard_mode = _hub_mode
	_main.input_hub.keyboard_enabled = false  # back to being the editor's shortcuts
	_main.live_audio.on_sound = Callable()
	_main.live_audio.keep_song(false)


func hears_sound() -> bool:
	return play_as in ["guitar", "bass", "vocals"] and _main.live_audio.active


func _song_time(usec: int) -> float:
	var transport: Node = _main.transport
	return transport.now() - (Time.get_ticks_usec() - usec) / 1e6 * transport.speed


func _played_as() -> String:
	## Whose delay a MIDI note has: a voice, guitar or bass part played on a keyboard has the keyboard's, not that of the
	## microphone they're usually heard through.
	return play_as if play_as in ["drums", "keys", "pads"] else "keys"


func _on_note(midi: int, velocity: float, on: bool, time_usec: int, _source: String) -> void:
	var settings: Dictionary = _main.settings.data
	var t := _song_time(time_usec)
	if not on:
		if _held.has(midi):
			_held[midi]["end"] = t - Calibration.delay_seconds(settings, _played_as(), str(midi)) * _main.transport.speed
			_held.erase(midi)
		return
	var n := {"vel": velocity, "midi": midi}
	var input := str(midi)
	if play_as == "drums":
		input = Instruments.lane_for_note(settings["drum_map"], midi)
		if input == "":
			return
		n["piece"] = "hihat-open" if input == "hihat" and midi == 46 else input
	else:
		_held[midi] = n
	n["t"] = t - Calibration.delay_seconds(settings, _played_as(), input) * _main.transport.speed
	n["end"] = n["t"] if play_as == "drums" else INF
	notes.append(n)
	strokes = notes.size()


func _on_sound(samples: PackedVector2Array, first_usec: int, song := PackedVector2Array()) -> void:
	var count := _pcm.size()
	_starts.append(_song_time(first_usec) - count / _main.live_audio.mix_rate * _main.transport.speed)
	_pcm.resize(count + samples.size())
	for i in samples.size():
		_pcm[count + i] = samples[i].x if _main.live_audio.channel == 0 else samples[i].y
	_song.resize(_pcm.size())
	for i in mini(samples.size(), song.size()):
		_song[count + i] = (song[i].x + song[i].y) * 0.5
	if not notes.is_empty():
		return
	if play_as == "vocals":
		strokes += _main.live_audio.take_syllables().size()
	elif _main.live_audio.last_onset_usec != _onset:
		_onset = _main.live_audio.last_onset_usec
		strokes += 1


func finish(t: float) -> Callable:
	## Done, at song time `t`. Returns what makes the list of notes, for a thread: with sound it takes a moment.
	for n in notes:
		n["end"] = minf(n["end"], t)
	var out := notes
	if not notes.is_empty() or _pcm.is_empty():  # whoever plays a bass line on a keyboard isn't using the microphone
		return func() -> Array: return out
	var settings: Dictionary = _main.settings.data.duplicate(true)
	var part := play_as
	var pcm := _pcm
	var rate: float = _main.live_audio.mix_rate
	var speed: float = _main.transport.speed
	var from := Calibration.median(_starts)
	var how := {"strings": _track.get("tuning", {}).get("strings", []), "chords": _track.get("chords", []).duplicate(true) if strums else [],
		"song": _song, "from": from, "speed": speed, "cents": _cents, "gate": _main.live_audio.threshold}
	return func() -> Array:
		var heard: Array = ByEar.sung(pcm, rate, how) if part == "vocals" else ByEar.hear(pcm, rate, part, how)
		for n in heard:
			var late := Calibration.audio_delay_seconds(settings, part, float(n["midi"]) if n.has("midi") else NAN) * speed
			n["t"] = from + float(n["at"]) * speed - late
			n["end"] = minf(t, from + float(n["until"]) * speed - late)
		return heard
