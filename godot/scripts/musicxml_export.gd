## A song's chart as MusicXML 4.0, the score format notation programs read (MuseScore,
## Sibelius, Dorico, Finale, Guitar Pro): every part on its own staff, guitar and bass
## also as tablature (string and fret from the chart), keys on a grand staff split by
## hand, drums on a percussion staff, chord symbols, section marks, the song's tempo,
## key and time signatures. Notes are placed on a sixteenth-note grid along the song's
## own beats, so the bars match the recording. Lyrics go in only when asked for.
extends RefCounted

const MidiExport := preload("res://scripts/midi_export.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Hands := preload("res://scripts/hands.gd")
const Songs := preload("res://scripts/songs.gd")
const Lyrics := preload("res://scripts/lyrics.gd")
const Words := preload("res://scripts/words.gd")

const DIV := 4  ## divisions per quarter note: a sixteenth-note grid
const PARTS := ["vocals", "guitar", "bass", "keys", "drums"]
const NAME := {"vocals": "Vocals", "guitar": "Guitar", "bass": "Bass", "keys": "Keys", "drums": "Drums"}
## Note values in sixteenths, longest first: [length, type, dotted].
const VALUES := [[16, "whole", false], [12, "half", true], [8, "half", false], [6, "quarter", true],
	[4, "quarter", false], [3, "eighth", true], [2, "eighth", false], [1, "16th", false]]
## Where each drum sits on a five-line percussion staff (display step, octave), its notehead,
## and its General MIDI note.
const DRUM_SPOT := {
	"kick": ["F", 4, "normal", 36], "snare": ["C", 5, "normal", 38], "hihat": ["G", 5, "x", 42],
	"hihat-open": ["G", 5, "circle-x", 46], "hihat-pedal": ["D", 4, "x", 44], "tom1": ["E", 5, "normal", 48],
	"tom2": ["D", 5, "normal", 45], "tom3": ["A", 4, "normal", 43], "crash": ["A", 5, "x", 49],
	"ride": ["F", 5, "x", 51],
}
const KINDS := {"": "major", "m": "minor", "7": "dominant", "maj7": "major-seventh", "m7": "minor-seventh",
	"dim": "diminished", "dim7": "diminished-seventh", "m7b5": "half-diminished", "aug": "augmented",
	"sus2": "suspended-second", "sus4": "suspended-fourth", "5": "power", "6": "major-sixth", "m6": "minor-sixth",
	"9": "dominant-ninth", "maj9": "major-ninth", "m9": "minor-ninth", "mmaj7": "major-minor"}


static func save(chart: Dictionary, path: String, include_lyrics := false) -> String:
	## Writes the file; returns "" or what went wrong.
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return Words.t("Couldn't write %s (%s).") % [path.get_file(), error_string(FileAccess.get_open_error())]
	f.store_string(build(chart, include_lyrics))
	f.close()
	return ""


static func build(chart: Dictionary, include_lyrics := false) -> String:
	var clock := MidiExport.TickMap.new(chart.get("tempo", {}))
	var info: Dictionary = chart.get("song", {})
	var bars: Array = clock.bars(float(info.get("durationSec", 0.0)))
	var flats := Songs.uses_flats({"chart": chart})
	var parts := []
	for name in PARTS:
		var track: Dictionary = chart.get("tracks", {}).get(name, {})
		if not (track.get("notes", []).is_empty() and track.get("chords", []).is_empty()):
			parts.append(name)
	var x := PackedStringArray()
	x.append('<?xml version="1.0" encoding="UTF-8" standalone="no"?>')
	x.append('<!DOCTYPE score-partwise PUBLIC "-//Recordare//DTD MusicXML 4.0 Partwise//EN" '
		+ '"http://www.musicxml.org/dtds/partwise.dtd">')
	x.append('<score-partwise version="4.0">')
	x.append("  <work><work-title>%s</work-title></work>" % _esc(str(info.get("title", ""))))
	x.append("  <identification>")
	if str(info.get("artist", "")) != "":
		x.append('    <creator type="composer">%s</creator>' % _esc(str(info["artist"])))
	x.append("    <encoding><software>Riffline</software></encoding>")
	x.append("  </identification>")
	x.append("  <part-list>")
	for i in parts.size():
		x.append('    <score-part id="P%d"><part-name>%s</part-name>' % [i + 1, NAME[parts[i]]])
		if parts[i] == "drums":
			for piece in DRUM_SPOT:
				x.append('      <score-instrument id="P%d-%s"><instrument-name>%s</instrument-name></score-instrument>'
					% [i + 1, piece, piece.capitalize()])
			for piece in DRUM_SPOT:
				x.append('      <midi-instrument id="P%d-%s"><midi-channel>10</midi-channel><midi-unpitched>%d</midi-unpitched></midi-instrument>'
					% [i + 1, piece, int(DRUM_SPOT[piece][3]) + 1])
		x.append("    </score-part>")
	x.append("  </part-list>")
	var chord_part := "guitar" if parts.has("guitar") else "keys"  # chord symbols go above one part
	for i in parts.size():
		var track: Dictionary = chart["tracks"][parts[i]]
		x.append_array(_part("P%d" % (i + 1), parts[i], track, chart, clock, bars, flats, include_lyrics,
			parts[i] == chord_part))
	x.append("</score-partwise>")
	return "\n".join(x) + "\n"


# ---- one part --------------------------------------------------------------------------------------

static func _part(id: String, name: String, track: Dictionary, chart: Dictionary, clock, bars: Array,
		flats: bool, include_lyrics: bool, with_chords: bool) -> PackedStringArray:
	var x := PackedStringArray()
	x.append('  <part id="%s">' % id)
	var tuning: Dictionary = track.get("tuning", {})
	var fretted := name in ["guitar", "bass"] and tuning.has("strings")
	var staves := 2 if fretted or name == "keys" else 1
	# Voices: [staff, voice number, events]; events are {q, len, notes: [{midi, string, fret}], lyric}.
	var voices := []
	match name:
		"keys":
			var both := _events(track, clock, name, include_lyrics)
			var left := []
			var right := []
			for e in both:
				var l: Array = e["notes"].filter(func(n): return n["hand"] == "L")
				var r: Array = e["notes"].filter(func(n): return n["hand"] != "L")
				if not l.is_empty():
					left.append({"q": e["q"], "len": e["len"], "notes": l})
				if not r.is_empty():
					right.append({"q": e["q"], "len": e["len"], "notes": r})
			voices = [[1, 1, _no_overlap(right)], [2, 5, _no_overlap(left)]]
		_:
			var events := _no_overlap(_events(track, clock, name, include_lyrics))
			voices = [[1, 1, events]]
			if fretted:
				voices.append([2, 5, events])  # the tab staff: the same notes, with string and fret
	var chords := _chord_symbols(track, chart, clock) if with_chords else []
	var sections := []
	for sec in chart.get("sections", []):
		sections.append([roundi(clock.beat_of(float(sec["start"])) * DIV), str(sec["name"])])
	var meter := -1
	for m in bars.size():
		var start: int = int(bars[m][0]) * DIV
		var length: int = int(bars[m][1]) * DIV
		x.append('    <measure number="%d">' % (m + 1))
		if m == 0 or int(bars[m][1]) != meter:
			x.append("      <attributes>")
			if m == 0:
				x.append("        <divisions>%d</divisions>" % DIV)
				x.append("        <key>%s</key>" % _key(chart))
			x.append("        <time><beats>%d</beats><beat-type>4</beat-type></time>" % int(bars[m][1]))
			if m == 0:
				if staves == 2:
					x.append("        <staves>2</staves>")
				x.append_array(_clefs(name, fretted))
				if fretted:
					x.append_array(_staff_details(tuning, 2))
			x.append("      </attributes>")
			meter = int(bars[m][1])
		if id == "P1":
			x.append_array(_directions(m, start, length, sections, clock, bars))
		for c in chords:
			if c[0] >= start and c[0] < start + length:
				x.append(_harmony(c[1], c[0] - start))
		var first := true
		for v in voices:
			if not first:
				x.append("      <backup><duration>%d</duration></backup>" % length)
			first = false
			x.append_array(_measure_voice(v[2], start, length, int(v[1]), int(v[0]) if staves == 2 else 0,
				name, fretted and int(v[0]) == 2, tuning, flats, id))
		x.append("    </measure>")
	x.append("  </part>")
	return x


static func _events(track: Dictionary, clock, name: String, include_lyrics: bool) -> Array:
	## The part as {q, len, notes} on the grid: its notes, and the chords that are strummed.
	var raw := []  # [start s, end s, {midi, string, fret, piece}]
	for n in track.get("notes", []):
		var end := float(n["t"]) + (float(n["d"]) if n.has("d") else 0.12)
		raw.append([float(n["t"]), end, {"midi": int(n.get("midi", 0)), "string": int(n.get("string", -1)),
			"fret": int(n.get("fret", -1)), "piece": str(n.get("piece", ""))}])
	var strums := Songs.strummed(track)
	if not strums.is_empty():
		var strings: Array = track.get("tuning", {}).get("strings", [])
		for c in strums:
			var frets = c.get("frets")
			if frets is Array and strings.size() == frets.size():
				for s in frets.size():
					if frets[s] != null:
						raw.append([float(c["t"]), float(c["t"]) + float(c["d"]),
							{"midi": int(strings[s]) + int(frets[s]), "string": s, "fret": int(frets[s]), "piece": ""}])
			else:
				for m in c.get("midi", []):
					raw.append([float(c["t"]), float(c["t"]) + float(c["d"]), {"midi": int(m), "string": -1, "fret": -1, "piece": ""}])
	raw.sort_custom(func(a, b): return a[0] < b[0])
	var events := []
	for r in raw:
		var q := roundi(clock.beat_of(r[0]) * DIV)
		var end := roundi(clock.beat_of(r[1]) * DIV)
		if name == "drums":
			end = q + DIV  # hits ring until the next one (at most a quarter note)
		if not events.is_empty() and events[-1]["q"] == q:
			var e: Dictionary = events[-1]
			if not e["notes"].any(func(n): return n["midi"] == r[2]["midi"] and n["piece"] == r[2]["piece"]):
				e["notes"].append(r[2])
			e["len"] = maxi(e["len"], end - q)
		else:
			events.append({"q": q, "len": maxi(1, end - q), "notes": [r[2]], "lyric": ""})
	if name == "keys":  # which hand plays each note
		var targets := events.map(func(e): return {"parts": e["notes"]})
		Hands.assign(targets)
	if name == "vocals" and include_lyrics:
		for w in track.get("lyrics", []):
			var q := roundi(clock.beat_of(float(w["t"])) * DIV)
			var best := -1
			for i in events.size():
				if events[i]["q"] <= q + 1:
					best = i
			if best >= 0:
				var e: Dictionary = events[best]
				e["lyric"] = Lyrics.line([e["lyric"], str(w["text"])]).strip_edges()
	return events


static func _no_overlap(events: Array) -> Array:
	## One voice: each event lasts at most until the next one starts.
	var out := []
	for i in events.size():
		var e: Dictionary = events[i].duplicate()
		if i + 1 < events.size():
			e["len"] = clampi(e["len"], 1, maxi(1, int(events[i + 1]["q"]) - int(e["q"])))
		out.append(e)
	return out


static func _measure_voice(events: Array, start: int, length: int, voice: int, staff: int, name: String,
		tab: bool, tuning: Dictionary, flats: bool, part_id: String) -> PackedStringArray:
	var x := PackedStringArray()
	var at := start
	var stop := start + length
	var any := false
	for e in events:
		var q: int = e["q"]
		var end: int = q + int(e["len"])
		if end <= start or q >= stop or (name == "drums" and q < start):
			continue  # (a drum hit isn't tied into the next bar: it's cut at the barline)
		any = true
		var a := maxi(q, start)
		var b := mini(end, stop)
		if a > at:
			x.append_array(_rests(a - at, voice, staff))
		var pieces := _split(b - a)
		for k in pieces.size():
			var tie_stop := k > 0 or q < start
			var tie_start := (k < pieces.size() - 1 or end > stop) and name != "drums"
			var lyric: String = e.get("lyric", "") if k == 0 and q >= start else ""
			x.append_array(_notes(e["notes"], pieces[k], voice, staff, name, tab, tuning, flats, part_id,
				tie_start, tie_stop, lyric))
		at = b
	if not any:
		x.append('      <note><rest measure="yes"/><duration>%d</duration><voice>%d</voice>%s</note>'
			% [length, voice, _staff(staff)])
	elif at < stop:
		x.append_array(_rests(stop - at, voice, staff))
	return x


static func _notes(notes: Array, value: Array, voice: int, staff: int, name: String, tab: bool, tuning: Dictionary,
		flats: bool, part_id: String, tie_start: bool, tie_stop: bool, lyric: String) -> PackedStringArray:
	var x := PackedStringArray()
	var sorted := notes.duplicate()
	sorted.sort_custom(func(a, b): return a["midi"] < b["midi"])
	for i in sorted.size():
		var n: Dictionary = sorted[i]
		if tab and n["string"] < 0:
			continue  # a note the chart has no string for can't go on the tab staff
		var body := PackedStringArray()
		if i > 0:
			body.append("<chord/>")
		var piece: Array = DRUM_SPOT.get(n["piece"], DRUM_SPOT["snare"])
		if name == "drums":
			body.append("<unpitched><display-step>%s</display-step><display-octave>%d</display-octave></unpitched>"
				% [piece[0], piece[1]])
		else:
			body.append(_pitch(int(n["midi"]), flats))
		body.append("<duration>%d</duration>" % value[0])
		if tie_stop:
			body.append('<tie type="stop"/>')
		if tie_start:
			body.append('<tie type="start"/>')
		if name == "drums":
			body.append('<instrument id="%s-%s"/>' % [part_id, n["piece"] if DRUM_SPOT.has(n["piece"]) else "snare"])
		body.append("<voice>%d</voice><type>%s</type>%s" % [voice, value[1], "<dot/>" if value[2] else ""])
		if name == "drums":
			body.append("<stem>up</stem>")
			if piece[2] != "normal":
				body.append("<notehead>%s</notehead>" % piece[2])
		body.append(_staff(staff))
		var marks := PackedStringArray()
		if tie_stop:
			marks.append('<tied type="stop"/>')
		if tie_start:
			marks.append('<tied type="start"/>')
		if tab:
			var count: int = tuning["strings"].size()
			marks.append("<technical><string>%d</string><fret>%d</fret></technical>" % [count - int(n["string"]), int(n["fret"])])
		if not marks.is_empty():
			body.append("<notations>%s</notations>" % "".join(marks))
		if lyric != "" and i == 0:
			body.append("<lyric><syllabic>single</syllabic><text>%s</text></lyric>" % _esc(lyric))
		x.append("      <note>%s</note>" % "".join(body))
	if x.is_empty():  # nothing playable on this staff at this moment: keep the time with a rest
		x.append_array(_rests(value[0], voice, staff))
	return x


static func _rests(length: int, voice: int, staff: int) -> PackedStringArray:
	var x := PackedStringArray()
	for value in _split(length):
		x.append("      <note><rest/><duration>%d</duration><voice>%d</voice><type>%s</type>%s%s</note>"
			% [value[0], voice, value[1], "<dot/>" if value[2] else "", _staff(staff)])
	return x


static func _split(length: int) -> Array:
	## A length in sixteenths as written note values, longest first (tied together).
	var out := []
	var left := length
	while left > 0:
		for v in VALUES:
			if v[0] <= left:
				out.append(v)
				left -= int(v[0])
				break
	return out


static func _staff(staff: int) -> String:
	return "<staff>%d</staff>" % staff if staff > 0 else ""


# ---- spelling, clefs, symbols ---------------------------------------------------------------------

static func _pitch(midi: int, flats: bool) -> String:
	var name: String = Instruments.pc_name(midi, flats)
	var alter := 0
	if name.length() > 1:
		alter = 1 if name[1] == "#" else -1
	var octave := floori(midi / 12.0) - 1
	return "<pitch><step>%s</step>%s<octave>%d</octave></pitch>" % [name[0],
		"<alter>%d</alter>" % alter if alter != 0 else "", octave]


static func _key(chart: Dictionary) -> String:
	var key: Dictionary = chart.get("key", {})
	if not key.has("tonic"):
		return "<fifths>0</fifths>"
	var minor: bool = key.get("mode", "major") == "minor"
	var name: String = key["tonic"]
	var pc: int = (MidiExport.PC.get(name.left(1), 0) + (1 if "#" in name else 0)
		- (1 if name.length() > 1 and name[1] == "b" else 0) + 12) % 12
	var sf: int = MidiExport.KEY_SF[(pc + (3 if minor else 0)) % 12]
	if sf == 6 and "b" in name:
		sf = -6
	return "<fifths>%d</fifths><mode>%s</mode>" % [sf, "minor" if minor else "major"]


static func _clefs(name: String, fretted: bool) -> PackedStringArray:
	var x := PackedStringArray()
	match name:
		"keys":
			x.append('        <clef number="1"><sign>G</sign><line>2</line></clef>')
			x.append('        <clef number="2"><sign>F</sign><line>4</line></clef>')
		"drums":
			x.append("        <clef><sign>percussion</sign></clef>")
		"bass":
			x.append('        <clef%s><sign>F</sign><line>4</line><clef-octave-change>-1</clef-octave-change></clef>'
				% (' number="1"' if fretted else ""))
		"guitar":
			x.append('        <clef%s><sign>G</sign><line>2</line><clef-octave-change>-1</clef-octave-change></clef>'
				% (' number="1"' if fretted else ""))
		_:
			x.append("        <clef><sign>G</sign><line>2</line></clef>")
	if fretted:
		x.append('        <clef number="2"><sign>TAB</sign><line>5</line></clef>')
	return x


static func _staff_details(tuning: Dictionary, staff: int) -> PackedStringArray:
	## The tab staff: one line per string, each tuned to the chart's tuning (line 1 = lowest).
	var strings: Array = tuning["strings"]
	var x := PackedStringArray()
	x.append('        <staff-details number="%d"><staff-lines>%d</staff-lines>' % [staff, strings.size()])
	for i in strings.size():
		var m: int = strings[i]
		var name: String = Instruments.pc_name(m, false)
		x.append('          <staff-tuning line="%d"><tuning-step>%s</tuning-step>%s<tuning-octave>%d</tuning-octave></staff-tuning>'
			% [i + 1, name[0], "<tuning-alter>1</tuning-alter>" if name.length() > 1 else "", floori(m / 12.0) - 1])
	x.append("        </staff-details>")
	return x


static func _directions(m: int, start: int, length: int, sections: Array, clock, bars: Array) -> PackedStringArray:
	## The first part carries the tempo (where it changes by 2 BPM or more) and the section marks.
	var x := PackedStringArray()
	for sec in sections:
		if (sec[0] >= start and sec[0] < start + length) or (m == 0 and sec[0] < start):
			x.append('      <direction placement="above"><direction-type><rehearsal>%s</rehearsal></direction-type></direction>'
				% _esc(sec[1]))
	var bpm := _bar_bpm(clock, bars, m)
	if m == 0 or absf(bpm - _bar_bpm(clock, bars, m - 1)) >= 2.0:
		x.append('      <direction placement="above"><direction-type><metronome><beat-unit>quarter</beat-unit>'
			+ '<per-minute>%d</per-minute></metronome></direction-type><sound tempo="%d"/></direction>' % [roundi(bpm), roundi(bpm)])
	return x


static func _bar_bpm(clock, bars: Array, m: int) -> float:
	## The bar's average tempo along the song's beats.
	var a: int = bars[m][0]
	var n: int = bars[m][1]
	var beats: Array = clock.beats
	if beats.size() < 2:
		return 60.0 / clock.first
	var i := clampi(a - clock.lead, 0, beats.size() - 2)
	var j := clampi(a - clock.lead + n, i + 1, beats.size() - 1)
	return 60.0 * (j - i) / maxf(0.001, float(beats[j]) - float(beats[i]))


static func _chord_symbols(track: Dictionary, chart: Dictionary, clock) -> Array:
	## [grid position, chord name] for the chords of this part (or the song's guitar chords).
	var chords: Array = track.get("chords", [])
	if chords.is_empty():
		chords = chart.get("tracks", {}).get("guitar", {}).get("chords", [])
	var out := []
	for c in chords:
		if str(c.get("name", "")) != "" and str(c.get("name", "")) != "N":
			out.append([roundi(clock.beat_of(float(c["t"])) * DIV), str(c["name"])])
	return out


static func _harmony(name: String, offset: int) -> String:
	## A chord symbol: root, kind and an optional slash bass ("F#m7/E").
	var root := name.left(2) if name.length() > 1 and name[1] in ["#", "b"] else name.left(1)
	var rest := name.substr(root.length())
	var bass := ""
	if "/" in rest:
		bass = rest.get_slice("/", 1)
		rest = rest.get_slice("/", 0)
	var kind: String = KINDS.get(rest, "other")
	var x := "<harmony>%s<kind%s>%s</kind>" % [_step("root", root), (' text="%s"' % _esc(rest)) if kind == "other" else "", kind]
	if bass != "":
		x += "<bass>%s</bass>" % _step("bass", bass)
	if offset > 0:
		x += "<offset>%d</offset>" % offset
	return "      " + x + "</harmony>"


static func _step(tag: String, name: String) -> String:
	var alter := ""
	if name.length() > 1:
		alter = "<%s-alter>%d</%s-alter>" % [tag, 1 if name[1] == "#" else -1, tag]
	return "<%s><%s-step>%s</%s-step>%s</%s>" % [tag, tag, name.left(1), tag, alter, tag]


static func _esc(text: String) -> String:
	return text.xml_escape(true)
