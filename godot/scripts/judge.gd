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
		if wait_mode or now - t["t"] <= WINDOWS["good"] + miss_delay:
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


func _complete(target: Dictionary, time: float) -> void:
	var offset := absf(time - target["t"])
	var judgement := "good"
	if offset <= WINDOWS["perfect"]:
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
