## Listen, then play: the song two bars at a time. First the game plays them (your part turned up in the song and
## played by the game too, the notes playing themselves on the highway), then it's your turn. 80 % or more moves on
## to the next two; less, and you hear them again. At the end, the whole song in one go.
extends RefCounted

const BarStrip := preload("res://scripts/bar_strip.gd")
const Words := preload("res://scripts/words.gd")

const BARS := 2  ## heard, then played
const ENOUGH := 0.8  ## of the notes in them, to move on

var play: Control  ## screens/play.gd
var on := false
var phase := ""  ## "listen" or "play"
var first := 0  ## the first of the bars being learned
var _bars: Array = []
var _stats := {}  ## the judge's numbers before the game played the bars itself


func _own_stats() -> void:
	## What the game played while you listened doesn't count as yours: hits, score and streak as they were.
	if not _stats.is_empty():
		play.judge.stats = _stats.duplicate(true)
		_stats = {}


func _init(screen: Control) -> void:
	play = screen


func bar_at(t: float) -> int:
	for i in _bars.size():
		if t < float(_bars[i]["end"]):
			return i
	return 0


func new_notes() -> void:
	## Another difficulty: new notes, and a judge that has counted nothing yet.
	if on:
		_bars = BarStrip.measure(play.song, play.targets)
		if phase == "listen":
			_stats = play.judge.stats.duplicate(true)


func start(from_bar := 0) -> bool:
	## False when the song's bars aren't known.
	_bars = BarStrip.measure(play.song, play.targets)
	if _bars.is_empty():
		play.say(Words.t("This song's bars aren't known, so it can't go two bars at a time."), 4.0)
		return false
	on = true
	first = clampi(from_bar, 0, _bars.size() - 1)
	_listen("")
	return true


func stop() -> void:
	if not on:
		return
	if phase == "listen":
		_own_stats()
	on = false
	phase = ""
	play.autoplay = false
	play.loop = Vector2.ZERO
	_loud(false)


func finish_pass(accuracy: float) -> void:
	## At the end of each time round the bars.
	if phase == "listen":
		_turn()
	elif accuracy < ENOUGH:
		_listen(Words.t("%d%%: listen again.") % roundi(accuracy * 100.0))
	elif first + BARS >= _bars.size():
		stop()
		play.say(Words.t("%d%%: that's the whole song, two bars at a time. Now all of it in one go.") % roundi(accuracy * 100.0), 5.0)
		play.restart_from(0.0)
	else:
		first += BARS
		_listen(Words.t("%d%%: on to the next.") % roundi(accuracy * 100.0))


func listening() -> bool:
	return on and phase == "listen"


func _span() -> Vector2i:
	return Vector2i(first, mini(first + BARS - 1, _bars.size() - 1))


func _name() -> String:
	return Words.section(BarStrip.name_of(_span().x, _span().y))


func _listen(before: String) -> void:
	if phase != "listen":
		_stats = play.judge.stats.duplicate(true)  # (put back once it's the player's turn)
	phase = "listen"
	play.loop = Vector2(_bars[_span().x]["start"], _bars[_span().y]["end"])
	play.autoplay = true
	play.assisted = true
	_loud(true)
	play.restart_from(play.loop.x)
	play.say(((before + "  ") if before != "" else "") + Words.t("Listen: %s") % _name(), 3.0)


func _turn() -> void:
	_own_stats()
	phase = "play"
	play.autoplay = false
	_loud(false)
	play.restart_from(play.loop.x)
	play.say(Words.t("Your turn: %s") % _name(), 3.0)


func _loud(listen: bool) -> void:
	## While listening your part is turned up in the song, and the game plays it too.
	var transport: Node = play.main.transport
	transport.part_volume = 1.0 if listen else float(play.main.settings.data["part_volume"])
	transport.apply_volumes()
	play.tone.update()
