## Has a part made into sound on a thread and then played along with the song (Transport.set_guides), and made
## again when something changes meanwhile. The play screen and the chart editor each have one.
extends RefCounted

var transport: Node
var kind := "guide"  ## which of the transport's tracks (Transport.set_tracks)
var _task := -1
var _made: Array = []  ## tracks, when the thread is done
var _next = null  ## [what makes the tracks, gain], if it changed while the thread was busy
var _gain := 0.0


func _init(game_transport: Node) -> void:
	transport = game_transport


func play(make: Callable, gain_db: float) -> void:
	## `make` returns the tracks. It runs on a thread, so it mustn't touch anything that changes.
	if _task >= 0:
		_next = [make, gain_db]
		return
	_gain = gain_db
	_task = WorkerThreadPool.add_task(func(): _made = make.call())


func stop() -> void:
	if _task >= 0:
		_next = [func(): return [], 0.0]
	else:
		transport.set_tracks(kind, [])


func level(gain_db: float) -> void:
	## Louder or quieter, now and when tracks being made arrive.
	_gain = gain_db
	if _next != null:
		_next[1] = gain_db
	transport.set_tracks_gain(kind, gain_db)


func busy() -> bool:
	return _task >= 0


func tick() -> void:
	## Every frame: hands the tracks over when they're ready.
	if _task < 0 or not WorkerThreadPool.is_task_completed(_task):
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	if _next != null:
		var next: Array = _next
		_next = null
		play(next[0], next[1])
	else:
		transport.set_tracks(kind, _made, _gain)
		_made = []


func leave() -> void:
	## Before the screen goes: a thread must not outlive what it works for.
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	_next = null
