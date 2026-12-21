## The player's part sung (vocals: a guide tone) or played (guitar, bass, keys, drums) by the game along with
## the song; for a singer, holding the note the song is waiting for; and note cues (note_cues.gd).
extends RefCounted

const QuietPlayer := preload("res://scripts/quiet_player.gd")
const GuideTone := preload("res://scripts/guide_tone.gd")
const PartSound := preload("res://scripts/part_sound.gd")
const PartPlayer := preload("res://scripts/part_player.gd")
const NoteCues := preload("res://scripts/note_cues.gd")
const Calibration := preload("res://scripts/calibration.gd")

const LEVEL := -13.0  ## dB

var play: Control  ## screens/play.gd
var _player: PartPlayer
var _held: AudioStreamPlayer
var _holding := -1  ## the note being held, or -1
var _cues: PartPlayer
var _cue_key := ""  ## what the cues were made for, so that they aren't made again for nothing
var _cue_gain := 0.0


func _init(screen: Control) -> void:
	play = screen


func wanted() -> Array:
	## The voices to sing, each a list of notes. A lesson's step says ("mine", "tune" or "both"); in a
	## song it's the player's own part, if they switched it on.
	if play.play_as != "vocals":
		return []
	var mine: Array = play.targets.filter(func(t): return t["kind"] == "sung").map(func(t):
		return {"t": t["t"], "d": t["d"], "midi": t["parts"][0]["midi"]})
	var which: String = "mine" if play.main.settings.data["guide_tone"] or play.by_ear.listening() else ""
	if not play.lesson.is_empty():
		which = play.guide.step().get("tone", which)
	return {"mine": [mine], "tune": [play.other_voice], "both": [mine, play.other_voice]}.get(which, []).filter(func(v): return not v.is_empty())


func update() -> void:
	## Call when the song, the part or the wish for it changed.
	if _player == null:
		_player = PartPlayer.new(play.main.transport)
	_update_cues()
	var what: String = play.play_as
	if play.listening.on:
		_player.stop()
	elif what in PartSound.PLAYED and (play.main.settings.data["hear_part"] or play.by_ear.listening()):
		var notes := PartSound.notes_of(play.targets, what)
		_player.play(func(): return PartSound.tracks(notes, what), PartSound.LEVEL[what])
	else:
		var voices := wanted()
		if voices.is_empty():
			_player.stop()
		else:
			_player.play(func(): return voices.map(func(v): return GuideTone.track(v)), LEVEL)


func _update_cues() -> void:
	## Made again only when the notes or how early they come change. Not heard while the game plays the part itself
	## (Listen, then play) or what you played is heard back.
	var s: Dictionary = play.main.settings.data
	if _cues == null:
		_cues = PartPlayer.new(play.main.transport)
		_cues.kind = "cue"
	if not (s["note_cues"] and play.play_as in NoteCues.CUED):
		if _cue_key != "":
			_cue_key = ""
			_cues.stop()
		return
	var gain := _cue_level()
	var notes := NoteCues.notes_of(play.targets, play.play_as)
	var lead := float(s["cue_lead"])
	var key := "%s %s %d %d" % [play.play_as, lead, notes.size(), hash(notes)]
	if key == _cue_key and (_cues.busy() or play.main.transport.players.has("cue:0")):
		_cue_gain = gain
		_cues.level(gain)
		return
	_cue_key = key
	_cue_gain = gain
	play.main.cue_headphones(play.play_as)
	var beats: Array = play.song["chart"]["tempo"].get("beats", []).duplicate()
	var pans := NoteCues.pans(bool(s["left_handed"]))
	var what: String = play.play_as
	_cues.play(func():
		var cues := NoteCues.cues(notes, beats, lead, what)
		return [NoteCues.track(cues, what, pans)] if not cues.is_empty() else [], gain)


func _cue_level() -> float:
	## Not heard while the game plays the part itself (Listen, then play) or what you played is heard back. With a
	## microphone, not in the first HOLD seconds it listens to songs each time the game is started: then it finds out
	## how late the loudspeakers are, and puts that right (play.gd _find_delay), which the cues' sharp starts can lead
	## astray. After that the cues are heard and that's left as it is. Not when the player set the delay.
	if play.listening.on or play.by_ear.listening():
		return -80.0
	if play.play_as in NoteCues.HEARD and play.main.live_audio.active and float(play.main.heard_for.get(play.play_as, 0.0)) < NoteCues.HOLD \
			and play.main.settings.data["input_delay_found"].get(play.play_as, 0.0) != Calibration.BY_HAND:
		return -80.0
	return NoteCues.LEVEL


func cues_heard() -> bool:
	## Note cues are on and can be heard now.
	return _cue_key != "" and _cue_level() > -80.0


func tick() -> void:
	if _cues:
		_cues.tick()
		if _cue_key != "" and _cue_level() != _cue_gain:
			_cue_gain = _cue_level()
			_cues.level(_cue_gain)
	if _player:
		_player.tick()
	_hold()


func _hold() -> void:
	## Wait mode: the song stands still, so the note it's waiting for is held here.
	var midi := -1
	if play.waiting and play.main.transport.has_guides():
		var next: Array = play.judge.next_pending()
		if not next.is_empty() and next[0]["kind"] == "sung":
			midi = int(next[0]["parts"][0]["midi"])
	if midi == _holding and (midi < 0 or _held.playing):
		return
	_holding = midi
	if _held == null:
		if midi < 0:
			return
		_held = QuietPlayer.new()
		_held.bus = "Music"
		_held.volume_db = LEVEL
		play.add_child(_held)
	if midi < 0:
		_held.stop()
	else:
		_held.stream = GuideTone.note(midi, 3.0)
		_held.play()


func leave() -> void:
	if _cues:
		_cues.leave()
	if _player:
		_player.leave()
