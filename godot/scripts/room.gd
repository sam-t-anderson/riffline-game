## The game's own sound, coming out of loudspeakers and back into the player's microphone: how late, and how strongly
## in each part of the spectrum. The ears (voice_ear.gd, string_ear.gd) take that off what they hear.
##
## Nothing has to be set up: late is when new sound in the song turns up as new sound in the microphone, and the
## moments where the microphone has least next to the song are the song alone. With headphones or a cable those are
## as good as silent, so nothing is taken off.
extends RefCounted

const LATEST := 0.6  ## seconds the song may take to come back (wireless loudspeakers are slow)
const TAIL := 0.7  ## what a room keeps of a sound a thirtieth of a second later
const MOMENTS := 150  ## how many moments the room is measured by
const ENOUGH := 10  ## a place is known by more of them than this...
const FIRST := 3  ## ...or this at the start of a song: the clicks before it say more than nothing
const SHARE := 0.25  ## in this many of them the microphone has the song alone, or nearly...
const EARLY := 0.5  ## ...and in this many of the first few: clicks are too short to be compared well, and hardly anybody sings yet
const PEAK := 4.0  ## how much more (energy) may come back at one place in the spectrum than at most places near it...
const EVEN := 3.0  ## ...and than in most of the spectrum
const NEAR := 2  ## parts on either side that are near
const BANDS := 24

var comes_back := false  ## there's enough of the song in the microphone to matter
var late := 0  ## looks until the song comes back
var back := PackedFloat32Array()  ## the share of the song's energy that comes back at each place; `cover` is in it
var cover: float  ## how much more than what's measured to take off: a room never sounds the same twice
var _per_second: float
var _every: int  ## energies are measured at one look in so many...
var _keep: int  ## ...and kept, to measure the room by, at one in so many
var _memory: float
var _longest: int
var _places: int
var _band := PackedInt32Array()  ## which part of the spectrum each place belongs to
var _songs: Array = []  ## the song's latest spectra
var _tail := PackedFloat32Array()  ## the song as the room still held it
var _was: Array = [PackedFloat32Array(), PackedFloat32Array()]  ## both spectra a look ago, as loudness
var _usual_news: Array = [PackedFloat32Array(), PackedFloat32Array()]  ## how much is new in each part, on average
var _news_of_song: Array = []  ## how much was, at the latest looks
var _matches := PackedFloat32Array()  ## for every delay, how well new sound in both has gone together lately
var _usual := PackedFloat32Array()  ## the song's energy at each place, on average
var _shares := PackedFloat32Array()  ## microphone to song, MOMENTS for each place; -1 where the song didn't sound
var _measured := PackedFloat32Array()  ## `back` before there's a limit to it; -1 where it isn't known
var _limits := PackedFloat32Array()  ## for each part
var _typical := PackedFloat32Array()  ## ...and what comes back in most places near it: for a pitch the song hasn't had lately
var _silent := false  ## there are no loudspeakers: nothing is taken off
var _exactly := NAN  ## `late` in seconds, once it's known and not guessed
var _from_before := false  ## some of that is from the last song, and stays until there's something newer
var _moment := 0
var _next := 0  ## the place to measure next
var _energies: Array = []  ## [of the microphone, of what isn't the song] lately, while the song sounded
var _latest: Array = []  ## the same for the last moments, whether it sounded or not
var _looks := 0


func _init(per_second: float, every: int, places: int, hz: float, how_much: float, memory := 10.0) -> void:
	## `per_second`: looks; `places`, `hz`: the spectrum's size, and how far apart its places are; `memory`: seconds measured.
	cover = how_much
	_per_second = per_second
	_every = every
	_memory = memory
	_keep = maxi(every, int(memory * per_second / MOMENTS))
	_longest = int(LATEST * per_second)
	_places = places
	back.resize(places)
	_measured.resize(places)
	_measured.fill(-1.0)
	_usual.resize(places)
	_shares.resize(places * MOMENTS)
	_shares.fill(-1.0)
	_limits.resize(BANDS)
	_typical.resize(BANDS)
	_matches.resize(_longest + 1)
	for side in 2:
		_was[side].resize(places)
		_usual_news[side].resize(BANDS)
	for k in places:
		_band.append(clampi(int(log(maxf(1.0, k * hz) / 60.0) / log(5200.0 / 60.0) * BANDS), 0, BANDS - 1))


func known() -> bool:
	## Enough has been heard to be worth remembering.
	return _looks > _per_second * 8.0


func memory() -> Dictionary:
	return {"late": late, "measured": _measured, "limits": _limits, "typical": _typical, "comes back": comes_back, "silent": _silent}


func begin_with(what: Dictionary) -> void:
	## It's the same room as in the last song, most likely: what was found out then will do for the first seconds.
	if what.is_empty() or what["measured"].size() != _places:
		return
	late = what["late"]
	_measured = what["measured"].duplicate()
	_limits = what["limits"].duplicate()
	_typical = what["typical"].duplicate()
	comes_back = what["comes back"]
	_silent = what["silent"]
	_from_before = true
	for k in _places:
		_take_off(k)


func told(loop: RefCounted) -> void:
	## What comparing the sounds themselves has shown (loopback.gd): more certain than going by loudness.
	if not is_nan(loop.seconds):
		if _from_before and _silent:  # the last song was with headphones; this one is with loudspeakers
			_from_before = false
		_silent = false
		_exactly = loop.seconds
		_set_late(roundi(loop.seconds * _per_second))
	elif loop.compared >= 15:
		_silent = loop.height < 6.0
		if _from_before and _silent and comes_back:  # the last song was with loudspeakers; this one isn't
			_from_before = false
		comes_back = comes_back and not _silent


func delay() -> float:
	## Seconds until the song comes back.
	return _exactly if not is_nan(_exactly) else late / _per_second


func share(place: int) -> float:
	## Of the song's energy at that place in the spectrum, how much to take off.
	return 0.0 if _silent else back[place]


func _set_late(looks: int) -> void:
	if absi(looks - late) > _per_second * 0.04:  # what was measured with the wrong delay is worth nothing
		_shares.fill(-1.0)
		_from_before = false
	late = clampi(looks, 0, _longest)


func look(mic: PackedFloat32Array, song: PackedFloat32Array) -> PackedFloat32Array:
	## Both spectra. Returns the energy at each place that isn't the song's, or nothing if
	## this isn't a look for that.
	_songs.append(song)
	if _songs.size() > _longest + 1:
		_songs.pop_front()
	_looks += 1
	if is_nan(_exactly):
		_how_late(_news(mic, 0), _news(song, 1))
	if _looks % _every != 0:
		return PackedFloat32Array()
	var now: PackedFloat32Array = _songs[maxi(0, _songs.size() - 1 - late)]
	if _tail.is_empty():
		_tail.resize(_places)
	var hold := pow(TAIL, 30.0 * _every / _per_second)
	var keeping := _looks % _keep < _every
	var slow := minf(1.0, maxf(_every / (_per_second * 5.0), 1.0 / (_looks / _every)))
	var left := PackedFloat32Array()
	left.resize(_places)
	var all := 0.0
	var rest := 0.0
	var song_heard := false
	for k in _places:
		var v := maxf(now[k], _tail[k] * hold)
		_tail[k] = v
		var sounds := now[k] >= 0.7 * v  # and isn't just dying away in the room
		v *= v
		var heard := mic[k] * mic[k]
		var own := maxf(0.0, heard - back[k] * v) if not _silent else heard
		left[k] = own
		all += heard
		rest += own
		_usual[k] += (v - _usual[k]) * slow
		var counts := sounds and v > 0.3 * _usual[k] + 1e-10  # (1e-5 is silence)
		song_heard = song_heard or counts
		if keeping:
			_shares[k * MOMENTS + _moment] = heard / v if counts else -1.0
	_latest.append(Vector2(all, rest))
	if _latest.size() > _per_second / _every:  # a second
		_latest.pop_front()
	if not song_heard:  # paused, the results, a break: nothing about the room in that (and the next moment overwrites it)
		return left
	_energies.append(Vector2(all, rest))
	if _energies.size() > _memory * _per_second / _every:
		_energies.pop_front()
	if keeping:
		_moment = (_moment + 1) % MOMENTS
		_measure(_places / 8)
	return left


func own(looks: int) -> float:
	## Of what the microphone heard in the latest looks (a second at most), the share that isn't the song.
	return _share_of(_latest.slice(-maxi(1, looks / _every)))


static func _share_of(energies: Array) -> float:
	var sum := Vector2(1e-12, 1e-12)
	for e in energies:
		sum += e
	return sum.y / sum.x


func _news(levels: PackedFloat32Array, side: int) -> PackedFloat32Array:
	## How much is new in each part of a spectrum since the last look, more or less than usual.
	var was: PackedFloat32Array = _was[side]
	var usual: PackedFloat32Array = _usual_news[side]
	var out := PackedFloat32Array()
	out.resize(BANDS)
	for k in _places:
		var now := log(1.0 + 400.0 * levels[k])
		if now > was[k]:
			out[_band[k]] += now - was[k]
		was[k] = now
	var slow := minf(1.0, maxf(1.0 / (_per_second * 5.0), 1.0 / _looks))
	for b in BANDS:
		usual[b] += (out[b] - usual[b]) * slow
		out[b] -= usual[b]
	_was[side] = was
	_usual_news[side] = usual
	return out


func _how_late(mic: PackedFloat32Array, song: PackedFloat32Array) -> void:
	## Each part of the spectrum on its own: a steady rhythm alone looks the same an eighth note later.
	_news_of_song.append(song)
	if _news_of_song.size() > _longest + 1:
		_news_of_song.pop_front()
	var forget := pow(0.5, 1.0 / (_per_second * 5.0))
	var best := late
	var n := _news_of_song.size()
	for shift in _matches.size():
		var sum := 0.0
		if shift < n:
			var then: PackedFloat32Array = _news_of_song[n - 1 - shift]
			for b in BANDS:
				sum += mic[b] * then[b]
		_matches[shift] = _matches[shift] * forget + sum
		if _matches[shift] > _matches[best]:
			best = shift
	if best == late or _looks % int(_per_second / 3.0) != 0 or _matches[best] < 1.1 * _matches[late]:
		return  # (rather stay)
	if _from_before and _looks < _per_second * 3.0:  # a few notes don't say more than the last song did
		return
	_set_late(best)


func _measure(count: int) -> void:
	## Some of the places, the next ones next time.
	for i in count:
		var k := _next
		_next = (_next + 1) % _places
		var sorted := _shares.slice(k * MOMENTS, (k + 1) * MOMENTS)
		sorted.sort()
		var silent := sorted.bsearch(0.0)
		var heard := MOMENTS - silent
		if heard > (ENOUGH if known() else FIRST):
			var now := cover * cover * sorted[silent + int(heard * (SHARE if heard > ENOUGH else EARLY))]
			_measured[k] = maxf(now, _measured[k]) if _from_before and heard < 40 else now
		elif not _from_before:
			_measured[k] = -1.0
		_take_off(k)
		if _next == 0:
			_find_limits()
			for place in _places:
				_take_off(place)


func _take_off(k: int) -> void:
	var b := _band[k]
	back[k] = clampf(_measured[k] if _measured[k] >= 0.0 else _typical[b], 0.0, _limits[b])


func _find_limits() -> void:
	## Where the player plays what's in the song, its sound is never there without theirs, so more seems to come back
	## than does. But a room has no such peaks: what comes back nearby is the most it can be. And loudspeakers bring back
	## all of the song, cymbals and voices too. If it's only the bass, that's somebody playing the same bass line.
	var parts: Array = []
	for b in BANDS:
		parts.append(PackedFloat32Array())
	for k in _places:
		if _measured[k] >= 0.0:
			parts[_band[k]].append(_measured[k])
	var middles := PackedFloat32Array()
	for b in BANDS:
		var near := PackedFloat32Array()
		for other in range(maxi(0, b - NEAR), mini(BANDS, b + NEAR + 1)):
			near.append_array(parts[other])
		near.sort()
		_limits[b] = near[near.size() / 2] * PEAK if not near.is_empty() else INF
		_typical[b] = near[near.size() / 2] if not near.is_empty() else INF
		if not parts[b].is_empty():
			middles.append(_limits[b] / PEAK)
	middles.sort()
	var most := EVEN * middles[middles.size() * 3 / 10] if not middles.is_empty() else 0.0
	for b in BANDS:
		_limits[b] = minf(_limits[b], most)
		_typical[b] = minf(_typical[b], most / EVEN)  # (nothing is known near it: as everywhere else)
	if not _from_before or _looks > _per_second * 5.0:
		comes_back = _share_of(_energies) < 0.97 and not _silent
