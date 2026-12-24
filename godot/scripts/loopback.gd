## How long the game's own sound takes to come back into the microphone, to the fraction of a millisecond: out through
## the sound card, through the air and in again. A player beside the loudspeakers plays along with what's heard there, so
## this is the delay Tune measures by having somebody play.
##
## Three times a second a piece of the song is compared with what the microphone heard from then on. In each part of
## the spectrum only the timing counts, not the loudness, so the rest of the song and the player don't get in the way;
## all the comparisons together have one sharp peak, at the delay. Without loudspeakers there's none.
extends RefCounted

const Fourier := preload("res://scripts/fourier.gd")

const RATE := 5500.0  ## about; enough to place a sound within 0.2 ms
const SIZE := 4096  ## samples of the microphone compared...
const PIECE := 1024  ## ...with so many of the song
const FORGET := 0.97  ## what an older comparison still counts for next to the one after it
const SURE := 9.0  ## how many times higher than everything else the peak has to be...
const AGREE := 4  ## ...and how many times in a row in the same place...
const WITHIN := 0.002  ## ...give or take (seconds)
const SHOWS := 3.0  ## a comparison by itself shows a place when it stands out there this far (chance: 1)...
const TWICE := 2  ## ...and so many of the last SEEN have to: one chance match would stay the peak of the sum for seconds
const SEEN := 16  ## (a few seconds' worth: a quiet song shows its place only now and then)
const FIRST := 0.01  ## seconds before the highest peak in which the direct sound may have come, before the room's echo

var seconds := NAN  ## the delay, once it's sure
var height := 0.0  ## how far the peak stands out
var compared := 0  ## pieces so far
var at_once := false  ## compare right away, not on another thread
var _rate := RATE
var _factor := 8
var _mic := PackedFloat32Array()
var _song := PackedFloat32Array()
var _rest := Vector2.ZERO
var _rest_count := 0
var _sum_r := PackedFloat32Array()  ## all the comparisons, place by place
var _sum_i := PackedFloat32Array()
var _task := -1
var _places: Array = []  ## where the peak was the last few times
var _latest: Array = []  ## the last SEEN comparisons, each by itself: [real, imaginary]


static func find(mic: PackedFloat32Array, song: PackedFloat32Array, rate: float) -> float:
	## The same for a recording that's there already: the delay in seconds, or NAN.
	var loop: RefCounted = new()
	loop.at_once = true
	loop.start(rate)
	var step := int(rate * 0.1)
	for from in range(0, mic.size() - step + 1, step):
		var a := PackedVector2Array()
		var b := PackedVector2Array()
		for i in range(from, from + step):
			a.append(Vector2(mic[i], 0.0))
			b.append(Vector2(song[i], song[i]))
		loop.feed(a, 0, b)
		if loop.compared > (12 if not is_nan(loop.seconds) else 80):  # it won't change any more
			break
	return loop.seconds


func start(mix_rate: float) -> void:
	_factor = maxi(1, roundi(mix_rate / RATE))
	_rate = mix_rate / _factor
	_sum_r.resize(SIZE)
	_sum_i.resize(SIZE)


func feed(samples: PackedVector2Array, channel: int, song: PackedVector2Array) -> void:
	if song.size() != samples.size():
		return
	for i in samples.size():
		_rest += Vector2(samples[i].x if channel == 0 else samples[i].y, (song[i].x + song[i].y) * 0.5)
		_rest_count += 1
		if _rest_count == _factor:
			_mic.append(_rest.x / _factor)
			_song.append(_rest.y / _factor)
			_rest = Vector2.ZERO
			_rest_count = 0
	if _mic.size() < SIZE or (_task >= 0 and not WorkerThreadPool.is_task_completed(_task)):
		return
	finish()
	var from := _loudest_piece()
	if from >= 0:
		var mic := _mic.slice(from, from + SIZE)
		var piece := _song.slice(from, from + PIECE)
		if at_once:
			_compare(mic, piece)
		else:
			_task = WorkerThreadPool.add_task(_compare.bind(mic, piece))
	var gone := _mic.size() - SIZE + PIECE * 2
	_mic = _mic.slice(gone)
	_song = _song.slice(gone)


func finish() -> void:
	## Waits for the comparison going on, if there is one.
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _loudest_piece() -> int:
	## Where the song's loudest piece starts that can still be heard for long enough; -1 if it's silent.
	var best := -1
	var most := 0.02
	for from in range(0, _mic.size() - SIZE + 1, PIECE / 4):
		var sum := 0.0
		for i in range(from, from + PIECE, 4):
			sum += absf(_song[i] - _song[i + 1])
		if sum > most:
			most = sum
			best = from
	return best


func _compare(mic: PackedFloat32Array, piece: PackedFloat32Array) -> void:
	for i in PIECE:
		piece[i] *= 0.5 - 0.5 * cos(TAU * i / PIECE)
	var both := Fourier.turn(mic, piece, SIZE)
	var re: PackedFloat32Array = both[0]
	var im: PackedFloat32Array = both[1]
	var own_r := PackedFloat32Array()
	var own_i := PackedFloat32Array()
	own_r.resize(SIZE / 2)
	own_i.resize(SIZE / 2)
	for k in range(8, SIZE / 2):  # (under 10 Hz there's only rumble)
		var m := SIZE - k
		var mr := re[k] + re[m]
		var mi := im[k] - im[m]
		var sr := im[k] + im[m]
		var si := re[m] - re[k]
		var r := mr * sr + mi * si
		var i := mi * sr - mr * si
		var size := sqrt(r * r + i * i) + 1e-9
		own_r[k] = r / size
		own_i[k] = i / size
		_sum_r[k] = _sum_r[k] * FORGET + own_r[k]
		_sum_i[k] = _sum_i[k] * FORGET + own_i[k]
	compared += 1
	_latest.append([own_r, own_i])
	if _latest.size() > SEEN:
		_latest.pop_front()
	# Back from places in the spectrum to delays. The other half of the spectrum mirrors this one.
	var full_r := PackedFloat32Array()
	var full_i := PackedFloat32Array()
	full_r.resize(SIZE)
	full_i.resize(SIZE)
	for k in range(8, SIZE / 2):
		full_r[k] = _sum_r[k]
		full_i[k] = _sum_i[k]
		full_r[SIZE - k] = _sum_r[k]
		full_i[SIZE - k] = -_sum_i[k]
	var match: PackedFloat32Array = Fourier.turn(full_i, full_r, SIZE)[1]
	# A delay that ends halfway between two samples is a third lower at both: something the song repeats could be higher.
	# So those places are looked at as well (0.637 and so on: a peak's own shape there).
	var fine := PackedFloat32Array()
	var usual := 0.0
	var count := SIZE - PIECE
	fine.resize(count * 2)
	for i in count:
		usual += match[i] * match[i] / count
		fine[i * 2] = match[i]
		fine[i * 2 + 1] = 0.637 * (match[i] + match[i + 1]) - 0.212 * (match[i - 1] + match[i + 2]) + 0.127 * (match[i - 2] + match[i + 3])
	var best := 0
	for i in count * 2:
		if fine[i] > fine[best]:
			best = i
	for i in range(maxi(0, best - int(FIRST * _rate * 2.0)), best):
		if fine[i] > 0.6 * fine[best] and fine[i] >= fine[i + 1]:
			best = i
			break
	height = fine[best] / (sqrt(usual) + 1e-9)
	_places.append(best * 0.5 / _rate)
	if _places.size() > AGREE:
		_places.pop_front()
	if height > SURE and _places.size() == AGREE and _places.max() - _places.min() < WITHIN:
		if _latest.filter(func(one): return _stands_out(one, best * 0.5) > SHOWS).size() >= TWICE:
			seconds = _places[-1]


func _stands_out(one: Array, place: float) -> float:
	## How far a comparison by itself stands out at that place: by chance about 1, up or down.
	var sum := 0.0
	for k in range(8, SIZE / 2):
		var turn := TAU * k * place / SIZE
		sum += one[0][k] * cos(turn) - one[1][k] * sin(turn)
	return sum / sqrt((SIZE / 2 - 8) / 2.0)
