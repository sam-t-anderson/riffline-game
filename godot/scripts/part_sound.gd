## A part played by the game itself, to hear how it goes: what's on the highway as sound along the song.
## Keys and drums sound as they do when you listen back (take.gd); guitar and bass are plucked strings.
extends RefCounted

const Take := preload("res://scripts/take.gd")
const KitSounds := preload("res://scripts/kit_sounds.gd")

const RATE := KitSounds.RATE
const PLAYED := ["guitar", "bass", "keys", "drums"]  ## (a voice has the guide tone, and pads sound by themselves)
const LEVEL := {"guitar": -6.0, "bass": -7.0, "keys": -7.0, "drums": -5.0}  ## dB: about as loud as each other, and a little under the song
const STRUM := 0.007  ## seconds from one string of a chord to the next
const RING := 1.8  ## the longest a string is heard
const HANDS := 2  ## tracks of plucks, so a note can ring into the next

static var _strings := {}  ## MIDI note (and "b" for a bass) -> its pluck, made once
static var _lock := Mutex.new()


static func notes_of(targets: Array, play_as: String) -> Array:
	## What to play, copied out of the targets: those change while the song runs, and the sound is made on a thread.
	var out := []
	for t in targets:
		var parts := []
		if t.has("sound"):  # on a game controller's buttons: the real notes
			parts = t["sound"].duplicate()
		for p in t["parts"] if parts.is_empty() else []:
			if play_as == "drums":
				parts.append("hihat-open" if t.get("open", false) else str(p["lane"]))
			else:
				parts.append(int(p["midi"]))
		out.append({"t": float(t["t"]), "d": float(t["d"]), "parts": parts,
			"soft": str(t.get("tech", "")) in ["hammer", "pull", "slide"]})
	return out


static func tracks(notes: Array, play_as: String) -> Array:
	## One AudioStreamWAV for each voice of the part. Takes a moment: call it on a thread.
	if notes.is_empty():
		return []
	if play_as in ["guitar", "bass"]:
		return _plucks(notes, play_as == "bass")
	var take := Take.new()
	for n in notes:
		for what in n["parts"]:
			take.note(n["t"], what, 0.8)
			take.notes[-1][3] = maxf(0.12, n["d"])
	return take.tracks().values().map(func(track): return track[0])


static func _plucks(notes: Array, bass: bool) -> Array:
	var hands := []
	for i in 1 if bass else HANDS:
		hands.append([])
	var made := {}  # a song has a few dozen chords, each played many times
	for k in notes.size():
		var n: Dictionary = notes[k]
		var parts: Array = n["parts"].duplicate()
		parts.sort()
		var seconds := snappedf(clampf(n["d"] + 0.12, 0.2, RING), 0.1)
		var key := "%s %.1f %s" % [parts, seconds, n["soft"]]
		if not made.has(key):
			made[key] = strum(parts, seconds, bass, 0.55 if n["soft"] else 1.0)
		hands[k % hands.size()].append([n["t"], made[key]])
	return hands.filter(func(h): return not h.is_empty()).map(func(h): return Take.lay(h))


static func strum(midis: Array, seconds: float, bass: bool, level := 1.0) -> PackedByteArray:
	## The strings one after the other, together as loud as one of them alone, nearly.
	var count := int(seconds * RATE)
	var sum := PackedFloat32Array()
	sum.resize(count)
	var gain := level / sqrt(float(maxi(1, midis.size())))
	for i in midis.size():
		var late := int(i * STRUM * RATE)
		var string := pluck(int(midis[i]), bass)
		for k in mini(count - late, string.size()):
			sum[late + k] += string[k] * gain
	var out := PackedByteArray()
	out.resize(count * 2)
	var fade := mini(count, 900)
	for k in count:
		var v := sum[k] * minf(1.0, float(count - k) / fade)
		out.encode_s16(k * 2, int(clampf(v, -1.0, 1.0) * 32000.0))
	return out


static func pluck(midi: int, bass: bool) -> PackedFloat32Array:
	var key := "%d%s" % [midi, "b" if bass else ""]
	_lock.lock()
	if not _strings.has(key):
		_strings[key] = _string(midi, bass)
	var out: PackedFloat32Array = _strings[key]
	_lock.unlock()
	return out


static func _string(midi: int, bass: bool) -> PackedFloat32Array:
	## A wave going up and down a string (Karplus and Strong): a burst of noise, as long as one swing of the
	## string, goes round and round, a little duller and softer each time.
	var hz := 440.0 * pow(2.0, (midi - 69) / 12.0)
	var blunt := clampf(0.5 - (midi - 52) * 0.012, 0.15, 0.5)  # how much duller each lap makes it: short strings ring on
	var lap := RATE / hz - blunt  # what the averaging below takes is already on its way
	var length := maxi(2, int(lap - 0.1))
	var part := lap - length  # the rest of a sample, made up by a filter that only delays
	var late := (1.0 - part) / (1.0 + part)
	var rng := RandomNumberGenerator.new()
	rng.seed = midi
	var wave := PackedFloat32Array()
	wave.resize(length)
	var last := 0.0
	for i in length:  # a soft finger for a bass, a pick for a guitar
		last = lerpf(rng.randf_range(-1.0, 1.0), last, 0.75 if bass else 0.35)
		wave[i] = last
	var picked := PackedFloat32Array()
	picked.resize(length)
	var middle := 0.0
	var spot := maxi(1, roundi(length * 0.14))  # struck near the bridge: that harmonic is missing
	for i in length:
		picked[i] = wave[i] - wave[(i + length - spot) % length]
		middle += picked[i] / length
	var keep := pow(10.0, -3.0 / (hz * (3.6 if bass else clampf(4.2 - (midi - 40) * 0.06, 1.0, 4.2))))
	var out := PackedFloat32Array()
	out.resize(int((RING + 0.1) * RATE))
	var at := 0
	var before := 0.0
	var into := 0.0
	var from := 0.0
	var top := 0.001
	for i in length:
		picked[i] -= middle
	for i in out.size():
		var now := picked[at]
		out[i] = now
		top = maxf(top, absf(now))
		var dull := lerpf(now, before, blunt) * keep
		before = now
		from = late * dull + into - late * from
		into = dull
		picked[at] = from
		at += 1
		if at == length:
			at = 0
	for i in out.size():  # through a small amplifier: the pluck rounded off, what rings on louder beside it
		out[i] = tanh(out[i] * 3.0 / top) * 0.6
	return out
