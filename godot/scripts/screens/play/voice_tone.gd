## The player's part sung (vocals: a guide tone) or played (guitar, bass, keys, drums) by the game along with
## the song; and, for a singer, holding the note the song is waiting for.
extends RefCounted

const QuietPlayer := preload("res://scripts/quiet_player.gd")
const GuideTone := preload("res://scripts/guide_tone.gd")
const PartSound := preload("res://scripts/part_sound.gd")
const PartPlayer := preload("res://scripts/part_player.gd")

const LEVEL := -13.0  ## dB

var play: Control  ## screens/play.gd
var _player: PartPlayer
var _held: AudioStreamPlayer
var _holding := -1  ## the note being held, or -1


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


func tick() -> void:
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
	if _player:
		_player.leave()
