## Guitar/bass through an audio interface (or a phone's mic for an acoustic).
## Captures the input bus, finds attacks per 256-sample block, and computes
## pitch (YIN) and chroma on demand. Needs audio/driver/enable_input, and on
## phones the microphone permission (requested in the export presets).
extends Node

const Pitch := preload("res://scripts/pitch.gd")
const INPUT_BUS := "Input"
const RING := 16384
const PROFILES := {"bass": [28.0, 450.0, 6000.0], "guitar": [70.0, 1400.0, 12000.0]}

var active := false
var profile := "guitar"
var gate := 0.008
var channel := 0
var level := 0.0
var last_onset_usec := -1
var mix_rate := 48000.0

var _player: AudioStreamPlayer
var _capture: AudioEffectCapture
var _spectrum: AudioEffectSpectrumAnalyzerInstance
var _ring := PackedFloat32Array()
var _write := 0
var _levels: Array = []  ## [time_usec, level]


func start(device := "Default") -> void:
	stop()
	if not ProjectSettings.get_setting("audio/driver/enable_input", false):
		return
	if OS.get_name() in ["Android", "iOS"]:
		OS.request_permissions()
	if device in AudioServer.get_input_device_list():
		AudioServer.input_device = device
	var bus := AudioServer.get_bus_index(INPUT_BUS)
	if bus < 0:
		AudioServer.add_bus()
		bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus, INPUT_BUS)
		AudioServer.add_bus_effect(bus, AudioEffectCapture.new())
		var analyzer := AudioEffectSpectrumAnalyzer.new()
		analyzer.fft_size = AudioEffectSpectrumAnalyzer.FFT_SIZE_4096
		AudioServer.add_bus_effect(bus, analyzer)
		AudioServer.set_bus_volume_db(bus, -80.0)  # listen only; don't play the input back
	_capture = AudioServer.get_bus_effect(bus, 0) as AudioEffectCapture
	_spectrum = AudioServer.get_bus_effect_instance(bus, 1) as AudioEffectSpectrumAnalyzerInstance
	mix_rate = AudioServer.get_mix_rate()
	_ring.resize(RING)
	_ring.fill(0.0)
	_player = AudioStreamPlayer.new()
	_player.stream = AudioStreamMicrophone.new()
	_player.bus = INPUT_BUS
	add_child(_player)
	_player.play()
	active = true


func stop() -> void:
	if _player:
		_player.stop()
		_player.queue_free()
		_player = null
	active = false


func _process(_delta: float) -> void:
	if not active or _capture == null:
		return
	var frames := _capture.get_frames_available()
	if frames <= 0:
		return
	var buf := _capture.get_buffer(frames)
	var now := Time.get_ticks_usec()
	var latency_usec := int(AudioServer.get_output_latency() * 1e6)
	var block := 256
	for start in range(0, buf.size(), block):
		var stop := mini(start + block, buf.size())
		var sum := 0.0
		for i in range(start, stop):
			var v: float = buf[i].x if channel == 0 else buf[i].y
			_ring[_write] = v
			_write = (_write + 1) % RING
			sum += v * v
		level = sqrt(sum / maxi(1, stop - start))
		var t := now - int((buf.size() - stop) / mix_rate * 1e6) - latency_usec
		_levels.append([t, level])
		while not _levels.is_empty() and t - _levels[0][0] > 150000:
			_levels.pop_front()
		var floor_level := level
		for entry in _levels:
			if t - entry[0] > 25000:
				floor_level = minf(floor_level, entry[1])
		if level > gate * 2.0 and level > floor_level * 1.8 and t - last_onset_usec > 90000:
			last_onset_usec = t


func latest(n: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = _ring[posmod(_write - n + i, RING)]
	return out


func analyse(a4 := 440.0) -> Dictionary:
	var p: Array = PROFILES[profile]
	var hz := 0.0
	var clarity := 0.0
	if active and level > gate:
		var factor := maxi(1, int(mix_rate / p[2]))
		var rate := mix_rate / factor
		var n := mini(RING, int(ceil(rate * 3.0 / p[0])) * factor)
		var found := Pitch.yin(Pitch.decimate(latest(n), factor), rate, p[0], p[1])
		hz = found.x
		clarity = found.y
	var chroma := []
	chroma.resize(12)
	chroma.fill(0.0)
	if active and _spectrum and level > gate:
		for midi in range(36, 97):
			var lo := a4 * pow(2.0, (midi - 69.5) / 12.0)
			var hi := a4 * pow(2.0, (midi - 68.5) / 12.0)
			chroma[posmod(midi, 12)] += _spectrum.get_magnitude_for_frequency_range(lo, hi).length()
		var peak: float = chroma.max()
		if peak > 0.0:
			for i in 12:
				chroma[i] /= peak
	return {"level": level, "hz": hz, "midi": Pitch.hz_to_midi(hz, a4) if hz > 0.0 else NAN,
		"clarity": clarity, "chroma": chroma, "last_onset_usec": last_onset_usec}
