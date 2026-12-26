## Guitar/bass through an audio interface (or a phone's mic for an acoustic).
## Captures the input bus, finds attacks per 256-sample block, and computes
## pitch (YIN) and chroma on demand. Needs audio/driver/enable_input, and on
## phones the microphone permission (requested in the export presets).
extends Node

const QuietPlayer := preload("res://scripts/quiet_player.gd")
const SoundDelay := preload("res://scripts/sound_delay.gd")
const Pitch := preload("res://scripts/pitch.gd")
const Loopback := preload("res://scripts/loopback.gd")
const INPUT_BUS := "Input"
var bus_name := INPUT_BUS  ## band mode gives a second listener its own bus ("Input2")
const RING := 16384
const USUAL_GATE := 0.008
const PROFILES := {"bass": [28.0, 450.0, 6000.0], "guitar": [70.0, 1400.0, 12000.0],
	"vocals": [70.0, 1100.0, 12000.0]}

signal input_lost  ## the microphone or audio interface was unplugged...
signal input_back  ## ...and plugged in again
signal not_allowed  ## the player told the phone not to let the game listen
signal nothing_heard  ## not even hiss comes in, since it was started: a computer that doesn't let the game listen gives that

var active := false
var lost := false
var missing := ""  ## the device that was asked for, when it isn't there and another is listened to
var on_sound := Callable()  ## called with everything heard: (samples, when the first one was, in usec, what the game played meanwhile)
var ear: RefCounted  ## guitar and bass while playing: listens for the notes that are due (string_ear.gd)
var voice: RefCounted  ## a singer's microphone while playing: finds the pitch, also beside loudspeakers (voice_ear.gd)
var profile := "guitar"
var lowest := 0.0  ## Hz: listen this far down, for strings below the profile's range (see listen_for)
var gate := USUAL_GATE:  ## the player's setting: quieter than this is silence...
	set(value):
		gate = value
		threshold = value
var threshold := USUAL_GATE  ## ...or than this, on an input that turns out to be quiet (_find_silence)
var channel := 0
var level := 0.0
var last_onset_usec := -1  ## when the latest attack began
var _detected_usec := -1  ## ...and when it was loud enough to be sure of
var sounding: Array = []  ## vocals: [from, to] (usec) of each block that was loud enough, since last taken
var syllables: Array = []  ## vocals: when each syllable began (usec) since someone last took them
var mix_rate := 48000.0

var _player: AudioStreamPlayer
var _capture: AudioEffectCapture
var _song: AudioEffectCapture  ## what the game itself plays, for telling it from the player
var _lost := [0, 0]  ## frames neither got to hear so far, as each counts them: the buffers were full
var _song_missing := 0  ## frames in a row without any of it
var loop: Loopback  ## while there's an ear: whether the song comes back from loudspeakers, and how late
var at_once := false  ## in tests, where sound comes faster than it's played: nothing is left for later
var _since_mix: Array = []  ## how long ago sound had been mixed each time some was fetched
var _wanted := "Default"  ## the device that was asked for
var _there := 0  ## how many devices there were then
var _sound_at := 0  ## when (ms) there was last any sound at all, hiss included
var _looked_at := 0  ## when (ms) the devices were last looked at
static var pretend_devices: Array = []  ## tests: what's plugged in
const DEAD := 1500  ## ms of nothing at all, which no microphone gives by itself
const NEVER := 4000  ## ms of it from the start on
var _heard := false  ## something came in since the start
static var _said_nothing := {}  ## the devices that has been said about: once is enough
var _recording := false  ## somebody wants it besides the ears (keep_song)
static var _rooms := {}  ## what the ears found out about the room, by kind of ear and the devices in use
var _spectrum: AudioEffectSpectrumAnalyzerInstance
var _ring := PackedFloat32Array()
var _write := 0
var _levels: Array = []  ## [time_usec, level]
var _moments := PackedFloat32Array()  ## the loudest of each twentieth of a second, the last six seconds
var _moment := 0.0  ## ...and of the one going on
var _moment_left := 0
var _peaks: Array = []  ## peak |sample| of the newest blocks, spanning one period of the lowest note
var _written := 0  ## samples captured so far
var _arrivals: Array = []  ## see _keep_time
var _sample_zero := 0  ## the clock time (usec) of sample 0
var _dips: Array = []  ## [heard at, level] lately, for finding syllables
var _syllable_at := -1000000
var _onset_written := -1  ## _written when the last attack began
var _chroma := []  ## chord colour of the latest attack, worked out once...
var _chroma_onset := -2  ## ...for the attack at this _onset_written
const CHROMA_SECONDS := 0.128  ## enough to tell chords a semitone apart


const MAY_LISTEN := "android.permission.RECORD_AUDIO"
const MAY_LISTEN_APPLE := "appleembedded.permission.AUDIO_RECORD"
var _asked := false  ## the phone is asking the player whether the game may listen
var _deaf := false  ## started without being allowed to: there's only silence until it's started again
var _went_behind := false  ## something came in front of the game since it asked: an iPad's question
static var pretend_refused := false  ## (tests: a phone whose player has said no)


func _ready() -> void:
	if OS.get_name() in ["Android", "iOS"]:
		get_tree().on_request_permissions_result.connect(_on_answer, CONNECT_DEFERRED)  # (iOS answers on a thread of its own)


func _on_answer(permission: String, granted: bool) -> void:
	## The microphone can't be opened before the player has said yes, so it's opened again then.
	if not permission in [MAY_LISTEN, MAY_LISTEN_APPLE] or not _deaf:
		return
	_asked = false
	if active and granted:
		start(_wanted)
	elif active:
		not_allowed.emit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_went_behind = true
	if what == NOTIFICATION_APPLICATION_RESUMED:  # back in front: allowed in the phone's settings meanwhile?
		_asked = false
		if active and _deaf and _may_listen():
			start(_wanted)


static func _may_listen() -> bool:
	if pretend_refused:
		return false
	match OS.get_name():
		"Android":
			return MAY_LISTEN in OS.get_granted_permissions()
		"iOS":  # (before iOS 17 Godot can't tell, and the system asks by itself)
			return int(OS.get_version()) < 17 or MAY_LISTEN_APPLE in OS.get_granted_permissions()
	return true


func _ask() -> void:
	if OS.get_name() != "iOS":
		OS.request_permissions()
		return
	_went_behind = false
	OS.request_permission(MAY_LISTEN_APPLE)
	# Somebody who said no before isn't asked again, and Godot doesn't say so: then nothing comes in front of the game.
	await get_tree().create_timer(1.5).timeout
	if active and _deaf and _asked and not _went_behind:
		_asked = false
		not_allowed.emit()


func asking() -> bool:
	return active and _asked


func listen_for(strings: Array) -> void:
	## The open strings (MIDI) that will be played. A guitar in Drop C or with a seventh string goes
	## lower than guitars usually do. Hearing lower takes longer, so only as low as it has to be.
	lowest = 0.0
	if not strings.is_empty():
		lowest = 440.0 * pow(2.0, (float(strings.min()) - 69.0 - 1.5) / 12.0)  # with room to be flat


func lowest_hz() -> float:
	var usual := float(PROFILES[profile][0])
	return minf(usual, lowest) if lowest > 0.0 else usual


func start(device := "Default") -> void:
	stop()
	if not ProjectSettings.get_setting("audio/driver/enable_input", false):
		return
	_deaf = not _may_listen()
	_asked = _deaf
	if _deaf:
		_ask()
	var devices := _devices()
	_wanted = device
	_there = devices.size()
	missing = "" if device in devices else device
	lost = false
	_heard = false
	_sound_at = Time.get_ticks_msec()
	if device in devices:
		AudioServer.input_device = device
	var bus := AudioServer.get_bus_index(bus_name)
	if bus < 0:
		AudioServer.add_bus()
		bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus, bus_name)
		AudioServer.add_bus_effect(bus, _new_capture())
		var analyzer := AudioEffectSpectrumAnalyzer.new()
		analyzer.fft_size = AudioEffectSpectrumAnalyzer.FFT_SIZE_4096
		AudioServer.add_bus_effect(bus, analyzer)
		AudioServer.set_bus_mute(bus, true)  # listen only; don't play the input back
	_capture = AudioServer.get_bus_effect(bus, 0) as AudioEffectCapture
	_spectrum = AudioServer.get_bus_effect_instance(bus, 1) as AudioEffectSpectrumAnalyzerInstance
	mix_rate = AudioServer.get_mix_rate()
	_ring.resize(RING)
	_ring.fill(0.0)
	_arrivals.clear()
	_moments.clear()
	threshold = gate
	_dips.clear()
	syllables.clear()
	sounding.clear()
	_syllable_at = int(_written / mix_rate * 1e6) - 1000000
	_player = QuietPlayer.new()
	_player.stream = AudioStreamMicrophone.new()
	_player.bus = bus_name
	add_child(_player)
	_player.play()
	active = true
	_lost = [_capture.get_discarded_frames(), 0]
	if _recording:  # (plugged in again, or allowed, in the middle of it)
		_hear_the_song()


static func _new_capture() -> AudioEffectCapture:
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 0.5  # (as long as the game may stand still without missing anything)
	return capture


func start_virtual(buffer_seconds := 0.05) -> AudioStreamGeneratorPlayback:
	## A sound generator instead of the microphone, on the same bus: the test-play bot
	## (scripts/playtest.gd) plays synthesized strings into the real listening chain.
	start("Default")
	if _player == null:
		return null
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = AudioServer.get_mix_rate()
	generator.buffer_length = buffer_seconds
	_player.stop()
	_player.stream = generator
	_player.play()
	return _player.get_stream_playback() as AudioStreamGeneratorPlayback


func stop() -> void:
	if _player:
		_player.stop()
		_player.queue_free()
		_player = null
	_remember(ear)
	_remember(voice)
	ear = null
	voice = null
	_stop_loop()
	_forget_the_song()
	active = false


func _exit_tree() -> void:
	stop()


static func _devices() -> Array:
	return pretend_devices if not pretend_devices.is_empty() else Array(AudioServer.get_input_device_list())


func _watch_device() -> void:
	## An unplugged input gives silence to the last digit. Looking at the devices takes a moment, so only then.
	var now := Time.get_ticks_msec()
	if now - _sound_at < DEAD:
		if lost:  # the computer has gone over to another one by itself
			lost = false
			_there = _devices().size()
		return
	if now - _looked_at < 2000:
		return
	_looked_at = now
	var devices := _devices()
	var gone := not _wanted in devices if _wanted != "Default" else devices.size() < _there
	if lost and not gone:
		var device := _wanted
		stop()
		start(device)
		input_back.emit()
	elif gone and not lost and missing == "":
		lost = true
		input_lost.emit()
	elif not _heard and not lost and not _deaf and now - _sound_at >= NEVER and not _said_nothing.has(_wanted) \
			and (AudioServer.get_driver_name() != "Dummy" or not pretend_devices.is_empty()):
		_said_nothing[_wanted] = true
		nothing_heard.emit()


func _process(_delta: float) -> void:
	if not active or _capture == null:
		return
	_watch_device()
	if _capture.get_discarded_frames() > _lost[0] or (_song and _song.get_discarded_frames() > _lost[1]):
		_hear_the_gap()
		return
	var frames := _capture.get_frames_available()
	if _song and frames > 0:
		var played := _song.get_frames_available()
		_song_missing = 0 if played > 0 else _song_missing + 1
		if _song_missing > 10:  # better the player alone than nothing
			_forget_the_song()
		else:
			frames = mini(frames, played)  # both run off one clock; keep them side by side
	if frames <= 0:
		return
	_since_mix.append(AudioServer.get_time_since_last_mix())
	if _since_mix.size() > 90:
		_since_mix.pop_front()
	hear(_capture.get_buffer(frames), Time.get_ticks_usec() - int(SoundDelay.input() * 1e6),
		_song.get_buffer(frames) if _song else PackedVector2Array())


func _hear_the_gap() -> void:
	## The game stood still for longer than the buffers last. What came after they were full is gone; silence takes its
	## place, or everything from here on would seem to have been heard that much earlier.
	var heard := _with_gap(_capture, 0)
	var played := _with_gap(_song, 1) if _song else PackedVector2Array()
	if _song and played.size() != heard.size():
		var gap := played.size()
		played.resize(heard.size())
		for i in range(gap, heard.size()):
			played[i] = Vector2.ZERO
	hear(heard, Time.get_ticks_usec() - int(SoundDelay.input() * 1e6), played)


func _with_gap(capture: AudioEffectCapture, which: int) -> PackedVector2Array:
	var gone := capture.get_discarded_frames()
	var out := capture.get_buffer(capture.get_frames_available())
	var silence := PackedVector2Array()
	silence.resize(maxi(0, gone - int(_lost[which])))
	silence.fill(Vector2.ZERO)
	out.append_array(silence)
	_lost[which] = gone
	return out


func hear(buf: PackedVector2Array, now: int, song := PackedVector2Array()) -> void:
	## Some sound, the last of it heard at `now` (usec), and what the game was playing as it came in.
	var block := 256
	_written += buf.size()
	_keep_time(now)
	_written -= buf.size()
	if loop:
		loop.at_once = at_once
		loop.feed(buf, channel, song)
		for listener in [ear, voice]:
			if listener:
				listener.room.told(loop)
	if ear:
		ear.gate = threshold
		ear.feed(buf, channel, song)
	if voice:
		voice.gate = threshold
		voice.feed(buf, channel, song)
	if on_sound.is_valid():
		on_sound.call(buf, _sample_zero + int(_written / mix_rate * 1e6), song)
	for start in range(0, buf.size(), block):
		var stop := mini(start + block, buf.size())
		var peak := 0.0
		for i in range(start, stop):
			var v: float = buf[i].x if channel == 0 else buf[i].y
			_ring[_write] = v
			_write = (_write + 1) % RING
			peak = maxf(peak, absf(v))
		if peak > 0.0:
			_sound_at = Time.get_ticks_msec()
			_heard = true
		_written += stop - start
		_find_silence(peak, stop - start)
		# The level is the waveform's peak over at least one period of the lowest note. A block
		# alone is shorter than a low string's period, so its level would rise and fall with the
		# wave and a ringing note would keep looking like new attacks.
		_peaks.append(peak)
		var span := int(ceil(mix_rate / lowest_hz() / block)) + 1
		while _peaks.size() > span:
			_peaks.pop_front()
		level = float(_peaks.max()) * 0.7071  # as RMS, for a sine: the gate keeps its scale
		var t := now - int((buf.size() - stop) / mix_rate * 1e6)
		_levels.append([t, level])
		while not _levels.is_empty() and t - _levels[0][0] > 150000:
			_levels.pop_front()
		# The quiet before a new attack: never from before the last attack (that silence would
		# make the note's own ring look like another attack once the 90 ms re-arm has passed),
		# nor its own rising edge (the first 30 ms).
		var floor_level := level
		for entry in _levels:
			if t - entry[0] > 25000 and entry[0] >= _detected_usec + 30000:
				floor_level = minf(floor_level, entry[1])
		if level > threshold * 2.0 and level > floor_level * 1.8 and t - _detected_usec > 90000:
			_detected_usec = t
			last_onset_usec = t - _attack_age()
			_onset_written = _written - (stop - start)
		if profile == "vocals":
			_hear_syllable(int((_written - (stop - start)) / mix_rate * 1e6))


func _find_silence(peak: float, samples: int) -> void:
	## Many sound cards give a guitar or microphone at a tenth or less of what others do, and all of it would pass for
	## silence. So what counts as silence goes by the last few seconds: well under the loud moments, and over the
	## room's own noise where a pause lets it through. Only when loud and quiet differ, unlike in a steady hum.
	_moment = maxf(_moment, peak)
	_moment_left -= samples
	if _moment_left > 0:
		return
	_moment_left = int(mix_rate / 20.0)
	_moments.append(_moment)
	_moment = 0.0
	if _moments.size() > 120:
		_moments = _moments.slice(-120)
	if _moments.size() < 10 or _moments.size() % 5 != 0 and _moments.size() < 120:
		return
	var sorted := _moments.duplicate()
	sorted.sort()
	var quiet := sorted[sorted.size() / 10]
	var loud := sorted[sorted.size() * 19 / 20]
	if loud > quiet * 2.5 and gate <= USUAL_GATE:  # (who raised it has a reason)
		if sorted[2] >= loud * 0.06:  # (no pause to tell the noise by: the gate stays as it is, not under the noise)
			return
		var noise := sorted[2] * 1.5
		var wanted := clampf(maxf(noise, loud * 0.03), gate * 0.08, gate)
		threshold = wanted if wanted < threshold else lerpf(threshold, wanted, 0.05)


func listen_with(with: RefCounted) -> void:
	ear = with
	ear.gate = threshold
	ear.begin = _written
	ear.swing = 1.0 / lowest_hz()
	ear.start(mix_rate)
	ear.room.begin_with(_rooms.get(_room_of(ear), {}))
	_follow_the_song()


func listen_to_singer(with: RefCounted) -> void:
	voice = with
	voice.gate = threshold
	voice.begin = _written
	voice.start(mix_rate)
	voice.room.begin_with(_rooms.get(_room_of(voice), {}))
	_follow_the_song()


func _follow_the_song() -> void:
	_stop_loop()
	loop = Loopback.new()
	loop.start(mix_rate)
	_hear_the_song()


func _stop_loop() -> void:
	if loop:
		loop.finish()
	loop = null


func late() -> float:
	## How late (seconds) what's played along with the loudspeakers reaches the game, as Tune measures it; NAN if it
	## isn't known. It's the way from the sound card and back, less what the clocks of the song (transport.gd) and of the
	## microphone (_process) each allow for the sound card themselves.
	if loop == null or is_nan(loop.seconds) or _since_mix.is_empty():
		return NAN
	var sorted := _since_mix.duplicate()
	sorted.sort()
	return loop.seconds + sorted[sorted.size() / 2] - SoundDelay.output() - SoundDelay.input()


func keep_song(on: bool) -> void:
	## A recording (on_sound) wants to know what the game plays, too.
	_recording = on
	if on:
		_hear_the_song()
	elif ear == null and voice == null:
		_forget_the_song()


func let_go(of: RefCounted) -> void:
	## Whoever had that ear doesn't need it any more.
	if of != null and (ear == of or voice == of):
		_remember(of)
	if ear == of:
		ear = null
	if voice == of:
		voice = null
	if ear == null and voice == null:
		_stop_loop()
		if not _recording:
			_forget_the_song()


func _remember(of: RefCounted) -> void:
	if of != null and of.room != null and of.room.known():
		_rooms[_room_of(of)] = of.room.memory()


func _room_of(of: RefCounted) -> String:
	## Another microphone or other loudspeakers are another room.
	return "%s|%s|%s|%d" % [of.get_script().resource_path, AudioServer.input_device, AudioServer.output_device, channel]


func _hear_the_song() -> void:
	if _song == null and _capture and active:
		_song = _new_capture()
		_lost[1] = 0
		_song_missing = 0
		AudioServer.add_bus_effect(0, _song)
		_capture.clear_buffer()


func _forget_the_song() -> void:
	for i in AudioServer.get_bus_effect_count(0) if _song else 0:
		if AudioServer.get_bus_effect(0, i) == _song:
			AudioServer.remove_bus_effect(0, i)
			break
	_song = null


func usec_of(sample: int) -> int:
	## The clock time of one of its samples.
	return _sample_zero + int(sample / mix_rate * 1e6)


func _attack_age() -> int:
	## How long ago (usec) the attack just noticed began. Over a ringing note it takes a new one 10 to
	## 30 ms to stand out, so look back for the first moment louder than a whole wave before it.
	var hop := 64
	var wave := int(ceil(mix_rate / lowest_hz() / hop))
	var look := int(0.045 * mix_rate / hop)
	var samples := latest((wave + look) * hop)
	var peaks := PackedFloat32Array()
	for start in range(0, samples.size(), hop):
		var top := 0.0
		for i in range(start, start + hop):
			top = maxf(top, absf(samples[i]))
		peaks.append(top)
	var before := 0.0
	for k in wave:
		before = maxf(before, peaks[k])
	for k in range(wave, peaks.size()):
		if peaks[k] > before * 1.3 and peaks[k] > threshold:
			return int((peaks.size() - k) * hop / mix_rate * 1e6)
		before = 0.0
		for i in range(k - wave + 1, k + 1):
			before = maxf(before, peaks[i])
	return 0


func _keep_time(now: int) -> void:
	## Sound arrives in uneven chunks, so when a chunk turns up says little about when its samples
	## were heard. Counting samples is exact: all it needs is where the count sits on the clock,
	## the middle of the last second and a half of arrivals.
	## A second and a half by the clock, not so many arrivals: sound may come in few, large chunks, and a sound card's
	## clock isn't quite the computer's, so where the count sits moves on.
	if not _arrivals.is_empty() and now < int(_arrivals[-1][0]) - 1500000:  # another clock altogether (tests)
		_arrivals.clear()
	_arrivals.append([now, now - int(_written / mix_rate * 1e6)])
	while now - int(_arrivals[0][0]) > 1500000:
		_arrivals.pop_front()
	var sorted := _arrivals.map(func(a): return a[1])
	sorted.sort()
	_sample_zero = sorted[sorted.size() / 2]


func _hear_syllable(at: int) -> void:
	## `at`: when this block was heard, counted in samples (as microseconds). Rapped syllables run
	## together, so a small dip and rise is enough; 90 ms apart at least.
	_dips.append([at, level])
	while _dips[0][0] < at - 150000:
		_dips.pop_front()
	if level > threshold:
		sounding.append([_sample_zero + at, _sample_zero + at + int(256e6 / mix_rate)])
		if sounding.size() > 256:
			sounding.pop_front()
	if level <= threshold * 1.5 or at - _syllable_at < 90000:
		return
	var dip := level
	for entry in _dips:
		if at - entry[0] > 12000 and entry[0] >= _syllable_at + 40000:
			dip = minf(dip, entry[1])
	if level > dip * 1.4:
		_syllable_at = at
		syllables.append(_sample_zero + at)  # (one chunk of sound can hold two)
		if syllables.size() > 16:
			syllables.pop_front()


func take_syllables() -> Array:
	var out := syllables
	syllables = []
	return out


func take_sounding() -> Array:
	var out := sounding
	sounding = []
	return out


func latest(n: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = _ring[posmod(_write - n + i, RING)]
	return out


func _chord_chroma(a4: float) -> Array:
	## Pitch-class energy of the newest CHROMA_SECONDS: the audio brought down to ~6 kHz, then
	## each note from E3 up measured on its own (Goertzel). The engine's spectrum analyser has
	## bins too wide to tell neighbouring low notes apart, so a chord a semitone off looked right.
	var factor := maxi(1, roundi(mix_rate / 6000.0))
	var fs := mix_rate / factor
	var n := int(CHROMA_SECONDS * fs)
	var raw := latest(n * factor)
	var y := PackedFloat32Array()
	y.resize(n)
	for i in n:
		var acc := 0.0
		for k in factor:
			acc += raw[i * factor + k]
		y[i] = acc / factor * (0.5 - 0.5 * cos(TAU * i / (n - 1)))
	var out := []
	out.resize(12)
	out.fill(0.0)
	for m in range(52, 89):
		var f := a4 * pow(2.0, (m - 69) / 12.0)
		if f > fs * 0.45:
			break
		var c := 2.0 * cos(TAU * f / fs)
		var s1 := 0.0
		var s2 := 0.0
		for v in y:
			var s0 := v + c * s1 - s2
			s2 = s1
			s1 = s0
		out[m % 12] += sqrt(maxf(s1 * s1 + s2 * s2 - c * s1 * s2, 0.0))
	var peak: float = out.max()
	if peak > 0.0:
		for i in 12:
			out[i] /= peak
	return out


func analyse(a4 := 440.0) -> Dictionary:
	## Pitch and chroma only from audio after the latest attack: just after a new note the
	## window would still hold the previous one ringing, and a wrong note would read as right.
	var p: Array = PROFILES[profile]
	var hz := 0.0
	var clarity := 0.0
	var since := _written - _onset_written if _onset_written >= 0 else RING
	var factor := maxi(1, int(mix_rate / p[2]))
	var rate := mix_rate / factor
	var low := lowest_hz()
	var n := mini(RING, int(ceil(rate * 3.0 / low)) * factor)
	if active and level > threshold and since >= n:
		var found := Pitch.yin(Pitch.decimate(latest(n), factor), rate, low, p[1])
		hz = found.x
		clarity = found.y
	var chroma := []
	chroma.resize(12)
	chroma.fill(0.0)
	if active and level > threshold and since >= int(CHROMA_SECONDS * mix_rate):
		if _chroma_onset != _onset_written:
			_chroma = _chord_chroma(a4)
			_chroma_onset = _onset_written
		chroma = _chroma
	return {"level": level, "hz": hz, "midi": Pitch.hz_to_midi(hz, a4) if hz > 0.0 else NAN,
		"clarity": clarity, "chroma": chroma, "last_onset_usec": last_onset_usec}
