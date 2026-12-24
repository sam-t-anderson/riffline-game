## Sound for drums and keys played on the screen or the computer keyboard, which would otherwise be
## silent. A MIDI instrument makes its own sound, so it gets none from here. (Pads play the song's
## own sounds: pad_sampler.gd.)
extends Node

const Ahead := preload("res://scripts/ahead.gd")
const PadSampler := preload("res://scripts/pad_sampler.gd")
const KitSounds := preload("res://scripts/kit_sounds.gd")
const Instruments := preload("res://scripts/instruments.gd")

const SILENT := ["Touch", "Computer keyboard"]  ## what plays without a sound of its own

static var _drums := {}  ## piece -> sound, made once
static var _tones := {}  ## octave's C (MIDI) -> sound; the notes around it are that one, faster or slower

var main: Node
var _sampler: Node
var _task := -1


static func create(main_node: Node, play_as: String) -> Node:
	## For a play screen: null for an instrument that doesn't need it.
	if not play_as in ["drums", "pads", "keys"]:
		return null
	var out: Node = Ahead.script("res://scripts/tap_sounds.gd").new()
	out.main = main_node
	out._sampler = PadSampler.new()
	out.add_child(out._sampler)
	out._task = WorkerThreadPool.add_task(_make.bind(play_as == "keys"))  # a moment's work, longer on a phone
	return out


func _exit_tree() -> void:
	_finish()


func _finish() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


static func _make(keys: bool) -> void:
	if keys:
		for c in range(24, 109, 12):
			if not _tones.has(c):
				_tones[c] = PadSampler.tone(c)
		return
	for piece in KitSounds.PIECES:
		if not _drums.has(piece):
			var wav := AudioStreamWAV.new()
			wav.format = AudioStreamWAV.FORMAT_16_BITS
			wav.mix_rate = KitSounds.RATE
			wav.data = KitSounds.render(piece)
			_drums[piece] = wav


func drum(piece: String, velocity: float, source: String) -> bool:
	if not _wanted(source) or not _drums.has(piece):
		return false
	_sampler.play_stream(_drums[piece], 1.0, velocity)
	return true


func key(midi: int, velocity: float, source: String) -> bool:
	var c := 12 * floori((midi + 6) / 12.0)  # the nearest C
	if not _wanted(source) or not _tones.has(c):
		return false
	_sampler.play_stream(_tones[c], pow(2.0, (midi - c) / 12.0), velocity)
	return true


func _wanted(source: String) -> bool:
	## False too while the sounds are still being made: the first tap must not wait for them.
	if not source in SILENT or not main.settings.data["tap_sounds"]:
		return false
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return false
		_finish()
	return true
