## Playing a song: input -> judge -> playfield, plus the pause/practice menu and results.
## With a lesson (a tutorial or "Learn this song"), it runs the lesson's steps.
extends Control

const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Songs := preload("res://scripts/songs.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Targets := preload("res://scripts/targets.gd")
const Judge := preload("res://scripts/judge.gd")
const Playfield := preload("res://scripts/playfield.gd")
const KitGeometry := preload("res://scripts/kit_geometry.gd")
const Lessons := preload("res://scripts/lessons.gd")
const Tuner := preload("res://scripts/tuner.gd")
const FanGeometry := preload("res://scripts/fan_geometry.gd")
const StageFx := preload("res://scripts/stage_fx.gd")
const VoiceInput := preload("res://scripts/voice_input.gd")
const GradeBadge := preload("res://scripts/grade_badge.gd")
const IntroCard := preload("res://scripts/intro_card.gd")
const Covers := preload("res://scripts/covers.gd")
const CountIn := preload("res://scripts/count_in.gd")
const BarStrip := preload("res://scripts/bar_strip.gd")
const Follow := preload("res://scripts/follow.gd")
const Take := preload("res://scripts/take.gd")
const Race := preload("res://scripts/race.gd")
const HandsFree := preload("res://scripts/hands_free.gd")
const PadLights := preload("res://scripts/pad_lights.gd")
const PadSampler := preload("res://scripts/pad_sampler.gd")
const LedOut := preload("res://scripts/led_out.gd")
const SongMedia := preload("res://scripts/song_media.gd")
const FailMeter := preload("res://scripts/fail_meter.gd")
const MelodicPads := preload("res://scripts/melodic_pads.gd")
const Calibration := preload("res://scripts/calibration.gd")
const TimingChart := preload("res://scripts/timing_chart.gd")

const RESUME_MS := 1500  ## the 3-2-1 before a paused song carries on
const BASE_LOOKAHEAD := 2.4  ## seconds of song on screen at note speed 1.0

const LEAD_IN := 2.0
## Seconds a new pitch played without an attack is recognised after it starts: about one and a
## half pitch windows (3 periods of the lowest note, live_audio.gd PROFILES), as measured by
## the test-play bot's legato bass (bass-legato).
const LEGATO_LAG := {"bass": 0.16, "guitar": 0.065}
const STEM_FOR := {"guitar": "guitar", "bass": "bass", "keys": "keys", "drums": "drums", "pads": "drums",
	"vocals": "vocals"}
const VOICE_TRAIL := 1.5  ## seconds of the singer's pitch line kept on screen

var main: Node
var song: Dictionary
var play_as := "drums"
var lesson: Dictionary = {}  ## {} for a normal play
var step_index := 0
var step_passed := false

var difficulty := 2
var mode := "names"
var perspective := true
var autoplay := false
var paused := false
var waiting := false
var wait_t := 0.0
var loop := Vector2.ZERO
var trainer := false

var judge: Judge
var targets: Array = []
var tuning: Dictionary = {}
var flats := false
var bursts: Array = []
var pressed := {}
var pressed_lanes := {}
var heard := {}

var playfield: Control
var _overlay: Control
var _lesson_panel: PanelContainer
var _lesson_status: Label
var _flags: Label
var pad_kit: Dictionary = {}  ## the song's own pad kit (finger drumming), when it has one
var melodic := false  ## pads play the keys part, laid out in fourths (Settings: what the pads play)
var lights: PadLights
var sampler: Node
var led: Node
var _last_pass := -1.0  ## accuracy of the last step's passing run, or -1
var _banner := ""
var _banner_until := 0
var meter: FailMeter  ## null unless failing songs is on (never in lessons)
var _onset_usec := -1  ## the latest attack heard (guitar/bass)...
var _onset_t := NAN  ## ...and its song time, fixed once its pitch is known
var _legato_pitch := -1  ## the pitch heard now (rounded), for notes played without an attack...
var _legato_t := NAN  ## ...and the song time it began
var offsets: Array = []  ## hit time minus note time, for every hit this run (the timing chart)
var assisted := false  ## autoplay, wait mode or a slower speed was used: not a personal best
var follow: Follow  ## the difficulty goes with how you play, or null
var take := Take.new()  ## this run as it was played, to listen back to
var _clock := []  ## song time minus real time in each of the last frames (_keep_sound)
var _listening := false  ## ...which is happening now
var _kept := {}  ## what listening back puts aside: the real judge, targets and so on
var _making := -1  ## the thread task turning the take into sound
var _made := {}
var _asked_from: Control  ## the results window it was asked for on
var _next := Vector3i.ZERO  ## the next judgement, note and voice point of the take to show
var _stop_button: Button
var race := Race.new()  ## this run against your best one
var _resume_at := 0  ## msec when a resume countdown ends, or 0
var _devices := 0
var _passes := 0  ## times round the loop
const DAILY_PASSES := 4  ## of the hard bars, before that step of today's practice counts as done
var fx := StageFx.new()  ## streak callouts; the backdrop follows the multiplier and the beat
var _downbeats := {}
var _cover: Texture2D  ## the album's cover, when the song has one
var _front: Control
var _pause_note := ""
var _voice: Array = []  ## vocals: [time, pitch shown] of the singer, newest last
var _voice_on := false
var _played_seconds := 0.0  ## time spent actually playing (not paused or watching), for the practice log
var _logged := false


func _ready() -> void:
	var s: Dictionary = main.settings.data
	difficulty = s["difficulty"]
	mode = s["mode"]
	perspective = s["perspective"]
	if s["backgrounds"]:
		var bg := SongMedia.background_node(song)
		if bg:
			bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(bg)
			var dim := ColorRect.new()
			dim.color = Color(0.03, 0.04, 0.07, s["background_dim"])
			dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(dim)
	playfield = Playfield.new()
	playfield.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	playfield.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(playfield)
	_cover = Covers.of(song, 264) if Covers.path_of(song) != "" else null
	_front = Control.new()  # a child of its own: children draw over this screen's own _draw
	_front.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_front.draw.connect(_draw_front)
	add_child(_front)
	var pause_button := UI.button("II", toggle_pause, false, Vector2(52, 46))
	pause_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	pause_button.offset_left = -64
	pause_button.offset_right = -12
	pause_button.offset_top = 14
	pause_button.offset_bottom = 60
	add_child(pause_button)
	_stop_button = UI.button("Back to the results", _stop_listening, true, Vector2(230, 52))
	_stop_button.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_stop_button.offset_left = 22
	_stop_button.offset_top = -74
	_stop_button.offset_bottom = -22
	_stop_button.offset_right = 252
	_stop_button.visible = false
	add_child(_stop_button)
	_flags = UI.label("", 13, D.GOOD, true)  # above the highway, which would cover a drawn label
	_flags.position = Vector2(250, 62)
	add_child(_flags)
	if not lesson.is_empty() and song["origin"] == "lesson":
		difficulty = 4  # lessons are written note for note
	melodic = play_as == "pads" and s.get("pads_layout", "kit") == "melodic" and MelodicPads.available(song)
	_setup_pads()
	if s["fail_mode"] != "off" and lesson.is_empty():
		meter = FailMeter.new(s["fail_mode"])
	rebuild()
	var transport: Node = main.transport
	var files := Songs.audio_files(song)
	if files.is_empty():  # lessons have no recording: a metronome instead
		var tempo: Dictionary = song["chart"]["tempo"]
		transport.load_click(tempo["beats"], tempo["downbeats"], Songs.duration(song))
	else:
		transport.load_song(files, Songs.duration(song), "keys" if melodic else STEM_FOR[play_as], main.song_gain(song))
	transport.set_tempo(song["chart"]["tempo"], s["count_in"], s["metronome"])
	transport.part_volume = s["part_volume"]
	transport.apply_volumes()
	transport.ended.connect(_on_ended)
	main.input_hub.note.connect(_on_note)
	main.input_hub.keyboard_mode = "keys" if play_as == "keys" else "drums"
	if play_as in ["guitar", "bass", "vocals"]:
		main.live_audio.on_sound = _keep_sound
	main.live_audio.profile = play_as if play_as in ["bass", "vocals"] else "guitar"
	if not lesson.is_empty():
		start_step(0)
		return
	transport.set_speed(s["speed"])
	restart_from(0.0)
	if not s["seen_hint"].get(play_as, false) and main.screenshot_dir.is_empty():
		_show_hint()
	_devices = main.input_hub.devices().size()
	main.input_hub.devices_changed.connect(_on_devices_changed)


func _exit_tree() -> void:
	if _making >= 0:
		WorkerThreadPool.wait_for_task_completion(_making)
	if _listening:
		_stop_listening()
	main.live_audio.on_sound = Callable()
	main.transport.pause()
	if led:
		led.stop()
	main.transport.extra_parts = []
	if main.transport.ended.is_connected(_on_ended):
		main.transport.ended.disconnect(_on_ended)
	if main.input_hub.note.is_connected(_on_note):
		main.input_hub.note.disconnect(_on_note)
	if main.input_hub.devices_changed.is_connected(_on_devices_changed):
		main.input_hub.devices_changed.disconnect(_on_devices_changed)
	_log_run(false)
	main.settings.data["mode"] = mode
	main.settings.data["perspective"] = perspective
	main.settings.save()


func rebuild() -> void:
	var s: Dictionary = main.settings.data
	var keyboard: Vector2i = main.settings.keyboard()
	var tuning_id: String = main.settings.tuning_for(song["id"], play_as)
	var hand: String = {"left": "L", "right": "R"}.get(s.get("keys_hand", "both"), "") if play_as == "keys" else ""
	var build := func(level: int) -> Dictionary:
		return MelodicPads.build(song, level) if melodic else Targets.build(song, play_as, level, keyboard, tuning_id, hand)
	var result: Dictionary = build.call(difficulty)
	targets = result["targets"]
	follow = null
	if s["follow_me"] and lesson.is_empty() and play_as != "vocals":
		follow = Follow.new(range(1, 5).map(func(l): return build.call(l)["targets"]), difficulty, song["chart"]["tempo"]["downbeats"])
	tuning = result["tuning"]
	flats = result["flats"]
	var wait: bool = judge.wait_mode if judge else s["wait_mode"]
	judge = Judge.new(targets)
	judge.wait_mode = wait
	judge.octave_lenient = s["vocals_any_octave"] if play_as == "vocals" else s["octave_lenient"]
	judge.pitch_tolerance = Instruments.VOCAL_TOLERANCE[clampi(difficulty, 1, 4) - 1]
	judge.syllable_window = Instruments.SYLLABLE_WINDOW[clampi(difficulty, 1, 4) - 1]
	judge.miss_delay = 0.25 if play_as in ["guitar", "bass"] else 0.0  # pitch needs audio after the attack
	judge.reference_cents = song["chart"]["reference"].get("offsetCents", 0.0)
	judge.judged.connect(_on_judged)
	_relayout()


func _relayout() -> void:
	if not pad_kit.is_empty():
		playfield.layout = Playfield.make_pad_layout(pad_kit, mode, flats)
		# The parts you play are turned down in the backing: drums, then bass (Hard), then harmony (Expert).
		main.transport.extra_parts = [] if melodic else (["bass"] if difficulty >= 3 else []) + \
			(["guitar", "keys", "other"] if difficulty >= 4 else [])
		main.transport.apply_volumes()
		return
	var shown: Array = follow.levels[-1] if follow else targets  # room for every note that may come
	playfield.layout = Playfield.make_layout(play_as, mode, shown, tuning, main.settings.keyboard(), flats,
		main.settings.data["drum_style"], main.settings.data["left_handed"])


func _setup_pads() -> void:
	## The song's pad kit: its sounds, the light picture, and the Launchpad's LEDs.
	var s: Dictionary = main.settings.data
	if melodic:
		pad_kit = MelodicPads.kit(song, Songs.uses_flats(song))
		sampler = PadSampler.new()
		add_child(sampler)
		sampler.load_tones(pad_kit)
	elif play_as != "pads" or not song["chart"].has("pads") or not song.get("folder"):
		return
	else:
		pad_kit = song["chart"]["pads"]
		sampler = PadSampler.new()
		add_child(sampler)
		sampler.load_kit(song["folder"], pad_kit)
	lights = PadLights.new()
	for key in s["pad_colors"]:
		lights.colors[key] = Color(s["pad_colors"][key])
	lights.effects_on = s["pad_effects"]
	lights.effect_set = s["pad_effect_set"]
	for sound in pad_kit["sounds"]:
		lights.base[Targets.pad_cell(sound)] = Color(sound["color"])
	for key in pad_kit.get("by_cell", {}):  # melodic: every pad has a note, each lit softly
		var cell := Vector2i(int(key.get_slice(",", 0)), int(key.get_slice(",", 1)))
		lights.base[cell] = Color(MelodicPads.color_for(int(str(pad_kit["by_cell"][key]).substr(1))))
	if s["pad_lights"] and main.screenshot_dir.is_empty():
		led = LedOut.new()
		add_child(led)
		led.start(main.importer.engine, main.input_hub.devices(), main.input_hub.midi_plugin())


func _press_pad(cell: Vector2i, velocity: float, t: float) -> void:
	var sound: Dictionary = playfield.layout["by_cell"].get(cell, {})
	if sound.is_empty():
		return
	sampler.play(sound["id"], velocity)
	_keep_note(sound["id"], velocity, t)
	pressed_lanes[sound["id"]] = Time.get_ticks_usec()
	if judge.pad(sound["id"], t).is_empty():
		_stray(t)


func restart_from(t: float) -> void:
	waiting = false
	if follow and t <= 0.0 and follow.steps.size() > 1:  # back to the level it starts on
		_log_run(false)
		difficulty = follow.steps[0][1]
		rebuild()
	var lead := _lead_in() if t <= 0.0 else LEAD_IN  # further in, the song itself counts you in
	judge.reset(t - lead)
	if t > 0.0:
		take.rewind(t - lead)
	else:
		take = Take.new()
		_log_run(false)  # a restart: the run so far still counts as practice
		judge.reset_stats()
		fx.reset()
		offsets.clear()
		assisted = judge.wait_mode or autoplay or main.transport.speed < 0.999 or one_hand() or follow != null
		race.start(main.scores.best(song["id"], play_as, difficulty) if lesson.is_empty() else {})
		if meter:
			meter.reset()
	main.transport.seek(t - lead)
	main.transport.play()


func _lead_in() -> float:
	return CountIn.lead_in(main.transport.count_in, LEAD_IN)


func freeze_at(t: float) -> void:
	## For screenshots: everything before `t` counts as played, then hold still.
	main.transport.pause()
	main.transport.seek(t - 0.02)
	judge.autoplay(t - 0.02)
	main.transport.seek(t)
	# Autoplay just judged everything at once: keep the last half-second of hits, at their real ages.
	var now_usec := Time.get_ticks_usec()
	bursts = bursts.filter(func(b): return b["t"] > t - 0.45)
	fx.callout = {}
	for b in bursts:
		b["born"] = now_usec - int((t - b["t"]) * 1e6)
	if lights:
		lights.reset()
		for b in bursts:
			var cell: Vector2i = playfield.layout["cells"].get(b["key"], Vector2i(-1, -1))
			lights.hit(cell, now_usec / 1e6 - (t - b["t"]), b["color"])


func say(text: String, seconds := 2.5) -> void:
	_banner = text
	_banner_until = Time.get_ticks_msec() + int(seconds * 1000)


# ---- input -------------------------------------------------------------------------------------

func _song_time(t_usec: int) -> float:
	## The song time of a moment, before the instrument's input delay is taken off.
	var speed: float = main.transport.speed
	return main.transport.now() - (Time.get_ticks_usec() - t_usec) / 1e6 * speed


func _delay(input_id := "") -> float:
	## The instrument's input delay (and this key's, drum's or pad's own correction), in song time.
	return Calibration.delay_seconds(main.settings.data, play_as, input_id) * main.transport.speed


func _on_note(midi: int, _velocity: float, on: bool, time_usec: int, _source: String) -> void:
	if _listening:
		return
	if not on:
		take.release(midi, _song_time(time_usec) - _delay())
	if not on or paused:
		return
	var t := _song_time(time_usec)
	if not pad_kit.is_empty():
		var cell: Vector2i = led.cell_for_note(midi) if led and led.active() else Instruments.launchpad_pad(midi)
		_press_pad(cell, _velocity, t - _delay("%d,%d" % [cell.x, cell.y]))
		return
	if play_as == "drums" or play_as == "pads":
		var lane := Instruments.lane_for_note(main.settings.data["drum_map"], midi)
		t -= _delay(Calibration.pad_id(midi) if play_as == "pads" else lane)
		if lane != "":
			_keep_note("hihat-open" if lane == "hihat" and midi == 46 else lane, _velocity, t)
			pressed_lanes[lane] = Time.get_ticks_usec()
			if judge.drum(lane, t).is_empty():
				_stray(t)
	else:
		t -= _delay(str(midi))
		_keep_note(midi, _velocity, t)
		pressed[midi] = Time.get_ticks_usec()
		if judge.note(midi, t).is_empty():
			_stray(t)


func _listen_to_voice(now: float, delta: float) -> void:
	## Vocals: what's heard now was sung `delay` ago; it builds up the note being sung then.
	heard = main.live_audio.analyse(440.0)
	var clear: bool = heard["clarity"] >= 0.6 and not is_nan(heard["midi"])
	var speed: float = main.transport.speed
	var delay: float = Calibration.audio_delay_seconds(main.settings.data, "vocals", heard["midi"] if clear else NAN) * speed
	var sung_at: float = now - delay
	var dt := delta * speed if main.transport.playing else delta
	var r := VoiceInput.listen(main.live_audio, heard, judge, sung_at, dt,
		func(usec: int) -> float: return _song_time(usec) - delay, (playfield.layout["low"] + playfield.layout["high"]) / 2.0)
	_voice_on = r["on"]
	_voice.append([sung_at, r["shown"]])
	if _taking():
		take.voice.append([sung_at, r["shown"]])
	while not _voice.is_empty() and (_voice[0][0] < sung_at - VOICE_TRAIL or _voice.size() > 400):
		_voice.pop_front()  # (the count limit matters while wait mode holds the clock still)


func _level() -> int:
	return follow.mostly(targets) if follow else difficulty


func _follow_along(now: float) -> void:
	## A few bars went well, or badly: the notes still to come change level.
	if follow == null or loop != Vector2.ZERO or autoplay or judge.wait_mode or not main.transport.playing:
		return
	var was := difficulty
	var ahead := BASE_LOOKAHEAD / clampf(float(main.settings.data["note_speed"]), 0.5, 2.5) * 1.25 + 0.2
	var level := follow.update(targets, now, ahead)
	if level == 0:
		return
	difficulty = level
	if not pad_kit.is_empty():
		_relayout()  # which parts of the backing are turned down goes with the level
	say(("Going well: up to %s" if level > was else "Easing off to %s") % Instruments.DIFFICULTIES[level - 1])


func _log_run(finished: bool) -> void:
	## Practice time per day, and (for songs, not lessons) this run in the song's history.
	if _logged or _played_seconds < 5.0:
		return
	_logged = true
	main.scores.add_practice(_played_seconds)
	var total_seconds := 0.0
	for day in main.scores.data["days"]:
		total_seconds += float(main.scores.data["days"][day])
	main.award(main.achievements.on_practice(main.scores.day_streak(), total_seconds))
	var total: int = judge.stats["perfect"] + judge.stats["great"] + judge.stats["good"] + judge.stats["miss"]
	if lesson.is_empty() and total > 0:
		main.scores.log_run(song["id"], play_as, _level(), judge.accuracy(), int(judge.stats["score"]),
			main.transport.speed, finished)
	_played_seconds = 0.0
	_logged = false


func pretend_voice(at: float) -> void:
	## For screenshots: a voice trail that follows the melody up to `at`, a little unsteady.
	_voice.clear()
	var t := at - VOICE_TRAIL
	while t <= at:
		var m := NAN
		for target in targets:
			if float(target["t"]) <= t and t < float(target["t"]) + float(target["d"]):
				m = float(target["parts"][0]["midi"]) + 0.25 * sin(t * 30.0)
		_voice.append([t, m])
		t += 0.02
	_voice_on = true


func _meter_live() -> bool:
	## The meter counts only in a normal run: not while looping, waiting or watching.
	return meter != null and not meter.failed and loop == Vector2.ZERO and not judge.wait_mode and not autoplay


func _stray(t: float) -> void:
	## A note nothing asked for. Only on Hard and Expert, where the chart is (nearly) every note:
	## easier charts leave notes out, so playing them shouldn't count against you.
	if _meter_live() and difficulty >= 3 and main.transport.playing and t >= 0.0:
		meter.stray(t)


func _pad_picture(now: float, speed: float) -> Array:
	if lights == null:
		return []
	var upcoming := []
	for t in targets:
		if t["state"] != "pending":
			continue
		var dt: float = (t["t"] - now) / maxf(speed, 0.1)  # in real seconds: the fade keeps its pace
		if dt > PadLights.LOOKAHEAD:
			break
		for p in t["parts"]:
			upcoming.append([p.get("cell", playfield.layout["cells"].get(p["lane"], Vector2i(-1, -1))), dt])
	var grid := lights.frame(Time.get_ticks_msec() / 1000.0, upcoming)
	if led and led.active():
		led.show(grid)
	return grid


func _on_judged(target: Dictionary, judgement: String, time: float) -> void:
	if _taking():
		take.judged.append([main.transport.now(), target["id"], judgement, time])
	if _meter_live():
		meter.judged(judgement, time)
	fx.judged(judgement, judge.stats, judge.multiplier(), targets.size())
	if judgement != "miss" and not autoplay and not _listening and target["kind"] != "sung":  # sung notes are judged on pitch, not timing
		offsets.append(time - float(target["t"]))
	if lights:
		var real := Time.get_ticks_msec() / 1000.0
		for p in target["parts"]:
			var cell: Vector2i = p.get("cell", playfield.layout["cells"].get(p["lane"], Vector2i(-1, -1)))
			if judgement == "miss":
				lights.miss(cell, real)
			else:
				lights.hit(cell, real, playfield.color_of(p))
		if judgement != "miss" and judge.stats["streak"] > 0 and judge.stats["streak"] % 25 == 0:
			lights.streak(real)
	var spots := []  # [lane centre, lane width] for every lane this note or chord used
	for p in target["parts"]:
		var li: int = playfield.lane_of(p)
		if li >= 0:
			var lane: Dictionary = playfield.layout["lanes"][li]
			spots.append([lane["x"] + lane["w"] / 2.0, lane["w"]])
		elif li == -1:
			spots.append([0.5, 0.3])
	if play_as == "vocals":
		spots = [[0.5, 0.3]]
	if spots.is_empty():
		return
	var part: Dictionary = target["parts"][0]
	var u := 0.0
	for spot in spots:
		u += spot[0] / spots.size()
	bursts.append({"u": u, "lanes": spots, "color": playfield.color_of(part), "judgement": judgement,
		"key": part["lane"], "born": Time.get_ticks_usec(), "t": time, "offset": time - float(target["t"]),
		"midi": part["midi"], "sung": target["kind"] == "sung" or (target["kind"] == "spoken" and judgement == "good")})
	if bursts.size() > 24:
		bursts.pop_front()


func _gui_input(event: InputEvent) -> void:
	# Tapping a drum, pad or key on screen plays it (phones and tablets without an instrument).
	# Each finger is its own touch, so chords can be tapped. A phone also turns every tap into
	# an emulated mouse click; only the touch counts, or each tap would play twice.
	if paused or _listening or not is_tap(event):
		return
	var pos: Vector2 = event.position
	var layout: Dictionary = playfield.layout
	if layout["kind"] == "keys":
		var midi: int = playfield.key_at(pos)
		if midi >= 0:
			main.input_hub.inject(midi, true, "Touch")
		return
	if layout["kind"] == "padkit":
		_press_pad(playfield.pad_at(playfield.drum_area(), pos), 1.0, main.transport.now())
		return
	if layout["kind"] == "fan":
		var piece := FanGeometry.new(playfield.drum_area(), 2.4).piece_at(pos)
		if piece != "":
			main.input_hub.inject(int(main.settings.data["drum_map"][piece][0]), true, "Touch")
		return
	if layout["kind"] == "kit":
		var kv := KitGeometry.new(playfield.drum_area(), 2.4)
		for piece in Instruments.kit_map:
			var m: Array = Instruments.kit_map[piece]
			if kv.disc(m[0], m[1], m[2] * 1.1).has_point(pos):
				main.input_hub.inject(int(main.settings.data["drum_map"][piece][0]), true, "Touch")
				return


func one_hand() -> bool:
	## Practising one hand of a keys part: a run that isn't a personal best.
	return play_as == "keys" and main.settings.data.get("keys_hand", "both") != "both"


static func is_tap(event: InputEvent) -> bool:
	## A finger or a left click going down; not the mouse click a phone emulates from a touch.
	if event is InputEventScreenTouch:
		return event.pressed
	if event is InputEventMouseButton:
		return event.pressed and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION
	return false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if _listening and event.keycode in [KEY_F4, KEY_F5, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]:
			return
		match event.keycode:
			KEY_ESCAPE, KEY_P:
				toggle_pause()
			KEY_BACKSPACE:
				quick_restart()
			KEY_ENTER, KEY_KP_ENTER:
				if not lesson.is_empty() and not paused and (step_passed or _step()["kind"] != "play"):
					next_step()
			KEY_F2:
				mode = "diagram" if mode == "names" else "names"
				_relayout()
			KEY_F3:
				perspective = not perspective
			KEY_F4:
				judge.wait_mode = not judge.wait_mode
				assisted = assisted or judge.wait_mode
				say("Wait mode %s" % ("on" if judge.wait_mode else "off"))
			KEY_F5:
				autoplay = not autoplay
				assisted = assisted or autoplay
				say("Autoplay %s" % ("on" if autoplay else "off"))
			KEY_UP, KEY_DOWN:
				main.transport.set_speed(main.transport.speed + (0.05 if event.keycode == KEY_UP else -0.05))
				assisted = assisted or main.transport.speed < 0.999
			KEY_LEFT, KEY_RIGHT:
				var t: float = clampf(main.transport.now() + (5.0 if event.keycode == KEY_RIGHT else -5.0), -_lead_in(),
					Songs.duration(song))
				assisted = true  # notes left out, or played twice
				judge.reset(t)
				take.rewind(t)
				main.transport.seek(t)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:  # Android back button
		toggle_pause()


# ---- per frame -------------------------------------------------------------------------------

func _process(_delta: float) -> void:
	var transport: Node = main.transport
	var now: float = transport.now()
	if _making >= 0 and WorkerThreadPool.is_task_completed(_making):
		WorkerThreadPool.wait_for_task_completion(_making)
		_making = -1
		if paused and _overlay and _overlay == _asked_from:  # still on the results
			_start_listening()
	if _listening:
		_replay(now)
		_show_scene(now)
		return
	if transport.playing and not paused and not autoplay:
		_played_seconds += _delta
	if transport.playing and play_as in ["guitar", "bass", "vocals"]:
		var ahead: float = now - Time.get_ticks_usec() / 1e6 * transport.speed
		if not _clock.is_empty() and absf(ahead - _clock[-1]) > 0.2:  # moved in the song, or a new speed
			_clock.clear()
		_clock.append(ahead)
		if _clock.size() > 90:
			_clock.pop_front()
	# What the player plays reaches the game this much later: the judge's clock runs that far
	# behind, so a late-arriving note isn't given up on (or an attack thought stale) too soon.
	var arriving := now - _delay()
	if main.live_audio.active and (play_as == "guitar" or play_as == "bass") and not paused:
		heard = main.live_audio.analyse(440.0)  # the judge applies the recording's reference offset
		var onset: int = heard["last_onset_usec"]
		if onset != _onset_usec:
			_onset_usec = onset
			_onset_t = NAN
		# An attack's time is fixed once, when what was played is known: its delay depends on
		# its pitch (low notes are recognised later), and the judge counts each attack once.
		var known: bool = heard["clarity"] >= 0.8 and not is_nan(heard["midi"])
		if onset >= 0 and is_nan(_onset_t) and (known or heard["chroma"].max() > 0.0):
			_onset_t = _song_time(onset) - Calibration.audio_delay_seconds(main.settings.data, play_as,
				heard["midi"] if known else NAN) * transport.speed
		judge.audio(arriving, _onset_t if not is_nan(_onset_t) else -INF, heard["midi"], heard["clarity"], heard["chroma"])
		# Hammer-ons, pull-offs and slides: a new pitch with no attack. The pitch window holds
		# about half of the old note when the new one is first recognised.
		var rounded := roundi(heard["midi"]) if known else -1
		if rounded != _legato_pitch:
			_legato_pitch = rounded
			_legato_t = arriving - LEGATO_LAG.get(play_as, 0.03) * transport.speed if known else NAN
		if known and not is_nan(_legato_t):
			judge.legato(_legato_t, heard["midi"], heard["clarity"])
	if play_as == "vocals" and main.live_audio.active and not paused:
		judge.holding = waiting
		_listen_to_voice(now, _delta)
	if autoplay and not paused:
		judge.autoplay(now)
	if judge.wait_mode and not paused and not step_passed:
		var nxt := judge.next_pending()
		if waiting:
			if nxt.is_empty() or nxt[0]["t"] > wait_t + 0.01:
				waiting = false
				transport.play()
		elif not nxt.is_empty() and transport.playing and nxt[0]["t"] <= now:
			waiting = true
			wait_t = nxt[0]["t"]
			transport.pause()
	judge.update(arriving)
	if not paused:
		_follow_along(now)
	if transport.playing and not paused and not assisted and loop == Vector2.ZERO:
		race.at(now, int(judge.stats["score"]))
	if _resume_at > 0 and Time.get_ticks_msec() >= _resume_at:
		_resume_at = 0
		paused = false
		main.transport.play()
	if meter and meter.failed and not paused:
		_show_failed()
	if loop != Vector2.ZERO and not paused and not waiting and not step_passed and now >= loop.y + 0.25:
		if lesson.is_empty():
			_finish_loop()
		else:
			_finish_pass(loop.x, loop.y)
	if _lesson_status and not step_passed:
		_lesson_status.text = "speed %d%%   ·   need %d%% to pass" % [roundi(transport.speed * 100),
			roundi(_step()["pass_accuracy"] * 100)]

	_show_scene(now)


func _show_scene(now: float) -> void:
	var transport: Node = main.transport
	var tempo: Dictionary = song["chart"]["tempo"]
	if _downbeats.is_empty():
		for b in tempo["downbeats"]:
			_downbeats[b] = true
	if main.backdrop:
		var live: bool = transport.playing and not paused
		main.backdrop.react(StageFx.heat(judge.multiplier()) if live else 0.0,
			StageFx.pulse(now, tempo["beats"], _downbeats) if live else 0.0)
	playfield.scene = {
		"now": now, "targets": targets, "beats": tempo["beats"], "downbeats": _downbeats, "callout": fx.callout,
		"sections": song["chart"]["sections"], "bursts": bursts, "waiting": waiting, "loop": loop,
		"play_as": play_as, "mode": mode, "pressed": pressed, "pressed_lanes": pressed_lanes,
		"drum_map": main.settings.data["drum_map"], "perspective": perspective,
		"stats": judge.stats, "multiplier": judge.multiplier(), "accuracy": judge.accuracy(),
		"lyrics": Songs.track(song, "vocals").get("lyrics", []) if play_as == "vocals" else [],
		"voice": _voice, "voice_on": _voice_on,
		"meter": meter.health if meter and (_meter_live() or meter.failed) else -1.0,
		"duration": Songs.duration(song), "speed": transport.speed,
		"lookahead": BASE_LOOKAHEAD / clampf(float(main.settings.data["note_speed"]), 0.5, 2.5),
		"key_labels": main.settings.data["key_labels"],
		"ahead": race.ahead(now, int(judge.stats["score"])) if main.settings.data["race_best"] and not race.best.is_empty() \
			and not assisted and not _listening and loop == Vector2.ZERO and now > Race.STEP else null,
		"pad_grid": _pad_picture(now, transport.speed),
		"reserve_right": 410.0 if _lesson_panel and play_as in ["drums", "pads"] else 0.0,
		"title": "%s  ·  %s" % [lesson["title"] if not lesson.is_empty() else Songs.title(song),
			Instruments.PLAY_AS_LABEL[play_as]],
	}
	_front.queue_redraw()


func _draw_front() -> void:
	## Everything over the highway: the title card, banners, the resume countdown, what's heard.
	if Time.get_ticks_msec() < _banner_until:
		var w := size.x
		var left := clampf((_banner_until - Time.get_ticks_msec()) / 300.0, 0.0, 1.0)
		var half := D.condensed().get_string_size(_banner.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x / 2.0 + 28.0
		var strip := PackedVector2Array([Vector2(w / 2.0 - half + 6, 92), Vector2(w / 2.0 + half + 6, 92),
			Vector2(w / 2.0 + half - 6, 130), Vector2(w / 2.0 - half - 6, 130)])
		_front.draw_colored_polygon(strip, Color(D.SURFACE_HI, 0.92 * left))
		_front.draw_line(strip[3], strip[2], Color(D.ACCENT, left), 2.0, true)
		D.text(_front, Vector2(w / 2.0, 111), _banner.to_upper(), 21, Color(D.TEXT, left), "center", "middle", false, D.condensed())
	var flags := []
	if judge and judge.wait_mode:
		flags.append("WAIT MODE")
	if autoplay:
		flags.append("AUTOPLAY")
	if trainer:
		flags.append("SPEED TRAINER")
	if follow and not _listening:
		flags.append("FOLLOWING YOU: %s" % Instruments.DIFFICULTIES[difficulty - 1].to_upper())
	_flags.text = "   ".join(flags)
	if play_as in ["guitar", "bass", "vocals"]:
		if not main.live_audio.active:
			D.text(_front, Vector2(16, size.y - 30), "No audio input: turn it on in Settings", 13, D.MUTED)
		elif heard.get("clarity", 0.0) > 0.8 and not is_nan(heard.get("midi", NAN)):
			var m: float = heard["midi"]
			D.text(_front, Vector2(16, size.y - 30), "hearing %s %+dc" % [Instruments.note_with_octave(roundi(m)),
				roundi((m - roundf(m)) * 100.0)], 13, D.TEXT)
	var now: float = main.transport.now()
	if main.transport.playing and now < IntroCard.GONE and not paused:
		_draw_intro(now)
	if main.transport.playing and not paused:
		CountIn.draw_number(_front, size, main.transport.count_in, now, CountIn.beat_gap(song["chart"]["tempo"]["beats"]))
	if _resume_at > 0:
		var left := ceili((_resume_at - Time.get_ticks_msec()) / float(RESUME_MS / 3))
		D.outlined(_front, Vector2(size.x / 2.0, size.y * 0.4), str(clampi(left, 1, 3)), 96, D.TEXT)
	# The keyboard shortcuts, for the first few seconds (the pause menu lists them too).
	var shortcuts := clampf((SHORTCUTS_UNTIL - now) / 1.5, 0.0, 1.0)
	if not paused and shortcuts > 0.0 and not main.handheld():
		D.text(_front, Vector2(size.x / 2.0, size.y - 8), SHORTCUTS, 13, Color(D.MUTED, 0.8 * shortcuts), "center", "bottom")


func _draw_intro(now: float) -> void:
	var about := [Instruments.PLAY_AS_LABEL[play_as]]
	if lesson.is_empty():
		about.append(Instruments.DIFFICULTIES[difficulty - 1])
	var artist := str(song["chart"]["song"].get("artist", ""))
	if artist != "":
		about.push_front(artist)
	if main.setlist_run != null and lesson.is_empty():
		about.append("Song %d of %d" % [main.setlist_run.index + 1, main.setlist_run.songs.size()])
	IntroCard.draw(_front, size, now, str(lesson["title"] if not lesson.is_empty() else Songs.title(song)), about,
		main.transport.count_in, _cover)


func _finish_loop() -> void:
	var acc := judge.accuracy_in(loop.x, loop.y)
	_passes += 1
	if acc >= 0.95 and main.transport.speed >= 0.999:  # cracked it: nothing to work on there any more
		var known: Dictionary = main.scores.data["trouble"].get("%s|%s" % [song["id"], play_as], {})
		if not known.is_empty() and absf(float(known["start"]) - loop.x) < 0.1:
			main.scores.set_trouble(song["id"], play_as, {})
	if _passes >= DAILY_PASSES and main.daily_step >= 0 and not main.settings.data["daily"]["done"][main.daily_step]:
		main.daily_step_done()
		main.notify("That step's done. Stay as long as you like: pause to go back to today's practice.", 5.0)
	var transport: Node = main.transport
	if trainer and acc >= 0.9 and transport.speed < 0.999:
		var faster := minf(1.0, transport.speed + 0.05)
		say("%d%%: clean pass! Speed up to %d%%" % [roundi(acc * 100), roundi(faster * 100)])
		transport.set_speed(faster)
		if faster >= 0.999 and not autoplay:
			main.award(main.achievements.on_trainer_full_speed())
	else:
		say("%d%% on that pass" % roundi(acc * 100))
	restart_from(loop.x)


func _on_ended() -> void:
	if _listening:
		_stop_listening()
		return
	if not lesson.is_empty():
		if _step()["kind"] == "play" and loop == Vector2.ZERO and not step_passed:
			_finish_pass(0.0, Songs.duration(song))
		return
	if loop == Vector2.ZERO:
		_show_results()


# ---- pause / practice menu ----------------------------------------------------------------------

func toggle_pause() -> void:
	if _listening:
		_stop_listening()
		return
	if _resume_at > 0:  # Esc during the countdown: back to the menu
		_resume_at = 0
		_open_overlay(_pause_menu())
		return
	paused = not paused
	if paused:
		main.transport.pause()
		_open_overlay(_pause_menu())
	else:
		_close_overlay()
		if not lesson.is_empty():
			if _step()["kind"] != "play":
				_show_step_card()
				return
			if step_passed:
				return
		if not waiting:
			if main.transport.now() > 0.0 and lesson.is_empty():
				paused = true  # hold still through a 3-2-1, then carry on
				_resume_at = Time.get_ticks_msec() + RESUME_MS
			else:
				main.transport.play()


func quick_restart() -> void:
	## Backspace: from the top, straight away (a lesson restarts its step).
	if _listening:
		_stop_listening()
	_resume_at = 0
	_pause_note = ""
	_restart()


func _on_devices_changed() -> void:
	## A MIDI instrument unplugged mid-song pauses it rather than counting misses.
	var n: int = main.input_hub.devices().size()
	if n < _devices and play_as in ["keys", "drums", "pads"] and not paused and not _listening and main.transport.playing:
		_pause_note = "Your MIDI instrument was disconnected. Plug it back in, then resume."
		toggle_pause()
	_devices = n


func _open_overlay(content: Control, tall := true, footer: Control = null) -> void:
	## `footer`: buttons kept in sight under the content, which scrolls on small screens.
	_close_overlay()
	var shade := ColorRect.new()
	shade.color = Color(D.BG, 0.84)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	# Before the first layout (cards opened from _ready) this screen has no size yet.
	var area := size if size.x > 0.0 else get_viewport_rect().size
	var box_size := Vector2(minf(900.0, area.x - 40.0), minf(640.0, area.y - 40.0))
	panel.custom_minimum_size = box_size
	var scroll := ScrollContainer.new()  # small phone screens scroll instead of overflowing
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = box_size - Vector2(40, 40)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var room := UI.slant_room(content)
	scroll.add_child(room)
	if tall:
		content.custom_minimum_size.y = box_size.y - 40
	else:  # as tall as what's in it
		panel.custom_minimum_size.y = 0
		var fit := func(): scroll.custom_minimum_size.y = minf(room.get_combined_minimum_size().y, box_size.y - 40.0)
		room.minimum_size_changed.connect(fit)
		fit.call()
	if footer:
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 10)
		var under := UI.slant_room(footer)
		column.add_child(scroll)
		column.add_child(under)
		scroll.custom_minimum_size.y -= under.get_combined_minimum_size().y + 10.0
		content.custom_minimum_size.y = 0.0
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		panel.add_child(UI.margin(column, 20))
	else:
		panel.add_child(UI.margin(scroll, 20))
	center.add_child(panel)
	shade.add_child(center)
	_overlay = shade
	add_child(shade)


func _close_overlay() -> void:
	if _overlay:
		_overlay.queue_free()
		_overlay = null


func _pause_menu() -> Control:
	var s: Dictionary = main.settings.data
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 10)
	left.add_child(UI.label("Paused", 22, D.TEXT, true))
	if _pause_note != "":
		left.add_child(UI.label(_pause_note, 15, D.judgement_color("good"), true, true))
		_pause_note = ""
	left.add_child(UI.button("Resume", toggle_pause, true))
	left.add_child(UI.button("Restart this step" if not lesson.is_empty() else "Restart", _restart))
	left.add_child(UI.segmented([["names", "Names", true], ["diagram", "Diagram", true]], mode, func(v):
		mode = v
		_relayout()))
	left.add_child(UI.toggle("3D highway", perspective, func(v): perspective = v))
	if play_as == "keys":
		left.add_child(UI.toggle("Note names on the keys", s["key_labels"], func(v): s["key_labels"] = v))
	if not main.transport.players.has("click"):  # (lessons have their own)
		left.add_child(UI.toggle("Metronome", s["metronome"], func(v):
			s["metronome"] = v
			main.transport.set_metronome(v)
			main.transport.apply_volumes()))
	left.add_child(UI.toggle("Wait mode", judge.wait_mode, func(v):
		judge.wait_mode = v
		assisted = assisted or v))
	left.add_child(UI.toggle("Autoplay (watch the chart)", autoplay, func(v):
		autoplay = v
		assisted = assisted or v))
	left.add_child(UI.toggle("Any octave counts", judge.octave_lenient, func(v):
		judge.octave_lenient = v
		s["octave_lenient"] = v))
	left.add_child(UI.slider("Speed", main.transport.speed, 0.25, 1.5, 0.05, func(v): return "%d%%" % roundi(v * 100.0),
		func(v):
			main.transport.set_speed(v)
			assisted = assisted or v < 0.999))
	left.add_child(UI.slider("Note speed", s["note_speed"], 0.5, 2.5, 0.1, func(v): return "%.1f×" % v,
		func(v): s["note_speed"] = v))
	if not song["chart"]["audio"]["stems"].is_empty():
		left.add_child(UI.slider("Your part in the backing", s["part_volume"], 0.0, 1.0, 0.05,
			func(v): return "%d%%" % roundi(v * 100.0), func(v):
				s["part_volume"] = v
				main.transport.part_volume = v
				main.transport.apply_volumes()))
	var diffs := []
	for i in Instruments.DIFFICULTIES.size():
		diffs.append([i + 1, Instruments.DIFFICULTIES[i], true])
	if lesson.is_empty() or song["origin"] != "lesson":
		left.add_child(UI.segmented(diffs, difficulty, _set_difficulty))
	if song["origin"] == "library" and lesson.is_empty():
		left.add_child(UI.button("Fix the chart here", func(): main.show_editor(song, play_as, maxf(0.0, main.transport.now()))))
	left.add_child(UI.button("Back to today's practice" if main.daily_step >= 0 else ("Quit lesson" if not lesson.is_empty() else "Quit to songs"), _quit))

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 10)
	var by_section := UI.label("Practice: pick a section to loop it", 16, D.MUTED, true)
	right.add_child(by_section)
	var cleared := []  # what else to do when looping stops
	var sections := ItemList.new()
	sections.custom_minimum_size = Vector2(0, 120)
	sections.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for sec in song["chart"]["sections"]:
		sections.add_item("%s    %s - %s" % [sec["name"], _mmss(sec["start"]), _mmss(sec["end"])])
	sections.item_selected.connect(func(i):
		var sec: Dictionary = song["chart"]["sections"][i]
		loop = Vector2(sec["start"], sec["end"])
		say("Looping %s" % sec["name"]))
	right.add_child(sections)
	var bars := BarStrip.measure(song, targets)
	if not bars.is_empty():
		var by_bars := UI.label("Practice: click a bar to loop it, another to stretch the loop", 16, D.MUTED, true, true)
		right.add_child(by_bars)
		by_section.text = "...or pick a section"
		var strip := BarStrip.new()
		strip.bars = bars
		for i in bars.size():  # the loop that's set, if it's made of whole bars
			if absf(bars[i]["start"] - loop.x) < 0.05 and loop != Vector2.ZERO:
				strip.from = i
			if absf(bars[i]["end"] - loop.y) < 0.05 and strip.from >= 0:
				strip.to = i
		if strip.to < 0:
			strip.from = -1
		strip.picked.connect(func(a, b):
			sections.deselect_all()
			loop = Vector2(bars[a]["start"], bars[b]["end"])
			say("Looping %s" % BarStrip.name_of(a, b)))
		right.add_child(strip)
		right.move_child(by_bars, 0)
		right.move_child(strip, 1)
		sections.item_selected.connect(func(_i):
			strip.from = -1
			strip.to = -1
			strip.queue_redraw())
		cleared.append(func():
			strip.from = -1
			strip.to = -1
			strip.queue_redraw())
	right.add_child(UI.toggle("Speed trainer (+5% per clean pass)", trainer, func(v): trainer = v))
	var buttons := HBoxContainer.new()
	var stop := UI.button("Stop looping", func():
		loop = Vector2.ZERO
		sections.deselect_all()
		for also in cleared:
			also.call())
	stop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var play_loop := UI.button("Play loop", _play_loop, true)
	play_loop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(stop)
	buttons.add_child(play_loop)
	right.add_child(buttons)
	if not main.handheld():
		right.add_child(UI.label(SHORTCUTS.replace("   ", "  ·  "), 13, D.MUTED, false, true))
	row.add_child(left)
	row.add_child(right)
	return row


const SHORTCUTS := "Esc pause   Backspace restart   F2 names/diagram   F3 3D   F4 wait mode   F5 autoplay   Up/Down speed   Left/Right seek"
const SHORTCUTS_UNTIL := 8.0  ## song time (s) when they've faded away


const SETLIST_BREAK := 12  ## seconds between the songs of a setlist


const HINTS := {
	"drums": "Each drum and cymbal has its own track. Hit it the moment the circle fills the ring on it. Kick notes come down the middle track.",
	"pads": "Notes come down the lanes; hit the pad that lights up on the grid when a note reaches the line.",
	"keys": "Notes fall onto the keys you'll play. Press each key as its note touches the keyboard. Chords show their name on the left.",
	"guitar": "Each lane is a string; a note shows which note to play on it. Press F2 (or pause > Diagram) to see the frets on a neck instead.",
	"bass": "Each lane is a string; a note shows which note to play on it. Press F2 (or pause > Diagram) to see the frets on a neck instead.",
	"vocals": "Notes slide in from the right: higher bars are higher notes. Sing each one as it crosses the line; your voice is the dot. Hold the note for as long as its bar: the more of it you sing in tune, the better. Any octave counts. Tall orange blocks are rapped: say each one in time, at any pitch.",
}


func _show_hint() -> void:
	paused = true
	main.transport.pause()
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 18)
	box.add_child(UI.heading("How to play", 34))
	box.add_child(UI.label(HINTS[play_as], 19, D.TEXT, false, true))
	box.add_child(UI.label("Too fast? Pause (Esc or II) to slow the song down, loop a section, or turn on wait mode.", 16, D.MUTED, false, true))
	box.add_child(_with_hands_free(UI.button("Let's play", _dismiss_hint, true, Vector2(0, 58)), [["Let's play", _dismiss_hint]]))
	_open_overlay(box, false)


func _dismiss_hint() -> void:
	main.settings.data["seen_hint"][play_as] = true
	main.settings.save()
	paused = false
	_close_overlay()
	restart_from(0.0)


func _play_loop() -> void:
	if loop != Vector2.ZERO:
		paused = false
		_close_overlay()
		restart_from(loop.x)


func _show_results() -> void:
	paused = true
	_log_run(true)
	var stats: Dictionary = judge.stats
	var acc := judge.accuracy()
	var counted: bool = lesson.is_empty() and loop == Vector2.ZERO and not assisted and not autoplay \
		and not judge.wait_mode and main.transport.speed >= 0.999
	var record: Dictionary = main.scores.record(song["id"], play_as, difficulty, stats, acc, race.curve) if counted else {}
	if not counted:
		main.scores.played(song["id"])
	main.daily_step_done()
	main.play_sound("grade_" + GradeBadge.of(acc))
	if lesson.is_empty() and loop == Vector2.ZERO and not autoplay:  # what to work on next time
		var hard_bars := BarStrip.measure(song, targets)
		var hard := BarStrip.hardest(hard_bars)
		main.scores.set_trouble(song["id"], play_as, _bars_as_section(hard_bars, hard.x, hard.y).merged({"diff": _level()}) if hard.x >= 0 else {})
	if lesson.is_empty():
		main.award(main.achievements.on_run({"finished": true, "counted": counted, "autoplay": autoplay,
			"accuracy": acc, "perfect": stats["perfect"], "miss": stats["miss"],
			"total": stats["perfect"] + stats["great"] + stats["good"] + stats["miss"], "best_streak": stats["best_streak"],
			"difficulty": _level(), "play_as": play_as, "melodic": melodic,
			"own_instrument": tuning.get("id", "") == "own", "meter_lowest": meter.lowest if meter else 1.0,
			"failed": meter != null and meter.failed}))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	var title := UI.heading(Songs.title(song), 34)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 28)
	box.add_child(row)

	# Left: the score, and how it compares with your best.
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(300, 0)
	left.add_theme_constant_override("separation", 6)
	var grade_row := HBoxContainer.new()
	grade_row.add_theme_constant_override("separation", 18)
	var grade := GradeBadge.new()
	grade.grade = GradeBadge.of(acc)
	grade.full_combo = int(stats["miss"]) == 0 and lesson.is_empty()
	grade.custom_minimum_size = Vector2(96, 96)
	grade_row.add_child(grade)
	var big := UI.heading("%d%%" % roundi(acc * 100), 72, D.GOOD)
	grade_row.add_child(big)
	left.add_child(grade_row)
	if grade.full_combo:  # its words go under the badge
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(0, 14)
		left.add_child(gap)
	for item in [["Score %s" % Playfield._thousands(stats["score"]), 22, D.TEXT],
			["Best streak %d" % stats["best_streak"], 17, D.TEXT],
			["Perfect %d   Great %d   Good %d   Missed %d" % [stats["perfect"], stats["great"], stats["good"], stats["miss"]], 15, D.MUTED]]:
		left.add_child(UI.label(item[0], item[1], item[2], item[1] > 18))
	var best_text := ""
	var best_color := D.MUTED
	if counted and record.get("new_best", false):
		var was: Dictionary = record["previous"]
		best_text = "New personal best! (was %d%%, %s)" % [roundi(float(was["accuracy"]) * 100.0), Playfield._thousands(int(was["score"]))]
		best_color = D.GOOD
	elif counted and record.get("first", false):
		best_text = "Your first score on %s: the one to beat" % Instruments.DIFFICULTIES[difficulty - 1]
	elif counted:
		var b: Dictionary = record["previous"]
		best_text = "Your best: %d%%, %s" % [roundi(float(b["accuracy"]) * 100.0), Playfield._thousands(int(b["score"]))]
	elif follow:
		best_text = "Mostly on %s. It followed how you played, so it isn't counted for your best." % Instruments.DIFFICULTIES[_level() - 1]
	else:
		best_text = "Practice run: not counted for your best (slower, looped, wait mode or autoplay)"
	if stats["miss"] == 0 and stats["perfect"] + stats["great"] + stats["good"] > 0:
		best_text += "\nFull combo: nothing missed!"
	left.add_child(UI.label(best_text, 15, best_color, true, true))
	if take.heard() and lesson.is_empty():
		var listen := UI.button("Listen back", _listen_back, false, Vector2(0, 44))
		listen.tooltip_text = "Hear and watch what you played, with your part in the song turned down"
		left.add_child(listen)
	if follow and follow.steps.size() > 1 and _level() != follow.steps[0][1]:
		var level := _level()
		left.add_child(UI.button("Play it on %s" % Instruments.DIFFICULTIES[level - 1], func():
			main.settings.data["difficulty"] = level
			main.settings.data["follow_me"] = false
			main.show_play(song, play_as), false, Vector2(0, 44)))
	if meter and not meter.failed:
		left.add_child(UI.label("Made it through on %s" % FailMeter.LEVELS[meter.level]["label"], 15, D.GOOD))
	row.add_child(left)

	# Right: when you played (early or late), and how each section went.
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	var timing := TimingChart.summary(offsets)
	if not offsets.is_empty():  # (vocals are judged on pitch: no timing chart)
		right.add_child(UI.label("Timing", 15, D.MUTED, true))
		var chart := TimingChart.new()
		chart.offsets = offsets
		right.add_child(chart)
		var feel := "Right on time on average" if timing["tendency"] == "on time" else \
			"On average %d ms %s" % [roundi(absf(timing["mean_ms"])), timing["tendency"]]
		right.add_child(UI.label("%s, give or take %d ms." % [feel, roundi(timing["spread_ms"])], 14, D.MUTED, false, true))
	if timing["tendency"] != "on time" and offsets.size() >= 20 and absf(timing["mean_ms"]) >= 20.0:
		right.add_child(UI.button("Always %s? Tune your input delay" % timing["tendency"],
			main.show_calibration.bind(play_as), false, Vector2(0, 40)))
	var weakest := {}
	var weakest_acc := 2.0
	var sections := VBoxContainer.new()
	for sec in song["chart"]["sections"]:
		var n := targets.filter(func(t): return t["t"] >= sec["start"] and t["t"] < sec["end"]).size()
		if n == 0:
			continue
		var a: float = judge.accuracy_in(sec["start"], sec["end"])
		if n >= 4 and a < weakest_acc:
			weakest_acc = a
			weakest = sec
		var line := HBoxContainer.new()
		var name := UI.label(sec["name"], 15, D.TEXT)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.max_value = 1.0
		bar.value = a
		bar.custom_minimum_size = Vector2(160, 10)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(bar)
		line.add_child(UI.label("  %d%%" % roundi(a * 100.0), 15, D.TEXT, true))
		sections.add_child(line)
	var bars := BarStrip.measure(song, targets)
	var spot := BarStrip.hardest(bars)
	if spot.x >= 0:  # the few bars that went worst, rather than the whole section
		weakest = _bars_as_section(bars, spot.x, spot.y)
		weakest_acc = 0.0
	if not bars.is_empty():
		right.add_child(UI.label("Bar by bar: click one to practise it" if lesson.is_empty() else "Bar by bar", 15, D.MUTED, true))
		var strip := BarStrip.new()
		strip.bars = bars
		if spot.x >= 0:
			strip.from = spot.x
			strip.to = spot.y
		strip.picked.connect(func(a, b): _practise(_bars_as_section(bars, a, b)))
		right.add_child(strip)
	if sections.get_child_count() > 0:
		right.add_child(UI.label("Sections (notes hit)", 15, D.MUTED, true))
		right.add_child(sections)
	row.add_child(right)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	var run = main.setlist_run if lesson.is_empty() else null
	if run != null:
		_record_in_set(false)
		_open_overlay(box, true, _setlist_buttons(run))
		return
	var choices := [["Play again", quick_restart]]
	if main.daily_step >= 0:
		choices.push_front(["Back to today's practice", main.show_daily])
	if not weakest.is_empty() and weakest_acc < 0.9:
		choices.append(["Practise %s" % weakest["name"], _practise.bind(weakest)])
	if main.daily_step < 0:
		choices.append(["Songs", func(): main.show_library(song["id"])])
	for c in choices:
		var b := UI.button(c[0] + ("  (Backspace)" if c[0] == "Play again" else ""), c[1], c == choices[0], Vector2(0, 52))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buttons.add_child(b)
	_open_overlay(box, true, _with_hands_free(buttons, choices))


func _with_hands_free(buttons: Control, choices: Array) -> Control:
	## The buttons, and under them how to press them from the instrument.
	if not main.settings.data["hands_free"]:
		return buttons
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	column.add_child(buttons)
	column.add_child(HandsFree.create(main, play_as, tuning, choices))
	return column


# ---- listening back -----------------------------------------------------------------------------------

func _taking() -> bool:
	## Runs from start to end only: a loop, wait mode or autoplay isn't a performance.
	return main.settings.data["listen_back"] and lesson.is_empty() and loop == Vector2.ZERO and not autoplay \
		and not judge.wait_mode and not _listening and not paused


func _keep_note(what, velocity: float, t: float) -> void:
	if _taking() and main.transport.playing:
		take.note(t, what, velocity)


func _keep_sound(samples: PackedVector2Array, at_usec: int) -> void:
	## The song's clock is a little ahead or behind depending on when in a block of sound it's read,
	## and samples always arrive at the same point in a block: so its average over the frames, not now.
	var speed: float = main.transport.speed
	if _taking() and main.transport.playing and not _clock.is_empty():
		var ahead := 0.0
		for c in _clock:
			ahead += c / _clock.size()
		take.sound(samples, main.live_audio.channel, main.live_audio.mix_rate, ahead + at_usec / 1e6 * speed - _delay(), speed)


func _listen_back() -> void:
	if _listening or _making >= 0:
		return
	_asked_from = _overlay
	main.notify("Getting it ready…", 1.5)
	_making = WorkerThreadPool.add_task(func(): _made = take.tracks())


func _start_listening() -> void:
	## The run again, as it was played and judged, with the part in the song turned down.
	var transport: Node = main.transport
	_kept = {"judge": judge, "targets": targets, "meter": meter, "part": transport.part_volume, "count": transport.count_in,
		"speed": transport.speed}
	_overlay.visible = false
	_overlay.process_mode = Node.PROCESS_MODE_DISABLED  # a setlist's countdown waits
	targets = targets.duplicate(true)
	judge = Judge.new(targets)
	judge.reset(-1000.0)
	judge.judged.connect(_on_judged)
	meter = null
	_listening = true
	paused = false
	_next = Vector3i.ZERO
	_clear_marks()
	transport.part_volume = 0.0
	transport.count_in = []
	transport.set_take(_made)
	transport.set_speed(take.speed())
	transport.seek(-1.0)
	transport.play()
	_stop_button.visible = true
	say("Listening back to what you played")


func _clear_marks() -> void:
	bursts.clear()
	_voice.clear()
	pressed.clear()
	pressed_lanes.clear()
	fx.reset()
	if lights:
		lights.reset()


func _replay(now: float) -> void:
	while _next.x < take.judged.size() and take.judged[_next.x][0] <= now:
		var j: Array = take.judged[_next.x]
		judge.replay(targets[j[1]], j[2], j[3])
		_next.x += 1
	var soon := now + AudioServer.get_output_latency() * float(main.transport.speed)  # pads sound as they're shown
	while _next.y < take.notes.size() and take.notes[_next.y][0] <= soon:
		var n: Array = take.notes[_next.y]
		if typeof(n[1]) == TYPE_INT:
			pressed[n[1]] = Time.get_ticks_usec()
		else:
			pressed_lanes["hihat" if n[1] == "hihat-open" else n[1]] = Time.get_ticks_usec()
			if sampler:
				sampler.play(n[1], n[2])
		_next.y += 1
	while _next.z < take.voice.size() and take.voice[_next.z][0] <= now:
		_voice.append(take.voice[_next.z])
		_voice_on = not is_nan(take.voice[_next.z][1])
		_next.z += 1
	while not _voice.is_empty() and _voice[0][0] < now - VOICE_TRAIL:
		_voice.pop_front()


func _stop_listening() -> void:
	var transport: Node = main.transport
	transport.pause()
	transport.set_take({})
	_listening = false
	paused = true
	judge = _kept["judge"]
	targets = _kept["targets"]
	meter = _kept["meter"]
	transport.part_volume = _kept["part"]
	transport.count_in = _kept["count"]
	transport.set_speed(_kept["speed"])
	transport.apply_volumes()
	_clear_marks()
	_made = {}
	_banner_until = 0
	_stop_button.visible = false
	if _overlay:
		_overlay.process_mode = Node.PROCESS_MODE_INHERIT
		_overlay.visible = true


func _record_in_set(failed: bool) -> void:
	var stats: Dictionary = judge.stats
	main.setlist_run.record({"title": Songs.title(song), "accuracy": judge.accuracy(), "score": stats["score"], "miss": stats["miss"],
		"notes": stats["perfect"] + stats["great"] + stats["good"] + stats["miss"], "failed": failed})


func _setlist_buttons(run) -> VBoxContainer:
	## After a song in a setlist: the next one starts by itself, so you can stay at your instrument.
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	var upcoming: Dictionary = run.upcoming()
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	var next := UI.button("", main.next_in_setlist, true, Vector2(0, 56))
	next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	next.size_flags_stretch_ratio = 2.0
	next.clip_text = true
	next.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	next.text = "Setlist results" if upcoming.is_empty() else "Next: %s" % Songs.title(upcoming)
	buttons.add_child(next)
	var where := "%s  ·  song %d of %d" % [run.name, run.index + 1, run.songs.size()]
	var status := UI.label(where, 16, D.MUTED)
	if not upcoming.is_empty():
		var countdown := Timer.new()
		var left := [SETLIST_BREAK]
		status.text = "%s  ·  the next one starts in %d" % [where, left[0]]
		countdown.wait_time = 1.0
		countdown.autostart = true
		countdown.timeout.connect(func():
			left[0] -= 1
			status.text = "%s  ·  the next one starts in %d" % [where, left[0]]
			if left[0] <= 0:
				countdown.stop()
				main.next_in_setlist.call_deferred())
		column.add_child(countdown)
		var stay := UI.button("Take a break", func():
			countdown.stop()
			status.text = where, false, Vector2(0, 56))
		stay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buttons.add_child(stay)
	for spec in [["Play it again", quick_restart], ["End the set", main.end_setlist]]:
		var b := UI.button(spec[0], spec[1], false, Vector2(0, 56))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buttons.add_child(b)
	column.add_child(status)
	column.add_child(_with_hands_free(buttons, [[next.text, main.next_in_setlist], ["Play it again", quick_restart], ["End the set", main.end_setlist]]))
	return column


func _show_failed() -> void:
	paused = true
	main.transport.pause()
	_log_run(false)
	var at: float = meter.failed_at
	var duration := Songs.duration(song)
	var stats: Dictionary = judge.stats
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 12)
	for item in [[Songs.title(song), 24, D.TEXT], ["Song failed", 60, D.JUDGEMENT["miss"][1]],
			["You made it %s into %s (%d%%)" % [_mmss(at), _mmss(duration), roundi(100.0 * at / maxf(duration, 0.01))], 20, D.TEXT],
			["Perfect %d   Great %d   Good %d   Missed %d" % [stats["perfect"], stats["great"], stats["good"], stats["miss"]], 18, D.MUTED]]:
		var l := UI.label(item[0], item[1], item[2], item[1] > 20)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(l)
	var section := {}
	for sec in song["chart"]["sections"]:
		if sec["start"] <= at and at < sec["end"]:
			section = sec
	var try_again := func():
		paused = false
		_close_overlay()
		restart_from(0.0)
	box.add_child(UI.button("Try again", try_again, true, Vector2(0, 56)))
	if not section.is_empty():
		box.add_child(UI.button("Practise %s slower" % section["name"], _practise.bind(section), false, Vector2(0, 50)))
	box.add_child(UI.button("Keep going without failing", func():
		meter = null
		paused = false
		_close_overlay()
		restart_from(at), false, Vector2(0, 50)))
	if main.setlist_run != null and lesson.is_empty():
		_record_in_set(true)
		var upcoming: Dictionary = main.setlist_run.upcoming()
		box.add_child(UI.button("Setlist results" if upcoming.is_empty() else "Next: %s" % Songs.title(upcoming), main.next_in_setlist,
			false, Vector2(0, 50)))
	box.add_child(_with_hands_free(UI.button("Back to songs" if main.daily_step < 0 else "Back to today's practice", _quit, false, Vector2(0, 50)),
		[["Try again", try_again]] + ([["Practise %s slower" % section["name"], _practise.bind(section)]] if not section.is_empty() else [])))
	_open_overlay(box)


func practise_bars(bars: Dictionary) -> void:
	## Today's practice opens on the bars to work on.
	assisted = true
	_practise(bars)


static func _bars_as_section(bars: Array, first: int, last: int) -> Dictionary:
	return {"name": BarStrip.name_of(first, last), "start": bars[first]["start"], "end": bars[last]["end"]}


func _practise(section: Dictionary) -> void:
	## Loop a section, or a few bars, slower, with the speed trainer on.
	loop = Vector2(section["start"], section["end"])
	trainer = true
	main.transport.set_speed(maxf(0.5, main.transport.speed - 0.25))
	paused = false
	_close_overlay()
	if meter:
		meter.reset()
	restart_from(loop.x)
	say("Looping %s at %d%%: the speed goes up each time you play it cleanly" % [section["name"],
		roundi(main.transport.speed * 100.0)], 4.0)


func _restart() -> void:
	paused = false
	_close_overlay()
	if lesson.is_empty():
		restart_from(0.0)
	else:
		start_step(step_index)


func _set_difficulty(value: int) -> void:
	if value != difficulty and main.transport.now() > 0.0:
		assisted = true  # part of the run was on another difficulty: not a personal best
	difficulty = value
	take = Take.new()  # (what it kept is about the old notes)
	var wait := judge.wait_mode
	rebuild()
	judge.wait_mode = wait
	judge.reset(main.transport.now())


func _quit() -> void:
	if main.daily_step >= 0:
		main.show_daily()
		return
	if not lesson.is_empty() and song["origin"] == "lesson":
		main.show_lessons(play_as, lesson["id"])
	else:
		main.show_library(song["id"])


# ---- lessons ----------------------------------------------------------------------------------

func _step() -> Dictionary:
	return lesson["steps"][step_index]


func start_step(index: int) -> void:
	step_index = clampi(index, 0, lesson["steps"].size() - 1)
	step_passed = false
	_last_pass = -1.0
	waiting = false
	paused = false
	_close_overlay()
	var st := _step()
	if st["kind"] != "play":
		main.transport.pause()
		loop = Vector2.ZERO
		trainer = false
		_build_lesson_panel()
		_show_step_card()
		return
	loop = Vector2(st["start"], st["end"]) if st["start"] >= 0.0 else Vector2.ZERO
	trainer = st["trainer"]
	judge.wait_mode = st["wait"]
	main.transport.set_speed(st["speed"])
	_build_lesson_panel()
	restart_from(maxf(0.0, st["start"]))


func next_step() -> void:
	if step_index >= lesson["steps"].size() - 1:
		_finish_lesson()
	else:
		start_step(step_index + 1)


func _finish_pass(start: float, end: float) -> void:
	var acc := judge.accuracy_in(start, end)
	var need: float = _step()["pass_accuracy"]
	var result := Lessons.judge_pass(acc, need, trainer, main.transport.speed)
	match result["action"]:
		"faster":
			say("%d%%: clean pass! Speed up to %d%%" % [roundi(acc * 100), roundi(result["speed"] * 100)])
			main.transport.set_speed(result["speed"])
			if float(result["speed"]) >= 0.999 and not autoplay:
				main.award(main.achievements.on_trainer_full_speed())
			restart_from(start)
		"passed":
			step_passed = true
			_last_pass = acc
			main.transport.pause()
			say("Step complete (%d%%)" % roundi(acc * 100), 4.0)
			_build_lesson_panel()
		_:
			say("%d%%: again! You need %d%% to pass" % [roundi(acc * 100), roundi(need * 100)])
			restart_from(start)


func _build_lesson_panel() -> void:
	## The step card beside the highway while playing a step.
	if _lesson_panel:
		_lesson_panel.queue_free()
		_lesson_panel = null
		_lesson_status = null
	var st := _step()
	if st["kind"] != "play":
		return
	_lesson_panel = PanelContainer.new()
	_lesson_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_lesson_panel.offset_left = -400
	_lesson_panel.offset_right = -16
	_lesson_panel.offset_top = 84
	_lesson_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_lesson_panel.add_theme_stylebox_override("panel", UI._style(Color(0.08, 0.09, 0.16, 0.92), 12,
		Color(D.LINE, 0.9), 1))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.add_child(UI.label("%s   ·   step %d of %d" % [lesson["title"], step_index + 1, lesson["steps"].size()],
		13, D.MUTED, false, true))
	box.add_child(UI.label(st["title"], 19, D.TEXT, true, true))
	box.add_child(UI.label(st["text"], 14, D.TEXT, false, true))
	if step_passed:
		box.add_child(UI.label("Step complete!", 16, D.GOOD, true))
	else:
		_lesson_status = UI.label("", 13, D.MUTED)
		box.add_child(_lesson_status)
	box.add_child(_step_buttons(step_passed))
	_lesson_panel.add_child(UI.margin(box, 14))
	add_child(_lesson_panel)
	move_child(_lesson_panel, playfield.get_index() + 1)  # above the highway, under the pause button and overlays


func _step_buttons(done: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	if step_index > 0:
		row.add_child(UI.button("Back", func(): start_step(step_index - 1), false, Vector2(90, 40)))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(gap)
	var last: bool = step_index == lesson["steps"].size() - 1
	if done:
		row.add_child(UI.button("Finish" if last else "Next step", next_step, true, Vector2(150, 40)))
	else:
		row.add_child(UI.button("Skip", next_step, false, Vector2(100, 40)))
	return row


func _show_step_card() -> void:
	## "About this song" and tuning steps fill the screen instead of the highway.
	var st := _step()
	var s: Dictionary = main.settings.data
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	box.add_child(UI.label("%s   ·   step %d of %d" % [lesson["title"], step_index + 1, lesson["steps"].size()],
		14, D.MUTED, true))
	box.add_child(UI.label(st["title"], 26, D.TEXT, true))
	box.add_child(UI.label(st["text"], 18, D.TEXT, false, true))
	if st["kind"] == "tune":
		box.add_child(UI.toggle("Listen to my audio interface", s["audio_input"], _set_listening))
		var tuner := Tuner.new()
		tuner.name = "Tuner"
		tuner.live_audio = main.live_audio
		var track := Songs.track(song, play_as)
		tuner.tuning = tuning if not tuning.is_empty() else track.get("tuning", {})  # what you play on
		tuner.a4 = song["chart"]["reference"].get("a4Hz", 440.0)
		tuner.flats = flats
		tuner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tuner.custom_minimum_size = Vector2(0, 220)
		box.add_child(tuner)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)
	var row := _step_buttons(true)
	var quit := UI.button("Quit lesson", _quit, false, Vector2(140, 40))
	row.add_child(quit)
	row.move_child(quit, 0)
	box.add_child(row)
	_open_overlay(box)


func _set_listening(on: bool) -> void:
	main.settings.data["audio_input"] = on
	main.apply_input_settings()


func _finish_lesson() -> void:
	main.transport.pause()
	paused = true
	main.settings.data["lessons_done"][lesson["id"]] = true
	main.settings.save()
	main.daily_step_done()
	if not autoplay:
		main.award(main.achievements.on_lesson(lesson["id"], main.settings.data["lessons_done"], Lessons.tutorials()))
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 16)
	var lines := [["Lesson complete", 20, D.MUTED], [lesson["title"], 30, D.TEXT]]
	if _last_pass >= 0.0:
		lines.append(["%d%% on the last step" % roundi(_last_pass * 100), 22, D.GOOD])
	for item in lines:
		var l := UI.label(item[0], item[1], item[2], true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(l)
	var after: Dictionary = Lessons.next_lesson(lesson["id"]) if song["origin"] == "lesson" else {}
	if not after.is_empty():
		box.add_child(UI.button("Next lesson: %s" % after["title"], _open_lesson.bind(after), true, Vector2(0, 56)))
	if main.daily_step >= 0:
		box.add_child(_with_hands_free(UI.button("Back to today's practice", _quit, after.is_empty(), Vector2(0, 50)), [["Back to today's practice", _quit]]))
	elif song["origin"] == "lesson":
		box.add_child(UI.button("Back to tutorials", _quit, after.is_empty(), Vector2(0, 50)))
	else:
		box.add_child(UI.button("Play the whole song", _play_song, true, Vector2(0, 56)))
		box.add_child(UI.button("Back to songs", _quit, false, Vector2(0, 50)))
	_open_overlay(box)


func _open_lesson(next: Dictionary) -> void:
	main.show_play(next["song"], next["play_as"], next)


func _play_song() -> void:
	main.show_play(song, play_as)


func _mmss(t: float) -> String:
	return "%d:%02d" % [int(t / 60.0), int(fmod(t, 60.0))]
