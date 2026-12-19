## Putting right a song's beat: the analyser can hear it at half or twice its speed, start the bars
## on the wrong beat, or lose a loose performance altogether. Every function gives back a new tempo
## ({"bpm", "beats", "downbeats", "beatsPerBar"}); apply() puts it into a chart, along with what
## hangs on it: sections start on bars again and the difficulty levels follow the new beat.
extends RefCounted

const CYMBALS := ["hihat", "hihat-open", "hihat-pedal", "ride"]  # at least Medium, as the engine has it (pipeline.py)
const FEWEST_TAPS := 8


static func _tempo(beats: Array, bars: Array, per_bar: int) -> Dictionary:
	## `bars`: which beats start one.
	var gaps := []
	for i in range(1, beats.size()):
		gaps.append(float(beats[i]) - float(beats[i - 1]))
	gaps.sort()
	var out := beats.map(func(b): return snappedf(float(b), 0.0001))
	return {"bpm": snappedf(60.0 / maxf(0.05, gaps[gaps.size() / 2]), 0.01) if not gaps.is_empty() else 120.0, "beats": out,
		"downbeats": bars.filter(func(i): return i >= 0 and i < out.size()).map(func(i): return out[i]), "beatsPerBar": per_bar}


static func nearest(beats: Array, t: float) -> int:
	var i := beats.bsearch(t)
	if i > 0 and (i >= beats.size() or t - float(beats[i - 1]) < float(beats[i]) - t):
		i -= 1
	return i


static func _bars(tempo: Dictionary) -> Array:
	return tempo["downbeats"].map(func(d): return nearest(tempo["beats"], float(d)))


static func _every(first: int, step: int, count: int) -> Array:
	return range(posmod(first, step), count, step)


static func _first_bar(tempo: Dictionary) -> int:
	return nearest(tempo["beats"], float(tempo["downbeats"][0])) if not tempo["downbeats"].is_empty() else 0


static func per_bar(tempo: Dictionary) -> int:
	return clampi(int(tempo.get("beatsPerBar", 4)), 2, 7)


static func twice(tempo: Dictionary) -> Dictionary:
	## A beat between every two; each bar becomes two.
	var beats := []
	for i in tempo["beats"].size():
		beats.append(float(tempo["beats"][i]))
		if i + 1 < tempo["beats"].size():
			beats.append((float(tempo["beats"][i]) + float(tempo["beats"][i + 1])) / 2.0)
	var bars := []
	var old := _bars(tempo)
	for i in old.size():
		var length: int = (old[i + 1] if i + 1 < old.size() else old[i] + per_bar(tempo)) - old[i]
		bars.append_array([old[i] * 2, old[i] * 2 + length])
	return _tempo(beats, bars, per_bar(tempo))


static func half(tempo: Dictionary) -> Dictionary:
	## Every other beat, keeping the ones bars start on; two bars become one.
	var first := _first_bar(tempo)
	var beats: Array = _every(first, 2, tempo["beats"].size()).map(func(i): return tempo["beats"][i])
	return _tempo(beats, _every(first / 2, per_bar(tempo), beats.size()), per_bar(tempo))


static func bar_at(tempo: Dictionary, t: float, onward := false) -> Dictionary:
	## A bar starts on the beat at `t`, and so every few beats from there: both ways, or only
	## `onward` (a song with an odd bar in it).
	var at := nearest(tempo["beats"], t)
	var count: int = tempo["beats"].size()
	var bars := _every(at, per_bar(tempo), count)
	if onward:
		bars = _bars(tempo).filter(func(i): return i < at) + range(at, count, per_bar(tempo))
	return _tempo(tempo["beats"], bars, per_bar(tempo))


static func meter(tempo: Dictionary, beats_in_bar: int) -> Dictionary:
	return _tempo(tempo["beats"], _every(_first_bar(tempo), beats_in_bar, tempo["beats"].size()), beats_in_bar)


static func shifted(tempo: Dictionary, seconds: float) -> Dictionary:
	return _tempo(tempo["beats"].map(func(b): return float(b) + seconds), _bars(tempo), per_bar(tempo))


static func onsets(chart: Dictionary) -> Array:
	## [[time, weight]] of everything played, in order; kick and snare say most about the beat.
	var out := []
	for p in chart["tracks"]:
		if p == "vocals":
			continue
		for n in chart["tracks"][p].get("notes", []):
			out.append([float(n["t"]), {"kick": 3.0, "snare": 3.0}.get(n.get("piece", ""), 1.0)])
	out.sort_custom(func(a, b): return a[0] < b[0])
	return out


static func from_taps(taps: Array, played: Array, duration: float, beats_in_bar: int) -> Dictionary:
	## The whole song's beat from someone tapping along to a stretch of it, the first tap on the
	## first beat of a bar. From there it's followed both ways through what's played (onsets()),
	## so it keeps up with a band that speeds up and slows down. {} for too few or uneven taps.
	if taps.size() < FEWEST_TAPS:
		return {}
	var gaps := []
	for i in range(1, taps.size()):
		gaps.append(float(taps[i]) - float(taps[i - 1]))
	var sorted := gaps.duplicate()
	sorted.sort()
	var period: float = sorted[sorted.size() / 2]
	if period < 0.2 or period > 2.0:
		return {}
	# A straight line through the taps (some may have been missed) evens out the hand.
	var at := [0]
	for g in gaps:
		at.append(at[-1] + maxi(1, roundi(g / period)))
	var mean_i := 0.0
	var mean_t := 0.0
	for i in taps.size():
		mean_i += at[i] / float(taps.size())
		mean_t += float(taps[i]) / taps.size()
	var up := 0.0
	var down := 0.0
	for i in taps.size():
		up += (at[i] - mean_i) * (float(taps[i]) - mean_t)
		down += (at[i] - mean_i) * (at[i] - mean_i)
	period = up / down
	var off := 0.0
	for i in taps.size():
		off = maxf(off, absf(mean_t + (at[i] - mean_i) * period - float(taps[i])))
	if off > period * 0.35:
		return {}
	var middle: int = at[-1] / 2
	var start := _settle(mean_t + (middle - mean_i) * period, period, played)
	var before := _follow(start, -period, played, duration)
	before.reverse()
	var beats := before + [start] + _follow(start, period, played, duration)
	return _tempo(beats, _every(before.size() - middle, beats_in_bar, beats.size()), beats_in_bar)


static func _settle(t: float, period: float, played: Array) -> float:
	## The phase: people tap a little early or late, so move onto what's played around there.
	var best := 0.0
	var most := -1.0
	for step in range(-10, 11):
		var shift := step * 0.01
		var score := -absf(shift) * 0.01
		for k in range(-8, 9):
			var near := _near(played, t + k * period + shift, 0.03)
			score += near[1] * (1.0 - absf(near[0]) / 0.03)
		if score > most:
			most = score
			best = shift
	return t + best


static func _near(played: Array, t: float, window: float) -> Array:
	## [how far off, weight] of the note that best marks a beat expected at `t`; weight 0 for none.
	var lo := 0
	var hi := played.size()
	while lo < hi:
		var mid := (lo + hi) / 2
		if played[mid][0] < t - window:
			lo = mid + 1
		else:
			hi = mid
	var best := [0.0, 0.0]
	var most := 0.0
	while lo < played.size() and played[lo][0] <= t + window:
		var score: float = played[lo][1] * (1.0 - absf(played[lo][0] - t) / (window * 1.25))
		if score > most:
			most = score
			best = [played[lo][0] - t, played[lo][1]]
		lo += 1
	return best


static func _follow(start: float, step: float, played: Array, duration: float) -> Array:
	var out := []
	var pace := step
	var t := start
	while true:
		t += pace
		var near := _near(played, t, absf(step) * 0.12)
		if near[1] > 0.0:
			t += near[0] * 0.5
			pace = clampf(absf(pace) + near[0] * signf(step) * 0.12, absf(step) * 0.8, absf(step) * 1.25) * signf(step)
		if t < 0.0 or t > duration:
			return out
		out.append(t)
	return out


# ---- into the chart --------------------------------------------------------------------------------

static func apply(chart: Dictionary, tempo: Dictionary) -> void:
	chart["tempo"] = tempo
	chart["sections"] = sections(chart.get("sections", []), tempo["downbeats"], float(chart["song"]["durationSec"]))
	for p in chart["tracks"]:
		if p == "vocals":  # every sung note is in every difficulty
			continue
		for kind in ["notes", "chords"]:
			var list: Array = chart["tracks"][p].get(kind, []).duplicate()
			list.sort_custom(func(a, b): return float(a["t"]) < float(b["t"]))
			var found := levels(list.map(func(n): return float(n["t"])), tempo["beats"])
			for i in list.size():
				list[i]["diff"] = maxi(2, found[i]) if list[i].get("piece", "") in CYMBALS else found[i]
	if chart.has("pads"):
		var by_hit := {}
		for n in chart["tracks"].get("drums", {}).get("notes", []):
			by_hit["%.4f|%s" % [float(n["t"]), n["piece"]]] = n["diff"]
		var piece_of := {}
		for s in chart["pads"]["sounds"]:
			if s.get("group", "") == "drums":
				piece_of[s["id"]] = s["key"]
		for n in chart["pads"]["notes"]:
			var piece: String = piece_of.get(n["pad"], "")
			var hit := "%.4f|%s" % [float(n["t"]), piece]
			if by_hit.has(hit):
				n["diff"] = maxi(1 if piece in ["kick", "snare"] else 2, int(by_hit[hit]))


static func sections(old: Array, downbeats: Array, duration: float) -> Array:
	## Named parts move to the nearest bar line; plain "Bars 1–4" are counted out again.
	if downbeats.is_empty() or old.is_empty():
		return old
	var out := []
	if old.all(func(s): return str(s["name"]).begins_with("Bars ") or s["name"] in ["Intro", "Whole song"]):
		if float(downbeats[0]) > 1.0:
			out.append({"name": "Intro", "start": 0.0, "end": downbeats[0]})
		for i in range(0, downbeats.size(), 4):
			var last := mini(i + 4, downbeats.size())
			out.append({"name": "Bars %d–%d" % [i + 1, last], "start": downbeats[i],
				"end": downbeats[i + 4] if i + 4 < downbeats.size() else duration, "bars": [i + 1, last]})
		for s in out:  # what the analyser was unsure of, it still is
			var unsure := {}
			for o in old:
				if minf(float(o["end"]), float(s["end"])) - maxf(float(o["start"]), float(s["start"])) > 0.5 * (float(s["end"]) - float(s["start"])):
					for p in o.get("unsure", []):
						unsure[p] = true
			if not unsure.is_empty():
				s["unsure"] = unsure.keys()
		return out
	for s in old:
		var moved: Dictionary = s.duplicate(true)
		if float(s["start"]) > 0.05:
			var i := nearest(downbeats, float(s["start"]))
			if not out.is_empty() and float(downbeats[i]) <= float(out[-1]["start"]) + 0.05:
				continue  # shorter than a bar now: part of the one before
			moved["start"] = downbeats[i]
		out.append(moved)
	for i in out.size():
		out[i]["end"] = out[i + 1]["start"] if i + 1 < out.size() else duration
		var first := downbeats.filter(func(d): return float(d) < float(out[i]["start"]) - 0.05).size()
		var last := downbeats.filter(func(d): return float(d) < float(out[i]["end"]) - 0.05).size()
		if last > first:
			out[i]["bars"] = [first + 1, last]
		else:
			out[i].erase("bars")
	return out


static func levels(times: Array, beats: Array) -> Array:
	## The lowest difficulty (1-4) with a note at each time: on the beat, eighths, sixteenths, the
	## rest. The same as difficulty_levels in the engine's analysis.py.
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
