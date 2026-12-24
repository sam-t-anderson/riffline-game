## Whole bars of a part at once, for the chart editor: take them out, put them somewhere else, silence them, move
## them by octaves, or write down what somebody just played.
##
## Places are counted in beats, so bars fit where they're put even when the song has sped up meanwhile. A bar's
## first note is often a hair early: it belongs to the bar it would be written in (half a sixteenth of slack).
extends RefCounted

const ChordShapes := preload("res://scripts/chord_shapes.gd")
const Fretting := preload("res://scripts/fretting.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Levels := preload("res://scripts/levels.gd")

const KINDS := ["notes", "chords", "spoken", "harmony"]  ## what a track has in time (its lyrics stay where they are)
const SHORTEST := 0.05  ## seconds: no note is written down shorter
const TOGETHER := 0.035  ## seconds: played "as it was", notes this close are one chord
const HIGHEST_FRET := 22


# ---- beats -------------------------------------------------------------------------------------------

static func beat_of(beats: Array, t: float) -> float:
	## Which beat a time is, counted from the first and with its fraction; steady before and after the known ones.
	if beats.size() < 2:
		return t * 2.0
	var i := clampi(beats.bsearch(t, false) - 1, 0, beats.size() - 2)
	return i + (t - float(beats[i])) / maxf(0.001, float(beats[i + 1]) - float(beats[i]))


static func time_of(beats: Array, beat: float) -> float:
	if beats.size() < 2:
		return beat / 2.0
	var i := clampi(floori(beat), 0, beats.size() - 2)
	return float(beats[i]) + (beat - i) * (float(beats[i + 1]) - float(beats[i]))


static func inside(beats: Array, item: Dictionary, start: float, end: float) -> bool:
	var slack := (time_of(beats, beat_of(beats, start) + 0.125) - start)
	return float(item["t"]) >= start - slack and float(item["t"]) < end - slack


# ---- whole bars ------------------------------------------------------------------------------------------

static func keep_strumming(track: Dictionary) -> void:
	## Before notes or chords change: from then on each chord says itself whether it's played (Songs.strummed), as it
	## is now. (Else a part whose last notes go would have every chord played, and one that gets its first note none.)
	if not track.get("chords", []).any(func(c): return c.has("strum")):
		var played: bool = track.get("notes", []).is_empty()
		for c in track.get("chords", []):
			c["strum"] = played


static func _cut(track: Dictionary, beats: Array, start: float, end: float) -> Array:
	## Chords that reach over either end become two, so that each is inside or outside. Returns those inside.
	var within := []
	var rest := []
	for c in track.get("chords", []):
		var from := float(c["t"])
		var to := from + float(c["d"])
		if inside(beats, c, start, end):
			if to > end + 0.1:
				var after: Dictionary = c.duplicate(true)
				after["t"] = end
				after["d"] = to - end
				rest.append(after)
				c["d"] = end - from
			within.append(c)
		elif from < start and to > start + 0.1:
			var middle: Dictionary = c.duplicate(true)
			middle["t"] = start
			middle["d"] = minf(to, end) - start
			within.append(middle)
			rest.append(middle)
			if to > end + 0.1:
				var after: Dictionary = c.duplicate(true)
				after["t"] = end
				after["d"] = to - end
				rest.append(after)
			c["d"] = start - from
	if track.has("chords"):
		track["chords"].append_array(rest)
		sort(track)
	return within


static func sort(track: Dictionary) -> void:
	for kind in KINDS:
		track.get(kind, []).sort_custom(func(a, b): return a["t"] < b["t"])


static func copy(track: Dictionary, beats: Array, start: float, end: float) -> Dictionary:
	## {"beats": how many, "items": {kind: [[beat it starts on, beats it lasts, the note], ...]}}
	track = track.duplicate(true)  # cutting chords must not change the chart
	keep_strumming(track)
	var first := beat_of(beats, start)
	var items := {}
	for kind in KINDS:
		var found: Array = _cut(track, beats, start, end) if kind == "chords" else track.get(kind, []).filter(func(n): return inside(beats, n, start, end))
		for n in found:
			var at := beat_of(beats, float(n["t"]))
			var lasts := beat_of(beats, float(n["t"]) + float(n.get("d", 0.0))) - at
			if kind == "chords":
				n["strum"] = n.get("strum", false)
			items.get_or_add(kind, []).append([at - first, lasts, n])
	return {"beats": beat_of(beats, end) - first, "items": items}


static func count(clip: Dictionary) -> int:
	var n := 0
	for kind in clip.get("items", {}):
		n += clip["items"][kind].size()
	return n


static func silence(track: Dictionary, beats: Array, start: float, end: float) -> int:
	## Nothing is played there any more. The names of the chords stay. Returns how many notes and chords went.
	keep_strumming(track)
	var gone := 0
	for c in _cut(track, beats, start, end):
		gone += int(c.get("strum", false))
		if c.has("strum"):
			c["strum"] = false
	for kind in ["notes", "spoken", "harmony"]:
		if track.has(kind):
			var kept: Array = track[kind].filter(func(n): return not inside(beats, n, start, end))
			gone += track[kind].size() - kept.size()
			track[kind] = kept
	return gone


static func paste(track: Dictionary, beats: Array, clip: Dictionary, start: float, duration: float) -> int:
	## The copied bars in place of what was there. Returns how many notes and chords came.
	var first := beat_of(beats, start)
	var end := time_of(beats, first + float(clip["beats"]))
	silence(track, beats, start, end)
	if clip["items"].has("chords"):
		for c in _cut(track, beats, start, end):
			c["old"] = true
		track["chords"] = track.get("chords", []).filter(func(c): return not c.has("old"))
	var came := 0
	for kind in clip["items"]:
		for spec in clip["items"][kind]:
			var n: Dictionary = spec[2].duplicate(true)
			var t := time_of(beats, first + float(spec[0]))
			if t >= duration:
				continue
			n["t"] = snappedf(maxf(0.0, t), 0.0001)
			if n.has("d"):
				n["d"] = snappedf(maxf(0.0, minf(duration, time_of(beats, first + float(spec[0]) + float(spec[1]))) - t), 0.0001)
			track.get_or_add(kind, []).append(n)
			came += 1
	sort(track)
	return came


static func by_octaves(track: Dictionary, beats: Array, start: float, end: float, octaves: int, strings := []) -> int:
	## Returns how many notes moved: those the instrument has that high or low.
	var moved := 0
	for kind in ["notes", "harmony"]:
		var chosen: Array = track.get(kind, []).filter(func(n): return inside(beats, n, start, end))
		var fits := func(n: Dictionary) -> bool:
			var midi := int(n["midi"]) + 12 * octaves
			return midi >= (21 if strings.is_empty() else int(strings.min())) and midi <= (108 if strings.is_empty() else int(strings.max()) + HIGHEST_FRET)
		# A chord moves whole or not at all: else a note that moves can land on a string another one is still on.
		var stuck := {}
		for n in chosen:
			if not fits.call(n):
				stuck[snappedf(float(n["t"]), 0.01)] = true
		var can := chosen.filter(func(n): return fits.call(n) and not stuck.has(snappedf(float(n["t"]), 0.01)))
		var were := can.map(func(n): return [n["midi"], n.get("string"), n.get("fret")])
		for n in can:
			n["midi"] = int(n["midi"]) + 12 * octaves
		var left := Fretting.place(can, strings, HIGHEST_FRET) if kind == "notes" and not strings.is_empty() else []
		for n in left:  # no string free for it up there: its chord stays too
			stuck[snappedf(float(n["t"]), 0.01)] = true
		for i in can.size():
			var n: Dictionary = can[i]
			if stuck.has(snappedf(float(n["t"]), 0.01)):
				n["midi"] = were[i][0]
				for k in 2:
					if were[i][k + 1] != null:
						n[["string", "fret"][k]] = were[i][k + 1]
					else:
						n.erase(["string", "fret"][k])
				continue
			moved += 1
			n.erase("alt")  # (the game finds it again in other tunings)
			if n.get("tech", "") == "harmonic":
				n.erase("tech")
	return moved


static func only_chords(track: Dictionary, beats: Array, start: float, end: float) -> int:
	## The chords written there are strummed, in place of the notes. Returns how many there are.
	keep_strumming(track)
	var chords := _cut(track, beats, start, end)
	if not chords.is_empty():
		silence(track, beats, start, end)
	for c in chords:
		c["strum"] = true
	return chords.size()


static func change_piece(track: Dictionary, beats: Array, start: float, end: float, from: String, to: String, midi: int) -> int:
	## Drums: every hit on one drum is on another instead (a ride taken for a hi-hat, say).
	var changed := 0
	for n in track.get("notes", []):
		if inside(beats, n, start, end) and Instruments.lane_of_piece(n["piece"]) == from and n["piece"] != "hihat-pedal":  # (a foot)
			n["piece"] = to
			n["midi"] = midi
			changed += 1
	return changed


# ---- from playing ------------------------------------------------------------------------------------------

static func written(played: Array, beats: Array, start: float, end: float, per_beat: int) -> Array:
	## What was played, as notes of a chart: {"t", "d", "vel" and "midi", "piece" or "chord"}. `played`: the same with
	## "end" for "d" (recorder.gd). `per_beat`: 4 moves them to the nearest sixteenth, 3 to the nearest triplet, 0 leaves
	## them where they were played.
	var out := []
	var seen := {}
	for p in played:
		var t := float(p["t"])
		var until := maxf(t + SHORTEST, float(p.get("end", t)))
		if per_beat > 0:
			var at := roundf(beat_of(beats, t) * per_beat)
			var to := maxf(at + 1.0, roundf(beat_of(beats, until) * per_beat))
			t = time_of(beats, at / per_beat)
			until = time_of(beats, to / per_beat)
			if t < start - 0.002 or t >= end - 0.002:
				continue
		elif not inside(beats, {"t": t}, start, end):
			continue
		t = snappedf(maxf(0.0, t), 0.0001)
		var what = p["piece"] if p.has("piece") else (p["chord"]["name"] if p.has("chord") else p["midi"])
		var key := "%s %.3f" % [what, t]
		if seen.has(key):  # twice on the same sixteenth: a flam, or a drum that bounced
			seen[key]["vel"] = maxf(seen[key]["vel"], p["vel"])
			continue
		var n := {"t": t, "vel": snappedf(clampf(p["vel"], 0.05, 1.0), 0.01)}
		if p.has("piece"):
			n["piece"] = p["piece"]
			n["midi"] = int(p.get("midi", 38))
		else:
			n["d"] = snappedf(maxf(SHORTEST, minf(until, end) - t), 0.0001)
			if p.has("chord"):
				n["chord"] = p["chord"]
			else:
				n["midi"] = int(p["midi"])
				if p.has("tech"):
					n["tech"] = p["tech"]
		seen[key] = n
		out.append(n)
	out.sort_custom(func(a, b): return a["t"] < b["t"])
	return out


static func write(chart: Dictionary, play_as: String, played: Array, start: float, end: float, per_beat: int, strings := []) -> int:
	## Puts what was played in place of what was there, with its difficulties chosen like any other notes'.
	var beats: Array = chart["tempo"]["beats"]
	var track: Dictionary = chart["tracks"][play_as]
	var notes := written(played, beats, start, end, per_beat)
	if notes.is_empty():
		return 0
	var count := notes.size()
	var beside: Array = track.get("harmony", [])  # another voice stays, whatever this one sings
	silence(track, beats, start, end)
	if track.has("harmony"):
		track["harmony"] = beside
	if play_as in ["guitar", "bass"]:
		var strums := notes.filter(func(n): return n.has("chord"))
		notes = notes.filter(func(n): return not n.has("chord"))
		if per_beat == 0:
			_gather(notes)
		var left := Fretting.place(notes, strings, HIGHEST_FRET)
		notes = notes.filter(func(n): return not left.has(n))  # more at once than there are strings
		if not strums.is_empty():
			_name(track, beats, strums, start, end)
		for s in strums:
			notes.append_array(_fingers(s, strings))
	if play_as == "vocals":
		for n in notes:
			n["diff"] = 1  # every sung note is in every difficulty
	else:
		Levels.choose(notes, play_as, chart["tempo"])
	track.get_or_add("notes", []).append_array(notes)
	sort(track)
	return count


static func _fingers(strum: Dictionary, strings: Array) -> Array:
	## A strum as the notes on its strings.
	var chord: Dictionary = strum["chord"]
	var frets: Array = chord["frets"] if chord.get("frets") is Array and chord["frets"].size() == strings.size() else ChordShapes.on_strings(chord, strings)
	var out := []
	for s in frets.size():
		if frets[s] != null:
			out.append({"t": strum["t"], "d": strum["d"], "vel": strum["vel"], "midi": int(strings[s]) + int(frets[s]), "string": s, "fret": int(frets[s])})
	return out


static func _name(track: Dictionary, beats: Array, strums: Array, start: float, end: float) -> void:
	## The chords that were played are the ones written above those bars.
	for c in _cut(track, beats, start, end):
		c["old"] = true
	track["chords"] = track.get("chords", []).filter(func(c): return not c.has("old"))
	var last := {}
	for s in strums:
		if not last.is_empty() and last["name"] == s["chord"]["name"]:
			continue
		if not last.is_empty():
			last["d"] = snappedf(float(s["t"]) - float(last["t"]), 0.0001)
		last = s["chord"].duplicate(true)
		last["t"] = s["t"]
		last["d"] = snappedf(end - float(s["t"]), 0.0001)
		last["strum"] = false
		track["chords"].append(last)
	sort(track)


static func _gather(notes: Array) -> void:
	for i in range(1, notes.size()):  # a strummed chord is one chord
		if float(notes[i]["t"]) - float(notes[i - 1]["t"]) < TOGETHER:
			notes[i]["t"] = notes[i - 1]["t"]
