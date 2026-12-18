## The keys part on a pad controller's 8x8 grid (Launchpad and similar): pitch rises
## one semitone to the right and a fourth (5 semitones) per row up, like the
## Launchpad's own chromatic Note layout and a bass guitar's strings, so a scale or
## chord shape looks the same wherever it's played. Each note's pad is chosen like a
## fret (Fretting, treating rows as strings), so the hand moves as little as possible;
## any pad that sounds the right note counts.
extends RefCounted

const Instruments := preload("res://scripts/instruments.gd")
const Songs := preload("res://scripts/songs.gd")
const Targets := preload("res://scripts/targets.gd")
const Fretting := preload("res://scripts/fretting.gd")

const SIZE := 8
const ROW_STEP := 5
const SPAN := (SIZE - 1) + ROW_STEP * (SIZE - 1)  ## semitones from the bottom-left pad to the top-right


static func available(song: Dictionary) -> bool:
	return not Songs.track(song, "keys").is_empty()


static func pitch_at(base: int, cell: Vector2i) -> int:
	return base + ROW_STEP * cell.y + cell.x


static func base_for(song: Dictionary) -> int:
	## The bottom-left pad's note: a C, chosen so the middle of the part fits the grid.
	var pitches := []
	var track := Songs.track(song, "keys")
	for n in track.get("notes", []):
		pitches.append(int(n["midi"]))
	if pitches.is_empty():
		for c in track.get("chords", []):
			for m in c.get("midi", []):
				pitches.append(int(m))
	if pitches.is_empty():
		return 48
	pitches.sort()
	var low: int = pitches[int(pitches.size() * 0.05)]
	var high: int = pitches[mini(pitches.size() - 1, int(pitches.size() * 0.95))]
	var base := 12 * floori(low / 12.0)
	if high > base + SPAN and low - 12 * floori(low / 12.0) >= 7:
		base += 5  # an F: a part that only just doesn't fit gains half an octave at the top
	return clampi(base, 24, 72)


static func color_for(midi: int) -> String:
	## Cs stand out (as on the Launchpad's own Note layout); white keys dim, black keys dimmer.
	var pc := posmod(midi, 12)
	if pc == 0:
		return "ff9f43"
	return "3f6fd8" if pc in [2, 4, 5, 7, 9, 11] else "23305c"


static func kit(song: Dictionary, flats: bool) -> Dictionary:
	## A pad kit (the shape the play screen and the lights already know) with one sound per
	## note on the grid; "pad" is the lowest pad that plays it. "by_cell" lists every pad.
	var base := base_for(song)
	var sounds := []
	var seen := {}
	var by_cell := {}
	for row in SIZE:
		for col in SIZE:
			var m := pitch_at(base, Vector2i(col, row))
			by_cell["%d,%d" % [col, row]] = "n%d" % m
			if seen.has(m):
				continue
			seen[m] = true
			sounds.append({"id": "n%d" % m, "midi": m, "label": Instruments.note_with_octave(m, flats),
				"pad": [row, col], "color": color_for(m)})
	return {"melodic": true, "base": base, "sounds": sounds, "by_cell": by_cell}


static func cells_for(base: int, midi: int) -> Array:
	## Every pad that plays a note (one or two on this layout).
	var out := []
	for row in SIZE:
		var col := midi - base - ROW_STEP * row
		if col >= 0 and col < SIZE:
			out.append(Vector2i(col, row))
	return out


static func place(targets: Array, base: int) -> void:
	## Choose each note's pad: chords as compact as possible, and close to where the
	## hand just was. The part first moves by whole octaves to fit the grid.
	var rows := []
	for r in SIZE:
		rows.append(base + ROW_STEP * r)
	var shift := Fretting.whole_part_shift(targets, rows, SIZE - 1)
	var hand := Vector2(3.5, 3.5)
	for t in targets:
		var pitches := []
		for p in t["parts"]:
			var m := Fretting.fit(int(p["midi"]) + shift, rows, SIZE - 1)
			if not pitches.has(m):
				pitches.append(m)
		var best: Array = []
		var best_cost := INF
		var combos := [[]]
		for m in pitches:
			var next := []
			for combo in combos:
				for cell in cells_for(base, m):
					next.append(combo + [cell])
			combos = next
		for combo in combos:
			var lo := Vector2(INF, INF)
			var hi := Vector2(-INF, -INF)
			var centre := Vector2.ZERO
			for cell in combo:
				lo = Vector2(minf(lo.x, cell.x), minf(lo.y, cell.y))
				hi = Vector2(maxf(hi.x, cell.x), maxf(hi.y, cell.y))
				centre += Vector2(cell) / combo.size()
			var cost := (hi - lo).length() + 0.35 * centre.distance_to(hand)
			if cost < best_cost:
				best_cost = cost
				best = combo
		var parts := []
		for i in pitches.size():
			var cell: Vector2i = best[i]
			parts.append({"midi": pitches[i], "string": cell.y, "fret": cell.x, "lane": "n%d" % pitches[i],
				"cell": cell, "hand": t["parts"][0].get("hand", "R")})
			hand = hand.lerp(Vector2(cell), 0.6 / pitches.size())
		if not parts.is_empty():
			t["parts"] = parts


static func build(song: Dictionary, difficulty: int) -> Dictionary:
	## Targets for the keys part on the grid. Each part keeps its note ("lane" n<midi>, which
	## any pad with that note answers) and gets the pad to light ("cell").
	var flats := Songs.uses_flats(song)
	var result := Targets.build(song, "keys", difficulty)
	var pad_kit := kit(song, flats)
	var targets: Array = result["targets"]
	place(targets, int(pad_kit["base"]))
	for t in targets:
		if t["kind"] == "note":
			t["detail"] = Instruments.note_with_octave(int(t["parts"][0]["midi"]), flats)
	return {"targets": targets, "tuning": {}, "pitches": [], "flats": flats, "pads": pad_kit}
