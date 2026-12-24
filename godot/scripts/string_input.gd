## A guitar or bass, by its sound, heard by the judge. Shared by the play screen and band mode (each player has
## their own).
##
## Each attack (string_ear.gd) is checked against the notes that are due around it (note_check.gd): soon, for a hit
## that's beyond doubt, and once more when there's enough sound to be fair to the others. Beside that, a string that
## sounds alone is known by its pitch, sooner still; and a pitch that changes without an attack is a hammer-on, a
## pull-off or a slide.
extends RefCounted

const Calibration := preload("res://scripts/calibration.gd")

## Seconds a new pitch played without an attack is recognised after it starts: about one and a half pitch windows
## (3 periods of the lowest note, live_audio.gd PROFILES), as measured by the test-play bot's legato bass.
const LEGATO_LAG := {"bass": 0.16, "guitar": 0.065}
const StringEar := preload("res://scripts/string_ear.gd")
const NoteCheck := preload("res://scripts/note_check.gd")

const EARLY := 0.06  ## seconds of sound after an attack for the first look...
const LATE := 0.128  ## ...and the second
const NEED_EARLY := 0.85  ## how likely a note has to be, right when it's due...
const NEED := 0.55
const FAR := 0.35  ## ...and how much likelier at the very edge of being on time: it may be the one before
const OWN := 0.5  ## beside loudspeakers: how much of a note has to be more than the song's own
const SAME := 0.05  ## seconds: attacks this close are one
const RECENT := 1.0  ## seconds an attack that counted is remembered
const SURE := 0.8  ## clarity of a pitch that counts as known
const JUMP := 4.0  ## how much sharper a corner the sound has where some of it was lost than anywhere near (a pluck: 1 to 3)...
const FRESH := 0.1  ## ...and how much of what sounds after that is new, at most, when nothing was plucked there
const CORNER := 1.3  ## the same for a note that's plucked again, which brings little that's new: a slight corner...
const EVEN := 0.05  ## ...in a sound that otherwise just fades (string_ear.gd) is lost sound too
const ELSE := 0.02  ## how much of another note may seem new when one that's sounding is plucked again
const LEAD := 1.05  ## how much clearer it has to sound than the frets beside it
const AGAIN := 0.95  ## how likely it is then that it was

var play_as: String
var ear := StringEar.new()
var _brought := {}  ## what the latest attack looked at brought, and...
var _brought_by := Vector2i(-1, -1)  ## ...which that was: [its sample, whether it was the early look]
var _looked := {}  ## attacks (their sample) that had their first look
var _done := -1  ## attacks up to this sample are dealt with
var _early_hits := {}  ## attacks after that one already counted on their first look
var _counted := PackedVector2Array()  ## the latest attacks that were hits (a strum is several, and the next may count before the last of them is looked at): song time, and sound heard by then
var _onset_usec := -1  ## the latest attack heard...
var _onset_t := NAN  ## ...and its song time, fixed once its pitch is known
var _pitch := -1  ## the pitch heard now (rounded), for notes played without an attack...
var _pitch_t := NAN  ## ...and the song time it began


func _init(part: String) -> void:
	play_as = part


func listen(live: Node, judge, settings: Dictionary, now: float, speed: float, song_time: Callable) -> Dictionary:
	## Every frame. `now`: the song time; `song_time(usec)`: that of a moment. Returns what was heard (analyse()).
	var heard: Dictionary = live.analyse(440.0)  # the judge applies the recording's reference offset
	# What's played reaches the game this much later: the judge's clock runs that far behind, so a late-arriving
	# note isn't given up on (or an attack thought stale) too soon.
	var arriving := now - Calibration.delay_seconds(settings, play_as) * speed
	var onset: int = heard["last_onset_usec"]
	if onset != _onset_usec:
		_onset_usec = onset
		_onset_t = NAN
	# An attack's time is fixed once, when what was played is known: its delay depends on its pitch (low notes are
	# recognised later), and the judge counts each attack once.
	var known: bool = heard["clarity"] >= SURE and not is_nan(heard["midi"])
	if onset >= 0 and is_nan(_onset_t) and (known or heard["chroma"].max() > 0.0):
		_onset_t = float(song_time.call(onset)) - Calibration.audio_delay_seconds(settings, play_as, heard["midi"] if known else NAN) * speed
	if not is_nan(_onset_t) and not _has_counted(_onset_t) and _is_own(live, onset, roundi(heard["midi"]) if known else -1, judge, _onset_t):
		if not judge.audio(arriving, _onset_t, heard["midi"], heard["clarity"], heard["chroma"]).is_empty():
			_count(_onset_t)
	if live.ear != ear:
		live.listen_with(ear)
		_looked.clear()
		_done = -1
		_early_hits.clear()
	ear.a4 = 440.0 * pow(2.0, judge.reference_cents / 1200.0)
	for attack in ear.attacks.duplicate():
		_look_at(attack, roundi(heard["midi"]) if known else -1, live, judge, settings, speed, song_time)
	# Hammer-ons, pull-offs and slides: a new pitch with no attack. The pitch window holds about half of the old
	# note when the new one is first recognised.
	var rounded := roundi(heard["midi"]) if known else -1
	if rounded != _pitch:
		_pitch = rounded
		_pitch_t = arriving - LEGATO_LAG.get(play_as, 0.03) * speed if known else NAN
	if known and not is_nan(_pitch_t) and not (ear.room.comes_back and ear.room.own(10) < OWN):
		judge.legato(_pitch_t, heard["midi"], heard["clarity"])
	return heard


func _has_counted(at: float) -> bool:
	for hit in _counted:
		if absf(at - hit.x) <= SAME and _is_recent(hit):
			return true
	return false


func _is_recent(hit: Vector2) -> bool:
	return absf(ear.heard() / ear.rate - hit.y) < RECENT  # (in a loop the same song time comes again)


func _count(at: float) -> void:
	var lately := PackedVector2Array([Vector2(at, ear.heard() / ear.rate)])
	for hit in _counted:
		if _is_recent(hit):
			lately.append(hit)
	_counted = lately


func _again(brought: Dictionary, every: PackedFloat32Array, clear: int) -> int:
	## The note that's sounding, when it has been plucked once more, or -1. What was there before leaves little of it that's
	## new. So it goes by what's heard, as long as no other note is new: by its pitch or, where plucks follow each other
	## too fast for a clear one, by which note's overtones are the strongest.
	if clear < 0:
		var sounding := NoteCheck.all_strings(brought["all"])
		var most := 0
		for i in sounding.size():
			if sounding[i] > sounding[most]:
				most = i
		clear = NoteCheck.LOWEST + most
		if not _stands_out(sounding, clear, [clear]):
			return -1
	return clear if _nothing_else(every, [clear]) else -1


func _strummed_again(brought: Dictionary, every: PackedFloat32Array, pitches: Array) -> bool:
	## The same for a chord: all of it sounds, and no other note is new.
	var sounding := NoteCheck.all_strings(brought["all"])
	return pitches.all(func(midi): return _stands_out(sounding, midi, pitches)) and _nothing_else(every, pitches)


func _is(midi: int, pitches: Array, judge) -> bool:
	return midi >= 0 and pitches.size() == 1 and (pitches[0] == midi or judge.octave_lenient and posmod(midi - pitches[0], 12) == 0)


func _stands_out(sounding: PackedFloat32Array, midi: int, among: Array) -> bool:
	## Whether this note sounds clearer than the frets beside it (but for those that are `among` the ones meant).
	var i := midi - NoteCheck.LOWEST
	if i < 0 or i >= sounding.size():
		return false
	for beside in [i - 1, i + 1]:
		if beside >= 0 and beside < sounding.size() and not among.has(NoteCheck.LOWEST + beside) and sounding[i] < sounding[beside] * LEAD:
			return false
	return true


func _nothing_else(every: PackedFloat32Array, pitches: Array) -> bool:
	## Whether nothing is newer than these notes, apart from what shares overtones with them.
	var it := 0.0
	var other := 0.0
	for i in every.size():
		var midi := NoteCheck.LOWEST + i
		if pitches.has(midi):
			it = maxf(it, every[i])
		elif not pitches.any(func(p): return posmod(midi - int(p), 12) in [0, 5, 7]):
			other = maxf(other, every[i])
	return other <= it + ELSE


func _what(attack: Array, early: bool) -> Dictionary:
	var which := Vector2i(attack[0], int(early))
	if which != _brought_by:
		_brought_by = which
		_brought = ear.brought(attack, EARLY if early else LATE)
	return _brought


func _is_own(live: Node, onset: int, clear: int, judge, time: float) -> bool:
	## Whether a note came from the player, and not from the loudspeakers: the song has the same part in it.
	if ear.room == null or not ear.room.comes_back:  # (the ear starts a moment after the screen)
		return true
	for attack in ear.attacks:
		if absf(live.usec_of(ear.sample_of(attack)) - onset) > SAME * 1e6 or not ear.ready_for(attack, EARLY):
			continue
		var pitches := [clear]
		if clear < 0:
			var due: Array = judge.due(time)
			if due.is_empty():
				return false
			pitches = due[0]["parts"].map(func(p): return int(p["midi"]))
		if NoteCheck.own(_what(attack, not ear.ready_for(attack, LATE)), pitches) >= OWN:
			return true
	return false


func _look_at(attack: Array, clear: int, live: Node, judge, settings: Dictionary, speed: float, song_time: Callable) -> void:
	var id: int = attack[0]
	if id <= _done or _early_hits.has(id):
		return
	var early := not ear.ready_for(attack, LATE)
	if early and (play_as == "bass" or _looked.has(id) or not ear.ready_for(attack, EARLY)):
		return  # (a bass string has hardly swung twice by then)
	_looked[id] = true
	if not early:
		_done = id
		_looked.clear()
	var time: float = float(song_time.call(live.usec_of(ear.sample_of(attack))))
	var due: Array = judge.due(time - Calibration.delay_seconds(settings, play_as) * speed)
	if due.is_empty():
		return
	var jump := ear.jump(attack)
	if jump >= JUMP and ear.fresh(attack) < FRESH:
		return
	var plucked := jump < JUMP and (jump < CORNER or ear.changed(attack) >= EVEN)
	var brought := _what(attack, early)
	var every := NoteCheck.all_strings(brought["new"])
	var again := _again(brought, every, clear) if plucked else -1
	# The pitch that's heard, when there's a clear one: a fret beside the one that's due sounds much like it, but then
	# this is likelier still.
	var instead := NoteCheck.likely(brought, [clear], every, early, play_as == "bass") if clear >= 0 else 0.0
	var best := {}
	var most := 0.0
	for target in due:  # the nearest first; one further away has to be clearly likelier
		var pitches: Array = target["parts"].map(func(p): return int(p["midi"]))
		var kind := "note" if pitches.size() == 1 else "chord"
		var likely := NoteCheck.likely(brought, pitches, every, early, play_as == "bass")
		if judge.octave_lenient and kind == "note":
			for octave in [-12, 12]:
				likely = maxf(likely, NoteCheck.likely(brought, [pitches[0] + octave], every, early, play_as == "bass"))
		if _is(again, pitches, judge) or kind == "chord" and plucked and _strummed_again(brought, every, pitches):
			likely = maxf(likely, AGAIN)
		if kind == "note" and instead > likely and clear != pitches[0] and not (judge.octave_lenient and posmod(clear - pitches[0], 12) == 0):
			continue
		var played_at: float = time - Calibration.audio_delay_seconds(settings, play_as, float(pitches[0])) * speed
		var off: float = clampf((absf(played_at - float(target["t"])) - 0.04) / 0.1, 0.0, 1.0) if not judge.wait_mode else 0.0
		if ear.room.comes_back and NoteCheck.own(brought, pitches) < OWN:
			continue
		if likely >= minf(0.97, (NEED_EARLY if early else NEED) + FAR * off) and likely > most + (0.0 if best.is_empty() else 0.25):
			best = target
			most = likely
	if best.is_empty() and not early and plucked:  # in 16th notes that long a look holds two plucks
		var short := ear.brought(attack, EARLY)
		every = NoteCheck.all_strings(short["new"])
		again = _again(short, every, -1)
		for target in due:
			var pitches: Array = target["parts"].map(func(p): return int(p["midi"]))
			if (_is(again, pitches, judge) or pitches.size() > 1 and _strummed_again(short, every, pitches)) and not (ear.room.comes_back and NoteCheck.own(short, pitches) < OWN):
				best = target
				break
	if best.is_empty():
		return
	var at: float = time - Calibration.audio_delay_seconds(settings, play_as, float(best["parts"][0]["midi"])) * speed
	if _has_counted(at):  # it has been heard as that already
		return
	_count(at)
	if early:
		_early_hits[id] = true  # (its own later look isn't needed; an earlier attack's still is)
	else:
		_done = id
		_looked.clear()
		for k in _early_hits.keys():
			if k <= id:
				_early_hits.erase(k)
	judge.struck(best, at)
