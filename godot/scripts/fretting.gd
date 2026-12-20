## Place a part's notes and chords on the player's own instrument: a 7- or 8-string
## guitar, a ukulele, a 5- or 6-string bass. Mirrors src/riffline/engine/fretting.py:
## every way to finger each note or chord gets a cost (hand stretch, open strings,
## skipped strings), and a Viterbi pass picks the cheapest path through the song,
## charging for hand movement. Notes the instrument can't reach move by octaves.
## Ukulele chords are voiced from their chord tones on all four strings, since its
## G string is tuned high (re-entrant) and guitar voicings don't fit it.
extends RefCounted

const HAND_SPAN := 3
const LIMIT := 16  ## fingerings kept per note or chord


static func ascending(strings: Array) -> bool:
	for i in range(1, strings.size()):
		if int(strings[i]) <= int(strings[i - 1]):
			return false
	return true


static func fit(pitch: int, strings: Array, max_fret: int) -> int:
	## Move a pitch by octaves until the instrument can play it.
	var low: int = strings.min()
	var high: int = int(strings.max()) + max_fret
	while pitch < low:
		pitch += 12
	while pitch > high:
		pitch -= 12
	return pitch


static func _combinations(n: int, k: int) -> Array:
	## Every increasing k-tuple of 0..n-1.
	var out := []
	var pick := []
	_combine(0, n, k, pick, out)
	return out


static func _combine(start: int, n: int, k: int, pick: Array, out: Array) -> void:
	if pick.size() == k:
		out.append(pick.duplicate())
		return
	for i in range(start, n):
		pick.append(i)
		_combine(i + 1, n, k, pick, out)
		pick.pop_back()


static func _permutations(n: int, k: int) -> Array:
	## Every ordered k-tuple of distinct values in 0..n-1.
	var out := []
	for combo in _combinations(n, k):
		_permute(combo, 0, out)
	return out


static func _permute(a: Array, i: int, out: Array) -> void:
	if i == a.size():
		out.append(a.duplicate())
		return
	for j in range(i, a.size()):
		var t = a[i]
		a[i] = a[j]
		a[j] = t
		_permute(a, i + 1, out)
		a[j] = a[i]
		a[i] = t


static func _cost(frets: Array, used: Array) -> Array:
	## [cost, lowest fretted fret or NAN, highest or NAN] (as engine/fretting.py _static_cost).
	var lo := INF
	var hi := -INF
	var opens := 0
	for f in frets:
		if f > 0:
			lo = minf(lo, f)
			hi = maxf(hi, f)
		else:
			opens += 1
	var span := 0.0
	if lo == INF:
		lo = NAN
		hi = NAN
	else:
		span = hi - lo
	var cost := 0.3 * span + 1.5 * pow(maxf(0.0, span - HAND_SPAN), 2.0)
	cost += 0.0 if is_nan(lo) else 0.02 * lo
	cost -= 0.25 * opens
	if used.size() > 1:
		cost += 0.4 * ((int(used.max()) - int(used.min()) + 1) - used.size())
	return [cost, lo, hi]


static func candidates(pitches: Array, strings: Array, max_fret: int) -> Array:
	## Every fingering of one note or chord, cheapest first:
	## [{"pos": {pitch: Vector2i(string, fret)}, "lo", "hi", "cost"}]. If it can't be
	## played whole, the fewest possible notes are dropped (3 points each).
	var unique := []
	for p in pitches:
		if not unique.has(int(p)):
			unique.append(int(p))
	unique.sort()
	var n_strings := strings.size()
	var up := ascending(strings)
	for keep_count in range(mini(unique.size(), n_strings), 0, -1):
		var found := []
		for keep in _combinations(unique.size(), keep_count):
			var kept := []
			for i in keep:
				kept.append(unique[i])
			# Higher notes on higher strings when the strings rise; a re-entrant
			# tuning (ukulele) can put any note on any string.
			var layouts := _combinations(n_strings, keep_count) if up else _permutations(n_strings, keep_count)
			for combo in layouts:
				var frets := []
				var ok := true
				for i in keep_count:
					var f: int = int(kept[i]) - int(strings[combo[i]])
					if f < 0 or f > max_fret:
						ok = false
						break
					frets.append(f)
				if not ok:
					continue
				var c := _cost(frets, combo)
				var pos := {}
				for i in keep_count:
					pos[kept[i]] = Vector2i(combo[i], frets[i])
				found.append({"pos": pos, "lo": c[1], "hi": c[2], "cost": c[0] + 3.0 * (unique.size() - keep_count)})
		if not found.is_empty():
			found.sort_custom(func(a, b): return a["cost"] < b["cost"])
			return found.slice(0, LIMIT)
	return []


static func voice_all_strings(pcs: Array, strings: Array, max_fret: int) -> Array:
	## A chord shape with every string sounding a chord tone (ukulele style):
	## frets per string, or [] if none fits. Every tone sounds (the fifth may be left
	## out of chords with four or more tones); low positions and open strings win.
	var tones := {}
	for pc in pcs:
		tones[posmod(int(pc), 12)] = true
	var required := tones.keys()
	if required.size() > strings.size():
		required = required.slice(0, strings.size())
	var best := []
	var best_cost := INF
	for w in range(1, maxi(2, max_fret - HAND_SPAN + 1)):
		var window := [0]
		for f in range(w, mini(max_fret, w + HAND_SPAN) + 1):
			window.append(f)
		var options := []
		for s in strings.size():
			var opts := []
			for f in window:
				if tones.has(posmod(int(strings[s]) + f, 12)):
					opts.append(f)
			if opts.is_empty():
				options = []
				break
			options.append(opts)
		if options.is_empty():
			continue
		var stack := [[]]
		while not stack.is_empty():
			var frets: Array = stack.pop_back()
			if frets.size() < strings.size():
				for f in options[frets.size()]:
					stack.append(frets + [f])
				continue
			var played := {}
			for s in frets.size():
				played[posmod(int(strings[s]) + int(frets[s]), 12)] = true
			var missing := 0
			for pc in required:
				if not played.has(pc):
					missing += 1
			if missing > (1 if required.size() >= 4 else 0):
				continue
			var c := _cost(frets, range(strings.size()))
			var cost: float = 0.25 * (0.0 if is_nan(c[1]) else c[1]) + 0.4 * (0.0 if is_nan(c[1]) else c[2] - c[1])
			cost += 0.8 * missing
			for f in frets:
				cost -= 0.15 if f == 0 else 0.0
			if cost < best_cost:
				best_cost = cost
				best = frets
	return best


static func whole_part_shift(targets: Array, strings: Array, max_fret: int) -> int:
	## The octave shift (-24..24) that puts the most notes in reach, the smallest on a tie.
	var low: int = strings.min()
	var high: int = int(strings.max()) + max_fret
	var best := 0
	var best_count := -1
	for shift in [0, 12, -12, 24, -24]:
		var count := 0
		for t in targets:
			for p in t["parts"]:
				var m: int = int(p["midi"]) + shift
				if m >= low and m <= high:
					count += 1
		if count > best_count:
			best_count = count
			best = shift
	return best


static func refret(targets: Array, strings: Array, max_fret: int, chords_by_tone := false) -> void:
	## Re-place every target's parts on `strings` (MIDI of each open string, in string
	## order). chords_by_tone: chords use voice_all_strings instead of their pitches.
	## The whole part first moves by the octaves that fit most of it (so a melody
	## keeps its shape); only the notes still out of reach then move on their own.
	var shift := whole_part_shift(targets, strings, max_fret)
	var options := []  # per target: candidates
	for t in targets:
		var cands := []
		if chords_by_tone and t["kind"] == "chord":
			var pcs := []
			for p in t["parts"]:
				pcs.append(int(p["midi"]))
			var frets := voice_all_strings(pcs, strings, max_fret)
			if not frets.is_empty():
				# Kept as frets per string: two strings may sound the same note.
				var c := _cost(frets, range(strings.size()))
				cands = [{"pos": {}, "frets": frets, "lo": c[1], "hi": c[2], "cost": 0.0, "whole": true}]
		if cands.is_empty():
			var pitches := []
			for p in t["parts"]:
				pitches.append(fit(int(p["midi"]) + shift, strings, max_fret))
			cands = candidates(pitches, strings, max_fret)
		if cands.is_empty():
			cands = [{"pos": {}, "lo": NAN, "hi": NAN, "cost": 5.0}]
		options.append(cands)
	if targets.is_empty():
		return
	# Viterbi over targets: hand stretch between positions and how far the hand moves.
	var cost := []
	for c in options[0]:
		cost.append(float(c["cost"]))
	var back := []
	for e in range(1, targets.size()):
		var prev: Array = options[e - 1]
		var cur: Array = options[e]
		var gap := maxf(0.0, float(targets[e]["t"]) - float(targets[e - 1]["t"]))
		var new_cost := []
		var idx := []
		for j in cur.size():
			var best := INF
			var arg := 0
			for i in prev.size():
				var trans := 0.0
				if not (is_nan(prev[i]["lo"]) or is_nan(cur[j]["lo"])):
					var spread := maxf(0.0, maxf(prev[i]["hi"], cur[j]["hi"]) - minf(prev[i]["lo"], cur[j]["lo"]) - HAND_SPAN)
					trans = (0.6 * spread + 0.08 * absf(prev[i]["lo"] - cur[j]["lo"])) / (1.0 + gap / 0.4)
				var total: float = cost[i] + trans
				if total < best:
					best = total
					arg = i
			new_cost.append(best + float(cur[j]["cost"]))
			idx.append(arg)
		cost = new_cost
		back.append(idx)
	var k := 0
	for i in cost.size():
		if cost[i] < cost[k]:
			k = i
	var path := [k]
	for i in range(back.size() - 1, -1, -1):
		path.append(back[i][path[-1]])
	path.reverse()
	for e in targets.size():
		var chosen: Dictionary = options[e][path[e]]
		var parts := []
		var placed := {}
		if chosen.get("whole", false):
			for s in chosen["frets"].size():
				var f: int = chosen["frets"][s]
				parts.append({"midi": int(strings[s]) + f, "string": s, "fret": f, "lane": ""})
		else:
			for p in targets[e]["parts"]:
				var pitch := fit(int(p["midi"]) + shift, strings, max_fret)
				if placed.has(pitch) or not chosen["pos"].has(pitch):
					continue  # the same note twice, or dropped
				placed[pitch] = true
				var at: Vector2i = chosen["pos"][pitch]
				var part: Dictionary = p.duplicate()
				part["midi"] = pitch
				part["string"] = at.x
				part["fret"] = at.y
				parts.append(part)
		parts.sort_custom(func(a, b): return a["string"] < b["string"])
		if not parts.is_empty():
			targets[e]["parts"] = parts


static func place(notes: Array, strings: Array, max_fret: int) -> Array:
	## A string and fret for each of a chart's notes, in order of time, so that the hand moves little. Returns the
	## notes that didn't fit: more at once than the strings can play.
	var targets := []
	for i in notes.size():
		if i == 0 or float(notes[i]["t"]) - float(notes[i - 1]["t"]) > 0.001:
			targets.append({"t": float(notes[i]["t"]), "kind": "note", "parts": []})
		targets[-1]["parts"].append({"midi": int(notes[i]["midi"]), "note": i})
	refret(targets, strings, max_fret)
	var left := range(notes.size())
	for t in targets:
		for p in t["parts"]:
			if p.has("string"):
				var n: Dictionary = notes[p["note"]]
				n["string"] = int(p["string"])
				n["fret"] = int(p["fret"])
				n["midi"] = int(p["midi"])
				left.erase(p["note"])
	return left.map(func(i): return notes[i])
