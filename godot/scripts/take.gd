## One run through a song as it was played, to listen back to: the notes from a MIDI instrument or
## the sound from a microphone or audio input, and how each note was judged. It only ever lives in
## memory, until the next run. Times are song time, with the instrument's input delay taken off.
##
## Listening back, all of it becomes tracks as long as the song that play along with its stems
## (Transport.set_take), so the timing heard is the timing played, whatever the frame rate. Saving
## it as a file is up to take_file.gd.
extends RefCounted

const KitSounds := preload("res://scripts/kit_sounds.gd")
const PadSampler := preload("res://scripts/pad_sampler.gd")
const WithoutSong := preload("res://scripts/without_song.gd")

const RATE := KitSounds.RATE
const LONGEST := 900.0  ## seconds of sound kept (about 85 MB, and as much again for the song)
const KEY_VOICES := 6  ## keys sounding at once
## Drums that cut each other off share a track.
const KIT_TRACKS := {"kick": "kick", "snare": "snare", "tom1": "toms", "tom2": "toms", "tom3": "toms", "hihat": "hats",
	"hihat-open": "hats", "crash": "crash", "ride": "ride"}

var judged: Array = []  ## [when it showed, target id, judgement, hit time]
var notes: Array = []  ## [time, MIDI note (int) or drum/pad (String), velocity, seconds held]
var voice: Array = []  ## vocals: [time, pitch shown]
var pedals: Array = []  ## the sustain pedal: [time, down]
var peak := 0.0  ## the loudest the sound got
var beside := false  ## it was played beside loudspeakers: the song is in the sound too
var _held := {}  ## MIDI note -> its entry in `notes`
var _pcm := PackedByteArray()
var _song := PackedByteArray()  ## what the game played meanwhile, for taking it out of a microphone beside loudspeakers
var _alone := {}  ## the sound without it, once that has been made: {"pcm", "peak"}
var _rate := 48000.0
var _pieces: Array = []  ## unbroken stretches of sound: {"t", "from" (sample), "speed", "off", "n"}


func heard() -> bool:
	return notes.size() > 0 or _pcm.size() / 2.0 / _rate > 2.0


func speed() -> float:
	## What sound was recorded at: it can only be heard back at that speed.
	return _pieces[0]["speed"] if not _pieces.is_empty() else 1.0


func note(t: float, what, velocity: float) -> void:
	var entry := [t, what, velocity, 1.0]
	notes.append(entry)
	if typeof(what) == TYPE_INT:
		_held[what] = entry


func release(midi: int, t: float) -> void:
	if _held.has(midi):
		_held[midi][3] = maxf(0.08, t - float(_held[midi][0]))
		_held.erase(midi)


func pedal(t: float, down: bool) -> void:
	if down or not pedals.is_empty():
		pedals.append([t, down])


func rings(n: Array) -> float:
	## Seconds a key sounds: while it's held, and on until the pedal comes up.
	var end: float = float(n[0]) + float(n[3])
	var down := false
	for p in pedals:
		if p[0] > end:
			if down and not p[1]:
				return p[0] - float(n[0])
		else:
			down = p[1]
	return INF if down else float(n[3])


func copy() -> RefCounted:
	## As it is now, for saving while the game goes on.
	var other: RefCounted = get_script().new()
	for name in ["judged", "notes", "voice", "pedals", "_pieces"]:
		other.set(name, get(name).duplicate(true))
	for name in ["peak", "beside", "_pcm", "_song", "_alone", "_rate"]:
		other.set(name, get(name))
	return other


func has_sound() -> bool:
	## Sound from a microphone or audio input that can be heard again: not a mix of speeds.
	return _pcm.size() / 2.0 / _rate > 2.0 and not _pieces.is_empty() \
		and _pieces.all(func(p): return is_equal_approx(p["speed"], speed()))


func sound(samples: PackedVector2Array, channel: int, rate: float, t: float, at_speed: float, song := PackedVector2Array()) -> void:
	## `t`: when the first of these samples was played. `song`: what the game played meanwhile, if that's known.
	var count := _pcm.size() / 2
	if count / rate > LONGEST:
		return
	_rate = rate
	var off := 0.0
	var fits := false
	if not _pieces.is_empty():
		var p: Dictionary = _pieces[-1]
		off = t - (float(p["t"]) + (count - int(p["from"])) / rate * at_speed)
		fits = is_equal_approx(p["speed"], at_speed) and absf(off) < 0.25
	if not fits:  # the start, or after a pause
		_pieces.append({"t": t, "from": count, "speed": at_speed, "off": 0.0, "n": 0})
		off = 0.0
	_pieces[-1]["off"] += off
	_pieces[-1]["n"] += 1
	_pcm.resize((count + samples.size()) * 2)
	for i in samples.size():
		var v: float = samples[i].x if channel == 0 else samples[i].y
		peak = maxf(peak, absf(v))
		_pcm.encode_s16((count + i) * 2, int(clampf(v, -1.0, 1.0) * 32767.0))
	_alone = {}
	_song.resize(_pcm.size())
	for i in mini(samples.size(), song.size()):
		_song.encode_s16((count + i) * 2, int(clampf((song[i].x + song[i].y) * 0.5, -1.0, 1.0) * 32767.0))


func earlier(by: float) -> void:
	## It turned out that the sound so far reached the game that much later than thought.
	for p in _pieces:
		p["t"] -= by
	for v in voice:
		v[0] -= by


func rewind(t: float) -> void:
	## Going back in the song: what came after is about to be played again.
	judged = judged.filter(func(j): return j[0] < t)
	notes = notes.filter(func(n): return n[0] < t)
	voice = voice.filter(func(v): return v[0] < t)
	pedals = pedals.filter(func(p): return p[0] < t)
	_pieces = _pieces.filter(func(p): return p["t"] < t)
	_held.clear()


# ---- as sound ----------------------------------------------------------------------------------------

func tracks() -> Dictionary:
	## {name: [stream, gain in dB, bus]} for Transport.set_take. (Pads play their own sounds.) This can
	## take a second, so it runs on a thread.
	var out := {}
	var mic := microphone()
	if mic:
		# Not on the Music bus: at slower speeds that one puts the song's pitch back up.
		out["sound"] = [mic, linear_to_db(clampf(0.7 / maxf(_by_itself()["peak"], 0.001), 0.25, 12.0)), "Master"]
	var kit := {}
	var keys := []
	for i in KEY_VOICES:
		keys.append([])
	for n in notes:
		if n[0] < -0.02:  # played during the count-in
			continue
		var level := 1.0 if float(n[2]) > 0.75 else (0.65 if float(n[2]) > 0.4 else 0.35)
		if typeof(n[1]) == TYPE_INT:
			var free := 0
			for i in KEY_VOICES:  # the one that has been quiet longest
				if _ends(keys[i]) < _ends(keys[free]):
					free = i
			keys[free].append([n[0], _key(n[1], level, minf(1.1, rings(n) + 0.06))])
		elif KIT_TRACKS.has(n[1]):
			kit.get_or_add(KIT_TRACKS[n[1]], []).append([n[0], KitSounds.sound(n[1], level)])
	for name in kit:
		out[name] = [lay(kit[name]), -3.0, "Music"]
	for i in KEY_VOICES:
		if not keys[i].is_empty():
			out["keys%d" % i] = [lay(keys[i]), -5.0, "Music"]
	return out


static func _ends(track: Array) -> float:
	return -1.0 if track.is_empty() else float(track[-1][0]) + track[-1][1].size() / 2.0 / RATE


var _tones := {}


func _key(midi: int, level: float, seconds: float) -> PackedByteArray:
	var key := "%d %.2f" % [midi, level]
	if not _tones.has(key) or _tones[key].size() < int(seconds * RATE) * 2:
		var data: PackedByteArray = PadSampler.tone(midi, seconds, RATE).data
		for i in data.size() / 2 if level < 1.0 else 0:
			data.encode_s16(i * 2, int(data.decode_s16(i * 2) * level))
		_tones[key] = data
	return _faded(_tones[key].slice(0, int(seconds * RATE) * 2), 900)


static func _faded(pcm: PackedByteArray, samples: int) -> PackedByteArray:
	var count := pcm.size() / 2
	samples = mini(samples, count)
	for k in samples:
		var i := (count - samples + k) * 2
		pcm.encode_s16(i, int(pcm.decode_s16(i) * (1.0 - float(k) / samples)))
	return pcm


static func _wav(pcm: PackedByteArray, rate: int) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = pcm
	return wav


static func lay(events: Array) -> AudioStreamWAV:
	## One track with each [time, samples] at its time, cutting short the one before.
	events.sort_custom(func(a, b): return a[0] < b[0])
	var pcm := PackedByteArray()
	for e in events:
		var start := maxi(0, roundi(float(e[0]) * RATE)) * 2
		var cut := start < pcm.size()
		pcm.resize(start)
		if cut:
			pcm = _faded(pcm, 48)
		pcm.append_array(e[1])
	return _wav(pcm, RATE)


func _by_itself() -> Dictionary:
	## The sound without what the microphone heard of the song: {"pcm", "peak"}. Takes about a second for each twenty
	## the first time.
	if not beside:
		return {"pcm": _pcm, "peak": peak}
	if _alone.is_empty():
		var both := [PackedFloat32Array(), PackedFloat32Array()]
		for side in 2:
			var bytes: PackedByteArray = [_pcm, _song][side]
			both[side].resize(bytes.size() / 2)
			for i in both[side].size():
				both[side][i] = bytes.decode_s16(i * 2) / 32768.0
		var clean := WithoutSong.clean(both[0], both[1], _rate)
		if clean == both[0]:
			_alone = {"pcm": _pcm, "peak": peak}
		else:
			var out := PackedByteArray()
			out.resize(clean.size() * 2)
			var most := 0.0
			for i in clean.size():
				most = maxf(most, absf(clean[i]))
				out.encode_s16(i * 2, int(clampf(clean[i], -1.0, 1.0) * 32767.0))
			_alone = {"pcm": out, "peak": most}
	return _alone


func microphone() -> AudioStreamWAV:
	## The sound laid along the song: at half speed two seconds of it make one second of song, so
	## played back at half speed it sounds as it did. Null for none, or a mix of speeds.
	if not has_sound():
		return null
	var rate := roundi(_rate / speed())
	var sound: PackedByteArray = _by_itself()["pcm"]
	var pcm := PackedByteArray()
	for i in _pieces.size():
		var p: Dictionary = _pieces[i]
		var start := roundi((float(p["t"]) + float(p["off"]) / maxi(1, p["n"])) * rate)
		var from: int = int(p["from"]) + maxi(0, -start)
		var to: int = _pieces[i + 1]["from"] if i + 1 < _pieces.size() else sound.size() / 2
		pcm.resize(maxi(0, start) * 2)
		if from < to:
			pcm.append_array(sound.slice(from * 2, to * 2))
	return _wav(pcm, rate)
