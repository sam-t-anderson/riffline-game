## Plays the song's pad sounds (cut from its stems by the engine) when pads are pressed.
## Twelve voices, so fast rolls and combinations don't cut each other off.
extends Node

const QuietPlayer := preload("res://scripts/quiet_player.gd")
const VOICES := 12

var gain_db := 0.0  ## louder or quieter than usual, while listening back
var _streams := {}
var _scale := {}  ## id -> pitch scale (melodic pads share one tone per octave)
var _players: Array = []
var _next := 0
var _tones := {}  ## octave's C (MIDI) -> generated tone


func load_kit(folder: String, kit: Dictionary) -> int:
	## Returns how many sounds were found.
	for s in kit.get("sounds", []):
		var path := folder.path_join(s["file"])
		if FileAccess.file_exists(path):
			var stream := AudioStreamOggVorbis.load_from_buffer(FileAccess.get_file_as_bytes(path))
			if stream:
				_streams[s["id"]] = stream
	_make_players()
	return _streams.size()


func load_tones(kit: Dictionary) -> int:
	## Melodic pads: a soft electric-piano note for every note on the grid (one tone is
	## made per octave and played faster or slower for the notes around it).
	for s in kit.get("sounds", []):
		var midi := int(s["midi"])
		var c := 12 * floori((midi + 6) / 12.0)  # the nearest C: at most half an octave away
		if not _tones.has(c):
			_tones[c] = tone(c)
		_streams[s["id"]] = _tones[c]
		_scale[s["id"]] = pow(2.0, (midi - c) / 12.0)
	_make_players()
	return _streams.size()


static func tone(midi: int, seconds := 1.1, rate := 22050) -> AudioStreamWAV:
	var f := 440.0 * pow(2.0, (midi - 69) / 12.0)
	var n := int(seconds * rate)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / rate
		var env := minf(1.0, t / 0.004) * exp(-t * 3.2)
		var v := sin(TAU * f * t) + 0.35 * sin(TAU * 2.0 * f * t) * exp(-t * 4.0) + 0.12 * sin(TAU * 3.0 * f * t) * exp(-t * 7.0)
		data.encode_s16(i * 2, int(clampf(v * env * 0.42, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav


func sounds() -> Dictionary:
	## id -> [stream, speed]
	var out := {}
	for id in _streams:
		out[id] = [_streams[id], _scale.get(id, 1.0)]
	return out


func _make_players() -> void:
	if _players.is_empty():
		for i in VOICES:
			var p: AudioStreamPlayer = QuietPlayer.new()
			p.bus = "Effects" if AudioServer.get_bus_index("Effects") >= 0 else "Master"
			add_child(p)
			_players.append(p)


func play(id: String, velocity := 1.0) -> void:
	if _streams.has(id):
		play_stream(_streams[id], _scale.get(id, 1.0), velocity)


func play_stream(stream: AudioStream, pitch: float, velocity := 1.0) -> void:
	_make_players()
	var p: AudioStreamPlayer = _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = stream
	p.pitch_scale = pitch
	p.volume_db = linear_to_db(0.35 + 0.65 * clampf(velocity, 0.0, 1.0)) + gain_db
	p.play()
