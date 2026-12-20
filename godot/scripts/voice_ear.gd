## The pitch of a voice, also with the song coming out of loudspeakers beside it.
##
## A pitch is looked for in the spectrum: the one whose overtones are all there, with little between them. And the
## game knows its own sound. It sees how late and how strongly each part of the spectrum comes back through the room
## and takes that off, so that neither the band nor the singer in the recording counts as the player. With headphones
## nothing comes back, and nothing is taken off.
##
## live_audio.gd has one for a microphone and feeds it; by_ear.gd uses it on a whole recording.
extends RefCounted

const Fourier := preload("res://scripts/fourier.gd")
const Room := preload("res://scripts/room.gd")

const SIZE := 1024  ## samples looked at together (about 90 ms)
const PER_SECOND := 30.0  ## how often
const LOWEST := 38.0  ## MIDI, the pitches looked for...
const STEP := 0.25
const COUNT := 189  ## ...up to 85
const OVERTONES := [1.0, 0.9, 0.8, 0.7, 0.6, 0.5, 0.4, 0.35]
const BETWEEN := 0.6  ## how much sound halfway between the overtones speaks against a pitch
const COVER := 3.0  ## see room.gd
const PRESENT := 0.12  ## a voice is this loud at least, next to its loudest lately
const LEFT := 0.1  ## ...and this share of what the microphone hears

static var _fade := PackedFloat32Array()

var rate := 11025.0
var midi := NAN  ## the pitch at the latest look, or NAN without a voice
var looks: Array = []  ## since somebody last took them: [sample its middle is at, pitch or NAN, whether somebody's there]
var begin := 0  ## how many samples its sound card had given before it started listening
var gate := 0.008
var a4 := 440.0
var _per_second := PER_SECOND
var _factor := 4
var _hop := 368
var _mic := PackedFloat32Array()
var _song := PackedFloat32Array()
var _first := 0  ## number of the first sample in those
var _next := SIZE  ## a look is due when this many have come
var _rest := Vector2.ZERO
var _rest_count := 0
var _index := PackedInt32Array()  ## for each pitch looked for and overtone: where it is in the spectrum...
var _share := PackedFloat32Array()  ## ...and how far towards the next place
var _bound: float  ## the first is LOWEST at this a4
var room: Room  ## what comes back from the loudspeakers
var _loudest := 0.0


func start(mix_rate: float, per_second := PER_SECOND) -> void:
	_factor = maxi(1, roundi(mix_rate / 11500.0))
	rate = mix_rate / _factor
	_per_second = per_second
	_hop = int(rate / per_second)
	_mic.clear()
	_song.clear()
	_first = 0
	_next = SIZE
	_rest = Vector2.ZERO
	_rest_count = 0
	room = Room.new(per_second, 1, SIZE / 2, rate / SIZE, COVER)
	_loudest = 0.0
	midi = NAN
	looks.clear()
	_places()


func feed(samples: PackedVector2Array, channel: int, song: PackedVector2Array) -> void:
	## The microphone, and what the game played meanwhile (as many samples, or none if that isn't known).
	var with_song := song.size() == samples.size()
	for i in samples.size():
		_rest.x += samples[i].x if channel == 0 else samples[i].y
		if with_song:
			_rest.y += (song[i].x + song[i].y) * 0.5
		_rest_count += 1
		if _rest_count == _factor:
			_mic.append(_rest.x / _factor)
			_song.append(_rest.y / _factor)
			_rest = Vector2.ZERO
			_rest_count = 0
	while _first + _mic.size() >= _next:
		_look(_next - SIZE - _first)
		_next += _hop
	if _mic.size() > 8192:
		var gone := _mic.size() - SIZE * 2
		_mic = _mic.slice(gone)
		_song = _song.slice(gone)
		_first += gone


func take_looks() -> Array:
	## The new ones, with their place in the sound card's own samples.
	var out := looks.map(func(look): return [begin + int(look[0]) * _factor, look[1], look[2]])
	looks.clear()
	return out


func _places() -> void:
	_index.resize(COUNT * 12)
	_share.resize(COUNT * 12)
	for i in COUNT:
		var hz := a4 * pow(2.0, (LOWEST + i * STEP - 69.0) / 12.0)
		for h in 12:
			var at := hz * (h + 1.0 if h < 8 else h - 6.5) * SIZE / rate  # eight overtones; four places between them
			_index[i * 12 + h] = int(at) if at < SIZE / 2 - 1 else -1
			_share[i * 12 + h] = at - int(at)
	_bound = a4
	if _fade.is_empty():
		for i in SIZE:
			_fade.append(0.5 - 0.5 * cos(TAU * i / (SIZE - 1)))


func _look(from: int) -> void:
	if _bound != a4:
		_places()
	var half := SIZE / 2
	var heard := PackedFloat32Array()
	var played := PackedFloat32Array()
	heard.resize(SIZE)
	played.resize(SIZE)
	var scale := 4.0 / SIZE
	for i in SIZE:
		heard[i] = _mic[from + i] * _fade[i] * scale
		played[i] = _song[from + i] * _fade[i] * scale
	var both := Fourier.levels(heard, played, SIZE)
	var mic: PackedFloat32Array = both[0]
	var song: PackedFloat32Array = both[1]
	var left := room.look(mic, song)
	# As the square root of each level: soft overtones count too.
	var energy := 0.0
	var all := 1e-12
	for k in half:
		all += mic[k] * mic[k]
		energy += left[k]
		left[k] = sqrt(sqrt(left[k]))
	var loud := sqrt(energy)
	_loudest = maxf(_loudest * pow(0.5, 1.0 / (_per_second * 8.0)), loud)
	var there := loud > PRESENT * _loudest and energy > LEFT * all and _loud_enough(from)
	midi = _best(left) if there else NAN
	looks.append([_first + from + half, midi, there])
	if looks.size() > 20000:
		looks.pop_front()


func _loud_enough(from: int) -> bool:
	var most := 0.0
	for i in range(from + SIZE / 4, from + SIZE * 3 / 4, 2):
		most = maxf(most, absf(_mic[i]))
	return most > gate


func _best(left: PackedFloat32Array) -> float:
	var most := -INF
	var best := 0
	var sums := PackedFloat32Array()
	sums.resize(COUNT)
	for i in COUNT:
		var sum := 0.0
		for h in 12:
			var at := _index[i * 12 + h]
			if at < 0:
				continue
			var share := _share[i * 12 + h]
			sum += (left[at] * (1.0 - share) + left[at + 1] * share) * (OVERTONES[h] if h < 8 else -BETWEEN)
		sums[i] = sum
		if sum > most:
			most = sum
			best = i
	var a := sums[maxi(0, best - 1)]
	var c := sums[mini(COUNT - 1, best + 1)]
	var bend := a + c - 2.0 * most
	return LOWEST + STEP * (best + (clampf((a - c) / (2.0 * bend), -0.5, 0.5) if bend < -1e-9 else 0.0))
