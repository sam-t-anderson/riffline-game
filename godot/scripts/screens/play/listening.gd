## Listening back: keeps the run as it's played (take.gd) and, from the results, plays it again with
## the same hits and misses and the part in the song turned down.
extends RefCounted

const Judge := preload("res://scripts/judge.gd")
const SoundDelay := preload("res://scripts/sound_delay.gd")
const Take := preload("res://scripts/take.gd")
const UI := preload("res://scripts/ui.gd")

var play: Control  ## screens/play.gd
var take := Take.new()  ## this run as it was played, to listen back to
var _clock := []  ## [real time, song time minus real time] in the frames of the last second and a half (keep_sound)
var on := false  ## the take is being played back now
var _kept := {}  ## what listening back puts aside: the real judge, targets and so on
var _making: Thread  ## turns the take into sound
var _made := {}
var _asked_from: Control  ## the results window it was asked for on
var _next := Vector3i.ZERO  ## the next judgement, note and voice point of the take to show
var _controls: Array = []  ## while it plays: the way back, and how loud you are


func _init(screen: Control) -> void:
	play = screen


func add_controls() -> void:
	var back := UI.button(tr("Back to the results"), stop, true, Vector2(230, 52))
	back.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	back.offset_left = 22
	back.offset_top = -74
	back.offset_bottom = -22
	back.offset_right = 252
	var level := UI.slider(tr("Your volume"), play.main.settings.data["take_level"], -12.0, 12.0, 1.0,
		func(v): return tr("as usual") if v == 0.0 else tr("%+d dB") % int(v), _set_level)
	level.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	level.grow_vertical = Control.GROW_DIRECTION_BEGIN
	level.offset_left = -212
	level.offset_right = -22
	level.offset_top = -14
	level.offset_bottom = -14
	level.tooltip_text = tr("How loud you are against the song")
	_controls = [back, level]
	for c in _controls:
		c.visible = false
		play.add_child(c)


func _set_level(db: float) -> void:
	## Kept for next time, and for a file of it (saving.gd).
	play.main.settings.data["take_level"] = db
	play.main.transport.set_take_level(_made, db)
	if play.sampler:
		play.sampler.gain_db = db


func leave() -> void:
	## The play screen is closing.
	if _making:
		_making.wait_to_finish()
		_making = null
	if on:
		stop()


func restarted(from: float) -> void:
	## The song goes on from somewhere else: what came after is about to be played again.
	if from > 0.0:
		take.rewind(from)
	else:
		take = Take.new()


func keep_time(now: float) -> void:
	## Every frame of playing, for keep_sound.
	## As long a stretch as the microphone's clock looks at (live_audio._keep_time): the song's clock and the
	## computer's drift apart, and over the same stretch that falls out of both.
	var real := Time.get_ticks_usec() / 1e6
	var ahead: float = now - real * play.main.transport.speed
	if not _clock.is_empty() and absf(ahead - _clock[-1][1]) > 0.2:  # moved in the song, or a new speed
		_clock.clear()
	_clock.append([real, ahead])
	while real - _clock[0][0] > 1.5:
		_clock.pop_front()


func start_if_ready() -> void:
	## Every frame: once the sound has been made, unless the player has moved on from the results.
	if _making and not _making.is_alive():
		_made = _making.wait_to_finish()
		_making = null
		play.main.notify(tr("Ready"), 0.5)
		if play.paused and play._overlay and play._overlay == _asked_from:
			start()


func taking() -> bool:
	## Runs from start to end only: a loop, wait mode or autoplay isn't a performance.
	return play.main.settings.data["listen_back"] and play.lesson.is_empty() and play.loop == Vector2.ZERO and not play.autoplay \
		and not play.judge.wait_mode and not on and not play.paused


func keep_note(what, velocity: float, t: float) -> void:
	if taking() and play.main.transport.playing:
		take.note(t, what, velocity)


func keep_sound(samples: PackedVector2Array, at_usec: int, song: PackedVector2Array) -> void:
	## The song's clock is a little ahead or behind depending on when in a block of sound it's read,
	## and samples always arrive at the same point in a block: so its average over the frames, not now.
	var speed: float = play.main.transport.speed
	if taking() and play.main.transport.playing and not _clock.is_empty():
		var ahead := 0.0
		for c in _clock:
			ahead += c[1] / _clock.size()
		var loop: RefCounted = play.main.live_audio.loop
		take.beside = take.beside or (loop != null and not is_nan(loop.seconds))
		take.sound(samples, play.main.live_audio.channel, play.main.live_audio.mix_rate, ahead + at_usec / 1e6 * speed - play._delay(), speed, song)


func ask() -> void:
	if on or _making:
		return
	_asked_from = play._overlay
	play.main.notify(tr("Getting it ready…"), 90.0)
	_making = Thread.new()
	var this := take  # (held on to: another run may begin meanwhile)
	_making.start(func() -> Dictionary: return this.tracks())


func start() -> void:
	## The run again, as it was played and judged, with the part in the song turned down.
	var transport: Node = play.main.transport
	_kept = {"judge": play.judge, "targets": play.targets, "meter": play.meter, "part": transport.part_volume, "count": transport.count_in,
		"speed": transport.speed}
	play._overlay.visible = false
	play._overlay.process_mode = Node.PROCESS_MODE_DISABLED  # a setlist's countdown waits
	play.targets = play.targets.duplicate(true)
	play.judge = Judge.new(play.targets)
	play.judge.reset(-1000.0)
	play.judge.judged.connect(play._on_judged)
	play.meter = null
	on = true
	play.paused = false
	_next = Vector3i.ZERO
	_clear_marks()
	transport.part_volume = 0.0
	transport.count_in = []
	play.tone.update()  # (quiet now, even if a part was still being made)
	transport.set_take(_made, play.main.settings.data["take_level"])
	if play.sampler:
		play.sampler.gain_db = play.main.settings.data["take_level"]
	transport.set_speed(take.speed())
	transport.seek(-1.0)
	transport.play()
	for c in _controls:
		c.visible = true
	play.say(tr("Listening back to what you played"))


func _clear_marks() -> void:
	play.bursts.clear()
	play._voice.clear()
	play.pressed.clear()
	play.pressed_lanes.clear()
	play.fx.reset()
	if play.lights:
		play.lights.reset()


func replay(now: float) -> void:
	while _next.x < take.judged.size() and take.judged[_next.x][0] <= now:
		var j: Array = take.judged[_next.x]
		play.judge.replay(play.targets[j[1]], j[2], j[3])
		_next.x += 1
	var soon := now + SoundDelay.output() * float(play.main.transport.speed)  # pads sound as they're shown
	while _next.y < take.notes.size() and take.notes[_next.y][0] <= soon:
		var n: Array = take.notes[_next.y]
		if typeof(n[1]) == TYPE_INT:
			play.pressed[n[1]] = Time.get_ticks_usec()
		else:
			play.pressed_lanes["hihat" if n[1] == "hihat-open" else n[1]] = Time.get_ticks_usec()
			if play.sampler:
				play.sampler.play(n[1], n[2])
		_next.y += 1
	while _next.z < take.voice.size() and take.voice[_next.z][0] <= now:
		play._voice.append(take.voice[_next.z])
		play._voice_on = not is_nan(take.voice[_next.z][1])
		_next.z += 1
	while not play._voice.is_empty() and play._voice[0][0] < now - play.VOICE_TRAIL:
		play._voice.pop_front()


func stop() -> void:
	var transport: Node = play.main.transport
	transport.pause()
	transport.set_take({})
	on = false
	play.paused = true
	play.judge = _kept["judge"]
	play.targets = _kept["targets"]
	play.meter = _kept["meter"]
	transport.part_volume = _kept["part"]
	transport.count_in = _kept["count"]
	transport.set_speed(_kept["speed"])
	transport.apply_volumes()
	_clear_marks()
	_made = {}
	play.tone.update()
	play._banner_until = 0
	for c in _controls:
		c.visible = false
	if play.sampler:
		play.sampler.gain_db = 0.0
	if play._overlay:
		play._overlay.process_mode = Node.PROCESS_MODE_INHERIT
		play._overlay.visible = true
