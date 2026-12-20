## Whether what an attack brought (string_ear.gd) is the note or chord that was due: the signs, and how they weigh up.
extends RefCounted

const LOWEST := 23  ## as in string_ear.gd
const Weights := preload("res://scripts/note_check_weights.gd")
const OVERTONES := [[0, 1.0], [12, 0.8], [19, 0.6], [24, 0.5], [28, 0.4], [31, 0.3]]  ## semitones up, weight


static func signs(brought: Dictionary, pitches: Array, every: PackedFloat32Array) -> PackedFloat32Array:
	## Nine numbers about a note or chord (MIDI) at an attack. `every`: all_strings() of what it brought.
	var fresh: PackedFloat32Array = brought["new"]
	var loudest := 1e-6
	for v in brought["all"]:
		loudest = maxf(loudest, v)
	var newest := 0.0
	for v in fresh:
		newest = maxf(newest, v)
	var strongest := 1e-6
	for v in every:
		strongest = maxf(strongest, v)
	var level := func(midi: int) -> float:
		return fresh[midi - LOWEST] if midi >= LOWEST and midi - LOWEST < fresh.size() else 0.0
	var string := func(midi: int) -> float:
		return every[midi - LOWEST] if midi >= LOWEST and midi - LOWEST < every.size() else 0.0
	var n := pitches.size()
	var ratio := 0.0
	var least := INF
	var sum := 0.0
	var base := 0.0
	var second := 0.0
	var under := 0.0
	var classes := {}
	for midi in pitches:
		var h: float = string.call(midi)
		var beside := 0.0
		for d in [-2, -1, 1, 2]:
			if not pitches.has(midi + d):
				beside = maxf(beside, string.call(midi + d))
		var r := log((h + 1e-4) / (beside + 1e-4))
		ratio += r / n
		least = minf(least, r)
		sum += h / n
		base += level.call(midi) / n
		second += level.call(midi + 12) / n
		under += (level.call(midi - 12) + level.call(midi + 7)) / n
		classes[posmod(midi, 12)] = true
	var of_it := 0.0
	var total := 1e-6
	for i in mini(fresh.size(), 89 - LOWEST):
		total += fresh[i]
		if classes.has((LOWEST + i) % 12):
			of_it += fresh[i]
	return PackedFloat32Array([ratio, least, log(sum / strongest + 1e-3), log((sum + 1e-5) / loudest), log((base + 0.3 * second + 1e-4) / (sum + 1e-4)),
		log((under + 1e-4) / (base + second + 1e-4)), log(brought["flux"] + 1e-3), of_it / total, log(newest / loudest + 1e-3)])


static func own(brought: Dictionary, pitches: Array) -> float:
	## How much of these notes, overtones and all, isn't the song coming back from the loudspeakers (0 to 1).
	var left := 0.0
	var all := 1e-6
	for midi in pitches:
		for o in OVERTONES:
			var i: int = midi + o[0] - LOWEST
			if i >= 0 and i < brought["new"].size():
				left += brought["new"][i]
				all += brought["with song"][i]
	return left / all


static func all_strings(fresh: PackedFloat32Array) -> PackedFloat32Array:
	## For every note, how much of what's new its overtones could be.
	var out := PackedFloat32Array()
	out.resize(90 - LOWEST)
	for i in out.size():
		var sum := 0.0
		for o in OVERTONES:
			if i + o[0] < fresh.size():
				sum += o[1] * fresh[i + o[0]]
		out[i] = sum
	return out


static func likely(brought: Dictionary, pitches: Array, every: PackedFloat32Array, early: bool, bass := false) -> float:
	## How likely (0 to 1) it is that this note or chord just started.
	if pitches.is_empty():
		return 0.0
	var about := signs(brought, pitches, every)
	var trees: Array = Weights.TREES[("early " if early else "") + ("chord" if pitches.size() > 1 else ("bass note" if bass else "note"))]
	var sum := 0.0
	for tree: Array in trees:  # a tree is [sign, limit, where to go on up to it, and above it] or [what to add], the root first
		var node: Array = tree[0]
		while node.size() > 1:
			node = tree[node[2] if about[node[0]] <= node[1] else node[3]]
		sum += node[0]
	return 1.0 / (1.0 + exp(-sum))
