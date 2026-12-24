## Listens to a guitar or bass for one question: did THIS note (or chord) just start?
##
## Asking "what was that?" doesn't work on a real instrument: strings ring into each other, so there's seldom one
## clean pitch, and a new note is seldom louder than what's there. But the game knows what's due. So: an attack is
## where much that's new appears all over the spectrum at once, and what's new around it, with what was ringing
## before taken off, either has the note's overtones or it hasn't. How the signs weigh up is in note_check.gd.
##
## Each player with an audio input has one; live_audio.gd feeds it.
extends RefCounted

const Fourier := preload("res://scripts/fourier.gd")
const Room := preload("res://scripts/room.gd")

const HOP := 0.005  ## seconds
const SIZE := 256  ## samples looked at together for attacks (21 ms)
const APART := 8  ## hops between two attacks at least
const KEPT := 12000  ## samples of sound kept (a second)
const LOWEST := 23  ## the notes whose levels are measured: B0 (a five-string bass)...
const HIGHEST := 100  ## ...to E7
const COVER := 2.0  ## see room.gd
const GAP := 0.006  ## seconds left out on either side of an attack
const SOON := 0.06  ## seconds of sound on either side of an attack that are compared
const LEAST := 0.012  ## how much new an attack has at least, beside what's usual...
const IN_SWING := 0.004  ## ...and next to a low string's whole last swing

static var _fade := PackedFloat32Array()

var rate := 12000.0
var attacks: Array = []  ## [sample where it began, how much new there was]; the latest second's
var gate := 0.008
var a4 := 440.0  ## what the player is tuned to
var swing := 0.0  ## seconds the lowest string takes to swing once
var begin := 0  ## how many samples its sound card had given before it started listening
var _factor := 4
var room: Room  ## what comes back from the loudspeakers
var _x := PackedFloat32Array()  ## sound, at `rate`...
var _s := PackedFloat32Array()  ## ...and what the game played meanwhile
var _first := 0  ## number of the first sample in it
var _rest := Vector2.ZERO  ## a sample being averaged...
var _rest_count := 0  ## ...and how many are in it already
var _hop := 60
var _next_hop := 0  ## the next to look at
var _bands: Array = []  ## the last few hops' spectra
var _tops: Array = []  ## the loudest each place in them was, 10 to 20 ms before each of the last hops
var _new: Array = []  ## how much new each hop had, the last second and a half...
var _in_swing: Array = []  ## ...and how much of it wasn't there at any moment of the string's last swing either
var _peak := 0.0  ## the loudest lately
var _usual := 0.0
var _compared := -1  ## the attack whose before and after were compared last...
var _fresh := 0.0  ## ...and what fresh()...
var _changed := 0.0  ## ...and changed() say about it


func start(mix_rate: float) -> void:
	_factor = maxi(1, roundi(mix_rate / 12000.0))
	rate = mix_rate / _factor
	_hop = int(HOP * rate)
	_x.clear()
	_s.clear()
	room = Room.new(0.5 / HOP, 2, SIZE / 2, rate / SIZE, COVER, 12.0)
	_first = 0
	_next_hop = 0
	_rest = Vector2.ZERO
	_rest_count = 0
	_bands.clear()
	_tops.clear()
	_new.clear()
	_in_swing.clear()
	attacks.clear()
	_compared = -1
	_peak = 0.0
	_usual = 0.0


func feed(samples: PackedVector2Array, channel: int, song := PackedVector2Array()) -> void:
	## The instrument, and what the game played meanwhile (as many samples, or none if that isn't known).
	var count := _x.size()
	_x.resize(count + (samples.size() + _rest_count) / _factor)
	_s.resize(_x.size())
	var with_song := song.size() == samples.size()
	for i in samples.size():
		_rest.x += samples[i].x if channel == 0 else samples[i].y
		if with_song:
			_rest.y += (song[i].x + song[i].y) * 0.5
		_rest_count += 1
		if _rest_count == _factor:
			_x[count] = _rest.x / _factor
			_s[count] = _rest.y / _factor
			count += 1
			_rest = Vector2.ZERO
			_rest_count = 0
	while (_next_hop + 2) * _hop + SIZE / 2 <= _first + _x.size():
		# Two at a time, as one Fourier transform does both; the song every other time, if there's any.
		var both := Fourier.levels(_cut(_x, _next_hop), _cut(_x, _next_hop + 1), SIZE)
		_look(_next_hop, both[0])
		_look(_next_hop + 1, both[1])
		_next_hop += 2
		if with_song:
			room.look(both[1], Fourier.levels(_cut(_s, _next_hop - 1), PackedFloat32Array(), SIZE)[0])
	if _x.size() > KEPT * 2:
		var gone := _x.size() - KEPT
		_x = _x.slice(gone)
		_s = _s.slice(gone)
		_first += gone


func sample_of(attack: Array) -> int:
	## Where an attack began, in the sound card's own samples.
	return begin + (int(attack[0]) + _hop) * _factor  # (what's measured starts a hop before it, to be safe)


func heard() -> int:
	## Samples so far.
	return _first + _x.size()


# ---- attacks ----------------------------------------------------------------------------------------------

func _look(hop: int, levels: PackedFloat32Array) -> void:
	var middle := hop * _hop - _first
	var loud := 0.0
	for i in range(maxi(0, middle), mini(_x.size(), middle + _hop)):
		loud = maxf(loud, absf(_x[i]))
	_peak = maxf(maxf(_peak * 0.9995, loud), gate * 4.0)
	var news := _news(levels, 100.0 / _peak)
	var amount := news.x
	_new.append(amount)
	_in_swing.append(news.y)
	if _new.size() > 300:
		_new.pop_front()
		_in_swing.pop_front()
	if hop % 20 == 0:
		var sorted := _new.duplicate()
		sorted.sort()
		_usual = sorted[sorted.size() / 2]
	var n := _new.size()
	if n < 3 or _new[n - 2] < LEAST + _usual or _new[n - 2] < _new[n - 3] or _new[n - 2] <= amount or loud < gate:
		return
	if maxf(_in_swing[n - 3], maxf(_in_swing[n - 2], news.y)) < IN_SWING:
		return  # only a low string swinging: it's louder at one point of each swing
	var at := (hop - 2) * _hop  # the top was a hop ago, and what's new is noticed a hop after it starts
	if not attacks.is_empty() and at - int(attacks[-1][0]) < APART * _hop:
		if _new[n - 2] > attacks[-1][1]:
			attacks[-1] = [at, _new[n - 2]]
		return
	attacks.append([at, _new[n - 2]])
	while attacks[0][0] < at - rate:
		attacks.pop_front()


func _news(levels: PackedFloat32Array, gain: float) -> Vector2:
	## How much there is in a spectrum that wasn't in the ones before it, 10 to 20 ms ago; and that wasn't there for as
	## long as the lowest string takes to swing once. (The same for a guitar: its strings swing faster than that.)
	var now := PackedFloat32Array()
	now.resize(levels.size())
	for i in now.size():
		now[i] = log(1.0 + gain * levels[i])
	_bands.append(now)
	if _bands.size() < 5:
		return Vector2.ZERO
	if _bands.size() > 5:
		_bands.pop_front()
	var a: PackedFloat32Array = _bands[2]
	var b: PackedFloat32Array = _bands[1]
	var c: PackedFloat32Array = _bands[0]
	var top := PackedFloat32Array()
	top.resize(now.size())
	var amount := 0.0
	for i in now.size():
		top[i] = maxf(a[i], maxf(b[i], c[i]))
		amount += maxf(0.0, now[i] - top[i])
	amount /= now.size()
	if swing <= SIZE / rate:
		return Vector2(amount, amount)
	_tops.append(top)
	var earlier := ceili((swing / HOP - 3.0) / 3.0) * 3  # each of them is about three hops, and starts two before it
	if _tops.size() > earlier + 1:
		_tops.pop_front()
	var rest := 0.0
	if amount >= LEAST:
		var before: Array = range(_tops.size() - 1, -1, -3).map(func(k): return _tops[k])
		for i in now.size():
			var most := 0.0
			for t: PackedFloat32Array in before:
				most = maxf(most, t[i])
			rest += maxf(0.0, now[i] - most)
	return Vector2(amount, rest / now.size())


func _cut(sound: PackedFloat32Array, hop: int) -> PackedFloat32Array:
	## The sound around a hop, faded in and out.
	if _fade.is_empty():
		for i in SIZE:
			_fade.append((0.5 - 0.5 * cos(TAU * i / (SIZE - 1))) * 4.0 / SIZE)
	var from := hop * _hop - _first - SIZE / 2
	var out := PackedFloat32Array()
	out.resize(SIZE)
	for i in range(maxi(0, -from), mini(SIZE, sound.size() - from)):
		out[i] = sound[from + i] * _fade[i]
	return out


# ---- what an attack brought ----------------------------------------------------------------------------------

func ready_for(attack: Array, seconds: float) -> bool:
	return heard() >= int(attack[0]) + int((seconds + GAP) * rate) + 2


func jump(attack: Array) -> float:
	## How much sharper the sharpest corner around an attack is than those a moment before and after it.
	var from := maxi(2, int(attack[0]) - _hop - _first)
	var to := mini(_x.size(), int(attack[0]) + 3 * _hop - _first)
	var at := -1
	var most := 0.0
	for i in range(from, to):
		var corner := absf(_x[i] - 2.0 * _x[i - 1] + _x[i - 2])
		if corner > most:
			most = corner
			at = i
	var other := 1e-6
	for i in range(maxi(2, at - 40), mini(_x.size(), at + 41)):
		if absi(i - at) > 5:
			other = maxf(other, absf(_x[i] - 2.0 * _x[i - 1] + _x[i - 2]))
	return most / other


func fresh(attack: Array) -> float:
	## Of what sounds right after an attack, the share that didn't sound right before it. A pluck puts something into a
	## string. Where the sound card has lost a moment of sound, the string just goes on from another point of its swing.
	_compare(attack)
	return _fresh


func changed(attack: Array) -> float:
	## How much the sound is another one after it, however loud: 0 when all of it fades alike, 1 when nothing stays.
	_compare(attack)
	return _changed


func _compare(attack: Array) -> void:
	if attack[0] == _compared:
		return
	_compared = attack[0]
	var n := int(SOON * rate) / 2 * 2
	var gap := int(GAP * rate)
	var after: PackedFloat32Array = _levels(int(attack[0]) + gap - _first, n, 0)[0]
	var before: PackedFloat32Array = _levels(int(attack[0]) - gap - n - _first, n, 0)[0]
	var now := 1e-9
	var was := 1e-9
	for i in after.size():
		now += after[i]
		was += before[i]
	var more := 0.0
	var other := 0.0
	var both := 1e-9
	for i in after.size():
		var faded := before[i] * now / was
		more += maxf(0.0, after[i] - before[i])
		other += absf(after[i] - faded)
		both += maxf(after[i], faded)
	_fresh = more / now
	_changed = other / both


func brought(attack: Array, seconds: float) -> Dictionary:
	## What's new in the `seconds` after an attack: {"new": level of each note from LOWEST to HIGHEST, less what was
	## there before, "all": the same with what was there, "flux", "with song": "new" before the song was taken off}. The levels are next to the loudest lately: sound
	## cards differ tenfold.
	var n := int(seconds * rate) / 2 * 2
	var gap := int(GAP * rate)
	var late := int(room.delay() * rate)
	var after := _levels(int(attack[0]) + gap - _first, n, late)
	var before := _levels(int(attack[0]) - gap - n - _first, n, late)
	var fresh := PackedFloat32Array()
	fresh.resize(HIGHEST - LOWEST + 1)
	var gain := 0.5 / _peak
	var with_song := PackedFloat32Array()
	with_song.resize(fresh.size())
	for i in fresh.size():
		var song: float = maxf(0.0, after[1][i] - 0.7 * before[1][i]) * sqrt(room.share(roundi(_hz(i) * SIZE / rate)))
		var heard := maxf(0.0, after[0][i] - 0.9 * before[0][i])
		fresh[i] = maxf(0.0, heard - song) * gain
		after[0][i] *= gain
		with_song[i] = heard * gain
	return {"new": fresh, "all": after[0], "flux": attack[1], "with song": with_song}


func _hz(i: int) -> float:
	return a4 * pow(2.0, (LOWEST + i - 69) / 12.0)


func _levels(from: int, n: int, late: int) -> Array:
	## The level of each note in the instrument, and in the song `late` samples before. On half as many samples (up to
	## 3 kHz is enough).
	var out := [PackedFloat32Array(), PackedFloat32Array()]
	out[0].resize(HIGHEST - LOWEST + 1)
	out[1].resize(HIGHEST - LOWEST + 1)
	if from < 0 or from + n > _x.size():
		return out
	var count := n / 2
	var mic := PackedFloat32Array()
	var song := PackedFloat32Array()
	mic.resize(count)
	song.resize(count)
	var turn := TAU / (count - 1)
	var scale := 2.0 / count
	for i in count:
		var fade := (0.5 - 0.5 * cos(turn * i)) * scale
		var at := from + 2 * i
		mic[i] = (_x[at] + _x[at + 1]) * fade
		if at >= late:
			song[i] = (_s[at - late] + _s[at - late + 1]) * fade
	var size := 1024 if count <= 400 else 2048  # (so fine that a level between two places is as good as known)
	var both := Fourier.levels(mic, song, size)
	for k in HIGHEST - LOWEST + 1:
		var at := _hz(k) * size / (rate * 0.5)
		var i := int(at)
		if i >= size * 0.46:
			break
		out[0][k] = lerpf(both[0][i], both[0][i + 1], at - i)
		out[1][k] = lerpf(both[1][i], both[1][i + 1], at - i)
	return out
