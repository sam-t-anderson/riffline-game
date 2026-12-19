## Tutorials (built-in lessons with a metronome) and "Learn this song" walkthroughs.
## Mirrors src/riffline/game/lessons.py: same lessons, steps and texts (singing and the capo, which
## the Python game doesn't have, are only here).
##
## A lesson is a list of steps. A step loops a stretch of the chart at a speed,
## optionally in wait mode (the song stops until you play the note) or with the
## speed trainer (every clean pass adds 5 % until full speed), and passes when
## you reach the step's accuracy.
##
##   step   {title, text, kind: "play"|"info"|"tune", start, end (-1 = whole chart),
##           speed, wait, trainer, pass_accuracy, tone (singing: what the guide tone sings, "mine",
##           "tune" or "both")}
##   lesson {id, title, play_as, description, song, steps, tuning (optional: "capo:2")}
extends RefCounted

const Instruments := preload("res://scripts/instruments.gd")
const Songs := preload("res://scripts/songs.gd")
const Words := preload("res://scripts/words.gd")

const TUNE_TEXT := "Play each open string and turn its tuning peg until the needle sits in the middle. Low notes take a moment to read, so let each string ring."


static func step(title: String, text: String, opts := {}) -> Dictionary:
	var s := {"title": title, "text": text, "kind": "play", "start": -1.0, "end": -1.0, "speed": 1.0,
		"wait": false, "trainer": false, "pass_accuracy": 0.8}
	s.merge(opts, true)
	return s


static func lesson(id: String, title: String, play_as: String, description: String, song: Dictionary,
		steps: Array) -> Dictionary:
	return {"id": id, "title": title, "play_as": play_as, "description": description, "song": song, "steps": steps}


## Accumulates notes on a beat grid after a one-bar count-in.
class ChartBuilder:
	var bpm: float
	var beat: float
	var cursor := 4.0  # beats; bar 1 is the count-in
	var notes: Array = []
	var chords: Array = []

	func _init(tempo: float) -> void:
		bpm = tempo
		beat = 60.0 / tempo

	func t(at_beat: float) -> float:
		return snappedf(at_beat * beat, 0.0001)

	func note(midi: int, beats := 1.0, string := -1, fret := -1) -> void:
		var n := {"t": t(cursor), "d": snappedf(beats * beat * 0.9, 0.0001), "midi": midi, "vel": 0.8, "diff": 1}
		if string >= 0:
			n["string"] = string
			n["fret"] = fret
		notes.append(n)
		cursor += beats

	func drum(piece: String, midi: int, at: float) -> void:
		notes.append({"t": t(at), "piece": piece, "midi": midi, "vel": 0.8, "diff": 1})

	func chord(name: String, midi: Array, beats: float, frets = null) -> void:
		var c := {"t": t(cursor), "d": snappedf(beats * beat, 0.0001), "name": name, "midi": midi, "diff": 1}
		if frets != null:
			c["frets"] = frets
		chords.append(c)
		cursor += beats

	func song(lesson_id: String, title: String, instrument: String, extra := {}) -> Dictionary:
		var total_beats := int(cursor) + 4
		var beats := []
		var downbeats := []
		for b in total_beats:
			beats.append(t(b))
			if b % 4 == 0:
				downbeats.append(t(b))
		var track := {"instrument": instrument, "source": "lesson", "notes": notes}
		if instrument != "drums":
			track["chords"] = chords
		track.merge(extra, true)
		var chart := {
			"format": "riffline-chart", "version": 1,
			"song": {"title": title, "artist": "Riffline lessons", "durationSec": beats[-1] + beat},
			"audio": {"mix": null, "stems": {}},
			"tempo": {"bpm": bpm, "beats": beats, "downbeats": downbeats, "beatsPerBar": 4},
			"sections": [{"name": "Count-in", "start": 0.0, "end": t(4)},
				{"name": title, "start": t(4), "end": beats[-1]}],
			"key": {"tonic": "C", "mode": "major", "name": "C major", "confidence": 1.0},
			"reference": {"a4Hz": 440.0, "offsetCents": 0.0},
			"tracks": {instrument: track},
		}
		return {"id": lesson_id, "folder": "", "origin": "lesson", "chart": chart}


static func _two_steps(slow_text: String, fast_text: String, slow := 0.75) -> Array:
	return [step("Slowly, at your pace", slow_text, {"wait": true, "speed": slow, "pass_accuracy": 1.0}),
		step("Now in time", fast_text, {"speed": slow, "trainer": true, "pass_accuracy": 0.8})]


static func _fretted(strings: Array, frets: Array) -> Array:
	var midi := []
	for s in frets.size():
		if frets[s] != null:
			midi.append(int(strings[s]) + int(frets[s]))
	return midi


static func _guitar_lessons() -> Array:
	var tuning: Dictionary = Instruments.DEFAULT_TUNINGS["guitar"]
	var strings: Array = tuning["strings"]
	var extra := {"tuning": tuning}
	var out := []
	out.append(lesson("guitar-tune", "Tune your guitar", "guitar", "Get every string in tune before you play.",
		ChartBuilder.new(70).song("guitar-tune", "Tune up", "guitar"), [step("Tune up", TUNE_TEXT, {"kind": "tune"})]))

	var c := ChartBuilder.new(70)
	for s in strings.size():
		for i in 4:
			c.note(strings[s], 1, s, 0)
	out.append(lesson("guitar-open", "Open strings", "guitar",
		"Pick each string without fretting, from the thickest to the thinnest.",
		c.song("guitar-open", "Open strings", "guitar", extra),
		_two_steps("Each lane is one string. Pick the string whose name is on the note.",
			"Same again, this time with the click. Pick on every beat.")))

	c = ChartBuilder.new(70)
	for s in [0, 1]:
		for fret in [1, 2, 3, 4, 4, 3, 2, 1]:
			c.note(strings[s] + fret, 1, s, fret)
	out.append(lesson("guitar-frets", "First frets", "guitar",
		"One finger per fret: index on 1, middle on 2, ring on 3, pinky on 4.",
		c.song("guitar-frets", "First frets", "guitar", extra),
		_two_steps("Press just behind the fret wire. Switch to Diagram view (F2) to see the neck.",
			"Keep one finger per fret and play with the click.")))

	c = ChartBuilder.new(80)
	var power := [["E5", [0, 2, null, null, null, null]], ["A5", [null, 0, 2, null, null, null]],
		["G5", [3, 5, null, null, null, null]], ["D5", [null, 5, 7, null, null, null]]]
	for i in 2:
		for shape in power:
			c.chord(shape[0], _fretted(strings, shape[1]), 2, shape[1])
	out.append(lesson("guitar-power", "Power chords", "guitar", "Two-note chords that rock music is built on.",
		c.song("guitar-power", "Power chords", "guitar", extra),
		_two_steps("Fret the two notes shown and strum only those strings.", "Change shapes in time: two beats each.")))

	c = ChartBuilder.new(70)
	var em := [0, 2, 2, 0, 0, 0]
	var g := [3, 2, 0, 0, 0, 3]
	for i in 3:
		for shape in [["Em", em], ["G", g]]:
			c.chord(shape[0], _fretted(strings, shape[1]), 4, shape[1])
	out.append(lesson("guitar-chords", "First chords: Em and G", "guitar", "Two open chords that sound great together.",
		c.song("guitar-chords", "Em and G", "guitar", extra),
		_two_steps("Diagram view shows exactly where each finger goes. Strum all six strings.",
			"Strum once per bar, then change chord on the click.", 0.7)))

	c = ChartBuilder.new(76)
	var four := [["G", [3, 2, 0, 0, 0, 3]], ["D", [null, null, 0, 2, 3, 2]], ["Em", [0, 2, 2, 0, 0, 0]],
		["C", [null, 3, 2, 0, 1, 0]]]
	for i in 2:
		for shape in four:
			c.chord(shape[0], _fretted(strings, shape[1]), 4, shape[1])
	out.append(lesson("guitar-four", "Four chords: G D Em C", "guitar", "The progression behind countless songs.",
		c.song("guitar-four", "G D Em C", "guitar", extra),
		_two_steps("Skip the strings marked as not played in the diagram.", "Up to full speed: one strum per bar.", 0.7)))

	c = ChartBuilder.new(80)
	# Down, down-up, (miss the down) up-down-up: the strum every busker knows. 0 is the missed stroke.
	var pattern := [1.0, 0.5, 0.5, 0.0, 0.5, 0.5, 0.5]
	for i in 2:
		for shape in four:
			for beats in pattern:
				if beats == 0.0:
					c.cursor += 0.5
				else:
					c.chord(shape[0], _fretted(strings, shape[1]), beats, shape[1])
	out.append(lesson("guitar-strum", "Strumming: down and up", "guitar",
		"A strumming pattern over G D Em C: down, down-up, up-down-up, a bar each.",
		c.song("guitar-strum", "Strumming", "guitar", extra),
		_two_steps("Keep your hand moving down and up with the beat; strum on the gems.",
			"The pattern in time, one bar per chord.", 0.6)))
	out.append(_hammer_lesson("guitar", extra, [[3, 2], [2, 2], [4, 1]]))

	c = ChartBuilder.new(76)
	# The shapes of "Four chords" with a capo on 2: what sounds is two frets higher.
	for i in 2:
		for k in four.size():
			var sounding: Array = [["A", "A", "maj"], ["E", "E", "maj"], ["F#m", "F#", "min"], ["D", "D", "maj"]][k]
			var frets: Array = four[k][1].map(func(f): return null if f == null else int(f) + 2)
			c.chord(sounding[0], _fretted(strings, frets), 4, frets)
			c.chords[-1].merge({"root": sounding[1], "quality": sounding[2]})
	out.append(lesson("guitar-capo", "Playing with a capo", "guitar",
		"The four chords you know, two frets higher. A capo lets you play in a new key with the same shapes.",
		c.song("guitar-capo", "Capo 2", "guitar", extra),
		[step("Put the capo on", "Clamp it just behind the second fret wire, square across all six strings. The shapes stay "
			+ "G, D, Em and C, but they now sound as A, E, F#m and D.", {"kind": "info"}),
		step("Check your tuning", "A capo pulls the strings a little sharp. Play each one with the capo on, and nudge any that are off.",
			{"kind": "tune"})]
		+ _two_steps("Count frets from the capo, not from the nut.", "One strum per beat, up to full speed.", 0.7)))
	out[-1]["tuning"] = "capo:2"
	return out


static func _hammer_lesson(play_as: String, extra: Dictionary, spots: Array) -> Dictionary:
	## A bar for each [string, fret], twice: pick the open string, hammer on, pull off, rest.
	var c := ChartBuilder.new(70)
	for i in 2:
		for spot in spots:
			var open := int(extra["tuning"]["strings"][spot[0]])
			c.note(open, 1, spot[0], 0)
			c.note(open + int(spot[1]), 1, spot[0], spot[1])
			c.notes[-1]["tech"] = "hammer"
			c.note(open, 1, spot[0], 0)
			c.notes[-1]["tech"] = "pull"
			c.cursor += 1
	return lesson("%s-hammer" % play_as, "Hammer-ons and pull-offs", play_as, "Three notes from a single pick: let your fretting hand do the rest.",
		c.song("%s-hammer" % play_as, "Hammer-ons and pull-offs", play_as, extra),
		_two_steps("Pick the open string. For h, bring a finger down hard on the fret. For p, pull it off sideways so the open string rings.",
			"Keep the three notes even, and as loud as each other.", 0.7))


static func _bass_lessons() -> Array:
	var tuning: Dictionary = Instruments.DEFAULT_TUNINGS["bass"]
	var strings: Array = tuning["strings"]
	var extra := {"tuning": tuning}
	var out := [lesson("bass-tune", "Tune your bass", "bass", "Get every string in tune before you play.",
		ChartBuilder.new(70).song("bass-tune", "Tune up", "bass"), [step("Tune up", TUNE_TEXT, {"kind": "tune"})])]
	var c := ChartBuilder.new(70)
	for s in strings.size():
		for i in 4:
			c.note(strings[s], 1, s, 0)
	out.append(lesson("bass-open", "Open strings", "bass", "Pluck each string, thickest first.",
		c.song("bass-open", "Open strings", "bass", extra),
		_two_steps("Each lane is one string. Alternate your index and middle fingers.", "Now with the click, one note per beat.")))
	var roots := [[28, 0, 0], [33, 1, 0], [35, 1, 2], [28, 0, 0]]
	c = ChartBuilder.new(80)
	for r in roots:
		for i in 4:
			c.note(r[0], 1, r[1], r[2])
	out.append(lesson("bass-roots", "Root notes: E A B", "bass", "Bass players hold the band together with roots.",
		c.song("bass-roots", "Root notes", "bass", extra),
		_two_steps("Four notes on each root. B is the A string, fret 2.", "Lock in with the click.")))
	c = ChartBuilder.new(90)
	for r in roots + roots:
		for i in 8:
			c.note(r[0], 0.5, r[1], r[2])
	out.append(lesson("bass-eighths", "Eighth-note groove", "bass", "Two notes per beat, steady as a clock.",
		c.song("bass-eighths", "Eighth-note groove", "bass", extra),
		_two_steps("Two notes per click. Keep them even.", "Up to speed, nice and steady.", 0.6)))
	c = ChartBuilder.new(84)
	var pairs := [[[28, 0, 0], [35, 1, 2]], [[33, 1, 0], [40, 2, 2]], [[35, 1, 2], [42, 2, 4]], [[28, 0, 0], [35, 1, 2]]]
	for pair in pairs + pairs:
		for n in [pair[0], pair[1], pair[0], pair[1]]:
			c.note(n[0], 1, n[1], n[2])
	out.append(lesson("bass-fifths", "Roots and fifths", "bass",
		"Root, then the fifth: one string up, two frets along. Half of all bass lines start here.",
		c.song("bass-fifths", "Roots and fifths", "bass", extra),
		_two_steps("Root, fifth, root, fifth. The fifth is always the same shape.", "Bounce between them with the click.", 0.7)))
	out.append(_hammer_lesson("bass", extra, [[2, 2], [1, 2], [3, 2]]))
	return out


static func _keys_lessons() -> Array:
	var out := []
	var c := ChartBuilder.new(70)
	for midi in [60, 60, 60, 60, 62, 62, 62, 62, 64, 64, 64, 64, 60, 60, 60, 60]:
		c.note(midi, 1)
	out.append(lesson("keys-c", "Find middle C", "keys",
		"Middle C is the white key just left of the two black keys, near the middle.",
		c.song("keys-c", "Middle C", "keys"),
		_two_steps("Thumb on C, then D and E with your next fingers.", "Same notes with the click.")))
	c = ChartBuilder.new(80)
	for midi in [60, 62, 64, 65, 67, 69, 71, 72, 72, 71, 69, 67, 65, 64, 62, 60]:
		c.note(midi, 1)
	out.append(lesson("keys-scale", "C major scale", "keys", "All the white keys from C to C. Tuck your thumb under after E.",
		c.song("keys-scale", "C major scale", "keys"),
		_two_steps("Fingers 1-2-3, thumb under to F, then 1-2-3-4-5.", "Smooth and even.")))
	c = ChartBuilder.new(70)
	var triads := [["C", [60, 64, 67]], ["F", [60, 65, 69]], ["G", [59, 62, 67]], ["C", [60, 64, 67]]]
	for chord in triads + triads:
		c.chord(chord[0], [48 + int(chord[1][0]) % 12] + chord[1], 4)
	out.append(lesson("keys-triads", "Chords: C, F and G", "keys",
		"Three-note chords for your right hand. Harder difficulties add a bass note.",
		c.song("keys-triads", "C F G", "keys"),
		_two_steps("Press all three keys together.", "Change chords on the first beat of each bar.", 0.7)))
	c = ChartBuilder.new(80)
	# Quarters, eighths and rests (a gap in the notes): count "1 and 2 and" as you play. -1 is a rest.
	var bars := [[[60, 1.0], [60, 1.0], [60, 1.0], [60, 1.0]], [[62, 0.5], [62, 0.5], [62, 1.0], [62, 0.5], [62, 0.5], [62, 1.0]],
		[[64, 1.0], [-1, 1.0], [64, 1.0], [-1, 1.0]], [[65, 0.5], [64, 0.5], [62, 0.5], [60, 0.5], [60, 2.0]]]
	for bar in bars + bars:
		for n in bar:
			if n[0] < 0:
				c.cursor += n[1]
			else:
				c.note(n[0], n[1])
	out.append(lesson("keys-rhythm", "Reading rhythms", "keys",
		"Quarter notes, eighth notes and rests. Count \"1 and 2 and\" out loud as you play.",
		c.song("keys-rhythm", "Rhythms", "keys"),
		_two_steps("The song waits for each note; feel where it falls in the count.",
			"Now in time: rests are as important as notes.", 0.7)))
	return out


static func _drum_lessons(play_as: String) -> Array:
	var out := []
	var c: ChartBuilder
	if play_as == "pads":
		c = ChartBuilder.new(70)
		var at := 4
		for piece in [["kick", 36], ["snare", 38], ["hihat", 42]]:
			for i in 4:
				c.drum(piece[0], piece[1], at)
				at += 1
		c.cursor = at
		out.append(lesson("pads-find", "Find your pads", "pads",
			"Kick, snare and hi-hat live on the bottom-left pads of the Launchpad Drum layout.",
			c.song("pads-find", "Find your pads", "drums"),
			_two_steps("Hit the pad that lights up.", "With the click this time.")))
	c = ChartBuilder.new(80)
	for bar in 4:
		for b in 4:
			var kick := b == 0 or b == 2
			c.drum("kick" if kick else "snare", 36 if kick else 38, 4 + bar * 4 + b)
	c.cursor = 20
	out.append(lesson("%s-kicksnare" % play_as, "Kick and snare", play_as,
		"The backbone of rock: kick on 1 and 3, snare on 2 and 4.",
		c.song("%s-kicksnare" % play_as, "Kick and snare", "drums"),
		_two_steps("Each drum has its own track. Kick notes ride the middle track to the pedal.", "Lock in with the click.")))
	c = ChartBuilder.new(80)
	for i in 32:
		c.drum("hihat", 42, 4 + i * 0.5)
	c.cursor = 20
	out.append(lesson("%s-hats" % play_as, "Hi-hat eighths", play_as, "Two even hi-hat hits per beat.",
		c.song("%s-hats" % play_as, "Hi-hat eighths", "drums"),
		_two_steps("Steady, even strokes.", "Keep it even at full speed.", 0.6)))
	c = ChartBuilder.new(90)
	for bar in 4:
		for e in 8:
			var at := 4 + bar * 4 + e * 0.5
			if e == 0 and bar == 0:
				c.drum("crash", 49, at)
			else:
				c.drum("hihat", 42, at)
			if e == 0 or e == 4:
				c.drum("kick", 36, at)
			if e == 2 or e == 6:
				c.drum("snare", 38, at)
	c.cursor = 20
	out.append(lesson("%s-rock" % play_as, "Your first rock beat", play_as,
		"Hi-hat eighths over kick and snare, with a crash to start.",
		c.song("%s-rock" % play_as, "Rock beat", "drums"),
		_two_steps("Put the hands and feet together slowly.", "Groove it up to speed.", 0.6)))
	c = ChartBuilder.new(80)
	var at := 4.0
	for r in [[1.0, 4], [0.5, 8], [0.25, 16], [0.5, 8]]:  # quarters, eighths, sixteenths, eighths
		for i in r[1]:
			c.drum("snare", 38, at)
			at += r[0]
	c.cursor = at
	out.append(lesson("%s-reading" % play_as, "Reading rhythms: 4, 8, 16", play_as,
		"One bar each of quarter notes, eighth notes and sixteenth notes on the snare.",
		c.song("%s-reading" % play_as, "Reading rhythms", "drums"),
		_two_steps("Alternate hands: right, left, right, left.", "Keep the hands even at speed.", 0.6)))
	c = ChartBuilder.new(84)
	for bar in 4:
		for e in 8:
			var beat := 4 + bar * 4 + e * 0.5
			if bar == 3 and e >= 4:  # the fill: snare, snare, tom 1, floor tom
				c.drum(["snare", "snare", "tom1", "tom3"][e - 4], [38, 38, 48, 43][e - 4], beat)
				continue
			var crash := e == 0 and bar == 0
			c.drum("crash" if crash else "hihat", 49 if crash else 42, beat)
			if e == 0 or e == 4:
				c.drum("kick", 36, beat)
			if e == 2 or e == 6:
				c.drum("snare", 38, beat)
	c.drum("crash", 49, 20)
	c.drum("kick", 36, 20)
	c.cursor = 21
	out.append(lesson("%s-fill" % play_as, "Your first fill", play_as,
		"Three bars of beat, then a fill down the toms and a crash on the one.",
		c.song("%s-fill" % play_as, "First fill", "drums"),
		_two_steps("Play the fill slowly; the crash lands with the kick.", "Beat, fill, crash, in time.", 0.6)))
	c = ChartBuilder.new(84)
	for bar in 4:
		for e in 8:
			var beat := 4 + bar * 4 + e * 0.5
			c.drum("hihat-open" if e == 7 else "hihat", 46 if e == 7 else 42, beat)
			if e == 0 or e == 4:
				c.drum("kick", 36, beat)
			if e == 2 or e == 6:
				c.drum("snare", 38, beat)
	c.drum("hihat", 42, 20)
	c.drum("kick", 36, 20)
	c.cursor = 21
	out.append(lesson("%s-openhat" % play_as, "Open hi-hats", play_as,
		"A rock beat with the hi-hat open on the last eighth of every bar. Open notes are drawn as rings.",
		c.song("%s-openhat" % play_as, "Open hi-hats", "drums"),
		_two_steps("Lift your foot off the hi-hat pedal for each ring, and press it down again for the next note. No pedal? Any hi-hat hit counts."
			if play_as == "drums" else "For each ring, play the open hi-hat: on a Launchpad, the pad right above the closed one.",
			"Let it ring, then cut it off on the one.", 0.6)))
	return out


static func _sung(notes: Array, words: Array, per_line := 4) -> Array:
	## One word (or syllable) per note, `per_line` to a line of lyrics.
	var out := []
	for i in notes.size():
		out.append({"t": notes[i]["t"], "d": notes[i]["d"], "text": words[i % words.size()], "line": i / per_line})
	return out


static func _vocal_lessons() -> Array:
	## Any octave counts (Settings), so each lesson suits any voice.
	var out := []
	var c := ChartBuilder.new(70)
	for midi in [60, 60, 60, 60, 64, 64, 67, 67]:
		c.note(midi, 2)
	out.append(lesson("vocals-match", "Match a note", "vocals",
		"Sing one steady \"ah\" and watch your dot settle on the bar. Any octave counts: sing where it's comfortable.",
		c.song("vocals-match", "Match a note", "vocals", {"lyrics": _sung(c.notes, ["ah"])}),
		_two_steps("The song waits until you find each note.", "Now hold each one for its whole bar.")))
	c = ChartBuilder.new(76)
	var scale := [60, 62, 64, 65, 67, 69, 71, 72, 72, 71, 69, 67, 65, 64, 62, 60]
	for midi in scale:
		c.note(midi, 1)
	out.append(lesson("vocals-scale", "Up and down the scale", "vocals",
		"Do, re, mi... up to the high do and back down, one step at a time.",
		c.song("vocals-scale", "Do re mi", "vocals", {"lyrics": _sung(c.notes,
			["do", "re", "mi", "fa", "so", "la", "ti", "do", "do", "ti", "la", "so", "fa", "mi", "re", "do"], 8)}),
		_two_steps("Find each step; the song waits for you.", "Now in time with the click.")))
	c = ChartBuilder.new(70)
	for midi in [60, 64, 67, 64, 60]:
		c.note(midi, 4)
	out.append(lesson("vocals-hold", "Hold it steady", "vocals",
		"Long notes: keep the dot on the bar all the way to its end. Breathe between notes, not during them.",
		c.song("vocals-hold", "Hold it steady", "vocals", {"lyrics": _sung(c.notes, ["oh"], 5)}),
		_two_steps("Find the note, then hold it.", "Hold each note for its whole length.", 0.8)))
	c = ChartBuilder.new(72)
	for midi in [60, 67, 60, 64, 60, 72, 67, 60]:
		c.note(midi, 2)
	out.append(lesson("vocals-jumps", "Leaps", "vocals",
		"Jumps between notes: up a fifth, a third, a whole octave. Hear the next note in your head before you sing it.",
		c.song("vocals-jumps", "Leaps", "vocals", {"lyrics": _sung(c.notes, ["la"])}),
		_two_steps("Take each jump at your own pace.", "Now the jumps in time.")))
	c = ChartBuilder.new(84)
	for n in [[64, 1], [62, 1], [60, 2], [62, 1], [64, 1], [67, 2], [65, 1], [64, 1], [62, 1], [64, 1], [60, 4]]:
		c.note(n[0], n[1])
	out.append(lesson("vocals-tune", "A little tune", "vocals",
		"A short melody with words: follow the bars and the lyrics underneath.",
		c.song("vocals-tune", "A little tune", "vocals", {"lyrics": _sung(c.notes,
			["Sing", "a", "song", "for", "the", "road,", "walk", "a-", "long", "and", "home"], 6)}),
		_two_steps("Line by line; the song waits for each note.", "Now the whole tune in time.", 0.8)))
	c = ChartBuilder.new(84)
	var spoken := []
	var said := []
	var words := {1.0: ["one", "two", "three", "four"], 0.5: ["one", "and", "two", "and", "three", "and", "four", "and"]}
	var line := 0
	for beats in [1.0, 0.5, 1.0, 0.5]:
		for word in words[beats]:
			spoken.append({"t": c.t(c.cursor), "d": snappedf(beats * c.beat * 0.7, 0.0001), "vel": 0.8, "diff": 1})
			said.append({"t": c.t(c.cursor), "d": snappedf(beats * c.beat * 0.7, 0.0001), "text": word, "line": line})
			c.cursor += beats
		line += 1
	out.append(lesson("vocals-rap", "Say it in time", "vocals",
		"Rap is rhythm: count out loud, first on the beat, then twice as fast. Rapped words are drawn as tall blocks.",
		c.song("vocals-rap", "Say it in time", "vocals", {"spoken": spoken, "lyrics": said}),
		_two_steps("Say each word as its block reaches the line. Any pitch will do.", "Now in time. Start each word sharply, right on its block.")))
	c = ChartBuilder.new(72)
	# The tune, and the voice a third above it in C major.
	for n in [[60, 2], [62, 2], [64, 4], [64, 2], [62, 2], [60, 4], [67, 2], [65, 2], [64, 2], [62, 2], [60, 4]]:
		c.note(n[0], n[1])
	var third := {60: 64, 62: 65, 64: 67, 65: 69, 67: 71}
	var upper: Array = c.notes.map(func(n): return n.merged({"midi": third[n["midi"]]}, true))
	out.append(lesson("vocals-harmony", "Sing in harmony", "vocals",
		"Harmony is a second tune that fits the first. Here you sing a third above: learn your part, then hold it against the other one.",
		c.song("vocals-harmony", "Sing in harmony", "vocals", {"harmony": upper, "lyrics": _sung(c.notes, ["oo"], 4)}),
		[step("Learn your part", "The tone sings your part, and the song waits for you. The thin line below is the tune.",
			{"wait": true, "speed": 0.75, "pass_accuracy": 1.0, "tone": "mine"}),
		step("With the tune", "Now the tone sings both. Listen for how your notes sit on top.", {"speed": 0.85, "pass_accuracy": 0.8, "tone": "both"}),
		step("On your own", "The tone sings only the tune. Hold your own line. If you slide onto the tune, find your first note again.",
			{"pass_accuracy": 0.8, "tone": "tune"})]))
	out[-1]["tuning"] = "voice:harmony"
	return out


static func tutorials() -> Dictionary:
	return {"guitar": _guitar_lessons(), "bass": _bass_lessons(), "keys": _keys_lessons(),
		"drums": _drum_lessons("drums"), "pads": _drum_lessons("pads"), "vocals": _vocal_lessons()}


static func find(lesson_id: String) -> Dictionary:
	for list in tutorials().values():
		for l in list:
			if l["id"] == lesson_id:
				return l
	return {}


static func next_lesson(lesson_id: String) -> Dictionary:
	## The lesson after this one for the same instrument, or {}.
	for list in tutorials().values():
		for i in list.size():
			if list[i]["id"] == lesson_id and i + 1 < list.size():
				return list[i + 1]
	return {}


# ---- "Learn this song" ---------------------------------------------------------------------------

static func learn_song(song: Dictionary, play_as: String, targets: Array, play_tuning := {}) -> Dictionary:
	## Walk through a song: tune, then each section slowly, then up to speed,
	## joining sections as you go, then the whole song. `targets` (from
	## Targets.build) is used to skip sections where this part is silent;
	## `play_tuning` (also from Targets.build) is what the player tunes to: the
	## recording's tuning, one they chose, or their own 7-string or ukulele.
	var chart: Dictionary = song["chart"]
	var track: Dictionary = chart["tracks"].get("drums" if play_as == "pads" else play_as, {})
	var key: Dictionary = chart.get("key", {})
	var chords := []
	for c in track.get("chords", []):
		if not c["name"] in chords:
			chords.append(c["name"])
	var intro := Words.t("This song is in %s at about %d BPM.") % [Words.key(key.get("name", "?")), roundi(chart["tempo"]["bpm"])]
	if not chords.is_empty():
		intro += " " + Words.t("It uses these chords: %s.") % ", ".join(chords.slice(0, 10))
	var steps := [step("About this song", intro, {"kind": "info"})]
	var tuning: Dictionary = play_tuning if not play_tuning.is_empty() else track.get("tuning", {})
	if not tuning.is_empty():
		var ref: Dictionary = chart.get("reference", {})
		var extra := ""
		if absf(ref.get("offsetCents", 0.0)) >= 10.0:
			extra = " " + Words.t("The recording is tuned to A = %s Hz.") % ref["a4Hz"]
		var names := []
		for s in tuning["strings"]:
			names.append(Instruments.pc_name(int(s), Songs.uses_flats(song)))
		steps.append(step("Tune up", Words.t("Tune to %s (%s).") % [tuning["name"], " ".join(names)] + extra, {"kind": "tune"}))

	var sections := []
	for sec in chart.get("sections", []):
		if targets.any(func(t): return sec["start"] <= t["t"] and t["t"] < sec["end"]):
			sections.append(sec)
	for i in sections.size():
		var sec: Dictionary = sections[i]
		steps.append(step(Words.t("%s: slowly") % Words.section(sec["name"]), "Take it at your own pace: the song waits for each note.",
			{"start": sec["start"], "end": sec["end"], "speed": 0.6, "wait": true, "pass_accuracy": 0.95}))
		steps.append(step(Words.t("%s: up to speed") % Words.section(sec["name"]),
			"Each clean pass (90 %) speeds the song up 5 % until it's at full speed.",
			{"start": sec["start"], "end": sec["end"], "speed": 0.6, "trainer": true, "pass_accuracy": 0.9}))
		if i % 2 == 1:
			var prev: Dictionary = sections[i - 1]
			steps.append(step("%s + %s" % [Words.section(prev["name"]), Words.section(sec["name"])], "Now join the two sections together.",
				{"start": prev["start"], "end": sec["end"], "speed": 0.8, "trainer": true, "pass_accuracy": 0.85}))
	steps.append(step("The whole song", "Play it from start to finish.", {"speed": 1.0, "pass_accuracy": 0.75}))
	return lesson("learn-%s-%s" % [song["id"], play_as], Words.t("Learn: %s") % song["chart"]["song"]["title"], play_as,
		"A guided walkthrough of this song.", song, steps)


# ---- passing a step ----------------------------------------------------------------------------------

static func judge_pass(accuracy: float, need: float, trainer: bool, speed: float) -> Dictionary:
	## What happens after a pass through a step (or a practice loop):
	##   {"action": "faster", "speed": s}  clean pass with the speed trainer: go 5 % faster
	##   {"action": "passed"}               the step is done
	##   {"action": "again"}                not there yet: play it again
	if accuracy >= need and trainer and speed < 0.999:
		return {"action": "faster", "speed": minf(1.0, snappedf(speed + 0.05, 0.01))}
	if accuracy >= need:
		return {"action": "passed"}
	return {"action": "again"}
