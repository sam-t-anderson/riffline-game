## Takes the song out of a recording that was made beside loudspeakers, afterwards, when there's time for it.
##
## While playing, only loudnesses are compared (room.gd). Here the sound itself is taken off: in each part of the
## spectrum, what comes back is the song now and a moment ago, each a bit louder or softer and turned. Which bits is
## found by trying to explain the microphone with the song alone, over four seconds at a time, where moments that can't
## be explained like that (the player) count for little. What's left of the song then goes by loudness.
extends RefCounted

const Fourier := preload("res://scripts/fourier.gd")
const Loopback := preload("res://scripts/loopback.gd")

const RATE := 12000.0  ## enough to tell notes by; any rate will do
const LOOK := 0.085  ## seconds looked at together, about; the next look is half of that later
const TAPS := 3  ## looks that a sound is spread over in a room
const STRETCH := 4.0  ## seconds explained together: the clocks of two sound cards drift apart
const ROUNDS := 3
const HIGHEST := 8000.0  ## Hz. Above that the clocks are never close enough; there it only goes by loudness
const COVER := 2.5  ## as in room.gd
const FLOOR := 0.05  ## nothing gets quieter than this, or it would sound like twittering
const AT_ONCE := 20.0  ## seconds worked on at a time, for the memory's sake...
const OVERLAP := 1.0  ## ...going over into the next

var _rate: float
var _size: int
var _hop: int
var _places: int
var _fade := PackedFloat32Array()


static func clean(mic: PackedFloat32Array, song: PackedFloat32Array, rate := RATE) -> PackedFloat32Array:
	## The microphone without the song that was playing meanwhile (as long, at the same rate). Takes a moment; best on
	## a thread. Without loudspeakers it's given back as it was.
	if song.size() != mic.size():
		return mic
	var late := Loopback.find(mic, song, rate)
	if is_nan(late):
		return mic
	var worker: RefCounted = new()
	worker._begin(rate)
	var step := int(AT_ONCE * rate)
	var over := int(OVERLAP * rate)
	if mic.size() <= step + over * 2:
		return worker._clean(mic, song, late)
	var out := PackedFloat32Array()
	var from := 0
	while from < mic.size():
		var to := from + step + over
		if mic.size() - to < over * 2:
			to = mic.size()
		var part: PackedFloat32Array = worker._clean(mic.slice(from, to), song.slice(from, to), late)
		if from == 0:
			out = part
		else:
			for i in over:
				out[from + i] = lerpf(out[from + i], part[i], float(i) / over)
			out.append_array(part.slice(over))
		if to == mic.size():
			break
		from += step
	return out


func _begin(rate: float) -> void:
	_rate = rate
	_size = 1024
	while _size < 4096 and _size / rate < LOOK * 0.7:
		_size *= 2
	_hop = _size / 2
	_places = _hop + 1
	for i in _size:
		_fade.append(sqrt(0.5 - 0.5 * cos(TAU * i / _size)))


func _clean(mic: PackedFloat32Array, song: PackedFloat32Array, seconds: float) -> PackedFloat32Array:
	if mic.size() < _size * 4:
		return mic
	var count := mic.size() / _hop + 1
	var spectra := []
	spectra.resize(count)
	_for_all(count, func(t: int) -> void: spectra[t] = _look(mic, song, (t - 1) * _hop))
	var late := roundi(seconds * _rate / _hop)
	var parts := []  # the microphone without the song, a group of places each
	parts.resize((_places + 31) / 32)
	_for_all(parts.size(), func(i: int) -> void:
		var out := []
		for k in range(i * 32, mini(_places, i * 32 + 32)):
			out.append(_one_place(spectra, k, late))
		parts[i] = out)
	var places := []
	for p in parts:
		places.append_array(p)
	_fade_the_rest(spectra, places, late)
	var pieces := []
	pieces.resize((count + 1) / 2)
	_for_all(pieces.size(), func(i: int) -> void: pieces[i] = _back(places, i * 2, count))
	var out := PackedFloat32Array()
	out.resize(mic.size())
	for i in pieces.size():
		for side in 2:
			var piece: PackedFloat32Array = pieces[i][side]
			var from := (i * 2 + side - 1) * _hop
			for j in range(maxi(0, -from), mini(piece.size(), mic.size() - from)):
				out[from + j] += piece[j]
	return out


static func _for_all(count: int, job: Callable) -> void:
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(job, count))


func _look(mic: PackedFloat32Array, song: PackedFloat32Array, from: int) -> Array:
	## [microphone real, imaginary, song real, imaginary] at every place.
	var a := PackedFloat32Array()
	var b := PackedFloat32Array()
	a.resize(_size)
	b.resize(_size)
	for i in range(maxi(0, -from), mini(_size, mic.size() - from)):
		a[i] = mic[from + i] * _fade[i]
		b[i] = song[from + i] * _fade[i]
	var both := Fourier.turn(a, b, _size)
	var re: PackedFloat32Array = both[0]
	var im: PackedFloat32Array = both[1]
	var out := [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]
	for part in out:
		part.resize(_places)
	for k in _places:
		var m := (_size - k) % _size
		out[0][k] = 0.5 * (re[k] + re[m])
		out[1][k] = 0.5 * (im[k] - im[m])
		out[2][k] = 0.5 * (im[k] + im[m])
		out[3][k] = 0.5 * (re[m] - re[k])
	return out


func _one_place(spectra: Array, k: int, late: int) -> Array:
	## [real, imaginary: the microphone without the song at every look]. `late`: looks until the song comes back.
	var count := spectra.size()
	var mr := PackedFloat32Array()
	var mi := PackedFloat32Array()
	var sr := PackedFloat32Array()  # the song, TAPS looks together
	var si := PackedFloat32Array()
	var out_r := PackedFloat32Array()
	var out_i := PackedFloat32Array()
	var weight := PackedFloat32Array()
	for x in [mr, mi, out_r, out_i, weight]:
		x.resize(count)
	sr.resize(count * TAPS)
	si.resize(count * TAPS)
	for t in count:
		mr[t] = spectra[t][0][k]
		mi[t] = spectra[t][1][k]
		for p in TAPS:
			var then := t - maxi(0, late - 1 + p)
			if then >= 0:
				sr[t * TAPS + p] = spectra[then][2][k]
				si[t * TAPS + p] = spectra[then][3][k]
	if k * _rate / _size > HIGHEST:
		return [mr, mi]
	var stretch := mini(count, int(STRETCH * _rate / _hop))
	var from := 0
	while true:
		var to := mini(count, from + stretch)
		var first := from == 0
		var last := to == count
		var found := _explain(mr, mi, sr, si, from, to)
		for t in range(from, to):
			var half := (to - from) / 2.0
			var w := 1.0 - absf(t - from + 0.5 - half) / half
			if first and t - from < half or last and t - from >= half:
				w = 1.0
			var r := mr[t]
			var i := mi[t]
			for p in TAPS:
				r -= found[p * 2] * sr[t * TAPS + p] - found[p * 2 + 1] * si[t * TAPS + p]
				i -= found[p * 2] * si[t * TAPS + p] + found[p * 2 + 1] * sr[t * TAPS + p]
			out_r[t] += r * w
			out_i[t] += i * w
			weight[t] += w
		if last:
			break
		from += stretch / 2
	for t in count:
		out_r[t] /= weight[t]
		out_i[t] /= weight[t]
	return [out_r, out_i]


func _explain(mr: PackedFloat32Array, mi: PackedFloat32Array, sr: PackedFloat32Array, si: PackedFloat32Array, from: int, to: int) -> PackedFloat32Array:
	## How much of the song now and before (TAPS complex numbers) makes the microphone, as well as can be.
	var n := to - from
	var counts := PackedFloat32Array()  # how much each look counts
	counts.resize(n)
	counts.fill(1.0)
	var off := PackedFloat32Array()
	off.resize(n)
	var found := PackedFloat32Array()
	for turn in ROUNDS:
		# The usual equations for least squares, as a table of real numbers: each complex one is two rows.
		var table := PackedFloat64Array()
		table.resize(TAPS * 2 * (TAPS * 2 + 1))
		var wide := TAPS * 2 + 1
		for p in TAPS:
			for q in range(p, TAPS):
				var re := 0.0
				var im := 0.0
				for t in n:
					var a := (from + t) * TAPS + p
					var b := (from + t) * TAPS + q
					re += counts[t] * (sr[a] * sr[b] + si[a] * si[b])
					im += counts[t] * (sr[a] * si[b] - si[a] * sr[b])
				table[p * 2 * wide + q * 2] = re
				table[p * 2 * wide + q * 2 + 1] = -im
				table[(p * 2 + 1) * wide + q * 2] = im
				table[(p * 2 + 1) * wide + q * 2 + 1] = re
				table[q * 2 * wide + p * 2] = re
				table[q * 2 * wide + p * 2 + 1] = im
				table[(q * 2 + 1) * wide + p * 2] = -im
				table[(q * 2 + 1) * wide + p * 2 + 1] = re
			var right_r := 0.0
			var right_i := 0.0
			for t in n:
				var a := (from + t) * TAPS + p
				right_r += counts[t] * (sr[a] * mr[from + t] + si[a] * mi[from + t])
				right_i += counts[t] * (sr[a] * mi[from + t] - si[a] * mr[from + t])
			table[p * 2 * wide + wide - 1] = right_r
			table[(p * 2 + 1) * wide + wide - 1] = right_i
		var size := 1e-9
		for p in TAPS * 2:
			size += table[p * wide + p] * 1e-4
		for p in TAPS * 2:
			table[p * wide + p] += size
		found = _solve(table, TAPS * 2)
		if turn == ROUNDS - 1:
			break
		for t in n:
			var r := mr[from + t]
			var i := mi[from + t]
			for p in TAPS:
				var a := (from + t) * TAPS + p
				r -= found[p * 2] * sr[a] - found[p * 2 + 1] * si[a]
				i -= found[p * 2] * si[a] + found[p * 2 + 1] * sr[a]
			off[t] = r * r + i * i
		var sorted := off.duplicate()
		sorted.sort()
		var usual := 0.1 * sorted[n / 2] + 1e-9
		var sum := 0.0
		for t in n:
			counts[t] = 1.0 / (off[t] + usual)
			sum += counts[t]
		for t in n:
			counts[t] *= n / sum
	return found


static func _solve(table: PackedFloat64Array, n: int) -> PackedFloat32Array:
	var wide := n + 1
	for i in n:
		var pivot := i
		for r in range(i + 1, n):
			if absf(table[r * wide + i]) > absf(table[pivot * wide + i]):
				pivot = r
		if absf(table[pivot * wide + i]) < 1e-15:
			continue
		for c in wide:
			var held := table[i * wide + c]
			table[i * wide + c] = table[pivot * wide + c]
			table[pivot * wide + c] = held
		for r in n:
			if r != i:
				var f := table[r * wide + i] / table[i * wide + i]
				for c in range(i, wide):
					table[r * wide + c] -= f * table[i * wide + c]
	var out := PackedFloat32Array()
	for i in n:
		out.append(table[i * wide + n] / table[i * wide + i] if absf(table[i * wide + i]) > 1e-15 else 0.0)
	return out


func _fade_the_rest(spectra: Array, places: Array, late: int) -> void:
	## What's still there of the song, by how loud it is: the quarter of the moments with least left are the song alone.
	var count := spectra.size()
	var shares := PackedFloat32Array()
	shares.resize(_places)
	var held := []
	held.resize(_places)
	_for_all(_places, func(k: int) -> void:
		var song := PackedFloat32Array()
		song.resize(count)
		var now := PackedFloat32Array()
		now.resize(count)
		var mean := 0.0
		for t in range(late, count):
			now[t] = pow(spectra[t - late][2][k], 2.0) + pow(spectra[t - late][3][k], 2.0)
			song[t] = maxf(now[t], song[t - 1] * 0.37 if t > 0 else 0.0)
			mean += song[t] / count
		var left := PackedFloat32Array()
		for t in count:
			if song[t] > 0.3 * mean + 1e-9 and now[t] >= 0.5 * song[t]:
				left.append((pow(places[k][0][t], 2.0) + pow(places[k][1][t], 2.0)) / song[t])
		left.sort()
		shares[k] = left[left.size() / 4] if left.size() > 8 else 0.0
		held[k] = song)
	_for_all(_places, func(k: int) -> void:
		var near := shares.slice(maxi(0, int(k / 1.4) - 1), mini(_places, int(k * 1.4) + 2))
		near.sort()
		var share := COVER * COVER * minf(shares[k], 4.0 * near[near.size() / 2])
		for t in count:
			var energy: float = pow(places[k][0][t], 2.0) + pow(places[k][1][t], 2.0) + 1e-12
			var gain := sqrt(maxf(FLOOR * FLOOR, 1.0 - share * held[k][t] / energy))
			places[k][0][t] *= gain
			places[k][1][t] *= gain)


func _back(places: Array, t: int, count: int) -> Array:
	## Two looks as sound again.
	var re := PackedFloat32Array()
	var im := PackedFloat32Array()
	re.resize(_size)
	im.resize(_size)
	var second := t + 1 < count
	for k in _places:
		var ar: float = places[k][0][t]
		var ai: float = places[k][1][t] if k > 0 and k < _size / 2 else 0.0
		var br: float = places[k][0][t + 1] if second else 0.0
		var bi: float = places[k][1][t + 1] if second and k > 0 and k < _size / 2 else 0.0
		re[k] = ar - bi
		im[k] = ai + br
		if k > 0 and k < _size / 2:
			re[_size - k] = ar + bi
			im[_size - k] = br - ai
	var both := Fourier.turn(im, re, _size)  # (backwards: the parts swapped)
	var out := [PackedFloat32Array(), PackedFloat32Array()]
	for side in 2:
		out[side].resize(_size)
		for i in _size:
			out[side][i] = both[1 - side][i] * _fade[i] / _size
	return out
