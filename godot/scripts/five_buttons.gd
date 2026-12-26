## A song's guitar or bass part for a guitar-shaped game controller: five coloured buttons on the neck and a strum bar.
##
## The real part decides everything: when to strum, which way the tune goes (higher notes are further along the neck),
## and which chords are the same one. A tune of up to five different notes gets a button for each; a wider one is squeezed,
## but two different notes in a row are always two different buttons, and a note played again stays where it was.
extends RefCounted

const BUTTONS := ["green", "red", "yellow", "blue", "orange"]  ## along the neck, the lowest first
const CUES := {"green": 60, "red": 62, "yellow": 64, "blue": 67, "orange": 69}  ## how a button sounds in the note cues
const USED := [3, 4, 5, 5]  ## how many of them Easy, Medium, Hard and Expert use
const PAIRS := [[0, 1], [0, 2], [1, 2], [1, 3], [2, 3], [2, 4], [3, 4]]  ## chords, from low to high
const TRIPLES := [[0, 1, 2], [0, 1, 3], [1, 2, 3], [1, 2, 4], [2, 3, 4]]  ## Expert: chords of four notes or more
const PHRASE_GAP := 1.0  ## seconds of rest after which the hand may start somewhere else
const PHRASE_LONGEST := 24  ## notes
const WRONG_WAY := 12.0  ## how bad it is when the tune goes up and the buttons go down, in buttons off their place, squared
const TAP_WITHIN := 0.17  ## Hard and Expert: a different note this soon after another needs no strum


static func build(targets: Array, difficulty: int) -> Array:
	## The targets of a guitar or bass part (targets.gd), each on one, two or three buttons.
	var count: int = USED[clampi(difficulty, 1, 4) - 1]
	var singles := targets.filter(func(t): return _is_single(t, difficulty))
	var placed := {}  # target id -> its buttons
	_place_singles(singles, count, placed)
	_place_chords(targets.filter(func(t): return not _is_single(t, difficulty)), count, difficulty, placed)
	var out := []
	var before := {}
	for t in targets:
		var made: Dictionary = t.duplicate(true)
		made["kind"] = "buttons"
		made["parts"] = placed[t["id"]].map(func(i): return {"midi": int(t["parts"][0]["midi"]), "string": -1, "fret": -1, "lane": BUTTONS[i]})
		made["sound"] = t["parts"].map(func(p): return int(p["midi"]))  # what it really is, for the game to play (part_sound.gd)
		for key in ["tech", "bend", "mark"]:
			made.erase(key)
		made["pressed"] = {}
		if difficulty >= 3 and made["parts"].size() == 1 and not before.is_empty() and before["parts"].size() == 1 \
				and before["parts"][0]["lane"] != made["parts"][0]["lane"] \
				and (float(t["t"]) - float(before["t"]) <= TAP_WITHIN or str(t.get("tech", "")) in ["hammer", "pull"]):
			made["tap"] = true
		out.append(made)
		before = made
	return out


static func _is_single(t: Dictionary, difficulty: int) -> bool:
	return t["parts"].size() == 1 or difficulty <= 1  # Easy: one button at a time


static func _pitch(t: Dictionary) -> int:
	var low := 999
	for p in t["parts"]:
		low = mini(low, int(p["midi"]))
	return low


static func _phrases(targets: Array) -> Array:
	var out := []
	for t in targets:
		if out.is_empty() or out[-1].size() >= PHRASE_LONGEST or float(t["t"]) - float(out[-1][-1]["t"]) > PHRASE_GAP:
			out.append([])
		out[-1].append(t)
	return out


static func _spread(rank: int, of: int, places: int, where: float) -> float:
	## The rank-th of `of` different notes on `places` places: side by side where they fit, starting further along the
	## higher they lie in the song (where: 0 to 1), else squeezed.
	if of <= places:
		return rank + roundi((places - of) * clampf(where, 0.0, 1.0))
	return float(rank) / (of - 1) * (places - 1)


static func _place_singles(targets: Array, count: int, placed: Dictionary) -> void:
	var lowest := 999
	var highest := -1
	for t in targets:
		lowest = mini(lowest, _pitch(t))
		highest = maxi(highest, _pitch(t))
	for phrase in _phrases(targets):
		var pitches := _different(phrase.map(_pitch))
		var middle: float = (pitches[0] + pitches[-1]) / 2.0
		var where := (middle - lowest) / maxf(1.0, highest - lowest)
		var tune: Array = phrase.map(_pitch)
		var at := _way_along(tune, tune.map(func(pitch): return _spread(pitches.find(pitch), pitches.size(), count, where)), count)
		for i in phrase.size():
			placed[phrase[i]["id"]] = [at[i]]


static func _way_along(tune: Array, ideal: Array, count: int) -> Array:
	## The button for each note of a phrase, the whole phrase weighed together: near its ideal place, going the way the
	## tune goes. A run longer than the neck starts again further down once, instead of wavering.
	var costs := [range(count).map(func(b): return pow(b - ideal[0], 2.0))]
	var came_from := [[]]
	for i in range(1, tune.size()):
		var way := signi(tune[i] - tune[i - 1])
		var row := []
		var from := []
		for b in count:
			var best := INF
			var best_from := 0
			for a in count:
				if (a == b) != (way == 0):
					continue
				var cost: float = costs[-1][a] + (0.0 if signi(b - a) == way else WRONG_WAY)
				if cost < best:
					best = cost
					best_from = a
			row.append(best + pow(b - ideal[i], 2.0))
			from.append(best_from)
		costs.append(row)
		came_from.append(from)
	var at := [costs[-1].find(costs[-1].min())]
	for i in range(tune.size() - 1, 0, -1):
		at.push_front(came_from[i][at[0]])
	return at


static func _place_chords(targets: Array, count: int, difficulty: int, placed: Dictionary) -> void:
	## The same chord is the same shape all through the song.
	for big in [false, true]:
		var some := targets.filter(func(t): return (difficulty >= 4 and t["parts"].size() >= 4) == big)
		if some.is_empty():
			continue
		var shapes: Array = (TRIPLES if big else PAIRS).filter(func(shape): return shape[-1] < count)
		var chords := {}  # its notes -> the lowest one
		for t in some:
			chords[_chord_key(t)] = _pitch(t)
		var order := chords.keys()
		order.sort_custom(func(a, b): return a < b if chords[a] == chords[b] else chords[a] < chords[b])
		for t in some:
			placed[t["id"]] = shapes[roundi(_spread(order.find(_chord_key(t)), order.size(), shapes.size(), 0.0))]


static func _chord_key(t: Dictionary) -> String:
	var notes := t["parts"].map(func(p): return int(p["midi"])) as Array
	notes.sort()
	return "%s" % [notes]


static func _different(numbers: Array) -> Array:
	var seen := {}
	for n in numbers:
		seen[n] = true
	var out := seen.keys()
	out.sort()
	return out
