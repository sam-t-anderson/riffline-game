## Soft sounds for the menus: a tap for buttons, a switch for toggles, a rising figure for the
## results (the better the grade, the further it climbs) and for achievements. All made here from a
## few decaying tones, played on the Effects bus, and never while a song is playing.
extends Node

const QuietPlayer := preload("res://scripts/quiet_player.gd")
const Words := preload("res://scripts/words.gd")

const RATE := 22050
## name -> [[start (s), MIDI note, length (s), level], ...]
const SCORES := {
	"tap": [[0.0, 76, 0.07, 0.16]],
	"main": [[0.0, 72, 0.10, 0.16], [0.045, 79, 0.16, 0.16]],
	"back": [[0.0, 67, 0.09, 0.15]],
	"on": [[0.0, 79, 0.06, 0.13], [0.04, 84, 0.08, 0.13]],
	"off": [[0.0, 84, 0.06, 0.12], [0.04, 79, 0.08, 0.12]],
	"achievement": [[0.0, 76, 0.5, 0.14], [0.09, 80, 0.5, 0.14], [0.18, 83, 0.6, 0.15], [0.27, 88, 0.9, 0.16]],
	"grade_D": [[0.0, 60, 0.5, 0.14], [0.14, 67, 0.7, 0.14]],
	"grade_C": [[0.0, 60, 0.5, 0.14], [0.12, 67, 0.6, 0.14], [0.24, 69, 0.8, 0.14]],
	"grade_B": [[0.0, 60, 0.5, 0.14], [0.11, 64, 0.5, 0.14], [0.22, 67, 0.9, 0.15]],
	"grade_A": [[0.0, 60, 0.6, 0.14], [0.1, 64, 0.6, 0.14], [0.2, 67, 0.7, 0.14], [0.3, 72, 1.1, 0.16]],
	"grade_S": [[0.0, 60, 0.7, 0.13], [0.09, 64, 0.7, 0.13], [0.18, 67, 0.7, 0.13], [0.27, 72, 1.3, 0.14], [0.36, 76, 1.3, 0.13], [0.45, 79, 1.4, 0.14]],
}
const LEAVES := ["Back", "Songs", "Quit", "Skip", "Done", "Cancel", "Setlists", "End the set",
	"Back to songs", "Back to the results", "Back to today's practice", "Back to tutorials"]

var main: Node
var _made := {}
var _voices: Array = []  ## a few players, taken in turn
var _turn := 0
var _task := -1


static func render(score: Array) -> AudioStreamWAV:
	var seconds := 0.0
	for n in score:
		seconds = maxf(seconds, float(n[0]) + float(n[2]))
	var mixed := PackedFloat32Array()
	mixed.resize(int(seconds * RATE))
	for n in score:
		var hz := 440.0 * pow(2.0, (float(n[1]) - 69.0) / 12.0)
		var start := int(float(n[0]) * RATE)
		var count := int(float(n[2]) * RATE)
		var fall := 5.0 / float(n[2])  # gone by the end of its length
		for i in mini(count, mixed.size() - start):
			var t := i / float(RATE)
			var v := sin(TAU * hz * t) + 0.28 * sin(TAU * hz * 2.0 * t) * exp(-t * fall) + 0.1 * sin(TAU * hz * 3.0 * t) * exp(-t * fall * 2.0)
			mixed[start + i] += v * float(n[3]) * minf(1.0, t / 0.004) * exp(-t * fall) * minf(1.0, (count - i) / 60.0)
	var pcm := PackedByteArray()
	pcm.resize(mixed.size() * 2)
	for i in mixed.size():
		pcm.encode_s16(i * 2, int(clampf(mixed[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = pcm
	return wav


func _ready() -> void:
	for i in 4:
		var p: AudioStreamPlayer = QuietPlayer.new()
		p.bus = "Effects"
		add_child(p)
		_voices.append(p)
	_task = WorkerThreadPool.add_task(_make_all)  # ready before anyone needs them
	get_tree().node_added.connect(_on_node_added)


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _make_all() -> void:
	for name in SCORES:
		_keep.call_deferred(name, render(SCORES[name]))


func _keep(name: String, wav: AudioStreamWAV) -> void:
	_made[name] = wav


func _on_node_added(node: Node) -> void:
	if not node is BaseButton:
		return
	if node.toggle_mode and not node.button_group:
		node.toggled.connect(func(on): play("on" if on else "off"))
	else:
		node.pressed.connect(func(): play(sound_for(node)))


static func sound_for(button: BaseButton) -> String:
	if button is Button:
		if LEAVES.any(func(leave): return button.text == Words.t(leave)):
			return "back"
		if button.has_meta("primary"):
			return "main"
	return "tap"


func play(name: String) -> bool:
	## False when it stays quiet: turned off, still being made, or a song is playing.
	if not main.settings.data["menu_sounds"] or main.transport.playing or not _made.has(name):
		return false
	var p: AudioStreamPlayer = _voices[_turn]
	_turn = (_turn + 1) % _voices.size()
	p.stream = _made[name]
	p.play()
	return true
