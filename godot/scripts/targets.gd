## Turn a chart track into the things the player must hit.
## Mirrors src/riffline/game/targets.py.
##
## A target is a Dictionary:
##   {id, t, d, kind ("note"|"chord"|"drum"|"buttons"...), parts: [{midi, string, fret, lane}],
##    label, detail, state ("pending"|"hit"|"missed"), judgement, hit_time, pressed: {}}
extends RefCounted

const Instruments := preload("res://scripts/instruments.gd")
const Songs := preload("res://scripts/songs.gd")
const Lyrics := preload("res://scripts/lyrics.gd")
const Hands := preload("res://scripts/hands.gd")
const Fretting := preload("res://scripts/fretting.gd")
const ChordShapes := preload("res://scripts/chord_shapes.gd")
const Harmony := preload("res://scripts/harmony.gd")
const Words := preload("res://scripts/words.gd")
const FiveButtons := preload("res://scripts/five_buttons.gd")

const GROUP_WINDOW := 0.035
const FRETS := 22  ## how high up the neck a note without a place may go
## Notes played with the fretting hand (no new pick attack) and bends.
const LEGATO := ["hammer", "pull", "slide"]
const TECH_WORD := {"hammer": "hammer-on", "pull": "pull-off", "slide": "slide", "bend": "bend",
	"harmonic": "natural harmonic: only touch the string"}


static func bend_size(semitones: float) -> String:
	## "½", "full", "1½"...: bends are counted in whole steps.
	var steps := semitones / 2.0
	var whole := floori(steps + 0.01)
	var half := steps - whole >= 0.25
	if whole == 0:
		return "½"
	if whole == 1 and not half:
		return "full"
	return "%d%s" % [whole, "½" if half else ""]


static func tech_mark(target: Dictionary, previous_midi := -1) -> String:
	## The mark drawn on a note: h, p, / or \ (a slide up or down), b½ / b1...
	match str(target.get("tech", "")):
		"hammer":
			return "h"
		"pull":
			return "p"
		"slide":
			return "\\" if previous_midi > int(target["parts"][0]["midi"]) else "/"
		"bend":
			var size := bend_size(float(target.get("bend", 0.0)))
			return "b" + ("1" if size == "full" else size)
		"harmonic":
			return "harm."
	return ""


static func _part(midi: int, string := -1, fret := -1, lane := "") -> Dictionary:
	return {"midi": midi, "string": string, "fret": fret, "lane": lane}


static func _target(t: float, d: float, kind: String, parts: Array, label: String, detail: String) -> Dictionary:
	return {"id": 0, "t": t, "d": d, "kind": kind, "parts": parts, "label": label, "detail": detail,
		"state": "pending", "judgement": "", "hit_time": 0.0, "pressed": {}}


static func _shape_name(chord: Dictionary, capo: int, flats: bool) -> String:
	return Instruments.pc_name(posmod(ChordShapes.root_of(chord) - capo, 12), flats) + ChordShapes.suffix_of(chord)


static func _string_word(tuning: Dictionary, s: int, flats: bool) -> String:
	return Words.t("%s string") % Instruments.string_name(tuning, s, flats)


static func _strum_times(chord: Dictionary, beats: Array, difficulty: int) -> Array:
	if difficulty <= 1 or beats.is_empty():
		return [float(chord["t"])]
	var out := [float(chord["t"])]
	var every := 2 if difficulty == 2 else 1
	var i := 0
	for b in beats:
		if b > chord["t"] + 0.05 and b < chord["t"] + chord["d"] - 0.05:
			i += 1
			if i % every == 0:
				out.append(float(b))
	return out


static func _knows_tunings(note: Dictionary, edited: bool) -> bool:
	## Whether the note has places in other tunings (from the analyser) that still hold: not if it was added in the
	## chart editor, or had its pitch corrected there (which once left the old places behind).
	if not note.has("alt"):
		return false
	for id in note["alt"] if edited else {}:
		var pos = note["alt"][id]
		if pos != null and posmod(int(pos[2]) - int(note["midi"]), 12) != 0:
			return false
	return true


static func _bass_position(midi: int, tuning: Dictionary) -> Dictionary:
	for fret in range(0, 13):
		for s in tuning["strings"].size():
			var open_pitch: int = tuning["strings"][s]
			if posmod(open_pitch + fret - midi, 12) == 0:
				return _part(open_pitch + fret, s, fret)
	return _part(midi)


static func build(song: Dictionary, play_as: String, difficulty: int, keyboard := Vector2i(-1, -1),
		tuning_id := "", hand := "") -> Dictionary:
	## Returns {targets: Array, tuning: Dictionary, pitches: Array, flats: bool}.
	## tuning_id: one of the track's alternative tunings to play in instead of the
	## recorded one; notes and chord shapes come from the chart's "alt" entries.
	## tuning_id "capo:3": standard tuning with a capo there, in open shapes where there are any.
	## tuning_id "own": the part re-placed on the player's own guitar or bass (a 7-string,
	## a ukulele, a 5-string bass...; Instruments.player_tuning), or put on a game controller's five buttons.
	## tuning_id "buttons": on those, whatever the player's own is (band mode has both kinds of players).
	## Vocals: tuning_id "voice:harmony" (or above, below) is another voice than the tune (harmony.gd);
	## the result then has "other", the notes of the voice beside it.
	## Keys: every part gets a "hand" ("L"/"R"); hand "L" or "R" keeps that hand's notes only.
	var flats := Songs.uses_flats(song)
	if play_as == "pads" and song["chart"].has("pads"):
		return _pad_targets(song["chart"]["pads"], difficulty, flats)
	var track := Songs.track(song, play_as)
	var out := []
	if track.is_empty():
		return {"targets": out, "tuning": {}, "pitches": [], "flats": flats}

	if track["instrument"] == "vocals":
		return _vocal_targets(track, flats, song, Harmony.voice_of(tuning_id))

	if track["instrument"] == "drums":
		var notes: Array = track["notes"].duplicate()
		notes.sort_custom(func(a, b): return a["t"] < b["t"])
		var seen := {}
		for n in notes:
			if int(n.get("diff", 1)) > difficulty:
				continue
			var lane := Instruments.lane_of_piece(n["piece"])
			var key := "%d:%s" % [roundi(n["t"] * 50.0), lane]
			if seen.has(key):
				continue
			seen[key] = true
			var label: String = Instruments.drum_name(lane)
			var open: bool = n["piece"] == "hihat-open"  # any hi-hat hit counts: many kits have no pedal
			if open:
				label = Words.t("Open hi-hat")
			var target := _target(n["t"], 0.0, "drum", [_part(int(n["midi"]), -1, -1, lane)], label, label)
			if open:
				target["open"] = true
			out.append(target)
		_number(out)
		return {"targets": out, "tuning": {}, "pitches": [], "flats": flats}

	var instrument: String = track["instrument"]
	var fretted := instrument == "guitar" or instrument == "bass"
	var own := {}
	if fretted and tuning_id in ["own", "buttons"]:
		own = Instruments.player_tuning(instrument, "buttons" if tuning_id == "buttons" else "")
		tuning_id = ""
	var buttons := own
	if own.get("buttons", false):  # made from the part as it was recorded
		own = {}
	var tuning: Dictionary = {}
	if fretted:
		tuning = track.get("tuning", Instruments.DEFAULT_TUNINGS[instrument])
	var capo := ChordShapes.capo_of(tuning_id) if instrument == "guitar" else 0
	if capo > 0:
		tuning = ChordShapes.capo_tuning(capo)
		tuning_id = ""
		if not track.get("notes", []).is_empty():  # a written-out part is re-fretted above the capo
			own = tuning
	var alt_id := ""
	if fretted and tuning_id != "" and tuning_id != tuning.get("id", ""):
		for alt in tuning.get("alternatives", []):
			if alt["id"] == tuning_id:
				tuning = alt
				alt_id = tuning_id
	var chords: Array = track.get("chords", [])

	var notes := []
	var edited: bool = song["chart"].get("analysis", {}).get("edited", false)
	var unplaced := []  # put there or changed in the chart editor: no place yet in the tuning chosen
	for n in track.get("notes", []):
		if int(n.get("diff", 1)) > difficulty:
			continue
		if n.get("tech", "") == "harmonic" and (alt_id != "" or not own.is_empty()):  # on other strings: a note like any other
			n = n.duplicate()
			n.erase("tech")
		if alt_id != "" and not _knows_tunings(n, edited):
			n = n.duplicate()
			unplaced.append(n)
		elif alt_id != "":
			var pos = n["alt"].get(alt_id)
			if pos == null:
				continue
			n = n.duplicate()
			n["string"] = int(pos[0])
			n["fret"] = int(pos[1])
			n["midi"] = int(pos[2])
		notes.append(n)
	if not unplaced.is_empty():
		unplaced.sort_custom(func(a, b): return a["t"] < b["t"])
		for n in Fretting.place(unplaced, tuning["strings"], FRETS):
			notes.erase(n)
	if not notes.is_empty():
		notes.sort_custom(func(a, b): return a["t"] < b["t"] or (a["t"] == b["t"] and a["midi"] < b["midi"]))
		var i := 0
		while i < notes.size():
			var group := [notes[i]]
			while i + group.size() < notes.size() and notes[i + group.size()]["t"] - notes[i]["t"] <= GROUP_WINDOW:
				group.append(notes[i + group.size()])
			i += group.size()
			if not fretted:
				for n in group:
					var name := Instruments.pc_name(int(n["midi"]), flats)
					out.append(_target(n["t"], n["d"], "note", [_part(int(n["midi"]))], name,
						Instruments.note_with_octave(int(n["midi"]), flats)))
				continue
			if alt_id != "":  # chosen for the recording's tuning: in another one, two notes can land on a string
				var strings := {}
				group = group.filter(func(n):
					var free: bool = not strings.has(n["string"])
					strings[n["string"]] = true
					return free)
			var parts := []
			for n in group:
				parts.append(_part(int(n["midi"]), int(n.get("string", -1)), int(n.get("fret", -1))))
			var first: Dictionary = group[0]
			if group.size() == 1:
				var detail := Instruments.pc_name(int(first["midi"]), flats)
				if first.has("string"):
					detail = Words.t("%s, fret %d") % [_string_word(tuning, int(first["string"]), flats), int(first["fret"])]
				var single := _target(first["t"], first["d"], "note", parts, Instruments.pc_name(int(first["midi"]), flats), detail)
				if first.has("tech"):
					single["tech"] = str(first["tech"])
					single["bend"] = float(first.get("bend", 0.0))
					var how: String = Words.t(TECH_WORD.get(single["tech"], single["tech"]))
					if single["tech"] == "bend":
						how += " " + bend_size(single["bend"])
					single["detail"] += " (%s)" % how
				out.append(single)
			else:
				var chord_name := ""
				for c in chords:
					if c["t"] <= first["t"] + 0.05 and first["t"] + 0.05 < c["t"] + c["d"]:
						chord_name = c["name"] if capo == 0 else _shape_name(c, capo, flats)
						break
				if chord_name.is_empty():
					var names := []
					for n in group:
						names.append(Instruments.pc_name(int(n["midi"]), flats))
					chord_name = "+".join(names)
				var longest := 0.0
				for n in group:
					longest = maxf(longest, n["d"])
				out.append(_target(first["t"], longest, "chord", parts, chord_name, Words.t("%s chord") % chord_name))
	var strums := Songs.strummed(track, difficulty)
	if not strums.is_empty():
		var beats: Array = song["chart"]["tempo"]["beats"]
		var taken := out.map(func(t): return float(t["t"]))  # a note there is played instead of the strum
		for chord in strums:
			if int(chord.get("diff", 1)) > difficulty:
				continue
			var parts := []
			var frets = chord.get("frets")
			if alt_id != "":
				frets = chord["alt"].get(alt_id, {}).get("frets") if chord.has("alt") else ChordShapes.on_strings(chord, tuning["strings"])
			if capo > 0:
				frets = ChordShapes.shape(ChordShapes.root_of(chord) - capo, ChordShapes.suffix_of(chord))
			if instrument == "guitar" and frets:
				for s in frets.size():
					var f = frets[s]
					if f != null:
						parts.append(_part(int(tuning["strings"][s]) + int(f), s, int(f)))
			elif instrument == "bass":
				var root: int = int(chord["midi"][0]) if chord.get("midi") else 40
				parts.append(_bass_position(root, tuning))
			else:
				var midi: Array = chord.get("midi", [])
				var chosen := midi.slice(1) if difficulty <= 1 else midi
				for m in chosen:
					parts.append(_part(int(m)))
			if parts.is_empty():
				continue
			var name: String = chord["name"]
			var about := Words.t("%s chord") % name
			if capo > 0:  # players think in the shape their fingers make
				name = _shape_name(chord, capo, flats)
				about = Words.t("%s shape (sounds %s)") % [name, chord["name"]]
			for t in _strum_times(chord, beats, difficulty):
				var after: int = taken.bsearch(t)
				if (after < taken.size() and taken[after] - t < 0.05) or (after > 0 and t - taken[after - 1] < 0.05):
					continue
				if parts.size() > 1:
					out.append(_target(t, minf(chord["d"], 0.5), "chord", parts.duplicate(true), name, about))
				else:
					var p: Dictionary = parts[0]
					var detail := name
					if p["string"] >= 0:
						detail = Words.t("%s, fret %d") % [_string_word(tuning, p["string"], flats), p["fret"]]
					out.append(_target(t, minf(chord["d"], 0.5), "note", parts.duplicate(true), name, detail))

	out.sort_custom(func(a, b): return a["t"] < b["t"])
	_number(out)
	if not own.is_empty():
		Fretting.refret(out, own["strings"], int(own["max_fret"]), own.get("by_tone", false))
		tuning = own
		for t in out:
			if t["kind"] == "note" and t["parts"].size() == 1 and t["parts"][0]["string"] >= 0:
				var p: Dictionary = t["parts"][0]
				t["detail"] = Words.t("%s, fret %d") % [_string_word(own, p["string"], flats), p["fret"]]
	var previous := -1
	for t in out:  # the mark each technique gets on the highway
		if t.has("tech"):
			t["mark"] = tech_mark(t, previous)
		previous = int(t["parts"][0]["midi"]) if not t["parts"].is_empty() else -1
	if instrument == "keys" and keyboard.x >= 0:
		_fit_keys(out, keyboard, flats)
	if instrument == "keys":
		Hands.assign(out)
		if hand in ["L", "R"]:
			out = Hands.only(out, hand)
			for t in out:
				if t["kind"] == "chord" and t["parts"].size() == 1:
					t["kind"] = "note"
					t["detail"] = "%s (%s)" % [Instruments.note_with_octave(int(t["parts"][0]["midi"]), flats), t["label"]]
			_number(out)
	if buttons.get("buttons", false):
		out = FiveButtons.build(out, difficulty)
		tuning = buttons
	var pitches := []
	for t in out:
		for p in t["parts"]:
			pitches.append(p["midi"])
	return {"targets": out, "tuning": tuning, "pitches": pitches, "flats": flats}


static func pad_cell(sound: Dictionary) -> Vector2i:
	## A kit sound's pad as (column, row from the bottom).
	return Vector2i(int(sound["pad"][1]), int(sound["pad"][0]))


static func _pad_targets(kit: Dictionary, difficulty: int, flats: bool) -> Dictionary:
	## The song's own pad kit: presses within GROUP_WINDOW of each other are one combination.
	var sounds := {}
	for s in kit.get("sounds", []):
		sounds[s["id"]] = s
	var events: Array = kit.get("notes", []).filter(
		func(e): return int(e.get("diff", 1)) <= difficulty and sounds.has(e["pad"]))
	events.sort_custom(func(a, b): return a["t"] < b["t"])
	var out := []
	var i := 0
	while i < events.size():
		var j := i
		var parts := []
		var labels := []
		var seen := {}
		while j < events.size() and float(events[j]["t"]) - float(events[i]["t"]) <= GROUP_WINDOW:
			var id: String = events[j]["pad"]
			if not seen.has(id):
				seen[id] = true
				parts.append(_part(Instruments.drum_layout_note(pad_cell(sounds[id])), -1, -1, id))
				labels.append(Songs.pad_label(sounds[id]))
			j += 1
		var label := " + ".join(labels)
		out.append(_target(float(events[i]["t"]), 0.0, "pad", parts, label, label))
		i = j
	_number(out)
	return {"targets": out, "tuning": {}, "pitches": [], "flats": flats, "pads": kit}


static func _vocal_targets(track: Dictionary, flats: bool, song := {}, voice := "tune") -> Dictionary:
	## Sung notes and rapped syllables: every one at every difficulty (easier levels forgive pitch
	## and timing instead of dropping notes). Each carries the words on it, and what's been heard:
	## how long it's been sung in tune ("sung"), or sounding ("voiced") for a rapped one.
	var words: Array = track.get("lyrics", [])
	var out := []
	var lo := 127
	var hi := 0
	var voices: Dictionary = Harmony.notes_for(song, voice) if not song.is_empty() else {"mine": track.get("notes", []), "other": []}
	for n in voices["mine"]:
		lo = mini(lo, int(n["midi"]))
		hi = maxi(hi, int(n["midi"]))
		var target := _target(float(n["t"]), float(n["d"]), "sung", [_part(int(n["midi"]))],
			Instruments.note_with_octave(int(n["midi"]), flats), _words_on(words, n))
		target["sung"] = 0.0
		for how in ["vib", "from", "to"]:  # drawn, not scored
			if n.has(how):
				target[how] = float(n[how])
		out.append(target)
	var middle := roundi((lo + hi) / 2.0) if lo <= hi else 63  # rap has no pitch: drawn mid-track
	var spoken: Array = track.get("spoken", [])
	for i in spoken.size():
		var n: Dictionary = spoken[i]
		var part := _part(middle)
		part["spoken"] = true
		var target := _target(float(n["t"]), float(n["d"]), "spoken", [part], "",
			_words_on(words, {"t": n["t"], "d": _until_next(spoken, i)}))
		target["voiced"] = 0.0
		out.append(target)
	out.sort_custom(func(a, b): return a["t"] < b["t"])
	_number(out)
	return {"targets": out, "tuning": {}, "pitches": [], "flats": flats, "other": voices["other"], "voice": voice}


static func _until_next(spoken: Array, i: int) -> float:
	## How long a rapped syllable's words can start in: up to the next syllable, or a second.
	var gap := float(spoken[i + 1]["t"]) - float(spoken[i]["t"]) if i + 1 < spoken.size() else 1.0
	return clampf(gap - 0.03, 0.05, 1.0)


static func _words_on(words: Array, note: Dictionary) -> String:
	var t0 := float(note["t"])
	var t1 := t0 + float(note["d"])
	return Lyrics.line(words.filter(func(w): return float(w["t"]) >= t0 - 0.05 and float(w["t"]) < t1 - 0.02)
		.map(func(w): return str(w["text"])))  # (Japanese and Chinese without spaces)


static func _number(targets: Array) -> void:
	for i in targets.size():
		targets[i]["id"] = i


static func _fit_keys(targets: Array, keyboard: Vector2i, flats: bool) -> void:
	# (Parts are rebuilt here, so hands are assigned afterwards.)
	## Shift the whole part by the octave that suits this keyboard, then fit each
	## chord or note that still runs off either end.
	var all := []
	for t in targets:
		for p in t["parts"]:
			all.append(p["midi"])
	var shift := 12 * Instruments.best_octave_shift(all, keyboard.x, keyboard.y)
	for t in targets:
		var shifted := []
		for p in t["parts"]:
			shifted.append(p["midi"] + shift)
		var fitted := Instruments.fit_to_keyboard(shifted, keyboard.x, keyboard.y)
		var parts := []
		for m in fitted:
			parts.append(_part(m))
		t["parts"] = parts
		if t["kind"] == "note":
			t["detail"] = Instruments.note_with_octave(fitted[0], flats)
