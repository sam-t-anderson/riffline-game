## Which hand plays each note of a keys part: "L" or "R" on every part.
##
## Each hand has a position that follows what it plays (left starts around C3, right around
## G4). A chord or note that one hand can reach (an octave or so, five notes at most) goes
## to the nearer hand; a wider one is split between the hands where it splits most
## naturally: at a wide gap, with each hand's share within reach and near where that hand
## already is. The hands never cross. So a bass line drifting above middle C stays in the
## left hand, and a melody dipping below it stays in the right.
extends RefCounted

const REACH := 12  ## semitones one hand covers comfortably (a ninth at a stretch)
const FINGERS := 5
const START_LEFT := 48.0
const START_RIGHT := 67.0
const FOLLOW := 0.6  ## how far a hand's position moves toward what it just played
const MIN_APART := 5.0  ## the right hand stays at least this far above the left


static func assign(targets: Array) -> void:
	var left := START_LEFT
	var right := START_RIGHT
	for t in targets:
		var parts: Array = t["parts"]
		if parts.is_empty():
			continue
		var order := range(parts.size())
		order.sort_custom(func(a, b): return int(parts[a]["midi"]) < int(parts[b]["midi"]))
		var pitches: Array = order.map(func(i): return int(parts[i]["midi"]))
		var split := _split(pitches, left, right)  # notes below index `split` are the left hand's
		for k in order.size():
			parts[order[k]]["hand"] = "L" if k < split else "R"
		if split > 0:
			left = lerpf(left, _centre(pitches.slice(0, split)), FOLLOW)
		if split < pitches.size():
			right = lerpf(right, _centre(pitches.slice(split)), FOLLOW)
		if right - left < MIN_APART:  # keep the hands apart (and uncrossed)
			var mid := (left + right) / 2.0
			left = mid - MIN_APART / 2.0
			right = mid + MIN_APART / 2.0


static func _split(pitches: Array, left: float, right: float) -> int:
	## The best place to divide sorted pitches between the hands (0: all right, n: all left).
	var n := pitches.size()
	var best := 0
	var best_cost := INF
	for k in range(n + 1):
		var low: Array = pitches.slice(0, k)
		var high: Array = pitches.slice(k)
		var cost := 0.0
		for share in [low, high]:
			if share.is_empty():
				continue
			cost += maxf(0.0, float(share[-1] - share[0] - REACH)) * 4.0  # out of reach
			cost += maxf(0.0, float(share.size() - FINGERS)) * 20.0  # more notes than fingers
		if not low.is_empty():
			cost += absf(_centre(low) - left) * 0.35
			if float(low[-1]) > right + 2.0:  # the left hand reaching over the right
				cost += 12.0
		if not high.is_empty():
			cost += absf(_centre(high) - right) * 0.35
			if float(high[0]) < left - 2.0:
				cost += 12.0
		if not low.is_empty() and not high.is_empty():
			cost += 1.0 - minf(float(high[0] - low[-1]), 7.0) * 0.4  # split where there's a gap
		if cost < best_cost:
			best_cost = cost
			best = k
	return best


static func _centre(pitches: Array) -> float:
	return (float(pitches[0]) + float(pitches[-1])) / 2.0


static func only(targets: Array, hand: String) -> Array:
	## The targets for practising one hand ("L" or "R"): the other hand's notes are left out.
	var out := []
	for t in targets:
		var parts: Array = t["parts"].filter(func(p): return p.get("hand", "R") == hand)
		if parts.is_empty():
			continue
		var kept: Dictionary = t.duplicate(true)
		kept["parts"] = parts.duplicate(true)
		out.append(kept)
	return out
