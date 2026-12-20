## A guitar or bass passage written down from its sound, after it has been played: when each stroke falls and which
## note or chord it is. Afterwards there's time to look at all of it, and it's known how long each stroke lasted,
## which live listening (live_audio.gd) can't know.
##
## A stroke is judged by what it added to whatever was still ringing. Whether that's one string or a strum isn't
## guessed: on real guitars the other strings always sound along a little, and every way of telling was wrong about
## one time in four. Whoever plays says which. Naming a strum out of nowhere goes wrong too often as well, so it's one
## of the chords the part already has, and rather the one written there. The rhythm is all the player's.
extends RefCounted

const ChordShapes := preload("res://scripts/chord_shapes.gd")
const Pitch := preload("res://scripts/pitch.gd")
const WithoutSong := preload("res://scripts/without_song.gd")

const HOP := 0.005  ## seconds
const APART := 0.055  ## seconds between strokes at least: a strum takes a moment to cross the strings
const CLEAR := 0.8  ## clarity of a pitch that counts as known
const WINDOW := 0.128  ## seconds it takes to tell chords a semitone apart...
const SHORTEST_WINDOW := 0.07  ## ...and what will do for a quick stroke
const HIGHEST := 88  ## E6: up to here a stroke is measured note by note
const STRUM_FROM := 52  ## E3: a chord is told by what sounds from here up (lower notes are too close to each other)
const OVERTONES := [[0, 1.0], [12, 0.8], [19, 0.6], [24, 0.5], [28, 0.4], [31, 0.3]]  ## semitones up, weight
const BEATING := 0.2  ## something new this small, next to the stroke just before, is that one still swelling
const SING_HOP := 0.0125  ## a voice is looked at this often (seconds)...
const SING_LOW := 70.0  ## ...between these pitches (Hz)
const SING_HIGH := 1100.0
const SING_CLEAR := 0.7
const MOVING := 10.0  ## what a voice's step to another note costs: about 45 ms of being a semitone off
const SING_SHORTEST := 0.075  ## seconds
const STRAY := 0.1  ## a peak this loud that isn't an overtone is another string
const WRITTEN_THERE := 0.08  ## how much nearer the chord in the chart may be than another that fits better


static func hear(pcm: PackedFloat32Array, rate: float, play_as: String, how: Dictionary) -> Array:
	## [{"at", "until" (seconds into `pcm`), "vel" and "midi" or "chord"}]. `how`: "strings" (MIDI), "chords" if it's
	## strums (the part's, to name them by), "from" and "speed" (song time = from + at * speed), "cents" the recording
	## is off A = 440, "gate" (quieter than this is silence) and "song": what the game was playing meanwhile, sample for
	## sample, if it's known, as loudspeakers may have brought it into the recording. Takes a moment; best on a thread.
	var alone := _alone(pcm, rate, how)
	pcm = alone[0]
	rate = alone[1]
	var factor := maxi(1, roundi(rate / (6000.0 if play_as == "bass" else 12000.0)))
	var x := Pitch.decimate(pcm, factor)
	var fs := rate / factor
	var found := strokes(x, fs, how.get("gate", 0.008), 0.043 if play_as == "bass" else 0.0213)
	var out := []
	out.resize(found.size())
	if found.is_empty():
		return out
	var job := func(i: int) -> void:
		var end: int = found[i + 1][0] if i + 1 < found.size() else x.size()
		out[i] = _stroke(x, fs, found[i][0], end, play_as == "bass", how)
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(job, found.size()))
	var loudest: float = found.reduce(func(most, f): return maxf(most, f[1]), 0.001)
	var notes := []
	for i in out.size():
		for n in out[i]:
			if n.has("quick"):  # over too soon to be recognised: back over the same chord, if there was one just before
				if notes.is_empty() or not notes[-1].has("chord") or n["at"] - notes[-1]["at"] > 1.0:
					continue
				n.erase("quick")
				n["chord"] = notes[-1]["chord"]
			n["vel"] = 0.45 + 0.55 * float(found[i][1]) / loudest
			notes.append(n)
	return notes


static func sung(pcm: PackedFloat32Array, rate: float, how: Dictionary) -> Array:
	## A tune sung into a microphone: [{"at", "until", "vel", "midi"}]. A new note starts after a breath or a
	## consonant, and when the voice has gone to another pitch and stayed. `how`: "cents", "gate" and "song" as in hear().
	var alone := _alone(pcm, rate, how)
	pcm = alone[0]
	rate = alone[1]
	var factor := maxi(1, roundi(rate / 12000.0))
	var x := Pitch.decimate(pcm, factor)
	var fs := rate / factor
	var hop := int(SING_HOP * fs)
	var size := int(3.0 * fs / SING_LOW)
	var hops := (x.size() - size) / hop
	var gate := maxf(how.get("gate", 0.008), 0.04 * _loudest(x, 0, x.size()))
	if hops < 4 or _loudest(x, 0, x.size()) < how.get("gate", 0.008):
		return []
	var a4 := 440.0 * pow(2.0, float(how.get("cents", 0.0)) / 1200.0)
	var part := 40
	var found := []
	found.resize((hops + part - 1) / part)
	var job := func(i: int) -> void:  # [pitch or NAN, loudness] of some hops
		var out := PackedVector2Array()
		for k in range(i * part, mini(hops, (i + 1) * part)):
			var middle := k * hop + size / 2
			var loud := _loudest(x, middle - hop / 2, middle + hop)  # (a moment only: a consonant is short)
			var heard := Pitch.yin(x.slice(k * hop, k * hop + size), fs, SING_LOW, SING_HIGH) if loud > gate else Vector2.ZERO
			out.append(Vector2(Pitch.hz_to_midi(heard.x, a4) if heard.x > 0.0 and heard.y >= SING_CLEAR else NAN, loud))
		found[i] = out
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(job, found.size()))
	var track := PackedVector2Array()
	for f in found:
		track.append_array(f)
	var notes := []
	for held in _held_pitches(track):  # [first hop, last hop, pitch]
		var loud := 0.0
		for k in range(held[0], held[1] + 1):
			loud = maxf(loud, track[k].y)
		notes.append({"at": (held[0] * hop + size * 0.5) / fs - 0.01, "until": (held[1] * hop + size * 0.5) / fs + 0.01, "midi": held[2], "vel": loud})
	var loudest: float = notes.reduce(func(most, n): return maxf(most, n["vel"]), 0.001)
	for n in notes:
		n["vel"] = 0.45 + 0.55 * n["vel"] / loudest
	return notes


static func _alone(pcm: PackedFloat32Array, rate: float, how: Dictionary) -> Array:
	## [the recording without the song, samples a second]
	var song: PackedFloat32Array = how.get("song", PackedFloat32Array())
	if song.is_empty() or song.size() != pcm.size():
		return [pcm, rate]
	var factor := maxi(1, roundi(rate / WithoutSong.RATE))
	return [WithoutSong.clean(Pitch.decimate(pcm, factor), Pitch.decimate(song, factor), rate / factor), rate / factor]


static func _held_pitches(track: PackedVector2Array) -> Array:
	## The notes in a voice's pitch, [[first hop, last hop, MIDI note]]. `track`: [pitch or NAN, loudness]. Going by
	## how far the pitch is from each semitone, the cheapest way through them all, where moving to another costs as
	## much as being a semitone off for a moment: so vibrato and a slide stay in their note, and a step doesn't.
	var off := _out_of_tune(track)
	var low := 127
	var high := 0
	for p in track:
		if not is_nan(p.x):
			low = mini(low, floori(p.x - off))
			high = maxi(high, ceili(p.x - off))
	if high < low:
		return []
	var count := high - low + 1
	var cost := PackedFloat32Array()
	cost.resize(count)
	var came := []  # for each hop, the semitone before (-1: the same)
	for k in track.size():
		var from := PackedInt32Array()
		from.resize(count)
		from.fill(-1)
		if not is_nan(track[k].x):
			var best := 0
			for i in count:
				if cost[i] < cost[best]:
					best = i
			var least := cost[best]
			for i in count:
				if least + MOVING < cost[i]:
					cost[i] = least + MOVING
					from[i] = best
				cost[i] += minf(4.0, pow(track[k].x - off - low - i, 2.0) * 3.0) - least
		came.append(from)
	var at := 0
	for i in count:
		if cost[i] < cost[at]:
			at = i
	var path := PackedInt32Array()
	path.resize(track.size())
	for k in range(track.size() - 1, -1, -1):
		path[k] = low + at
		if came[k][at] >= 0:
			at = came[k][at]
	var out := []
	var first := -1
	var last := -1
	for k in track.size():
		var silent := is_nan(track[k].x)
		if first >= 0 and ((silent and (k - last) * SING_HOP > 0.045) or (not silent and path[k] != path[last]) or _dips(track, k)):  # a breath, another note, "la la"
			out.append([first, last, path[last]])
			first = -1
		if not silent:
			first = k if first < 0 else first
			last = k
	if first >= 0:
		out.append([first, last, path[last]])
	return out.filter(func(h): return (h[1] - h[0] + 1) * SING_HOP >= SING_SHORTEST)


static func _out_of_tune(track: PackedVector2Array) -> float:
	## How far (semitones, at most a quarter) somebody sings above or below the notes all along.
	var sum := Vector2.ZERO
	for p in track:
		if not is_nan(p.x):
			sum += Vector2.from_angle(TAU * p.x)
	return clampf(sum.angle() / TAU, -0.25, 0.25) if sum.length() > 0.0 else 0.0


static func _dips(track: PackedVector2Array, k: int) -> bool:
	## The quietest point between two louder moments: a consonant that didn't stop the voice.
	if k < 12 or k + 12 >= track.size() or track[k].y > track[k - 1].y or track[k].y > track[k + 1].y:
		return false
	var before := 0.0
	var after := 0.0
	for i in range(1, 13):
		before = maxf(before, track[k - i].y)
		after = maxf(after, track[k + i].y)
	return track[k].y < 0.5 * minf(before, after)


static func strokes(x: PackedFloat32Array, fs: float, gate: float, window: float) -> Array:
	## [[sample where it starts, how loud]] for each time the strings are struck: where much that's new appears all
	## over the spectrum at once. (Going by loudness misses a soft low note after a bright one.) `window`: seconds
	## looked at together, more than one swing of the lowest string (or its swinging looks like something new).
	var hop := int(HOP * fs)
	var size := 1 << roundi(log(window * fs) / log(2.0))
	var most := _loudest(x, 0, x.size())
	var hops := x.size() / hop - 1
	if most < gate or hops < 8:
		return []
	var bands := size / 2
	var part := 128  # hops at a time, each on a thread of its own
	var spectra := []
	spectra.resize((hops + part - 1) / part)
	var job := func(i: int) -> void:
		spectra[i] = _spectra(x, hop, i * part, mini(hops, (i + 1) * part), size, 400.0 / most / size)
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(job, spectra.size()))
	var all := PackedFloat32Array()
	for s in spectra:
		all.append_array(s)
	var grown := PackedFloat32Array()
	grown.resize(hops)
	for k in range(4, hops):
		var sum := 0.0
		var now := k * bands
		for i in range(now, now + bands):
			sum += maxf(0.0, all[i] - maxf(all[i - 2 * bands], maxf(all[i - 3 * bands], all[i - 4 * bands])))
		grown[k] = sum / bands
	var usual := grown.duplicate()
	usual.sort()
	var enough := 0.03 + 2.0 * usual[hops / 2]
	var tops := []
	for k in range(1, hops - 1):
		if grown[k] >= enough and grown[k] >= grown[k - 1] and grown[k] > grown[k + 1]:
			var lately := 0.0
			for i in range(maxi(0, k - 30), k):
				lately = maxf(lately, grown[i])
			if grown[k] < BEATING * lately:  # two low strings close together swell and fade for a while after a stroke
				continue
			if not tops.is_empty() and k - tops[-1] < int(APART / HOP):
				if grown[k] > grown[tops[-1]]:
					tops[-1] = k
			else:
				tops.append(k)
	var out := []
	for k in tops:
		var loud := _loudest(x, k * hop, (k + 12) * hop)
		var stays := _loudest(x, (k + 5) * hop, (k + 12) * hop)
		if loud > gate and stays > 0.2 * maxf(loud, _loudest(x, (k - 8) * hop, k * hop)):  # else the strings were muted: a click
			out.append([maxi(0, (k if window > 0.03 else k - 1) * hop), loud])  # new sound is noticed a hop after it starts, or sooner in a long window
	return out


static func _loudest(x: PackedFloat32Array, from: int, to: int) -> float:
	var most := 0.0
	for i in range(maxi(0, from), mini(x.size(), to)):
		most = maxf(most, absf(x[i]))
	return most


static func _spectra(x: PackedFloat32Array, hop: int, from: int, to: int, size: int, gain: float) -> PackedFloat32Array:
	## The sound around each hop as log(1 + level) of `size` / 2 frequencies, two hops to a Fourier transform.
	var half := size / 2
	var fade := PackedFloat32Array()
	var cosine := PackedFloat32Array()
	var sine := PackedFloat32Array()
	var order := PackedInt32Array()
	for i in size:
		fade.append(0.5 - 0.5 * cos(TAU * i / (size - 1)))
		cosine.append(cos(TAU * i / size))
		sine.append(-sin(TAU * i / size))
		var r := 0
		var b := 1
		while b < size:
			r = r * 2 + int(i & b != 0)
			b *= 2
		order.append(r)
	var out := PackedFloat32Array()
	out.resize((to - from) * half)
	var re := PackedFloat32Array()
	var im := PackedFloat32Array()
	re.resize(size)
	im.resize(size)
	for k in range(from, to, 2):
		var a := k * hop - half
		var b := a + hop
		for i in size:
			var j := order[i]
			re[i] = x[a + j] * fade[j] if a + j >= 0 and a + j < x.size() else 0.0
			im[i] = x[b + j] * fade[j] if b + j >= 0 and b + j < x.size() else 0.0
		var span := 1
		while span < size:
			var turn := half / span
			for start in range(0, size, span * 2):
				for i in span:
					var c := cosine[i * turn]
					var s := sine[i * turn]
					var p := start + i
					var q := p + span
					var r1 := re[q] * c - im[q] * s
					var i1 := re[q] * s + im[q] * c
					re[q] = re[p] - r1
					im[q] = im[p] - i1
					re[p] += r1
					im[p] += i1
			span *= 2
		for i in half:
			var m := (size - i) % size
			out[(k - from) * half + i] = log(1.0 + gain * 0.5 * sqrt((re[i] + re[m]) ** 2 + (im[i] - im[m]) ** 2))
			if k + 1 < to:
				out[(k + 1 - from) * half + i] = log(1.0 + gain * 0.5 * sqrt((im[i] + im[m]) ** 2 + (re[m] - re[i]) ** 2))
	return out


static func _stroke(x: PackedFloat32Array, fs: float, start: int, end: int, bass: bool, how: Dictionary) -> Array:
	var strings: Array = how.get("strings", [])
	var low := 440.0 * pow(2.0, ((float(strings.min()) if not strings.is_empty() else (28.0 if bass else 40.0)) - 69.0 - 1.5) / 12.0)
	var high := 450.0 if bass else 1400.0
	var a4 := 440.0 * pow(2.0, float(how.get("cents", 0.0)) / 1200.0)
	var until := _silent_from(x, fs, start, end)
	var clear := []
	var whole := int(3.0 * fs / low)  # three swings of the lowest string
	var at := start + int(0.012 * fs)
	while at < start + int(0.11 * fs) and end - at > int(0.022 * fs):
		var n := mini(whole, end - at)
		var heard := Pitch.yin(x.slice(at, at + n), fs, maxf(low, 3.0 * fs / n), high)
		if heard.y >= CLEAR and heard.x > 0.0:
			clear.append(Pitch.hz_to_midi(heard.x, a4))
		at += int(0.02 * fs)
	var one := NAN
	if clear.size() >= 2 or (clear.size() == 1 and end - start < int(0.09 * fs)):
		clear.sort()
		one = clear[clear.size() / 2]
		if clear.filter(func(m): return absf(m - one) < 0.5).size() * 3 < clear.size() * 2:
			one = NAN
	var note := {"at": start / fs, "until": until / fs}
	if bass:
		if is_nan(one):
			return []
		note["midi"] = roundi(one)
		return _with_slurs(x, fs, note, start, end, whole, low, high, a4)
	var chords: Array = how.get("chords", [])
	var window := int(minf(WINDOW, (end - start) / fs - 0.008) * fs)
	if window < int(SHORTEST_WINDOW * fs):
		if is_nan(one) or not chords.is_empty():
			note["quick"] = true
		else:
			note["midi"] = roundi(one)
		return [note]
	# What's new since just before the stroke, note by note.
	var gap := int(0.006 * fs)
	var lowest := mini(int(strings.min()) - 1 if not strings.is_empty() else 39, STRUM_FROM)
	var now := _levels(x, fs, start + gap, window, lowest, a4)
	var was := _levels(x, fs, start - window - gap, window, lowest, a4)
	var levels := PackedFloat32Array()
	var loudest := 0.0
	var most := 0.0
	for i in now.size():
		loudest = maxf(loudest, now[i])
		levels.append(maxf(0.0, now[i] - 0.9 * was[i]))  # (it has died away a little)
		most = maxf(most, levels[i])
	if not chords.is_empty():
		var t: float = float(how.get("from", 0.0)) + note["at"] * float(how.get("speed", 1.0))
		note["chord"] = best_chord(chords, _by_pitch_class(levels if most > 0.12 * loudest else now, lowest), t)
		return [note]
	if most < 0.12 * loudest:  # hardly anything: the same string again, softer
		if is_nan(one):
			return []
		note["midi"] = roundi(one)
		return [note]
	var string := _strings_note(levels, lowest)
	if not is_nan(one) and _stray(levels, lowest, string) > STRAY and _stray(levels, lowest, roundi(one)) <= STRAY:
		string = roundi(one)  # a low string whose overtones are louder than itself
	var agreed := not is_nan(one) and absf(one - string) < 1.5  # the ear, and the overtones
	note["midi"] = roundi(one) if agreed else string
	return _with_slurs(x, fs, note, start, end, whole, low, high, a4) if agreed else [note]


static func _levels(x: PackedFloat32Array, fs: float, from: int, n: int, lowest: int, a4: float) -> PackedFloat32Array:
	## How loud each note from `lowest` up to HIGHEST is in a stretch of sound (Goertzel).
	var out := PackedFloat32Array()
	out.resize(HIGHEST - lowest + 1)
	if from < 0 or from + n > x.size():
		return out
	var y := PackedFloat32Array()  # half as many samples are enough
	var count := n / 2
	y.resize(count)
	for i in count:
		y[i] = (x[from + 2 * i] + x[from + 2 * i + 1]) * 0.5 * (0.5 - 0.5 * cos(TAU * i / (count - 1)))
	for k in out.size():
		var c := 2.0 * cos(TAU * a4 * pow(2.0, (lowest + k - 69) / 12.0) / (fs * 0.5))
		var s1 := 0.0
		var s2 := 0.0
		for v in y:
			var s0 := v + c * s1 - s2
			s2 = s1
			s1 = s0
		out[k] = sqrt(maxf(s1 * s1 + s2 * s2 - c * s1 * s2, 0.0))
	return out


static func _strings_note(levels: PackedFloat32Array, lowest: int) -> int:
	## The one string that fits best: the note whose overtones are all there.
	var best := lowest
	var most := -1.0
	for m in range(0, levels.size() - 8):
		var sum := 0.0
		for o in OVERTONES:
			if m + o[0] < levels.size():
				sum += o[1] * levels[m + o[0]]
		if sum > most:
			most = sum
			best = lowest + m
	return best


static func _stray(levels: PackedFloat32Array, lowest: int, string: int) -> float:
	## The loudest peak that isn't one of this string's overtones, next to the loudest of all.
	var base := 440.0 * pow(2.0, (string - 69) / 12.0)
	var most := 1e-9
	var stray := 0.0
	for i in range(1, levels.size() - 1):
		most = maxf(most, levels[i])
		if levels[i] < levels[i - 1] or levels[i] < levels[i + 1]:
			continue
		var hz := 440.0 * pow(2.0, (lowest + i - 69) / 12.0)
		if absf(hz - base * maxf(1.0, roundf(hz / base))) >= maxf(10.0, hz * 0.035):
			stray = maxf(stray, levels[i])
	return stray / most


static func _silent_from(x: PackedFloat32Array, fs: float, start: int, end: int) -> int:
	## When a stroke has died away (or was muted) before the next one.
	var hop := int(0.02 * fs)
	var most := 0.0
	for at in range(start, end - hop, hop):
		var a := 0.0
		for i in range(at, at + hop):
			a = maxf(a, absf(x[i]))
		most = maxf(most, a)
		if a < 0.08 * most:
			return at
	return end


static func _with_slurs(x: PackedFloat32Array, fs: float, note: Dictionary, start: int, end: int, whole: int, low: float, high: float, a4: float) -> Array:
	## Hammer-ons, pull-offs and slides: the pitch moves on while the string still rings.
	var out := [note]
	var until: float = note["until"]
	var moved := []
	var at := start + int(0.11 * fs)
	var step := int(0.025 * fs)
	while at + whole <= mini(end, int(until * fs)):
		var heard := Pitch.yin(x.slice(at, at + whole), fs, low, high)
		var midi := Pitch.hz_to_midi(heard.x, a4) if heard.y >= CLEAR and heard.x > 0.0 else NAN
		var away := absf(midi - float(out[-1]["midi"])) if not is_nan(midi) else 0.0
		if away < 0.7 or away > 9.5:  # (an octave is the ear slipping)
			moved.clear()
		else:
			if not moved.is_empty() and absf(midi - float(moved[0][1])) > 0.5:
				moved.clear()
			moved.append([at, midi])
			if moved.size() == 3:
				var when: float = (int(moved[0][0]) + whole * 0.5) / fs  # when half of what's heard is the new note
				out[-1]["until"] = when
				out.append({"at": when, "until": until, "midi": roundi(midi), "tech": "hammer" if midi > float(out[-1]["midi"]) else "pull"})
				moved.clear()
		at += step
	return out


static func _by_pitch_class(levels: PackedFloat32Array, lowest: int) -> Array:
	var out := []
	out.resize(12)
	out.fill(0.0)
	for i in range(STRUM_FROM - lowest, levels.size()):
		out[(lowest + i) % 12] += levels[i]
	return out


static func best_chord(chords: Array, chroma: Array, t: float) -> Dictionary:
	## The part's chord that sounds most like it.
	var best := {}
	var most := -1.0
	var tried := {}
	for c in chords:
		var here: bool = float(c["t"]) <= t + 0.1 and t + 0.1 < float(c["t"]) + float(c["d"])
		if tried.has(c["name"]) and not here:
			continue
		tried[c["name"]] = true
		var like := _likeness(chroma, c) + (WRITTEN_THERE if here else 0.0)
		if like > most:
			most = like
			best = c
	return best


static func _likeness(chroma: Array, chord: Dictionary) -> float:
	## How alike the sound and the chord are (1: the same), with each string's first overtones.
	var intervals: Array = [0, 4, 7]
	for q in ChordShapes.QUALITIES:
		if q[0] == ChordShapes.suffix_of(chord):
			intervals = q[2]
	var ideal := []
	ideal.resize(12)
	ideal.fill(0.0)
	for i in intervals:
		var pc: int = (ChordShapes.root_of(chord) + int(i)) % 12
		ideal[pc] += 1.0
		ideal[(pc + 7) % 12] += 0.25
		ideal[(pc + 4) % 12] += 0.08
	var both := 0.0
	var a := 0.0
	var b := 0.0
	for pc in 12:
		both += sqrt(chroma[pc]) * ideal[pc]  # (the root: soft strings count too)
		a += chroma[pc]
		b += ideal[pc] * ideal[pc]
	return both / sqrt(maxf(1e-9, a * b))
