## A guitar that's a game controller, as somebody plays it: the frets held when it's strummed say which note is meant.
## The play screen has one of these, and band mode one for every such player. What a strum hits is up to judge.gd.
extends RefCounted

const Controllers := preload("res://scripts/controllers.gd")
const LATE_FRET := 0.07  ## seconds after a strum in which its frets may still come

var on_stray := Callable()  ## told when (in the song) there was a strum that fitted nothing
var waiting := NAN  ## when (in the song) there was a strum that fits nothing yet
var _usec := 0  ## ...and by the clock: a song that waits for the player stands still
var _forgiven := false  ## ...if its frets never come, it was for a note that had just been tapped: no mistake


func button(judge: Object, part: String, down: bool, held: Array, t: float, time_usec: int) -> void:
	## A fret or the strum bar moved at `t` in the song; `held` are the frets down now.
	if part in Controllers.STRUMS:
		if not down:
			return
		give_up()
		if judge.strum(held, t).is_empty():
			waiting = t
			_usec = time_usec
			_forgiven = judge.just_tapped(t)
		return
	if not part in Controllers.FRETS:
		return
	if _forgiven and not judge.tap(held, t).is_empty():  # (the strum was for the note before)
		return
	if not is_nan(waiting) and time_usec - _usec <= int(LATE_FRET * 1e6) and not judge.strum(held, waiting, true).is_empty():
		clear()
		return
	judge.tap(held, t)


func settle(now_usec: int) -> void:
	## Every frame: a strum whose frets haven't come by now fitted nothing.
	if not is_nan(waiting) and now_usec - _usec > int(LATE_FRET * 1e6):
		give_up()


func give_up() -> void:
	if not is_nan(waiting) and not _forgiven and on_stray.is_valid():
		on_stray.call(waiting)
	clear()


func clear() -> void:
	waiting = NAN
	_forgiven = false
