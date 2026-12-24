## What a song's chart has to look like (docs/CHART_FORMAT.md), and putting one right that doesn't: one bad note isn't
## worth losing the song for. Charts come from files, and song packs from other people.
extends RefCounted

const Shape := preload("res://scripts/shape.gd")
const Fretting := preload("res://scripts/fretting.gd")

const NOTE := {"t!": 0.0, "d!": 0.0, "midi!": 0.0, "vel": 0.8, "diff": 1, "string?": 0.0, "fret?": 0.0, "alt?": {"*": [0.0]}, "tech?": "",
	"bend?": 0.0, "vib?": 0.0, "from?": 0.0, "to?": 0.0, "own?": true}
const CHORD := {"t!": 0.0, "d!": 0.0, "root!": "", "quality!": "", "name": "", "midi": [0.0], "diff": 1, "frets?": [null], "alt?": {"*": {"frets?": [null],
	"midi?": [0.0]}}, "strum?": true, "own?": true}
const TUNING := {"id!": "", "strings!": [0.0], "name": "", "capo?": 0.0, "named?": [0.0], "alternatives?": [{"id!": "", "strings!": [0.0], "name": "",
	"capo?": 0.0, "named?": [0.0]}]}
const PITCHED := {"notes": [NOTE], "chords": [CHORD], "tuning?": TUNING, "range?": [0.0], "source?": ""}
const DRUMS := {"notes": [{"t!": 0.0, "piece!": "", "vel": 0.8, "diff": 1, "midi?": 0.0, "own?": true}], "source?": ""}
const VOCALS := {"notes": [NOTE], "harmony?": [NOTE], "spoken?": [{"t!": 0.0, "d!": 0.0, "vel": 0.7}],
	"lyrics?": [{"t!": 0.0, "text!": "", "d": 0.2, "line": 0}], "voices?": 0.0, "listener?": 0.0, "lyricsSource?": "", "lyricsTimed?": false, "source?": ""}
const TRACKS := {"guitar": PITCHED, "bass": PITCHED, "keys": PITCHED, "drums": DRUMS, "vocals": VOCALS}
const DRUM_MIDI := {"kick": 36, "snare": 38, "hihat": 42, "hihat-open": 46, "hihat-pedal": 44, "tom1": 48, "tom2": 45, "tom3": 43, "crash": 49, "ride": 51}
const PADS := {"notes!": [{"t!": 0.0, "pad!": "", "diff": 1}], "sounds!": [{"id!": "", "file!": "", "pad!": [0.0], "group": "", "key": "", "label": "",
	"color": "#ffffff"}], "grid?": [0.0]}
const WHOLE := {
	"song": {"durationSec": 0.0, "title": "", "artist": "", "album": "", "sourceFile?": ""},
	"tempo": {"beats": [0.0], "downbeats": [0.0], "bpm": 120.0, "beatsPerBar": 4},
	"audio": {"stems": {"*": ""}, "mix?": "", "loudness?": {"lufs!": 0.0, "peakDb": 0.0}},
	"key": {"tonic": "C", "mode": "major", "name": "C major"},
	"reference": {"a4Hz": 440.0, "offsetCents": 0.0},
	"sections": [{"name!": "", "start!": 0.0, "end!": 0.0, "bars?": [0.0], "unsure?": [""], "confidence?": {"*": 0.0}}],
	"analysis?": {"*": null},
	"background?": {"file!": "", "kind!": ""},
	"tracks": {"*": {"*": null}}, "pads?": PADS, "levels?": 0.0}


const LONGEST := 24.0 * 3600.0  ## seconds


static func mend(chart: Variant) -> bool:
	## Puts it right, in place. False if it isn't a chart this game can use.
	if typeof(chart) != TYPE_DICTIONARY or str(chart.get("format", "riffline-chart")) != "riffline-chart":
		return false
	var version: Variant = Shape.fit(0.0, chart.get("version"))
	if version != null and version > 1.0 or Shape.fit(WHOLE, chart) == null:
		return false
	chart["format"] = "riffline-chart"
	chart["version"] = 1
	var audio: Dictionary = chart["audio"]
	for name in audio["stems"].keys():
		if not inside(audio["stems"][name]):
			audio["stems"].erase(name)
	if audio.has("mix") and not inside(audio["mix"]):
		audio.erase("mix")
	if chart.has("background") and not inside(chart["background"]["file"]):
		chart.erase("background")
	for name in chart["tracks"]:
		var track: Dictionary = chart["tracks"][name]
		if TRACKS.has(name):
			Shape.fit(TRACKS[name], track)
			track["instrument"] = name
			for kind in ["notes", "chords", "harmony", "spoken", "lyrics"]:
				if track.has(kind):
					track[kind] = _in_range(track[kind])
					_in_order(track[kind])
			if track.has("tuning") and (track["tuning"]["strings"].size() < 4 or track["tuning"]["strings"].size() > 8):
				track.erase("tuning")
			if name in ["guitar", "bass"]:
				_on_strings(track)
			if name == "drums":
				for n in track["notes"]:
					if not n.has("midi"):
						n["midi"] = DRUM_MIDI.get(n["piece"], 38)
	if chart.has("pads"):
		chart["pads"]["notes"] = _in_range(chart["pads"]["notes"])
		_in_order(chart["pads"]["notes"])
		var known := {}
		for sound in chart["pads"]["sounds"]:
			if sound["pad"].size() == 2 and inside(sound["file"]):
				known[sound["id"]] = true
		chart["pads"]["sounds"] = chart["pads"]["sounds"].filter(func(s): return known.has(s["id"]))
		chart["pads"]["notes"] = chart["pads"]["notes"].filter(func(n): return known.has(n["pad"]))
		if chart["pads"]["notes"].is_empty():
			chart.erase("pads")
	var lasts: float = chart["song"]["durationSec"]
	if lasts <= 0.0 or lasts > LONGEST:  # until the last note, then
		lasts = 0.0
		for track in chart["tracks"].values():
			for kind in ["notes", "chords"]:
				if not track.get(kind, []).is_empty():
					lasts = maxf(lasts, track[kind][-1]["t"] + 3.0)
		if lasts <= 0.0 or lasts > LONGEST:
			return false
		chart["song"]["durationSec"] = lasts
	var tempo: Dictionary = chart["tempo"]
	tempo["beats"] = _rising(tempo["beats"])
	tempo["downbeats"] = _rising(tempo["downbeats"])
	if tempo["bpm"] < 10.0 or tempo["bpm"] > 1000.0:
		tempo["bpm"] = 120.0
	if tempo["beatsPerBar"] < 1 or tempo["beatsPerBar"] > 16:
		tempo["beatsPerBar"] = 4
	if tempo["beats"].size() < 2:  # no beat to go by: an even one
		var gap: float = 60.0 / tempo["bpm"]
		for i in int(minf(lasts, 3600.0) / gap) + 2:
			tempo["beats"].append(i * gap)
		tempo["beats"] = _rising(tempo["beats"])
	return true


static func _on_strings(track: Dictionary) -> void:
	## Notes that don't say properly where they're played are given a place; chord shapes need a fret for every string.
	var strings: Array = track.get("tuning", {}).get("strings", [])
	var lost := []
	for n in track["notes"]:
		var string: float = n.get("string", -1.0)
		var fret: float = n.get("fret", -1.0)
		if string < 0 or string >= strings.size() or fret < 0 or fret > 36:
			n.erase("string")
			n.erase("fret")
			lost.append(n)
	for tuning in [track.get("tuning", {})] + track.get("tuning", {}).get("alternatives", []):
		if tuning.has("named") and tuning["named"].size() != tuning["strings"].size():
			tuning.erase("named")
	var count := {"": strings.size()}  # strings in each tuning the part can be played in
	for other in track.get("tuning", {}).get("alternatives", []):
		count[other["id"]] = other["strings"].size()
	for c in track["chords"]:
		if c.has("frets") and not _playable(c["frets"], count[""]):
			c.erase("frets")
		for id in c.get("alt", {}).keys():
			if not _playable(c["alt"][id].get("frets", []), count.get(id, -1)):
				c["alt"].erase(id)
	for n in track["notes"]:
		for id in n.get("alt", {}).keys():
			if n["alt"][id].size() != 3:
				n["alt"].erase(id)
	if not lost.is_empty() and not strings.is_empty():
		for n in Fretting.place(lost, strings, 24):
			track["notes"].erase(n)


static func _playable(frets: Array, strings: int) -> bool:
	return frets.size() == strings and frets.all(func(f): return f == null or f is float or f is int)


static func inside(file: String) -> bool:
	## Whether a file's name stays in the song's folder: a pack could name any file on the player's computer.
	return file != "" and not file.begins_with("/") and not ":" in file and not "\\" in file and not ".." in file.split("/")


static func _in_range(list: Array) -> Array:
	## Levels are 1 to 5, pitches 0 to 127, and nothing starts before the song or after a day.
	var wrong := false
	for n in list:
		if n.get("diff", 1) < 1 or n.get("diff", 1) > 5:
			n["diff"] = clampi(int(n["diff"]), 1, 5)
		wrong = wrong or not _possible(n)
	return list.filter(_possible) if wrong else list


static func _possible(n: Dictionary) -> bool:
	var midi: Variant = n.get("midi", 60)  # (a chord has several)
	return n["t"] >= -60.0 and n["t"] < LONGEST and n.get("d", 0.0) >= 0.0 and (midi is Array or midi >= 0 and midi <= 127)


static func _in_order(list: Array) -> void:
	for i in range(1, list.size()):
		if list[i]["t"] < list[i - 1]["t"]:
			list.sort_custom(func(a, b): return a["t"] < b["t"])
			return


static func _rising(times: Array) -> Array:
	## Beats one after the other, each once.
	var sorted := true
	for i in range(1, times.size()):
		if times[i] <= times[i - 1]:
			sorted = false
			break
	if sorted:
		return times
	times.sort()
	var out := []
	for t in times:
		if out.is_empty() or t > out[-1]:
			out.append(t)
	return out
