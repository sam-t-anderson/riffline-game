## Singing in harmony: the second voice the analyser found in a song, or one made up here, a third
## above or below the tune, from the song's key and chords.
##
## Which voice a player sings is kept like a tuning: "voice:harmony", "voice:above" or "voice:below"
## (anything else is the tune).
extends RefCounted

const Songs := preload("res://scripts/songs.gd")
const ChordShapes := preload("res://scripts/chord_shapes.gd")
const Words := preload("res://scripts/words.gd")

const NAMES := {"tune": "The tune", "harmony": "The harmony", "above": "A third above", "below": "A third below"}
const MAJOR := [0, 2, 4, 5, 7, 9, 11]
const MINOR := [0, 2, 3, 5, 7, 8, 10]
const TONICS := {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


static func name_of(voice: String) -> String:
	return Words.t(NAMES[voice])


static func voice_of(id: String) -> String:
	var v := id.trim_prefix("voice:") if id.begins_with("voice:") else "tune"
	return v if NAMES.has(v) else "tune"


static func available(song: Dictionary) -> Array:
	## The voices this song can be sung in.
	var track := Songs.track(song, "vocals")
	if track.get("notes", []).is_empty():
		return ["tune"]
	return ["tune"] + (["harmony"] if not track.get("harmony", []).is_empty() else []) + ["above", "below"]


static func notes_for(song: Dictionary, voice: String) -> Dictionary:
	## {"mine": the notes to sing, "other": the voice beside it}. Where the found harmony is silent you
	## sing the tune, so there's always something to do.
	var track := Songs.track(song, "vocals")
	var tune: Array = track.get("notes", [])
	match voice:
		"harmony":
			var found: Array = track.get("harmony", [])
			if found.is_empty():
				return {"mine": tune, "other": []}
			var mine := found.duplicate()
			for n in tune:
				var shared := 0.0
				for h in found:
					shared += maxf(0.0, minf(_end(n), _end(h)) - maxf(float(n["t"]), float(h["t"])))
				if shared < 0.35 * float(n["d"]):
					mine.append(n)
			mine.sort_custom(func(a, b): return a["t"] < b["t"])
			return {"mine": _apart(mine), "other": tune}
		"above", "below":
			return {"mine": made_up(song, voice == "above"), "other": tune}
	return {"mine": tune, "other": track.get("harmony", [])}


static func _end(n: Dictionary) -> float:
	return float(n["t"]) + float(n["d"])


static func _apart(notes: Array) -> Array:
	## One voice sings one note at a time: each ends before the next begins.
	var out := []
	for n in notes:
		var note: Dictionary = n.duplicate()
		if not out.is_empty() and _end(out[-1]) > float(note["t"]) - 0.01:
			out[-1]["d"] = float(note["t"]) - 0.01 - float(out[-1]["t"])
			if out[-1]["d"] < 0.08:
				out.pop_back()
		out.append(note)
	return out


static func scale_of(key: Dictionary) -> Array:
	## The key's seven pitch classes.
	var name := str(key.get("tonic", "C"))
	var tonic: int = TONICS.get(name.left(1), 0) + name.count("#") - name.substr(1).count("b")
	return (MINOR if key.get("mode", "major") == "minor" else MAJOR).map(func(s): return posmod(tonic + s, 12))


static func _chords(song: Dictionary) -> Array:
	## [[start, end, {pitch class: true}]] from the part that has the song's chords, in order.
	for p in ["guitar", "keys"]:
		var chords: Array = Songs.track(song, p).get("chords", [])
		if chords.is_empty():
			continue
		var out := []
		for c in chords:
			var pcs := {}
			for m in c.get("midi", []):
				pcs[posmod(int(m), 12)] = true
			out.append([float(c["t"]), float(c["t"]) + float(c["d"]), pcs])
		out.sort_custom(func(a, b): return a[0] < b[0])
		return out
	return []


static func made_up(song: Dictionary, above: bool) -> Array:
	## A second voice for every note of the tune: mostly thirds in the key, a fourth or so where the
	## chord asks for it, moving when the tune moves. The whole line is chosen together (the cheapest
	## way through), so it doesn't jump about to please one note.
	var tune: Array = Songs.track(song, "vocals").get("notes", [])
	var scale := scale_of(song["chart"].get("key", {}))
	var chords := _chords(song)
	var side := 1 if above else -1
	var costs := []  # per note: [[interval, best cost so far, where it came from]]
	for i in tune.size():
		var midi := int(tune[i]["midi"])
		var middle := float(tune[i]["t"]) + minf(0.15, float(tune[i]["d"]) / 2.0)
		var chord := {}
		for c in chords:
			if c[0] <= middle and middle < c[1]:
				chord = c[2]
				break
			if c[0] > middle:
				break
		var row := []
		for size in [3, 4, 5, 6, 7, 8, 9]:
			var pc := posmod(midi + side * size, 12)
			var cost: float = {3: 0.0, 4: 0.0, 5: 1.2, 6: 4.0, 7: 2.2, 8: 1.6, 9: 1.6}[size]
			if not pc in scale and not chord.has(pc):
				cost += 6.0
			if not chord.is_empty() and not chord.has(pc):
				cost += 0.9 * clampf(float(tune[i]["d"]) / 0.4, 0.4, 1.5)  # long notes sit on the chord
			var from := -1
			if i > 0:
				var gap := float(tune[i]["t"]) - _end(tune[i - 1])
				var best := INF
				for k in costs[i - 1].size():
					var before: Array = costs[i - 1][k]
					var step := absi((midi + side * size) - (int(tune[i - 1]["midi"]) + side * int(before[0])))
					var lead := absi(midi - int(tune[i - 1]["midi"]))
					# It may move about as far as the tune does; a still tune keeps it still.
					var move := maxf(0.0, step - lead - 1.0) * 0.5 + (0.7 if lead == 0 and step > 0 else 0.0)
					if gap > 1.0:
						move *= 0.2  # a new phrase starts where it likes
					if before[1] + move < best:
						best = before[1] + move
						from = k
				cost += best
			row.append([size, cost, from])
		costs.append(row)
	var out := []
	var at := -1
	for i in range(tune.size() - 1, -1, -1):
		if at < 0:
			for k in costs[i].size():
				if at < 0 or costs[i][k][1] < costs[i][at][1]:
					at = k
		var note := {"t": tune[i]["t"], "d": tune[i]["d"], "midi": int(tune[i]["midi"]) + side * int(costs[i][at][0]),
			"vel": tune[i].get("vel", 0.8), "diff": 1}
		out.append(note)
		at = costs[i][at][2]
	out.reverse()
	return out
