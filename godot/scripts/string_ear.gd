## Listens to a guitar or bass for one question: did THIS note (or chord) just start?
##
## Asking "what was that?" doesn't work on a real instrument: strings ring into each other, so there's seldom one
## clean pitch, and a new note is seldom louder than what's there. But the game knows what's due. So: an attack is
## where much that's new appears all over the spectrum at once, and what's new around it, with what was ringing
## before taken off, either has the note's overtones or it hasn't. How the signs weigh up is in note_check.gd.
##
## Each player with an audio input has one; live_audio.gd feeds it.
extends RefCounted

const HOP := 0.005  ## seconds
const SIZE := 256  ## samples looked at together for attacks (21 ms)
const APART := 8  ## hops between two attacks at least
const KEPT := 12000  ## samples of sound kept (a second)
const LOWEST := 23  ## the notes whose levels are measured: B0 (a five-string bass)...
const HIGHEST := 100  ## ...to E7
const GAP := 0.006  ## seconds left out on either side of an attack

static var _fade := PackedFloat32Array()
static var _cosine := PackedFloat32Array()
static var _sine := PackedFloat32Array()
static var _order := PackedInt32Array()

var rate := 12000.0
var attacks: Array = []  ## [sample where it began, how much new there was]; the latest second's
var gate := 0.008
var a4 := 440.0  ## what the player is tuned to
var begin := 0  ## how many samples its sound card had given before it started listening
var _factor := 4
var _x := PackedFloat32Array()  ## sound, at `rate`
var _first := 0  ## number of the first sample in it
var _rest := 0.0  ## a sample being averaged...
var _rest_count := 0  ## ...and how many are in it already
var _hop := 60
var _next_hop := 0  ## the next to look at
var _bands: Array = []  ## the last few hops' spectra
var _new: Array = []  ## how much new each hop had, [hop, amount], the last second and a half
var _peak := 0.0  ## the loudest lately
var _usual := 0.0


func start(mix_rate: float) -> void:
	_factor = maxi(1, roundi(mix_rate / 12000.0))
	rate = mix_rate / _factor
	_hop = int(HOP * rate)
	_x.clear()
	_first = 0
	_next_hop = 0
	_rest = 0.0
	_rest_count = 0
	_bands.clear()
	_new.clear()
	attacks.clear()
	_peak = 0.0
	_usual = 0.0


func feed(samples: PackedVector2Array, channel: int) -> void:
	var count := _x.size()
	_x.resize(count + (samples.size() + _rest_count) / _factor)
	for s in samples:
		_rest += s.x if channel == 0 else s.y
		_rest_count += 1
		if _rest_count == _factor:
			_x[count] = _rest / _factor
			count += 1
			_rest = 0.0
			_rest_count = 0
	while (_next_hop + 1) * _hop + SIZE / 2 <= _first + _x.size():
		_look(_next_hop)
		_next_hop += 1
	if _x.size() > KEPT * 2:
		var gone := _x.size() - KEPT
		_x = _x.slice(gone)
		_first += gone


func sample_of(attack: Array) -> int:
	## Where an attack began, in the sound card's own samples.
	return begin + (int(attack[0]) + _hop) * _factor  # (what's measured starts a hop before it, to be safe)


func heard() -> int:
	## Samples so far.
	return _first + _x.size()


# ---- attacks ----------------------------------------------------------------------------------------------

func _look(hop: int) -> void:
	var middle := hop * _hop - _first
	var loud := 0.0
	for i in range(maxi(0, middle), mini(_x.size(), middle + _hop)):
		loud = maxf(loud, absf(_x[i]))
	_peak = maxf(maxf(_peak * 0.9995, loud), gate * 4.0)
	var now := _spectrum(middle - SIZE / 2, 400.0 / _peak / SIZE)
	_bands.append(now)
	if _bands.size() > 5:
		_bands.pop_front()
	var amount := 0.0
	if _bands.size() == 5:
		var a: PackedFloat32Array = _bands[2]
		var b: PackedFloat32Array = _bands[1]
		var c: PackedFloat32Array = _bands[0]
		for i in now.size():
			amount += maxf(0.0, now[i] - maxf(a[i], maxf(b[i], c[i])))
		amount /= now.size()
	_new.append(amount)
	if _new.size() > 300:
		_new.pop_front()
	if hop % 20 == 0:
		var sorted := _new.duplicate()
		sorted.sort()
		_usual = sorted[sorted.size() / 2]
	var n := _new.size()
	if n < 3 or _new[n - 2] < 0.012 + _usual or _new[n - 2] < _new[n - 3] or _new[n - 2] <= amount or loud < gate:
		return
	var at := (hop - 2) * _hop  # the top was a hop ago, and what's new is noticed a hop after it starts
	if not attacks.is_empty() and at - int(attacks[-1][0]) < APART * _hop:
		if _new[n - 2] > attacks[-1][1]:
			attacks[-1] = [at, _new[n - 2]]
		return
	attacks.append([at, _new[n - 2]])
	while attacks[0][0] < at - rate:
		attacks.pop_front()


func _spectrum(from: int, gain: float) -> PackedFloat32Array:
	if _order.is_empty():
		_tables()
	var re := PackedFloat32Array()
	var im := PackedFloat32Array()
	re.resize(SIZE)
	im.resize(SIZE)
	for i in SIZE:
		var j := _order[i]
		re[i] = _x[from + j] * _fade[j] if from + j >= 0 and from + j < _x.size() else 0.0
	var half := SIZE / 2
	var span := 1
	while span < SIZE:
		var turn := half / span
		for start in range(0, SIZE, span * 2):
			for i in span:
				var c := _cosine[i * turn]
				var s := _sine[i * turn]
				var p := start + i
				var q := p + span
				var r1 := re[q] * c - im[q] * s
				var i1 := re[q] * s + im[q] * c
				re[q] = re[p] - r1
				im[q] = im[p] - i1
				re[p] += r1
				im[p] += i1
		span *= 2
	var out := PackedFloat32Array()
	out.resize(half)
	for i in half:
		out[i] = log(1.0 + gain * sqrt(re[i] * re[i] + im[i] * im[i]))
	return out


static func _tables() -> void:
	for i in SIZE:
		_fade.append(0.5 - 0.5 * cos(TAU * i / (SIZE - 1)))
		_cosine.append(cos(TAU * i / SIZE))
		_sine.append(-sin(TAU * i / SIZE))
		var r := 0
		var b := 1
		while b < SIZE:
			r = r * 2 + int(i & b != 0)
			b *= 2
		_order.append(r)


# ---- what an attack brought ----------------------------------------------------------------------------------

func ready_for(attack: Array, seconds: float) -> bool:
	return heard() >= int(attack[0]) + int((seconds + GAP) * rate) + 2


func brought(attack: Array, seconds: float) -> Dictionary:
	## What's new in the `seconds` after an attack: {"new": level of each note from LOWEST to HIGHEST, less what was
	## there before, "all": the same with what was there, "flux"}.
	var n := int(seconds * rate) / 2 * 2
	var gap := int(GAP * rate)
	var after := _levels(int(attack[0]) + gap - _first, n)
	var before := _levels(int(attack[0]) - gap - n - _first, n)
	var fresh := PackedFloat32Array()
	fresh.resize(after.size())
	for i in after.size():
		fresh[i] = maxf(0.0, after[i] - 0.9 * before[i])
	return {"new": fresh, "all": after, "flux": attack[1]}


func _levels(from: int, n: int) -> PackedFloat32Array:
	## Goertzel at each note, on half as many samples (up to 3 kHz is enough).
	var out := PackedFloat32Array()
	out.resize(HIGHEST - LOWEST + 1)
	if from < 0 or from + n > _x.size():
		return out
	var count := n / 2
	var y := PackedFloat32Array()
	y.resize(count)
	var turn := TAU / (count - 1)
	for i in count:
		y[i] = (_x[from + 2 * i] + _x[from + 2 * i + 1]) * (0.5 - 0.5 * cos(turn * i))
	var scale := 2.0 / count
	for k in out.size():
		var w := TAU * a4 * pow(2.0, (LOWEST + k - 69) / 12.0) / (rate * 0.5)
		if w > 2.9:
			break
		var c := 2.0 * cos(w)
		var s1 := 0.0
		var s2 := 0.0
		for v in y:
			var s0 := v + c * s1 - s2
			s2 = s1
			s1 = s0
		out[k] = scale * sqrt(maxf(s1 * s1 + s2 * s2 - c * s1 * s2, 0.0))
	return out
