## Scoring: match what the player plays against the targets.
## Mirrors src/riffline/game/judge.py.
extends RefCounted

const Pitch := preload("res://scripts/pitch.gd")

const WINDOWS := {"perfect": 0.045, "great": 0.09, "good": 0.14}
const POINTS := {"perfect": 100, "great": 70, "good": 40}

signal judged(target: Dictionary, judgement: String, time: float)

var targets: Array = []
var stats := {"perfect": 0, "great": 0, "good": 0, "miss": 0, "score": 0, "streak": 0, "best_streak": 0}
var wait_mode := false  ## nothing is missed; the song waits for the note
var octave_lenient := false  ## the right note in any octave counts
var reference_cents := 0.0  ## how far the recording sits from A = 440
## Extra time before an unplayed note counts as missed. Played through an audio input, a low
## note's pitch is known only ~0.1 s after its attack (the attack still decides the timing).
var miss_delay := 0.0
## Vocals: how many semitones off still counts as in tune (Instruments.VOCAL_TOLERANCE).
var pitch_tolerance := 0.5
## Rap: a syllable this close (s) to its time is perfect, GREAT_SYLLABLE more is great, and making
## yourself heard during it is good (Instruments.SYLLABLE_WINDOW).
var syllable_window := 0.09
const GREAT_SYLLABLE := 0.08
## Wait mode: the song is holding at the next note (the play screen sets this), so that note is
## being sung whatever the clock says (the microphone's delay puts the heard time before it).
var holding := false
var cursor := 0
var _used_onset := -INF  ## the attack that last completed a note: one attack, one note


func _init(list: Array) -> void:
	targets = list


func multiplier() -> int:
	return mini(4, 1 + stats["streak"] / 10)


func accuracy() -> float:
	var total: int = stats["perfect"] + stats["great"] + stats["good"] + stats["miss"]
	if total == 0:
		return 0.0
	return (stats["perfect"] + 0.8 * stats["great"] + 0.5 * stats["good"]) / float(total)


func _first_index_after(time: float) -> int:
	var lo := 0
	var hi := targets.size()
	while lo < hi:
		var mid := (lo + hi) / 2
		if targets[mid]["t"] < time:
			lo = mid + 1
		else:
			hi = mid
	return lo


func reset(time: float) -> void:
	## Targets from `time` on can be played again (rewind, loop).
	var start := _first_index_after(time - WINDOWS["good"])
	for i in range(start, targets.size()):
		var t: Dictionary = targets[i]
		t["state"] = "pending"
		t["judgement"] = ""
		t["pressed"] = {}
		for heard in ["sung", "voiced"]:  # vocals: nothing heard yet this time round
			if t.has(heard):
				t[heard] = 0.0
		t.erase("attack")
		t.erase("by_fret")
	cursor = start
	_used_onset = -INF


func reset_stats() -> void:
	stats = {"perfect": 0, "great": 0, "good": 0, "miss": 0, "score": 0, "streak": 0, "best_streak": 0}


func next_pending() -> Array:
	var i := cursor
	while i < targets.size() and targets[i]["state"] != "pending":
		i += 1
	if i >= targets.size():
		return []
	var first: Dictionary = targets[i]
	var group := []
	for j in range(i, mini(i + 12, targets.size())):
		if targets[j]["state"] == "pending" and targets[j]["t"] - first["t"] < 0.03:
			group.append(targets[j])
	return group


func update(now: float) -> void:
	while cursor < targets.size():
		var t: Dictionary = targets[cursor]
		if t["state"] != "pending":
			cursor += 1
			continue
		if t["kind"] == "sung":
			# A sung note is judged when it ends, by the share of it sung in tune.
			if wait_mode or now <= float(t["t"]) + float(t["d"]) + 0.1 + miss_delay:
				break
			var share := float(t.get("sung", 0.0)) / maxf(float(t["d"]), 0.05)
			if share >= 0.25:
				_complete(t, float(t["t"]), "perfect" if share >= 0.75 else ("great" if share >= 0.5 else "good"))
				cursor += 1
				continue
		elif t["kind"] == "spoken":
			# A rapped syllable: when it was said, else whether anything was said during it.
			if wait_mode or now <= float(t["t"]) + maxf(float(t["d"]), syllable_window + GREAT_SYLLABLE) + 0.1 + miss_delay:
				break
			var off: float = absf(float(t["attack"]) - float(t["t"])) if t.has("attack") else INF
			if off <= syllable_window + GREAT_SYLLABLE:
				_complete(t, float(t["attack"]), "perfect" if off <= syllable_window else "great")
				cursor += 1
				continue
			if float(t.get("voiced", 0.0)) >= 0.4 * float(t["d"]):
				_complete(t, float(t["t"]), "good")
				cursor += 1
				continue
		elif wait_mode or now - t["t"] <= WINDOWS["good"] + miss_delay:
			break
		t["state"] = "missed"
		stats["miss"] += 1
		stats["streak"] = 0
		judged.emit(t, "miss", now)
		cursor += 1


func _candidates(time: float) -> Array:
	if wait_mode:
		return next_pending()
	var found := []
	for i in range(_first_index_after(time - WINDOWS["good"]), targets.size()):
		var t: Dictionary = targets[i]
		if t["t"] > time + WINDOWS["good"]:
			break
		if t["state"] == "pending":
			found.append(t)
	found.sort_custom(func(a, b): return absf(a["t"] - time) < absf(b["t"] - time))
	return found


func _first_press(target: Dictionary) -> float:
	## A chord or combination is timed by its first note: that's when it starts to sound,
	## and players naturally spread a chord's notes over a few tens of milliseconds.
	var first := INF
	for v in target["pressed"].values():
		first = minf(first, float(v))
	return first


func _same(expected: int, played: int) -> bool:
	return expected == played or (octave_lenient and posmod(expected - played, 12) == 0)


func _complete(target: Dictionary, time: float, forced := "") -> void:
	var offset := absf(time - target["t"])
	var judgement := "good"
	if forced != "":
		judgement = forced
	elif offset <= WINDOWS["perfect"]:
		judgement = "perfect"
	elif offset <= WINDOWS["great"]:
		judgement = "great"
	target["state"] = "hit"
	target["judgement"] = judgement
	target["hit_time"] = time
	stats[judgement] += 1
	stats["streak"] += 1
	stats["best_streak"] = maxi(stats["best_streak"], stats["streak"])
	stats["score"] += POINTS[judgement] * multiplier()
	judged.emit(target, judgement, time)


func note(midi: int, time: float) -> Dictionary:
	## A MIDI note-on (keys, MIDI guitar). Chords complete when every note is down.
	for t in _candidates(time):
		var matches := false
		for p in t["parts"]:
			if _same(p["midi"], midi):
				matches = true
		if not matches:
			continue
		if not t["pressed"].has(midi):
			t["pressed"][midi] = time
		var done := true
		for p in t["parts"]:
			var any := false
			for m in t["pressed"]:
				if _same(p["midi"], m):
					any = true
			done = done and any
		if done:
			_complete(t, _first_press(t))
		return t
	return {}


func drum(lane: String, time: float) -> Dictionary:
	for t in _candidates(time):
		if t["parts"][0]["lane"] == lane:
			_complete(t, time)
			return t
	return {}


func drum_either(lane: String, other: String, time: float) -> Dictionary:
	## A hit on a kit that hasn't got the piece `other`: it counts for whichever of the two is due nearest.
	for t in _candidates(time):
		if t["parts"][0]["lane"] in [lane, other]:
			_complete(t, time)
			return t
	return {}


static func _fits(target: Dictionary, held: Array) -> bool:
	## Five-button guitar: whether these frets (the lowest first) play it. For a single button, lower ones may stay
	## down: on a real neck too, only the highest fret on a string sounds.
	var wanted: Array = target["parts"].map(func(p): return p["lane"])
	return not held.is_empty() and held[-1] == wanted[0] if wanted.size() == 1 else held == wanted


func strum(held: Array, time: float, late := false) -> Dictionary:
	## Five-button guitar: strummed with these frets held (`late`: they came a moment after the strum). Returns the note
	## that was meant: it may be one that its fret has just played by itself, and then the strum isn't for the next one.
	for t in _candidates(time):
		if t["kind"] == "buttons" and _fits(t, held):
			var played := _played_by_fret([] if late else held, time, late)
			if not played.is_empty() and absf(played["t"] - time) < absf(t["t"] - time):
				played.erase("by_fret")
				return played
			_complete(t, time)
			return t
	return {}


func _played_by_fret(held: Array, time: float, any_frets: bool) -> Dictionary:
	## The note nearest to this moment that was tapped a moment ago and hasn't had a strum yet, or {}.
	var best := {}
	for i in range(_first_index_after(time - WINDOWS["good"]), targets.size()):
		var t: Dictionary = targets[i]
		if t["t"] > time + WINDOWS["good"]:
			break
		if t.has("by_fret") and absf(time - t["by_fret"]) <= WINDOWS["good"] and (any_frets or _fits(t, held)) \
				and (best.is_empty() or absf(t["t"] - time) < absf(best["t"] - time)):
			best = t
	return best


func tap(held: Array, time: float) -> Dictionary:
	## Five-button guitar: the frets changed without a strum. That plays the next note if it's one that may be tapped
	## (a quick one after another, five_buttons.gd) and the note before it was hit.
	for t in _candidates(time):
		if not t.get("tap", false) or not _fits(t, held):
			continue
		var i := int(t["id"]) - 1
		if i >= 0 and i < targets.size() and targets[i]["state"] == "hit":
			_complete(t, time)
			t["by_fret"] = time
			return t
	return {}


func just_tapped(time: float) -> bool:
	## Whether a note that may be tapped was hit a moment ago: a strum meant for it too is no mistake.
	for i in range(_first_index_after(time - WINDOWS["good"]), targets.size()):
		var t: Dictionary = targets[i]
		if t["t"] > time + WINDOWS["good"]:
			break
		if t.get("tap", false) and t["state"] == "hit":
			return true
	return false


func pad(pad_id: String, time: float) -> Dictionary:
	## A pad press (finger drumming). Combinations complete when every pad in them is down.
	for t in _candidates(time):
		var lanes: Array = t["parts"].map(func(p): return p["lane"])
		if not pad_id in lanes or t["pressed"].has(pad_id):
			continue
		t["pressed"][pad_id] = time
		if lanes.all(func(l): return t["pressed"].has(l)):
			_complete(t, _first_press(t))
		return t
	return {}


func sing(time: float, dt: float, midi: float, clarity: float) -> Dictionary:
	## Vocals, every frame: time sung in tune builds up on the note being sung (judged when it
	## ends, in update()). In wait mode the song holds at a note until it's sung for a moment.
	## Returns {"on": in tune now, "shown": the pitch to draw (folded to the note's octave when
	## any octave counts), "active": a note is being sung}.
	var active := {}
	var near := {}
	if wait_mode:
		var nxt := next_pending()
		if not nxt.is_empty() and nxt[0]["kind"] == "sung":
			near = nxt[0]
			if holding or float(near["t"]) <= time + 0.05:
				active = near
	else:
		var i := cursor
		while i < targets.size() and float(targets[i]["t"]) <= time + 2.0:
			var t: Dictionary = targets[i]
			if t["state"] == "pending" and t["kind"] == "sung":
				if float(t["t"]) <= time and time < float(t["t"]) + float(t["d"]):
					active = t
					break
				if near.is_empty() and float(t["t"]) > time:
					near = t
			i += 1
	var ref: Dictionary = active if not active.is_empty() else near
	var shown := midi
	var on := false
	if clarity >= 0.6 and not is_nan(midi) and not ref.is_empty():
		var target_midi := float(ref["parts"][0]["midi"]) + reference_cents / 100.0
		var diff := midi - target_midi
		if octave_lenient:
			diff = fposmod(diff + 6.0, 12.0) - 6.0
			shown = target_midi + diff
		on = not active.is_empty() and absf(diff) <= pitch_tolerance
		if on:
			active["sung"] = float(active.get("sung", 0.0)) + dt
			if wait_mode and active["sung"] >= minf(0.3, float(active["d"]) * 0.5):
				_complete(active, float(active["t"]), "perfect")
	return {"on": on, "shown": shown, "active": not active.is_empty()}


func speak(time: float, spans: Array, attacks: Array) -> Dictionary:
	## Rap, every frame: when the voice has been sounding since the last one (`spans`, from-to in
	## song time), and the song times of syllables that have just begun. Each syllable counts for
	## the rapped note nearest to it. Returns {"active": a rapped note is being said, or comes
	## next, before any sung one}.
	if wait_mode:
		var nxt := next_pending()
		if nxt.is_empty() or nxt[0]["kind"] != "spoken":
			return {"active": false}
		for attack in attacks:
			if nxt[0]["state"] == "pending" and (holding or absf(attack - float(nxt[0]["t"])) <= syllable_window + GREAT_SYLLABLE):
				_complete(nxt[0], float(nxt[0]["t"]), "perfect")
		return {"active": true}
	var active := false
	var waiting := []  # rapped notes nearby, not judged yet
	var first_sung := INF  # when the next sung note starts
	var i := _first_index_after(time - 1.0)
	while i < targets.size() and float(targets[i]["t"]) <= time + 1.0:
		var t: Dictionary = targets[i]
		i += 1
		if t["kind"] == "sung" and float(t["t"]) + float(t["d"]) > time:
			first_sung = minf(first_sung, float(t["t"]))
		if t["kind"] != "spoken" or t["state"] != "pending":
			continue
		var t0 := float(t["t"])
		for span in spans:
			t["voiced"] = float(t.get("voiced", 0.0)) + maxf(0.0, minf(span.y, t0 + float(t["d"])) - maxf(span.x, t0))
		if time >= t0 - 0.5 and time < t0 + float(t["d"]) + 0.2 and first_sung > t0:
			active = true
		waiting.append(t)
	for attack in attacks:
		var best := {}
		for t in waiting:
			if best.is_empty() or absf(float(t["t"]) - attack) < absf(float(best["t"]) - attack):
				best = t
		if not best.is_empty() and (not best.has("attack")
				or absf(attack - float(best["t"])) < absf(float(best["attack"]) - float(best["t"]))):
			best["attack"] = attack
	return {"active": active}


func audio(frame_time: float, last_onset: float, midi: float, clarity: float, chroma: Array) -> Dictionary:
	## Live guitar/bass: single notes must match pitch, chords must show most of
	## their pitch classes. The attack decides the timing, and each attack plays one
	## note: a note still ringing mustn't also tick off the next one of the same pitch.
	if frame_time - last_onset > 0.25 or last_onset == _used_onset:
		return {}
	for t in _candidates(last_onset):
		var ok := false
		if t["parts"].size() == 1:
			if clarity < 0.8 or is_nan(midi):
				continue
			var diff: float = midi - (t["parts"][0]["midi"] + reference_cents / 100.0)
			var folded := fposmod(diff + 6.0, 12.0) - 6.0
			ok = absf(diff) <= 0.5 or (octave_lenient and absf(folded) <= 0.5)
		else:
			var pitches := []
			for p in t["parts"]:
				pitches.append(p["midi"])
			ok = Pitch.chord_fit(chroma, pitches) >= Pitch.CHORD_FIT
		if ok:
			_used_onset = last_onset
			_complete(t, last_onset)
			return t
	return {}


func due(time: float) -> Array:
	## The notes and chords an attack at this moment could be, the nearest first.
	return _candidates(time).filter(func(t): return t["kind"] in ["note", "chord"])


func struck(target: Dictionary, time: float) -> void:
	## Live guitar/bass: this note or chord was heard to start (string_input.gd).
	_complete(target, time)


func legato(time: float, midi: float, clarity: float) -> Dictionary:
	## Live guitar/bass: a hammer-on, pull-off or slide has no pick attack of its own, so it
	## counts when its pitch is heard (time: when that pitch began) at the right moment.
	if clarity < 0.8 or is_nan(midi):
		return {}
	for t in _candidates(time):
		if not str(t.get("tech", "")) in ["hammer", "pull", "slide"] or t["parts"].size() != 1:
			continue
		var diff: float = midi - (t["parts"][0]["midi"] + reference_cents / 100.0)
		var folded := fposmod(diff + 6.0, 12.0) - 6.0
		if absf(diff) <= 0.5 or (octave_lenient and absf(folded) <= 0.5):
			_complete(t, time)
			return t
	return {}


func replay(target: Dictionary, judgement: String, time: float) -> void:
	## Listening back: a note judged as it was when it was played.
	if target["state"] != "pending":
		return
	if judgement != "miss":
		_complete(target, time, judgement)
		return
	target["state"] = "missed"
	stats["miss"] += 1
	stats["streak"] = 0
	judged.emit(target, "miss", time)


func autoplay(now: float) -> void:
	var i := cursor
	while i < targets.size() and targets[i]["t"] <= now:
		if targets[i]["state"] == "pending":
			_complete(targets[i], targets[i]["t"])
		i += 1


func accuracy_in(start: float, end: float) -> float:
	var total := 0
	var hit := 0
	for t in targets:
		if t["t"] >= start and t["t"] < end:
			total += 1
			if t["state"] == "hit":
				hit += 1
	return 1.0 if total == 0 else hit / float(total)
