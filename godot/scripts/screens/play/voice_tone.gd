## The guide tone on the play screen: which notes it sings, made on a thread, and holding the note
## the song is waiting for.
extends RefCounted

const GuideTone := preload("res://scripts/guide_tone.gd")

const LEVEL := -13.0  ## dB

var play: Control  ## screens/play.gd
var _task := -1
var _made: Array = []  ## tracks, when the thread is done
var _again := false  ## something changed while it was busy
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
	var which: String = "mine" if play.main.settings.data["guide_tone"] else ""
	if not play.lesson.is_empty():
		which = play.guide.step().get("tone", which)
	return {"mine": [mine], "tune": [play.other_voice], "both": [mine, play.other_voice]}.get(which, []).filter(func(v): return not v.is_empty())


func update() -> void:
	## Call when the song, the part or the wish for a tone changed.
	if _task >= 0:
		_again = true
		return
	var voices := wanted()
	if voices.is_empty() or play.listening.on:
		play.main.transport.set_guides([])
		return
	_task = WorkerThreadPool.add_task(func(): _made = voices.map(func(v): return GuideTone.track(v)))


func tick() -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		if _again:
			_again = false
			update()
		else:
			play.main.transport.set_guides([] if play.listening.on else _made, LEVEL)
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
		_held = AudioStreamPlayer.new()
		_held.bus = "Music"
		_held.volume_db = LEVEL
		play.add_child(_held)
	if midi < 0:
		_held.stop()
	else:
		_held.stream = GuideTone.note(midi, 3.0)
		_held.play()


func leave() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
