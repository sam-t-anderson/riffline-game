## Guitar chord shapes: the open ones every player learns first, barre shapes for the rest, and
## where to put a capo so that most of a song becomes open chords.
extends RefCounted

const Instruments := preload("res://scripts/instruments.gd")
const Words := preload("res://scripts/words.gd")

const STANDARD := [40, 45, 50, 55, 59, 64]  ## E A D G B E
const HIGHEST_CAPO := 7

const QUALITIES := [["", "maj", [0, 4, 7]], ["m", "min", [0, 3, 7]], ["7", "7", [0, 4, 7, 10]],
	["maj7", "maj7", [0, 4, 7, 11]], ["m7", "m7", [0, 3, 7, 10]], ["sus2", "sus2", [0, 2, 7]],
	["sus4", "sus4", [0, 5, 7]], ["5", "5", [0, 7]], ["dim", "dim", [0, 3, 6]], ["aug", "aug", [0, 4, 8]],
	["6", "6", [0, 4, 7, 9]], ["m6", "m6", [0, 3, 7, 9]], ["add9", "add9", [0, 2, 4, 7]], ["9", "9", [0, 2, 4, 7, 10]]]

## Open shapes in standard tuning: suffix -> {root pitch class: frets from the low E string (null: not played)}.
const OPEN := {
	"": {0: [null, 3, 2, 0, 1, 0], 2: [null, null, 0, 2, 3, 2], 4: [0, 2, 2, 1, 0, 0], 7: [3, 2, 0, 0, 0, 3],
		9: [null, 0, 2, 2, 2, 0]},
	"m": {2: [null, null, 0, 2, 3, 1], 4: [0, 2, 2, 0, 0, 0], 9: [null, 0, 2, 2, 1, 0]},
	"7": {0: [null, 3, 2, 3, 1, 0], 2: [null, null, 0, 2, 1, 2], 4: [0, 2, 0, 1, 0, 0], 7: [3, 2, 0, 0, 0, 1],
		9: [null, 0, 2, 0, 2, 0], 11: [null, 2, 1, 2, 0, 2]},
	"maj7": {0: [null, 3, 2, 0, 0, 0], 2: [null, null, 0, 2, 2, 2], 4: [0, 2, 1, 1, 0, 0], 5: [null, null, 3, 2, 1, 0],
		7: [3, 2, 0, 0, 0, 2], 9: [null, 0, 2, 1, 2, 0]},
	"m7": {2: [null, null, 0, 2, 1, 1], 4: [0, 2, 0, 0, 0, 0], 9: [null, 0, 2, 0, 1, 0]},
	"sus2": {2: [null, null, 0, 2, 3, 0], 9: [null, 0, 2, 2, 0, 0]},
	"sus4": {2: [null, null, 0, 2, 3, 3], 4: [0, 2, 2, 2, 0, 0], 9: [null, 0, 2, 2, 3, 0]},
	"5": {2: [null, null, 0, 2, null, null], 4: [0, 2, null, null, null, null], 9: [null, 0, 2, null, null, null]},
	"add9": {0: [null, 3, 2, 0, 3, 0]},
	"6": {0: [null, 3, 2, 2, 1, 0], 2: [null, null, 0, 2, 0, 2], 4: [0, 2, 2, 1, 2, 0], 7: [3, 2, 0, 0, 0, 0]},
}


static func root_of(chord: Dictionary) -> int:
	var names := ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
	var flat_names := ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]
	var root := str(chord.get("root", "C"))
	return maxi(names.find(root), flat_names.find(root))


static func suffix_of(chord: Dictionary) -> String:
	var quality := str(chord.get("quality", "maj"))
	return {"maj": "", "min": "m"}.get(quality, quality)


static func is_open(root_pc: int, suffix: String) -> bool:
	return OPEN.get(suffix, {}).has(posmod(root_pc, 12))


static func shape(root_pc: int, suffix: String) -> Array:
	## Frets in standard tuning: the open shape, or a barre chord where there isn't one.
	root_pc = posmod(root_pc, 12)
	if is_open(root_pc, suffix):
		return OPEN[suffix][root_pc]
	for q in QUALITIES:
		if q[0] == suffix:
			return barre(root_pc, q[2], STANDARD)
	return barre(root_pc, [0, 4, 7], STANDARD)


static func on_strings(chord: Dictionary, strings: Array) -> Array:
	## Frets for a chord in any tuning.
	for q in QUALITIES:
		if q[0] == suffix_of(chord):
			return barre(root_of(chord), q[2], strings)
	return barre(root_of(chord), [0, 4, 7], strings)


static func open_share(chords: Array, capo: int) -> float:
	## How much of the song's chord time is open shapes with a capo on that fret (0: none).
	var all := 0.0
	var open := 0.0
	for c in chords:
		var d := float(c.get("d", 1.0))
		all += d
		if root_of(c) >= 0 and is_open(root_of(c) - capo, suffix_of(c)):
			open += d
	return open / all if all > 0.0 else 0.0


static func best_capo(chords: Array) -> int:
	## The fret that makes the most of the song open chords, the lowest if several do; 0 when no
	## capo is clearly better than none.
	var best := 0
	var share := open_share(chords, 0) + 0.1
	for fret in range(1, HIGHEST_CAPO + 1):
		var with := open_share(chords, fret)
		if with > share + 0.001:
			share = with
			best = fret
	return best


static func capo_tuning(fret: int) -> Dictionary:
	## Standard tuning with a capo: the strings sound higher, but keep their names and shapes.
	return {"id": "capo:%d" % fret, "name": Words.t("Capo %d") % fret, "capo": fret, "named": STANDARD, "low_extra": 0,
		"strings": STANDARD.map(func(m): return m + fret), "max_fret": 22 - fret}


static func capo_of(tuning_id: String) -> int:
	return clampi(int(tuning_id.trim_prefix("capo:")), 0, HIGHEST_CAPO) if tuning_id.begins_with("capo:") else 0


static func barre(root_pc: int, intervals: Array, strings: Array) -> Array:
	## A barre shape (root on the low E or A string), checked against the actual tuning:
	## if the shape doesn't make the chord there, a root-fifth shape on the two lowest strings.
	const E_SHAPES := {"": [0, 2, 2, 1, 0, 0], "m": [0, 2, 2, 0, 0, 0], "7": [0, 2, 0, 1, 0, 0],
		"maj7": [0, 2, 1, 1, 0, 0], "m7": [0, 2, 0, 0, 0, 0], "sus4": [0, 2, 2, 2, 0, 0], "5": [0, 2, 2, null, null, null]}
	const A_SHAPES := {"": [null, 0, 2, 2, 2, 0], "m": [null, 0, 2, 2, 1, 0], "7": [null, 0, 2, 0, 2, 0],
		"maj7": [null, 0, 2, 1, 2, 0], "m7": [null, 0, 2, 0, 1, 0], "sus4": [null, 0, 2, 2, 3, 0],
		"sus2": [null, 0, 2, 2, 0, 0], "5": [null, 0, 2, 2, null, null], "dim": [null, 0, 1, 2, 1, null]}
	var wanted := {}
	for i in intervals:
		wanted[(root_pc + int(i)) % 12] = true
	var suffix := ""
	for q in QUALITIES:
		if q[2] == intervals:
			suffix = q[0]
	var options := []
	if strings.size() >= 6:
		for spec in [[E_SHAPES, 0], [A_SHAPES, 1]]:
			if spec[0].has(suffix):
				var base := posmod(root_pc - int(strings[spec[1]]), 12)
				var frets := []
				var ok := true
				for s in 6:
					var rel = spec[0][suffix][s]
					if rel == null:
						frets.append(null)
					else:
						frets.append(base + int(rel))
						if not wanted.has((int(strings[s]) + base + int(rel)) % 12):
							ok = false
				if ok:
					options.append([base, frets])
	if not options.is_empty():
		options.sort_custom(func(a, b): return a[0] < b[0])
		return options[0][1]
	var frets := []
	for s in strings.size():
		frets.append(null)
	frets[0] = posmod(root_pc - int(strings[0]), 12)
	if strings.size() > 1:
		frets[1] = posmod(root_pc + 7 - int(strings[1]), 12)
	return frets
