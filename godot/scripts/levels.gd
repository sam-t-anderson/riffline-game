## Which notes each difficulty has, so that hands can play them.
##
## The analyser writes down everything it hears, and its `diff` only says how far from the beat a note is. That
## leaves chords smeared over a tenth of a second, six keys at once on Easy and drums for five hands. When a
## song is opened this gathers the notes into strikes (what's played in one go), chooses the strikes for each
## difficulty by the beat and by how soon the next may come, and gives each only as many notes as fit the hands.
## It changes the song in memory, so it does the same for songs imported long ago. A chart that says "levels"
## (docs/CHART_FORMAT.md) has been through this, or was written by somebody who chose them: it's left as it is.
## So is, always, a note with "own": the player put it there, or chose its difficulty, in the chart editor.
extends RefCounted

const VERSION := 2
const NEVER := 5  ## no difficulty has this note: it can't be played together with the others
const CYMBALS := ["hihat", "hihat-open", "hihat-pedal", "ride"]  ## at least Medium (as in the engine's pipeline.py)

## Seconds between strikes at least, on Easy, Medium, Hard and Expert: quarter notes up to 150 beats a minute,
## eighths and sixteenths up to 155. Faster than that, every other one.
const GAPS := [0.385, 0.185, 0.092, 0.055]
const QUICKEST := 0.09  ## ...and on Expert at slow speeds, unless it's a drum roll: closer than this is one strike heard twice
const NOTES := {  ## notes at once at most, by difficulty
	"keys": [2, 3, 4, 10], "guitar": [1, 2, 4, 6], "bass": [1, 1, 1, 1], "pads": [2, 3, 4, 6]}
const HANDS := [1, 2, 2, 2]  ## drums: things struck by hand at once (the kick comes on top)
const HAND_ORDER := ["snare", "crash", "tom1", "tom2", "tom3", "ride", "hihat-open", "hihat"]  ## who gets a hand first
const REACH := 5  ## frets from the lowest string's to any other's in a chord
const SPAN := 14  ## semitones a hand reaches on the keys


static func apply(chart: Dictionary, again := false) -> void:
	## Gather the notes and set every `diff`. `again`: even if that's been done (after a change of beat).
	if int(chart.get("levels", 0)) >= VERSION and not again:
		return
	chart["levels"] = VERSION
	var tempo: Dictionary = chart.get("tempo", {})
	var drum_times := {}  # "time|piece" as it was -> the hit, for the pad kit
	for p in chart.get("tracks", {}):
		if p == "vocals":  # every sung note is in every difficulty
			continue
		var track: Dictionary = chart["tracks"][p]
		for kind in ["notes", "chords"]:
			if track.get(kind, []).is_empty():
				continue
			var list: Array = track[kind]
			var hits := {}
			if p == "drums":
				for n in list:
					hits["%.4f|%s" % [float(n["t"]), n["piece"]]] = n
			list.sort_custom(_sooner)
			_assign(list, p if kind == "notes" else "chords", tempo)
			list.sort_custom(_sooner)
			drum_times.merge(hits)
	if chart.has("pads"):
		_pads(chart["pads"], drum_times, tempo)


static func choose(notes: Array, play_as: String, tempo: Dictionary) -> void:
	## The difficulties of some new notes, the way the whole song's were chosen.
	notes.sort_custom(_sooner)
	_assign(notes, play_as, tempo)


static func times_of(chart: Dictionary, play_as: String) -> Dictionary:
	## Everything the song has for a part, whatever the difficulty: drum, pad or note name (0-11) -> its times in
	## order. Playing more of the song than the chart asks for isn't a mistake.
	var out := {}
	var kit: bool = play_as == "pads" and chart.has("pads")
	for n in chart["pads"]["notes"] if kit else chart["tracks"].get("drums" if play_as == "pads" else play_as, {}).get("notes", []):
		var key = n["pad"] if kit else (drum_of(n["piece"]) if n.has("piece") else posmod(int(n["midi"]), 12))
		out.get_or_add(key, []).append(float(n["t"]))
	for key in out:
		out[key].sort()
	return out


static func has_near(times: Dictionary, key, t: float, within := 0.13) -> bool:
	return times.has(key) and absf(_nearest(times[key], t) - t) <= within


static func drum_of(piece: String) -> String:
	return "hihat" if piece.begins_with("hihat") else piece


static func _sooner(a: Dictionary, b: Dictionary) -> bool:
	if a["t"] != b["t"] or typeof(a.get("midi")) == TYPE_ARRAY:  # (a chord has a list)
		return float(a["t"]) < float(b["t"])
	return int(a.get("midi", 0)) < int(b.get("midi", 0))


static func metric(times: Array, beats: Array) -> Array:
	## Where each time falls: 1 on a beat (the first there), 2 an eighth, 3 a sixteenth, 4 anywhere else. The
	## same as difficulty_levels in the engine's analysis.py.
	if beats.size() < 2:
		return times.map(func(_t): return 1)
	var gaps := []
	for i in range(1, beats.size()):
		gaps.append(float(beats[i]) - float(beats[i - 1]))
	gaps.sort()
	var usual: float = (gaps[(gaps.size() - 1) / 2] + gaps[gaps.size() / 2]) / 2.0
	var first := float(beats[0])
	var last := float(beats[-1])
	var out := []
	var taken_beat := -1
	var taken_at := -1.0
	for t: float in times:
		var i := beats.bsearch(t, false) - 1
		var base: float
		var length := usual
		if i < 0:
			base = first - usual * ceilf((first - t) / usual)
		elif i >= beats.size() - 1:
			base = last + usual * floorf((t - last) / usual)
		else:
			base = float(beats[i])
			length = float(beats[i + 1]) - base
		var frac := (t - base) / length
		var slack := minf(0.1, 0.06 / length)
		var beat := roundi((base - first) / usual) + (1 if frac > 0.5 else 0)
		var level := 4
		if minf(frac, 1.0 - frac) <= slack:
			var together := absf(t - taken_at) <= 0.035
			level = 1 if beat != taken_beat or together else 2
			if level == 1:
				taken_beat = beat
				taken_at = taken_at if together else t
		elif absf(frac - 0.5) <= slack:
			level = 2
		elif minf(absf(frac - 0.25), absf(frac - 0.75)) <= slack:
			level = 3
		out.append(level)
	return out


static func _assign(list: Array, instrument: String, tempo: Dictionary) -> void:
	var beats: Array = tempo.get("beats", [])
	var sixteenth := (float(beats[-1]) - float(beats[0])) / (beats.size() - 1) / 4.0 if beats.size() > 1 else 0.125
	var strikes := _strikes(list, instrument, sixteenth)
	var times := strikes.map(func(s): return float(s[0]["t"]))
	var where := metric(times, beats)
	var level := _choose(times, where, strikes, tempo,
		GAPS[3] if instrument in ["drums", "chords"] else clampf(sixteenth * 0.6, GAPS[3], QUICKEST))
	for i in strikes.size():
		var strike: Array = strikes[i]
		var fits := _fit(strike, instrument)
		for k in strike.size():
			var n: Dictionary = strike[k]
			if not n.get("own", false):
				n["diff"] = mini(NEVER, maxi(level[i], fits[k]))


static func _strikes(list: Array, instrument: String, sixteenth: float) -> Array:
	## The notes that are played in one go: a strummed or rolled chord, hits that land together. They all start
	## when the first real one does (a faint one before it is the sound coming up).
	if instrument == "chords":
		return list.map(func(c): return [c])
	var reach := clampf(sixteenth * 0.55, 0.035, 0.05 if instrument == "drums" else 0.08)
	var what := "piece" if instrument == "drums" else "midi"
	var out := []
	var open := []
	var has := {}
	for n in list:
		if not open.is_empty() and (float(n["t"]) - float(open[0]["t"]) > reach or (instrument != "drums" and has.has(n[what]))):
			out.append(open)
			open = []
			has = {}
		open.append(n)
		has[n[what]] = true
	if not open.is_empty():
		out.append(open)
	for strike: Array in out:
		if strike.size() == 1:
			continue
		var loudest: float = strike.map(func(n): return float(n.get("vel", 0.8))).max()
		var at := float(strike[0]["t"])
		for n in strike:
			if float(n.get("vel", 0.8)) >= loudest * 0.5:
				at = float(n["t"])
				break
		for n in strike:
			if n.get("own", false):
				continue
			if n.has("d"):
				n["d"] = snappedf(maxf(0.05, float(n["t"]) + float(n["d"]) - at), 0.0001)
			n["t"] = at
	return out


static func _choose(times: Array, where: Array, strikes: Array, tempo: Dictionary, quickest: float) -> Array:
	## The lowest difficulty each strike is in.
	var downbeats: Array = tempo.get("downbeats", [])
	var order := range(times.size())
	var weight := []
	for i in times.size():  # what matters most comes first: bar lines, beats, eighths...; then what's loud
		var w := float(where[i])
		if where[i] == 1 and not downbeats.is_empty():
			var d: int = clampi(downbeats.bsearch(times[i] - 0.07), 0, downbeats.size() - 1)
			w -= 0.5 if absf(float(downbeats[d]) - times[i]) <= 0.07 else 0.0
		var loud := 0.0
		for n in strikes[i]:
			loud = maxf(loud, float(n.get("vel", 0.8)))
		weight.append(w - 0.3 * loud)
	order.sort_custom(func(a, b): return weight[a] < weight[b] or (weight[a] == weight[b] and a < b))
	var out := []
	out.resize(times.size())
	out.fill(NEVER)
	var taken := []  # times in the difficulty so far, sorted; each difficulty has all of the one below
	for level in range(1, 5):
		var gap: float = GAPS[level - 1] if level < 4 else quickest
		for i in order:
			if where[i] <= level and out[i] == NEVER and _room(taken, times[i], gap):
				out[i] = level
				taken.insert(taken.bsearch(times[i]), times[i])
		if level <= 2:
			_fill(times, order, out, taken, level, gap, tempo.get("beats", []), float(downbeats[0]) if not downbeats.is_empty() else 0.0)
	return out


static func _fill(times: Array, order: Array, out: Array, taken: Array, level: int, gap: float, beats: Array,
		first_bar: float) -> void:
	## A part that plays off the beat still plays: two beats on Easy, one on Medium, never go by without a note
	## where there is one.
	var step := 2 if level == 1 else 1
	var start := beats.bsearch(first_bar + 0.07) % step if step > 1 else 0  # (pairs of beats are halves of a bar)
	var best := {}  # stretch -> the strike that matters most there
	var full := {}
	for t in taken:
		full[(beats.bsearch(t + 0.07) + start) / step] = true
	for i in order:
		var stretch := (beats.bsearch(times[i] + 0.07) + start) / step
		if not full.has(stretch) and not best.has(stretch) and out[i] == NEVER and _room(taken, times[i], gap):
			best[stretch] = i
	for stretch in best:
		var i: int = best[stretch]
		if _room(taken, times[i], gap):
			out[i] = level
			taken.insert(taken.bsearch(times[i]), times[i])


static func _room(taken: Array, t: float, gap: float) -> bool:
	var i := taken.bsearch(t)
	return (i == 0 or t - taken[i - 1] >= gap) and (i == taken.size() or taken[i] - t >= gap)


static func _fit(strike: Array, instrument: String) -> Array:
	## For every note of a strike, the lowest difficulty with enough fingers for it.
	match instrument:
		"drums":
			return _limbs(strike)
		"keys":
			return _fingers(strike)
		"bass":  # one at a time: the note that's held, not the one on the way to it
			var order := range(strike.size())
			order.sort_custom(func(a, b): return float(strike[a].get("d", 0.0)) > float(strike[b].get("d", 0.0)))
			return _ranked(order, NOTES["bass"])
		"guitar":
			return _strings(strike)
	return strike.map(func(_n): return 1)


static func _strings(strike: Array) -> Array:
	## From the lowest string up: the root, the power chord, the whole chord. A string sounds once, and all the
	## frets have to be within reach of the first.
	var order := range(strike.size())
	order.sort_custom(func(a, b): return int(strike[a]["midi"]) < int(strike[b]["midi"]))
	var kept := []
	var used := {}
	var hand := -1
	for i in order:
		var string := int(strike[i].get("string", -1 - i))
		var fret := int(strike[i].get("fret", 0))
		if used.has(string) or (fret > 0 and hand > 0 and absi(fret - hand) > REACH):
			continue
		used[string] = true
		if fret > 0 and hand < 0:
			hand = fret
		kept.append(i)
	var ranks := _ranked(range(kept.size()), NOTES["guitar"])
	var out := []
	out.resize(strike.size())
	out.fill(NEVER)
	for k in kept.size():
		out[kept[k]] = ranks[k]
	return out


static func _ranked(order: Array, most: Array) -> Array:
	## order: the strike's notes, the most important first. most: how many each difficulty has.
	var out := []
	out.resize(order.size())
	for rank in order.size():
		out[order[rank]] = NEVER
		for level in range(4, 0, -1):
			if rank < most[level - 1]:
				out[order[rank]] = level
	return out


static func _limbs(strike: Array) -> Array:
	var order := range(strike.size())
	order.sort_custom(func(a, b): return _turn(strike[a]) < _turn(strike[b]))
	var out := []
	out.resize(strike.size())
	var hands := 0
	var seen := {}
	for i in order:
		var piece := str(strike[i]["piece"])
		var drum := drum_of(piece)
		out[i] = NEVER
		if seen.has(drum):  # the same drum twice at once
			continue
		seen[drum] = true
		if drum == "kick" or piece == "hihat-pedal":
			out[i] = 1
			continue
		hands += 1
		for level in range(4, 0, -1):
			if hands <= HANDS[level - 1]:
				out[i] = level
		if piece in CYMBALS:
			out[i] = maxi(2, out[i])
	return out


static func _turn(hit: Dictionary) -> float:
	var at := HAND_ORDER.find(str(hit["piece"]))
	return (at if at >= 0 else HAND_ORDER.size()) - 0.5 * float(hit.get("vel", 0.8))


static func _fingers(strike: Array) -> Array:
	## The tune on top, then the bass under it if that's a hand's own, then downwards from the tune. Notes that
	## neither hand reaches from there are left out.
	var order := range(strike.size())
	order.sort_custom(func(a, b): return int(strike[a]["midi"]) > int(strike[b]["midi"]))
	var top := int(strike[order[0]]["midi"])
	var low := int(strike[order[-1]]["midi"])
	if top - low >= 12:
		order.insert(1, order.pop_back())
	var most: Array = NOTES["keys"].duplicate()
	if top - low < 12:  # one hand: Easy is one finger
		most[0] = 1
		most[1] = 2
	var out := _ranked(order, most)
	var right := 0
	var left := 0
	for i in order:
		var midi := int(strike[i]["midi"])
		if top - midi <= SPAN and right < 5:
			right += 1
		elif midi - low <= SPAN and left < 5:
			left += 1
		else:
			out[i] = NEVER
	return out


static func _pads(kit: Dictionary, drums: Dictionary, tempo: Dictionary) -> void:
	## The song's own pad kit: its drums follow the drum part. The bass and the chords come in at Hard and Expert
	## (padkit.py), and there are only so many fingers.
	var sound := {}
	for s in kit.get("sounds", []):
		sound[s["id"]] = s
	var list: Array = kit.get("notes", [])
	var times := []
	for n in list:
		var s: Dictionary = sound.get(n["pad"], {})
		var hit: Dictionary = drums.get("%.4f|%s" % [float(n["t"]), s.get("key", "")], {}) if s.get("group", "") == "drums" else {}
		if not hit.is_empty():
			n["t"] = hit["t"]
			n["diff"] = int(hit["diff"])
			times.append([float(n["t"]), int(n["diff"])])
	times.sort()
	var taken := []  # by difficulty, when something is hit
	for level in range(1, 5):
		taken.append([])
		for t in times:
			if t[1] <= level and (taken[-1].is_empty() or taken[-1][-1] != t[0]):
				taken[-1].append(t[0])
	var together := {}
	for n in list:
		if sound.get(n["pad"], {}).get("group", "") != "drums":  # with the drum hit it belongs to, or with room around it
			for level in range(int(n.get("diff", 1)), 5):
				var near := _nearest(taken[level - 1], float(n["t"]))
				if absf(near - float(n["t"])) <= 0.05:
					n["t"] = near
				elif _room(taken[level - 1], float(n["t"]), GAPS[level - 1]):
					taken[level - 1].insert(taken[level - 1].bsearch(float(n["t"])), float(n["t"]))
				else:
					n["diff"] = level + 1
					continue
				break
		var at := roundi(float(n["t"]) * 1000.0)
		if not together.has(at):
			together[at] = []
		together[at].append(n)
	for at in together:
		var strike: Array = together[at]
		strike.sort_custom(func(a, b): return int(a.get("diff", 1)) < int(b.get("diff", 1)))
		for k in strike.size():
			for level in range(1, 5):
				if k >= NOTES["pads"][level - 1]:
					strike[k]["diff"] = maxi(int(strike[k].get("diff", 1)), level + 1)
	list.sort_custom(func(a, b): return float(a["t"]) < float(b["t"]))


static func _nearest(times: Array, t: float) -> float:
	var i := times.bsearch(t)
	var after: float = times[i] if i < times.size() else INF
	var before: float = times[i - 1] if i > 0 else -INF
	return after if after - t < t - before else before
