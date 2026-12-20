## A song's chart as a Standard MIDI File (format 1), to open in a DAW, notation software
## or another game: one track per part, on General MIDI channels and sounds, with the
## song's own tempo map (a tempo change on every beat), so the notes sit exactly where
## they're played in the recording and still line up with the DAW's bars and beats.
##
## Track 1 holds the tempo map, time signature, key signature and section markers. Chords
## are written as notes (when a part has no single notes) and always as text events with
## the chord's name. Lyrics go in only when asked for, as for a song pack.
extends RefCounted

const Songs := preload("res://scripts/songs.gd")
const Words := preload("res://scripts/words.gd")

const PPQ := 480
const PARTS := ["bass", "guitar", "keys", "drums", "vocals"]
const CHANNEL := {"bass": 0, "guitar": 1, "keys": 2, "vocals": 3, "drums": 9}
## General MIDI programs (0-based): finger bass, clean electric / steel acoustic, piano, voice oohs.
const PROGRAM := {"bass": 33, "guitar": 27, "keys": 0, "vocals": 53}
const NAME := {"bass": "Bass", "guitar": "Guitar", "keys": "Keys", "drums": "Drums", "vocals": "Vocals"}
## Major keys' sharps (+) or flats (-), by tonic pitch class.
const KEY_SF := {0: 0, 7: 1, 2: 2, 9: 3, 4: 4, 11: 5, 6: 6, 1: -5, 8: -4, 3: -3, 10: -2, 5: -1}
const PC := {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


static func save(chart: Dictionary, path: String, include_lyrics := false) -> String:
	## Writes the file; returns "" or what went wrong.
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return Words.t("Couldn't write %s (%s).") % [path.get_file(), error_string(FileAccess.get_open_error())]
	f.store_buffer(build(chart, include_lyrics))
	f.close()
	return ""


static func build(chart: Dictionary, include_lyrics := false) -> PackedByteArray:
	var clock := TickMap.new(chart.get("tempo", {}))
	var tracks: Array = [conductor(chart, clock)]
	for part in PARTS:
		var track: Dictionary = chart.get("tracks", {}).get(part, {})
		if track.get("notes", []).is_empty() and track.get("chords", []).is_empty():
			continue
		tracks.append(_part(part, track, clock, include_lyrics))
	return file(tracks)


static func file(tracks: Array) -> PackedByteArray:
	## `tracks`: lists of [tick, order at that tick, bytes].
	var out := PackedByteArray()
	out.append_array("MThd".to_ascii_buffer())
	out.append_array(_u32(6))
	out.append_array(_u16(1))
	out.append_array(_u16(tracks.size()))
	out.append_array(_u16(PPQ))
	for events in tracks:
		out.append_array(_chunk(events))
	return out


class TickMap:
	## Song seconds -> ticks along the song's beats. Tick 0 is the song's start, so the recording
	## lines up at zero in a DAW; the time before the first beat is filled with whole lead-in
	## beats (about the first beat's length), enough that the first downbeat starts a bar.
	var beats: Array = []
	var lead := 0  ## beats before the song's first beat
	var pre := 0.5  ## a lead-in beat's length
	var first := 0.5  ## the first beat's length
	var last := 0.5
	var per_bar := 4
	var downs: Array = []  ## the song's downbeats (seconds)

	func _init(tempo: Dictionary) -> void:
		beats = tempo.get("beats", []).duplicate()
		downs = tempo.get("downbeats", []).duplicate()
		per_bar = maxi(1, int(tempo.get("beatsPerBar", 4)))
		if beats.size() < 2:
			beats = []
			var bpm := float(tempo.get("bpm", 120.0))
			first = 60.0 / (bpm if bpm > 0.0 else 120.0)
			last = first
			pre = first
			return
		first = float(beats[1]) - float(beats[0])
		last = float(beats[-1]) - float(beats[-2])
		# (Any time before the first beat needs a lead-in, or everything would start that much early.)
		lead = maxi(1, roundi(float(beats[0]) / first)) if float(beats[0]) > 0.01 else 0
		var downs: Array = tempo.get("downbeats", [])
		var down_index := 0
		if not downs.is_empty():
			var best := INF
			for i in beats.size():
				if absf(float(beats[i]) - float(downs[0])) < best:
					best = absf(float(beats[i]) - float(downs[0]))
					down_index = i
		while (lead + down_index) % per_bar != 0:
			lead += 1
		pre = float(beats[0]) / lead if lead > 0 else first

	func beat_of(t: float) -> float:
		## The (fractional) beat number of a song time, counting tick 0 as beat 0.
		if beats.is_empty():
			return t / first
		if t <= float(beats[0]):
			return t / pre if lead > 0 else (t - float(beats[0])) / first
		if t >= float(beats[-1]):
			return lead + beats.size() - 1 + (t - float(beats[-1])) / last
		var lo := 0
		var hi := beats.size() - 1
		while hi - lo > 1:
			var mid := (lo + hi) / 2
			if float(beats[mid]) <= t:
				lo = mid
			else:
				hi = mid
		return lead + lo + (t - float(beats[lo])) / (float(beats[lo + 1]) - float(beats[lo]))

	func tick(t: float) -> int:
		return maxi(0, roundi(beat_of(t) * PPQ))

	func bars(end_time: float) -> Array:
		## [first beat, beats] of every bar from tick 0 to the song's end: bars of per_bar
		## up to the first downbeat (a short pickup first if they don't divide), then the
		## song's own bars from its downbeats (a stretch where downbeats were missed is cut
		## into per_bar bars), then per_bar again.
		var starts := []
		for d in downs:
			var b := roundi(beat_of(float(d)))
			if b >= 0 and (starts.is_empty() or b > starts[-1]):
				starts.append(b)
		var end_beat := maxi(1, ceili(beat_of(end_time) - 0.01))
		if starts.is_empty():
			starts = [0]
		var out := []
		var pickup: int = starts[0] % per_bar
		if pickup > 0:
			out.append([0, pickup])
		for b in range(pickup, starts[0], per_bar):
			out.append([b, per_bar])
		for i in starts.size():
			var a: int = starts[i]
			var stop: int = starts[i + 1] if i + 1 < starts.size() else maxi(end_beat, a + 1)
			if i + 1 == starts.size():  # after the last downbeat: whole bars to the end
				while a < stop:
					out.append([a, per_bar])
					a += per_bar
				break
			var length := stop - a
			if length > 7:  # missed downbeats: bars of per_bar, and what's left
				while stop - a > 7:
					out.append([a, per_bar])
					a += per_bar
				length = stop - a
			if length == 1 and not out.is_empty():
				out[-1][1] += 1  # a stray downbeat a beat after another: one longer bar, not a 1/4 bar
			elif length > 0:
				out.append([a, length])
		return out

	func tempos() -> Array:
		## [tick, microseconds per quarter note] for each beat whose length changes.
		var out := [[0, maxi(1, roundi((pre if lead > 0 else first) * 1e6))]]
		for i in maxi(0, beats.size() - 1):
			var mpq := roundi((float(beats[i + 1]) - float(beats[i])) * 1e6)
			if mpq != out[-1][1]:
				out.append([(lead + i) * PPQ, mpq])
		if beats.size() >= 2 and roundi(last * 1e6) != out[-1][1]:
			out.append([(lead + beats.size() - 1) * PPQ, roundi(last * 1e6)])
		return out


static func conductor(chart: Dictionary, clock: TickMap) -> Array:
	## [tick, order, bytes]: the tempo map, time and key signatures, and section markers.
	var events := []
	var title: String = chart.get("song", {}).get("title", "")
	events.append([0, 0, _meta(0x03, title.to_utf8_buffer())])
	var meter := -1  # a time signature wherever the bar length changes
	for bar in clock.bars(float(chart.get("song", {}).get("durationSec", 0.0))):
		if int(bar[1]) != meter:
			meter = int(bar[1])
			events.append([int(bar[0]) * PPQ, 1, _meta(0x58, PackedByteArray([meter, 2, 24, 8]))])
	var key: Dictionary = chart.get("key", {})
	if key.has("tonic"):
		var minor: bool = key.get("mode", "major") == "minor"
		var name: String = key["tonic"]
		var pc: int = (PC.get(name.left(1), 0) + (1 if "#" in name else 0) - (1 if name.length() > 1 and name[1] == "b" else 0) + 12) % 12
		var sf: int = KEY_SF[(pc + (3 if minor else 0)) % 12]
		if sf == 6 and "b" in name:
			sf = -6
		events.append([0, 1, _meta(0x59, PackedByteArray([sf & 0xFF, 1 if minor else 0]))])
	for tempo in clock.tempos():
		events.append([tempo[0], 2, _meta(0x51, PackedByteArray([(tempo[1] >> 16) & 0xFF, (tempo[1] >> 8) & 0xFF, tempo[1] & 0xFF]))])
	for section in chart.get("sections", []):
		events.append([clock.tick(float(section["start"])), 3, _meta(0x06, str(section["name"]).to_utf8_buffer())])
	return events


static func part_start(part: String, acoustic := false) -> Array:
	## A track's name and sound.
	var events := [[0, 0, _meta(0x03, NAME[part].to_utf8_buffer())]]
	if PROGRAM.has(part):
		events.append([0, 1, PackedByteArray([0xC0 | int(CHANNEL[part]), 25 if part == "guitar" and acoustic else PROGRAM[part]])])
	return events


static func _part(part: String, track: Dictionary, clock: TickMap, include_lyrics: bool) -> Array:
	var events := part_start(part, str(track.get("instrument", "")).contains("acoustic"))
	var notes := []  # [start s, end s, midi, velocity 1..127]
	for n in track.get("notes", []):
		var end := float(n["t"]) + (float(n["d"]) if n.has("d") else 0.1)
		notes.append([float(n["t"]), end, int(n["midi"]), _velocity(n)])
	for c in track.get("chords", []):
		events.append([clock.tick(float(c["t"])), 2, _meta(0x01, str(c.get("name", "")).to_utf8_buffer())])
	for c in Songs.strummed(track):
		for m in c.get("midi", []):
			notes.append([float(c["t"]), float(c["t"]) + float(c["d"]), int(m), _velocity(c)])
	if part == "vocals" and include_lyrics:
		for w in track.get("lyrics", []):
			events.append([clock.tick(float(w["t"])), 2, _meta(0x05, str(w["text"]).to_utf8_buffer())])
	events.append_array(note_events(notes, CHANNEL[part], clock))
	return events


static func note_events(notes: Array, ch: int, clock: TickMap) -> Array:
	## `notes`: [start s, end s, midi, velocity 1..127]. A note ends before the next one of the same
	## pitch starts (or that one would be cut off).
	var events := []
	notes.sort_custom(func(a, b): return a[0] < b[0])
	var next_start := {}
	for i in range(notes.size() - 1, -1, -1):
		var n: Array = notes[i]
		var start := clock.tick(n[0])
		var end := clock.tick(n[1])
		if next_start.has(n[2]):
			end = mini(end, next_start[n[2]])
		end = maxi(end, start + 1)
		next_start[n[2]] = start
		events.append([start, 5, PackedByteArray([0x90 | ch, clampi(n[2], 0, 127), n[3]])])
		events.append([end, 4, PackedByteArray([0x80 | ch, clampi(n[2], 0, 127), 0])])  # offs before ons at a tick
	return events


static func _velocity(n: Dictionary) -> int:
	return clampi(roundi(float(n.get("vel", 0.8)) * 127.0), 1, 127)


static func _chunk(events: Array) -> PackedByteArray:
	events.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	var body := PackedByteArray()
	var at := 0
	for e in events:
		body.append_array(_vlq(int(e[0]) - at))
		body.append_array(e[2])
		at = int(e[0])
	body.append_array(PackedByteArray([0x00, 0xFF, 0x2F, 0x00]))  # end of track
	var out := "MTrk".to_ascii_buffer()
	out.append_array(_u32(body.size()))
	out.append_array(body)
	return out


static func _meta(kind: int, data: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray([0xFF, kind])
	out.append_array(_vlq(data.size()))
	out.append_array(data)
	return out


static func _vlq(value: int) -> PackedByteArray:
	var bytes := [value & 0x7F]
	value >>= 7
	while value > 0:
		bytes.push_front((value & 0x7F) | 0x80)
		value >>= 7
	return PackedByteArray(bytes)


static func _u32(v: int) -> PackedByteArray:
	return PackedByteArray([(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF])


static func _u16(v: int) -> PackedByteArray:
	return PackedByteArray([(v >> 8) & 0xFF, v & 0xFF])
