## Playing a song: input -> judge -> playfield. Its windows and modes are in screens/play/: the results,
## the pause menu, listening back and the steps of a lesson.
## With a lesson (a tutorial or "Learn this song"), it runs the lesson's steps.
extends Control

const Unspoken := preload("res://scripts/unspoken.gd")
const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Songs := preload("res://scripts/songs.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Targets := preload("res://scripts/targets.gd")
const Levels := preload("res://scripts/levels.gd")
const Judge := preload("res://scripts/judge.gd")
const Playfield := preload("res://scripts/playfield.gd")
const KitGeometry := preload("res://scripts/kit_geometry.gd")
const FanGeometry := preload("res://scripts/fan_geometry.gd")
const StageFx := preload("res://scripts/stage_fx.gd")
const VoiceInput := preload("res://scripts/voice_input.gd")
const StringInput := preload("res://scripts/string_input.gd")
const IntroCard := preload("res://scripts/intro_card.gd")
const Covers := preload("res://scripts/covers.gd")
const CountIn := preload("res://scripts/count_in.gd")
const BarStrip := preload("res://scripts/bar_strip.gd")
const Listening := preload("res://scripts/screens/play/listening.gd")
const Results := preload("res://scripts/screens/play/results.gd")
const Saving := preload("res://scripts/screens/play/saving.gd")
const VoiceTone := preload("res://scripts/screens/play/voice_tone.gd")
const PauseMenu := preload("res://scripts/screens/play/pause_menu.gd")
const LessonGuide := preload("res://scripts/screens/play/lesson_guide.gd")
const ByEar := preload("res://scripts/screens/play/by_ear.gd")
const Harmony := preload("res://scripts/harmony.gd")
const TapSounds := preload("res://scripts/tap_sounds.gd")
const Follow := preload("res://scripts/follow.gd")
const Race := preload("res://scripts/race.gd")
const PadLights := preload("res://scripts/pad_lights.gd")
const PadSampler := preload("res://scripts/pad_sampler.gd")
const LedOut := preload("res://scripts/led_out.gd")
const SongMedia := preload("res://scripts/song_media.gd")
const FailMeter := preload("res://scripts/fail_meter.gd")
const MelodicPads := preload("res://scripts/melodic_pads.gd")
const Calibration := preload("res://scripts/calibration.gd")
const Words := preload("res://scripts/words.gd")
const Controllers := preload("res://scripts/controllers.gd")

const RESUME_MS := 1500  ## the 3-2-1 before a paused song carries on
const BASE_LOOKAHEAD := 2.4  ## seconds of song on screen at note speed 1.0

const LEAD_IN := 2.0
const STEM_FOR := {"guitar": "guitar", "bass": "bass", "keys": "keys", "drums": "drums", "pads": "drums",
	"vocals": "vocals"}
const VOICE_TRAIL := 1.5  ## seconds of the singer's pitch line kept on screen

var main: Node
var song: Dictionary
var play_as := "drums"
var lesson: Dictionary = {}  ## {} for a normal play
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
var _still_playing_until := 0  ## (by the clock, ms) what a controller sends isn't meant for the window that has just opened
var _flags: Label
var pad_kit: Dictionary = {}  ## the song's own pad kit (finger drumming), when it has one
var melodic := false  ## pads play the keys part, laid out in fourths (Settings: what the pads play)
var lights: PadLights
var sampler: Node
var voice := "tune"  ## vocals: which voice you sing (harmony.gd)...
var other_voice: Array = []  ## ...and the notes of the one beside it
var taps: Node  ## sounds for drums and keys on the screen (tap_sounds.gd), or null
var led: Node
var _banner := ""
var _banner_until := 0
var meter: FailMeter  ## null unless failing songs is on (never in lessons)
var _in_song := {}  ## everything the song has for this part, whatever the difficulty (Levels.times_of)
var on_buttons := false  ## a guitar or bass part on a game controller's five buttons (five_buttons.gd)
var _had_controller := false
var _strummed := NAN  ## when (in the song) there was a strum that fits nothing yet: its fret may come a moment later...
var _strum_forgiven := false  ## ...if none comes, it was for a note that had just been tapped: no mistake
var _strummed_usec := 0  ## ...(and by the clock: a song that waits stands still)
const LATE_FRET := 0.07
const STILL_PLAYING := 1500  ## ms (as in hands_free.gd)
var strings_in: StringInput  ## guitar and bass: hears what's played by its sound
var voice_in: VoiceInput  ## ...and a singer
var _delay_found := false  ## it has been looked at how late the microphone is...
var _delay_heard := NAN  ## ...and what it was then (seconds)
var _set_aside := false  ## no loudspeakers were heard: a delay found beside them isn't used
var offsets: Array = []  ## hit time minus note time, for every hit this run (the timing chart)
var assisted := false  ## autoplay, wait mode or a slower speed was used: not a personal best
var follow: Follow  ## the difficulty goes with how you play, or null
var listening := Listening.new(self)  ## keeps this run, to hear it again afterwards
var saving := Saving.new(self)  ## ...or to keep it as a file
var results := Results.new(self)  ## the windows at the end
var guide := LessonGuide.new(self)  ## the lesson's steps
var tone := VoiceTone.new(self)  ## sings or plays your part with you
var by_ear := ByEar.new(self)  ## listen, then play, two bars at a time
var _spoken: Label  ## what say() shows, for a screen reader (a live region; it can't be seen)
var _section := -1  ## the section playing now, to tell a screen reader when it changes
var _said_until := 0  ## (ms) something said is still being read out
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
	playfield.accessibility_name = tr("Highway: %s") % Instruments.name_of(play_as)
	playfield.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	playfield.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(playfield)
	_cover = Covers.of(song, 264) if Covers.path_of(song) != "" else null
	_front = Control.new()  # a child of its own: children draw over this screen's own _draw
	_front.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_front.draw.connect(_draw_front)
	add_child(_front)
	var pause_button := Unspoken.sign(UI.button("II", toggle_pause, false, Vector2(52, 46)), tr("Pause"))
	pause_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	pause_button.offset_left = -64
	pause_button.offset_right = -12
	pause_button.offset_top = 14
	pause_button.offset_bottom = 60
	add_child(pause_button)
	listening.add_controls()
	_flags = UI.label("", 13, D.GOOD, true)  # above the highway, which would cover a drawn label
	_flags.position = Vector2(250, 62)
	add_child(_flags)
	if not lesson.is_empty() and song["origin"] == "lesson":
		difficulty = 4  # lessons are written note for note
	melodic = play_as == "pads" and s.get("pads_layout", "kit") == "melodic" and MelodicPads.available(song)
	_setup_pads()
	taps = TapSounds.create(main, play_as) if pad_kit.is_empty() else null
	if taps:
		add_child(taps)
	if s["fail_mode"] != "off" and lesson.is_empty():
		meter = FailMeter.new(s["fail_mode"])
		_in_song = Levels.times_of(song["chart"], "keys" if melodic else play_as)
		if Instruments.on_buttons(play_as):  # a strum where the song has any note at all
			var all := []
			for times in _in_song.values():
				all.append_array(times)
			all.sort()
			_in_song["strum"] = all
	rebuild()
	var transport: Node = main.transport
	var files := Songs.audio_files(song)
	if files.is_empty():  # lessons have no recording: a metronome instead
		var tempo: Dictionary = song["chart"]["tempo"]
		transport.load_click(tempo["beats"], tempo["downbeats"], Songs.duration(song))
	else:
		# In harmony the tune stays up in the song: it's what you sing against.
		transport.load_song(files, Songs.duration(song), "keys" if melodic else (STEM_FOR[play_as] if voice == "tune" else ""),
			main.song_gain(song))
	transport.set_tempo(song["chart"]["tempo"], s["count_in"], s["metronome"])
	tone.update()
	transport.part_volume = s["part_volume"]
	transport.apply_volumes()
	transport.ended.connect(_on_ended)
	main.input_hub.note.connect(_on_note)
	main.input_hub.pedal.connect(_on_pedal)
	main.controllers.button.connect(_on_button)
	main.input_hub.keyboard_mode = "keys" if play_as == "keys" else "drums"
	if by_ear_of_audio():
		main.live_audio.on_sound = listening.keep_sound
	main.live_audio.profile = play_as if play_as in ["bass", "vocals"] else "guitar"
	strings_in = StringInput.new(play_as)
	voice_in = VoiceInput.new()
	_spoken = Label.new()  # (before a lesson's first step: lessons are spoken too)
	_spoken.modulate.a = 0.0  # only heard
	_spoken.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_spoken.accessibility_live = AccessibilityServer.LIVE_POLITE
	add_child(_spoken)
	if not lesson.is_empty():
		guide.start_step(0)
		return
	transport.set_speed(s["speed"])
	from_start()
	if not s["seen_hint"].get("buttons" if on_buttons else play_as, false) and main.screenshot_dir.is_empty():
		_show_hint()
	_devices = main.input_hub.devices().size()
	_had_controller = _controller_here()
	main.controllers.connected_changed.connect(_on_controllers_changed)
	main.input_hub.devices_changed.connect(_on_devices_changed)


func _exit_tree() -> void:
	by_ear.stop()  # (what the game played itself isn't logged as the player's)
	listening.leave()
	tone.leave()
	main.live_audio.on_sound = Callable()
	main.live_audio.let_go(strings_in.ear)
	main.live_audio.let_go(voice_in.ear)
	main.transport.pause()
	if led:
		led.stop()
	main.transport.extra_parts = []
	if main.transport.ended.is_connected(_on_ended):
		main.transport.ended.disconnect(_on_ended)
	if main.input_hub.note.is_connected(_on_note):
		main.input_hub.note.disconnect(_on_note)
		main.input_hub.pedal.disconnect(_on_pedal)
	if main.controllers.button.is_connected(_on_button):
		main.controllers.button.disconnect(_on_button)
	if main.controllers.connected_changed.is_connected(_on_controllers_changed):
		main.controllers.connected_changed.disconnect(_on_controllers_changed)
	if main.input_hub.devices_changed.is_connected(_on_devices_changed):
		main.input_hub.devices_changed.disconnect(_on_devices_changed)
	_log_run(false)
	main.settings.data["mode"] = mode
	main.settings.data["perspective"] = perspective
	main.settings.save()


func rebuild() -> void:
	var s: Dictionary = main.settings.data
	var keyboard: Vector2i = main.settings.keyboard()
	# (Lessons are about real strings.)
	var tuning_id: String = lesson.get("tuning", main.settings.tuning_for(song["id"], play_as) if lesson.is_empty() or not Instruments.on_buttons(play_as) else "")
	var hand: String = {"left": "L", "right": "R"}.get(s.get("keys_hand", "both"), "") if play_as == "keys" else ""
	var build := func(level: int) -> Dictionary:
		return MelodicPads.build(song, level) if melodic else Targets.build(song, play_as, level, keyboard, tuning_id, hand)
	var result: Dictionary = build.call(difficulty)
	targets = result["targets"]
	follow = null
	if s["follow_me"] and lesson.is_empty() and play_as != "vocals":
		follow = Follow.new(range(1, 5).map(func(l): return build.call(l)["targets"]), difficulty, song["chart"]["tempo"]["downbeats"])
	voice = result.get("voice", "tune")
	other_voice = result.get("other", [])
	tuning = result["tuning"]
	on_buttons = tuning.get("buttons", false)
	main.live_audio.listen_for(tuning.get("strings", []) if play_as in ["guitar", "bass"] and not on_buttons else [])
	flats = result["flats"]
	var wait: bool = judge.wait_mode if judge else s["wait_mode"]
	judge = Judge.new(targets)
	judge.wait_mode = wait
	judge.octave_lenient = s["vocals_any_octave"] if play_as == "vocals" else s["octave_lenient"]
	judge.pitch_tolerance = Instruments.VOCAL_TOLERANCE[clampi(difficulty, 1, 4) - 1]
	judge.syllable_window = Instruments.SYLLABLE_WINDOW[clampi(difficulty, 1, 4) - 1]
	judge.miss_delay = {"guitar": 0.25, "bass": 0.25, "vocals": VoiceInput.LATE}.get(play_as, 0.0) if not on_buttons else 0.0  # it takes sound to know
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
	var keyboard: Vector2i = main.settings.keyboard()
	playfield.layout = Playfield.make_layout(play_as, mode, shown, tuning,
		Playfield.keys_shown(shown, keyboard) if play_as == "keys" else keyboard, flats,
		main.settings.data["drum_style"], main.settings.data["left_handed"], other_voice)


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
	listening.keep_note(sound["id"], velocity, t)
	pressed_lanes[sound["id"]] = Time.get_ticks_usec()
	if judge.pad(sound["id"], t).is_empty():
		_stray(t, posmod(int(str(sound["id"]).substr(1)), 12) if pad_kit.has("by_cell") else sound["id"])


func restart_from(t: float, go := true) -> void:
	## `go`: false while the pause menu is open; the song goes on from there when it closes.
	waiting = false
	if follow and t <= 0.0 and follow.steps.size() > 1:  # back to the level it starts on
		_log_run(false)
		difficulty = follow.steps[0][1]
		rebuild()
		tone.update()
	var lead := _lead_in() if t <= 0.0 else LEAD_IN  # further in, the song itself counts you in
	judge.reset(t - lead)
	listening.restarted(t - lead if t > 0.0 else 0.0)
	if t <= 0.0:
		_log_run(false)  # a restart: the run so far still counts as practice
		judge.reset_stats()
		fx.reset()
		offsets.clear()
		assisted = judge.wait_mode or autoplay or main.transport.speed < 0.999 or one_hand() or follow != null or voice != "tune"
		race.start(main.scores.best(song["id"], scored_as(), difficulty) if lesson.is_empty() else {})
		if meter:
			meter.reset()
	main.transport.seek(t - lead)
	if go:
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
	_said_until = _banner_until  # (a section's name doesn't talk over it)
	speak(text)


func speak(text: String) -> void:
	## For a screen reader only. (The same words twice in a row are still read out.)
	if _spoken:
		_spoken.text = text + ("\u200b" if _spoken.text == text else "")


# ---- input -------------------------------------------------------------------------------------

func _song_time(t_usec: int) -> float:
	## The song time of a moment, before the instrument's input delay is taken off.
	var speed: float = main.transport.speed
	return main.transport.now() - (Time.get_ticks_usec() - t_usec) / 1e6 * speed


func _delay(input_id := "") -> float:
	## The instrument's input delay (and this key's, drum's or pad's own correction), in song time.
	return Calibration.delay_seconds(main.settings.data, "buttons" if on_buttons else play_as, input_id) * main.transport.speed


func _midi_delay(input_id := "") -> float:
	return Calibration.delay_seconds(main.settings.data, Calibration.by_midi(main.settings.data, play_as), input_id) * main.transport.speed


func by_ear_of_audio() -> bool:
	## Whether the part is heard through a microphone or an audio interface.
	return play_as == "vocals" or (play_as in ["guitar", "bass"] and not on_buttons)


func scored_as() -> String:
	return Instruments.scored_as(play_as) if on_buttons else play_as


func takes_controller() -> bool:
	## While the song plays, a guitar-shaped controller plays: only with a window open does it work the menus.
	## (The song's last strums mustn't press a button in the window that opens over them.)
	return not _window_open() or Time.get_ticks_msec() < _still_playing_until


func song_stopped() -> void:
	## The song is over, or has failed, with the player's hands still going.
	if on_buttons:
		_still_playing_until = Time.get_ticks_msec() + STILL_PLAYING


func _window_open() -> bool:
	return _overlay != null and is_instance_valid(_overlay)


func _on_button(part: String, down: bool, time_usec: int) -> void:
	## A guitar that's a game controller: the frets held when it's strummed say what's played.
	if not on_buttons or paused or listening.on or autoplay or _window_open():
		return
	var t := _song_time(time_usec) - _delay()
	var held: Array = main.controllers.held()
	if part in Controllers.STRUMS:
		if not down:
			return
		_give_up_strum()
		if judge.strum(held, t).is_empty():
			_strummed = t
			_strummed_usec = time_usec
			_strum_forgiven = judge.just_tapped(t)
		return
	if _strum_forgiven and not judge.tap(held, t).is_empty():  # (the strum was for the note before)
		return
	if not is_nan(_strummed) and time_usec - _strummed_usec <= int(LATE_FRET * 1e6) and not judge.strum(held, _strummed, true).is_empty():
		_strummed = NAN
		_strum_forgiven = false
		return
	judge.tap(held, t)


func _give_up_strum() -> void:
	## The strum before this moment fitted nothing, and no fret came to put it right.
	if not is_nan(_strummed) and not _strum_forgiven:
		_stray(_strummed, "strum")
	_strummed = NAN
	_strum_forgiven = false


func _on_note(midi: int, _velocity: float, on: bool, time_usec: int, source: String) -> void:
	if listening.on or on_buttons:
		return
	if not on:
		listening.take.release(midi, _song_time(time_usec) - _midi_delay())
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
			var piece := "hihat-open" if lane == "hihat" and midi == 46 else lane
			if taps:
				taps.drum(piece, _velocity, source)
			listening.keep_note(piece, _velocity, t)
			pressed_lanes[lane] = Time.get_ticks_usec()
			var other: String = main.controllers.stand_in(lane) if source == Controllers.SOURCE else ""
			if (judge.drum(lane, t) if other == "" else judge.drum_either(lane, other, t)).is_empty():
				_stray(t, lane)
	else:
		t -= _midi_delay(str(midi))
		if taps:
			taps.key(midi, _velocity, source)
		listening.keep_note(midi, _velocity, t)
		pressed[midi] = Time.get_ticks_usec()
		if judge.note(midi, t).is_empty():
			_stray(t, posmod(midi, 12))


func _on_pedal(down: bool, time_usec: int) -> void:
	if play_as == "keys" and listening.taking():
		listening.take.pedal(_song_time(time_usec) - _delay(), down)


func _listen_to_voice(now: float) -> void:
	heard = voice_in.listen(main.live_audio, judge, main.settings.data, main.transport.speed, main.transport.playing, _song_time,
		(playfield.layout["low"] + playfield.layout["high"]) / 2.0)
	_voice_on = voice_in.on
	_voice.append_array(voice_in.points)
	if listening.taking():
		listening.take.voice.append_array(voice_in.points)
	while not _voice.is_empty() and (_voice[0][0] < now - VOICE_TRAIL - 0.2 or _voice.size() > 400):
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
	tone.update()
	say((tr("Going well: up to %s") if level > was else tr("Easing off to %s")) % Instruments.level_name(level - 1))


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
		main.scores.log_run(song["id"], scored_as(), _level(), judge.accuracy(), int(judge.stats["score"]),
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


func _stray(t: float, what: Variant) -> void:
	## A note nothing asked for: `what` is the drum, the pad or the note's name (0-11). It only counts against you
	## on Hard and Expert, and not when the song has it there (a whole chord where the chart asks for part of it).
	if _meter_live() and difficulty >= 3 and main.transport.playing and t >= 0.0 and not Levels.has_near(_in_song, what, t):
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
	var grid := lights.frame(Time.get_ticks_msec() / 1000.0, upcoming, PadLights.counting(speed))
	if led and led.active():
		led.show(grid)
	return grid


func _on_judged(target: Dictionary, judgement: String, time: float) -> void:
	if listening.taking():
		listening.take.judged.append([main.transport.now(), target["id"], judgement, time])
	if _meter_live():
		meter.judged(judgement, time)
	fx.judged(judgement, judge.stats, judge.multiplier(), targets.size())
	if judgement != "miss" and not autoplay and not listening.on and target["kind"] != "sung":  # sung notes are judged on pitch, not timing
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
	if paused or listening.on or not is_tap(event):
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
		if listening.on and event.keycode in [KEY_F4, KEY_F5, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]:
			return
		match event.keycode:
			KEY_ESCAPE, KEY_P:
				toggle_pause()
			KEY_BACKSPACE:
				quick_restart()
			KEY_ENTER, KEY_KP_ENTER:
				if not lesson.is_empty() and not paused and (guide.passed or guide.step()["kind"] != "play"):
					guide.next_step()
			KEY_F2:
				mode = "diagram" if mode == "names" else "names"
				_relayout()
			KEY_F3:
				perspective = not perspective
			KEY_F4:
				judge.wait_mode = not judge.wait_mode
				assisted = assisted or judge.wait_mode
				say(tr("Wait mode on") if judge.wait_mode else tr("Wait mode off"))
			KEY_F5:
				autoplay = not autoplay
				assisted = assisted or autoplay
				say(tr("Autoplay on") if autoplay else tr("Autoplay off"))
			KEY_UP, KEY_DOWN:
				main.transport.set_speed(main.transport.speed + (0.05 if event.keycode == KEY_UP else -0.05))
				assisted = assisted or main.transport.speed < 0.999
			KEY_LEFT, KEY_RIGHT:
				var t: float = clampf(main.transport.now() + (5.0 if event.keycode == KEY_RIGHT else -5.0), -_lead_in(),
					Songs.duration(song))
				assisted = true  # notes left out, or played twice
				judge.reset(t)
				listening.take.rewind(t)
				main.transport.seek(t)


# ---- per frame -------------------------------------------------------------------------------

func _process(delta: float) -> void:
	var transport: Node = main.transport
	var now: float = transport.now()
	listening.start_if_ready()
	tone.tick()
	if listening.on:
		listening.replay(now)
		_show_scene(now)
		return
	if transport.playing and not paused and not autoplay:
		_played_seconds += delta
	if transport.playing and by_ear_of_audio():
		listening.keep_time(now)
	if not is_nan(_strummed) and Time.get_ticks_usec() - _strummed_usec > int(LATE_FRET * 1e6):
		_give_up_strum()
	# What the player plays reaches the game this much later: the judge's clock runs that far
	# behind, so a late-arriving note isn't given up on (or an attack thought stale) too soon.
	var arriving := now - _delay()
	if main.live_audio.active and by_ear_of_audio() and play_as != "vocals" and not paused:
		heard = strings_in.listen(main.live_audio, judge, main.settings.data, now, transport.speed, _song_time)
	if play_as == "vocals" and main.live_audio.active and not paused:
		judge.holding = waiting
		_listen_to_voice(now)
	elif play_as == "vocals" and main.live_audio.active:
		voice_in.drop(main.live_audio)
	if autoplay and not paused:
		judge.autoplay(now)
	if judge.wait_mode and not paused and not guide.passed:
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
	if main.live_audio.active and main.transport.playing and not paused:
		main.heard_for[play_as] = float(main.heard_for.get(play_as, 0.0)) + delta * main.transport.speed
	if (not _delay_found or Engine.get_process_frames() % 30 == 0) and not tone.cues_heard():  # (it may know better a
		# few seconds on; not with note cues to be heard, whose sharp starts can lead it astray)
		var late: float = main.live_audio.late()
		if not is_nan(late) and not absf(late - _delay_heard) < 0.008:
			_find_delay(late)
		elif is_nan(late) and not _set_aside and main.live_audio.loop and main.live_audio.loop.compared >= 20 \
				and is_nan(main.live_audio.loop.seconds) and main.live_audio.loop.height < 6.0:
			_set_aside = true  # (a while of song and no loudspeakers heard: headphones, or a cable)
			var before := _delay()
			if Calibration.set_aside(main.settings.data, play_as):
				listening.take.earlier(_delay() - before)
				main.settings.save()
				main.notify(tr("No loudspeakers heard here, so the delay found beside them is set aside."), 5.0)
	if not paused:
		_follow_along(now)
	if transport.playing and not paused and not assisted and loop == Vector2.ZERO:
		race.at(now, int(judge.stats["score"]))
	if _resume_at > 0 and Time.get_ticks_msec() >= _resume_at:
		_resume_at = 0
		paused = false
		main.transport.play()
	if meter and meter.failed and not paused:
		results.failed()
	if loop != Vector2.ZERO and not paused and not waiting and not guide.passed and now >= loop.y + 0.25:
		if lesson.is_empty():
			_finish_loop()
		else:
			guide.finish_pass(loop.x, loop.y)
	if guide.status and not guide.passed:
		guide.status.text = tr("speed %d%%   ·   need %d%% to pass") % [roundi(transport.speed * 100),
			roundi(guide.step()["pass_accuracy"] * 100)]

	_show_scene(now)


func _show_scene(now: float) -> void:
	var transport: Node = main.transport
	_tell_section(now)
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
		"voice": _voice, "voice_on": _voice_on, "other_voice": other_voice,
		"meter": meter.health if meter and (_meter_live() or meter.failed) else -1.0,
		"duration": Songs.duration(song), "speed": transport.speed,
		"lookahead": BASE_LOOKAHEAD / clampf(float(main.settings.data["note_speed"]), 0.5, 2.5),
		"key_labels": main.settings.data["key_labels"],
		"held": main.controllers.held() if on_buttons and not listening.on else [],
		"ahead": race.ahead(now, int(judge.stats["score"])) if main.settings.data["race_best"] and not race.best.is_empty() \
			and not assisted and not listening.on and loop == Vector2.ZERO and now > Race.STEP else null,
		"pad_grid": _pad_picture(now, transport.speed),
		"reserve_right": 410.0 if guide.panel and play_as in ["drums", "pads", "vocals"] else 0.0,
		"title": "%s  ·  %s" % [tr(lesson["title"]) if not lesson.is_empty() else Songs.title(song),
			Instruments.name_of(play_as)],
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
		flags.append(tr("WAIT MODE"))
	if by_ear.on:
		flags.append(tr("LISTEN") if by_ear.listening() else tr("YOUR TURN"))
	elif autoplay:
		flags.append(tr("AUTOPLAY"))
	if trainer:
		flags.append(tr("SPEED TRAINER"))
	if follow and not listening.on:
		flags.append(tr("FOLLOWING YOU: %s") % Instruments.level_name(difficulty - 1).to_upper())
	_flags.text = "   ".join(flags)
	if on_buttons and not listening.on:
		if not main.controllers.has("guitar"):
			D.text(_front, Vector2(16, size.y - 30), tr("No guitar controller: plug it in, or set it up in Settings"), 13, D.MUTED)
	elif by_ear_of_audio() and not listening.on:
		if not main.live_audio.active:
			D.text(_front, Vector2(16, size.y - 30), tr("No audio input: turn it on in Settings"), 13, D.MUTED)
		elif heard.get("clarity", 0.0) > 0.8 and not is_nan(heard.get("midi", NAN)):
			var m: float = heard["midi"]
			D.text(_front, Vector2(16, size.y - 30), tr("hearing %s %+dc") % [Instruments.note_with_octave(roundi(m)),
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
		var wide := D.font(false).get_string_size(tr(SHORTCUTS), HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		D.text(_front, Vector2(size.x / 2.0, size.y - 8), tr(SHORTCUTS), mini(13, int(13.0 * (size.x - 16.0) / wide)), Color(D.MUTED, 0.8 * shortcuts), "center", "bottom")


func _draw_intro(now: float) -> void:
	var about := [Instruments.name_of(play_as)]
	if lesson.is_empty():
		about.append(Instruments.level_name(difficulty - 1))
	var artist := str(song["chart"]["song"].get("artist", ""))
	if artist != "":
		about.push_front(tr("Riffline lessons") if song["origin"] == "lesson" else artist)
	if main.setlist_run != null and lesson.is_empty():
		about.append(tr("Song %d of %d") % [main.setlist_run.index + 1, main.setlist_run.songs.size()])
	IntroCard.draw(_front, size, now, str(tr(lesson["title"]) if not lesson.is_empty() else Songs.title(song)), about,
		main.transport.count_in, _cover)


func _finish_loop() -> void:
	var acc := judge.accuracy_in(loop.x, loop.y)
	if by_ear.on:
		by_ear.finish_pass(acc)
		return
	_passes += 1
	if acc >= 0.95 and main.transport.speed >= 0.999:  # cracked it: nothing to work on there any more
		var known: Dictionary = main.scores.data["trouble"].get("%s|%s" % [song["id"], scored_as()], {})
		if not known.is_empty() and absf(float(known["start"]) - loop.x) < 0.1:
			main.scores.set_trouble(song["id"], scored_as(), {})
	if _passes >= DAILY_PASSES and main.daily_step >= 0 and not main.settings.data["daily"]["done"][main.daily_step]:
		main.daily_step_done()
		main.notify(tr("That step's done. Stay as long as you like: pause to go back to today's practice."), 5.0)
	var transport: Node = main.transport
	if trainer and acc >= 0.9 and transport.speed < 0.999:
		var faster := minf(1.0, transport.speed + 0.05)
		say(tr("%d%%: clean pass! Speed up to %d%%") % [roundi(acc * 100), roundi(faster * 100)])
		transport.set_speed(faster)
		if faster >= 0.999 and not autoplay:
			main.award(main.achievements.on_trainer_full_speed())
	else:
		say(tr("%d%% on that pass") % roundi(acc * 100))
	restart_from(loop.x)


func _tell_section(now: float) -> void:
	## A screen reader hears the name of each section as it starts.
	var sections: Array = song["chart"].get("sections", [])
	var at := -1
	for i in sections.size():
		if now >= float(sections[i]["start"]):
			at = i
	if at != _section:
		_section = at
		var in_loop := loop == Vector2.ZERO or (now >= loop.x and now < loop.y)
		if at >= 0 and main.transport.playing and not paused and not by_ear.on and in_loop \
				and Time.get_ticks_msec() > _said_until:
			speak(Words.section(sections[at]["name"]))


func _find_delay(late: float) -> void:
	## Beside loudspeakers the microphone hears how late it is, within a few seconds. From then on it's allowed for. In
	## the first seconds it can settle on the wrong place and then put that right; if the game found the delay
	## itself, it goes along.
	_delay_found = true
	_delay_heard = late
	var before := _delay()
	if Calibration.find_out(main.settings.data, play_as, late):
		listening.take.earlier(_delay() - before)
		main.settings.save()
		main.notify(tr("Your microphone is %d ms late here. The game allows for that from now on.") % roundi(main.settings.data["input_delay"][play_as]), 5.0)


func _on_ended() -> void:
	if listening.on:
		listening.stop()
		return
	if not lesson.is_empty():
		if guide.step()["kind"] == "play" and loop == Vector2.ZERO and not guide.passed:
			guide.finish_pass(0.0, Songs.duration(song))
		return
	if loop == Vector2.ZERO:
		results.show()


# ---- pause / practice menu ----------------------------------------------------------------------

func pause_away() -> void:
	## The game went behind another window (or a phone took a call): pause, unless that's done already or the song
	## isn't going (results, listening back, a lesson's card).
	if _resume_at > 0:  # counting back in after Resume: the pause menu again
		toggle_pause()
	elif not paused and main.transport.playing and not listening.on and _overlay == null:
		toggle_pause()


func toggle_pause() -> void:
	if listening.on:
		listening.stop()
		return
	if _overlay and is_instance_valid(_overlay) and _overlay.get_meta("results", false):
		return  # (the song is over: Esc, B or II don't start it again with nothing to play)
	if _resume_at > 0:  # Esc during the countdown: back to the menu
		_resume_at = 0
		_open_overlay(PauseMenu.build(self))
		return
	paused = not paused
	if paused:
		main.transport.pause()
		_open_overlay(PauseMenu.build(self))
	else:
		_close_overlay()
		if not lesson.is_empty():
			if guide.step()["kind"] != "play":
				guide.show_card()
				return
			if guide.passed:
				return
		if not waiting:
			if main.transport.now() > 0.0 and lesson.is_empty():
				paused = true  # hold still through a 3-2-1, then carry on
				_resume_at = Time.get_ticks_msec() + RESUME_MS
			else:
				main.transport.play()


func quick_restart() -> void:
	## Backspace: from the top, straight away (a lesson restarts its step).
	if listening.on:
		listening.stop()
	_resume_at = 0
	_pause_note = ""
	_restart()


func on_input_lost() -> void:
	## The microphone or audio interface was unplugged: the same as for a MIDI instrument.
	if by_ear_of_audio() and not paused and not listening.on and main.transport.playing:
		_pause_note = tr("Your audio input was disconnected. Plug it back in, then resume.")
		toggle_pause()


func _on_controllers_changed() -> void:
	## The same for a guitar or drum kit that's a game controller.
	var here := _controller_here()
	if _had_controller and not here and not paused and not listening.on and main.transport.playing:
		_pause_note = tr("The controller was disconnected. Plug it back in, then resume.")
		toggle_pause()
	_had_controller = here


func _controller_here() -> bool:
	return main.controllers.has("guitar") if on_buttons else (play_as == "drums" and main.controllers.has("drums"))


func _on_devices_changed() -> void:
	## A MIDI instrument unplugged mid-song pauses it rather than counting misses.
	if led:
		led.follow(main.importer.engine, main.input_hub.devices(), main.input_hub.midi_plugin())
	var n: int = main.input_hub.devices().size()
	if n < _devices and play_as in ["keys", "drums", "pads"] and not paused and not listening.on and main.transport.playing:
		_pause_note = tr("Your MIDI instrument was disconnected. Plug it back in, then resume.")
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
	scroll.follow_focus = true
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
	UI.to_the_edges(shade, center, main.insets)
	_overlay = shade
	add_child(shade)
	main.focus_first.call_deferred(self)  # (its main button: a gamepad's A mustn't press what's behind it)


func _close_overlay() -> void:
	if _overlay:
		_overlay.queue_free()
		_overlay = null


const SHORTCUTS := "Esc pause   Backspace restart   F2 names/diagram   F3 3D   F4 wait mode   F5 autoplay   Up/Down speed   Left/Right seek"
const SHORTCUTS_UNTIL := 8.0  ## song time (s) when they've faded away


const HINTS := {
	"buttons": "Hold the frets whose circles are coming, and strum as they fill the rings. A lower fret may stay down under a single note, but not under a chord. An open circle needs no strum: just change frets.",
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
	box.add_child(UI.heading(tr("How to play"), 34))
	box.add_child(UI.label(tr(HINTS["buttons" if on_buttons else play_as]), 19, D.TEXT, false, true))
	box.add_child(UI.label(tr("Too fast? Pause (Esc or II) to slow the song down, loop a section, or turn on wait mode."), 16, D.MUTED, false, true))
	box.add_child(results.with_hands_free(UI.button(tr("Let's play"), _dismiss_hint, true, Vector2(0, 58)), [[tr("Let's play"), _dismiss_hint]]))
	_open_overlay(box, false)


func _dismiss_hint() -> void:
	main.settings.data["seen_hint"]["buttons" if on_buttons else play_as] = true
	main.settings.save()
	paused = false
	_close_overlay()
	from_start()


func from_start() -> void:
	## From the top: two bars at a time if the player asked to listen first, else the whole song.
	if not (lesson.is_empty() and main.settings.data["listen_first"] and by_ear.start(0)):
		restart_from(0.0)


func _play_loop() -> void:
	if loop != Vector2.ZERO:
		paused = false
		_close_overlay()
		restart_from(loop.x)


func practise_bars(bars: Dictionary) -> void:
	## Today's practice opens on the bars to work on.
	assisted = true
	_practise(bars)


static func _bars_as_section(bars: Array, first: int, last: int) -> Dictionary:
	return {"name": BarStrip.name_of(first, last), "start": bars[first]["start"], "end": bars[last]["end"]}


func _practise(section: Dictionary) -> void:
	## Loop a section, or a few bars, slower, with the speed trainer on.
	by_ear.stop()
	loop = Vector2(section["start"], section["end"])
	trainer = true
	main.transport.set_speed(maxf(0.5, main.transport.speed - 0.25))
	paused = false
	_close_overlay()
	if meter:
		meter.reset()
	restart_from(loop.x)
	say(tr("Looping %s at %d%%: the speed goes up each time you play it cleanly") % [Words.section(section["name"]),
		roundi(main.transport.speed * 100.0)], 4.0)


func _restart() -> void:
	paused = false
	_close_overlay()
	if lesson.is_empty():
		by_ear.stop()
		from_start()
	else:
		guide.start_step(guide.index)


func _set_difficulty(value: int) -> void:
	if value != difficulty and main.transport.now() > 0.0:
		assisted = true  # part of the run was on another difficulty: not a personal best
	difficulty = value
	listening.restarted(0.0)  # (what it kept is about the old notes)
	var wait := judge.wait_mode
	rebuild()
	by_ear.new_notes()
	tone.update()
	judge.wait_mode = wait
	judge.reset(main.transport.now())
	if loop != Vector2.ZERO:  # (else this pass's notes before now would count as missed)
		restart_from(loop.x, not paused)


func _quit() -> void:
	if main.daily_step >= 0:
		main.show_daily()
		return
	if not lesson.is_empty() and song["origin"] == "lesson":
		main.show_lessons(play_as, lesson["id"])
	else:
		main.show_library(song["id"])


func _mmss(t: float) -> String:
	return "%d:%02d" % [int(t / 60.0), int(fmod(t, 60.0))]
