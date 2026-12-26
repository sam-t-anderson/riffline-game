## Tune input delay: notes fall down a single track in time with a click, the player plays
## each one as it reaches the line, and the time between the note and when the game reads
## it is the instrument's delay. Every key, string, drum or pad is played at least five
## times; any with too few good readings comes round again. See calibration.gd.
##
## With a microphone that hears the loudspeakers it can also measure by itself: it plays a few peeps, and
## live_audio.gd finds out how late they come back (loopback.gd).
extends Control

const QuietPlayer := preload("res://scripts/quiet_player.gd")
const SoundDelay := preload("res://scripts/sound_delay.gd")
const Unspoken := preload("res://scripts/unspoken.gd")
const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Words := preload("res://scripts/words.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Calibration := preload("res://scripts/calibration.gd")
const StringEar := preload("res://scripts/string_ear.gd")
const StringInput := preload("res://scripts/string_input.gd")
const NoteCheck := preload("res://scripts/note_check.gd")

const LOOP := Calibration.BEAT * Calibration.GROUP_BEATS
const LOOKAHEAD := 2.0
const PEEPS := 10  ## when the game measures by itself
const PEEP_EVERY := 0.7  ## seconds; longer than any delay it can find

var main: Node
var instrument := "keys"

var state := "intro"  ## intro | running | alone (measuring by itself) | results
var inputs: Array = []
var groups: Array = []  ## input index per group; group g plays in loop g + 1 (loop 0 counts in)
var notes: Array = []  ## {t, input, group, got, offset}
var readings := {}  ## input id -> [offset seconds]
var tries := {}  ## input id -> groups played
var skipped := {}  ## input id -> true
var result := {}
var _evaluated := {}  ## group -> true
var _made_loops := 0  ## notes exist for loops below this
var _player: AudioStreamPlayer
var _loops := 0
var _last_pos := 0.0
var _clock_last := -INF
var _feedback := ""
var _feedback_good := true
var _feedback_until := 0
var _onset_usec := -1
var _ear := StringEar.new()  ## guitar and bass: hears the string that's due (string_input.gd)
var _ear_done := -1  ## attacks up to this one are dealt with
var _recorded_usec := -1000000  ## when the latest reading's attack was
var _onset_done := true
var _panel: Control
var _sung := {}  ## vocals: input id -> the pitches sung for it



func _notification(what: int) -> void:
	if what == NOTIFICATION_ACCESSIBILITY_UPDATE:
		Unspoken.picture(self, AccessibilityServer.ROLE_PANEL)  # (for a screen reader)

func _ready() -> void:
	accessibility_name = tr("Tune input delay: %s") % Instruments.name_of(instrument)
	inputs = Calibration.inputs(instrument, main.settings.keyboard())
	main.input_hub.note.connect(_on_note)
	main.controllers.button.connect(_on_button)
	if instrument in ["keys", "drums", "pads"]:
		main.input_hub.keyboard_mode = "keys" if instrument == "keys" else "drums"
	elif instrument != "buttons":
		main.live_audio.profile = instrument  # guitar, bass or vocals
		main.live_audio.listen_for(Instruments.player_tuning(instrument).get("strings", []) if instrument != "vocals" else [])
	_show_intro()


func _exit_tree() -> void:
	main.live_audio.let_go(_ear)
	if main.input_hub.note.is_connected(_on_note):
		main.input_hub.note.disconnect(_on_note)
	if main.controllers.button.is_connected(_on_button):
		main.controllers.button.disconnect(_on_button)
	if _player:
		_player.stop()


# ---- the clock: a looping click, counted by its own playback position ---------------------------

func _click_track() -> AudioStreamWAV:
	var rate := 44100
	var n := int(LOOP * rate)
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	for beat in Calibration.GROUP_BEATS:
		var note := beat < Calibration.READINGS
		var hz := 1600.0 if beat == 0 else (1000.0 if note else 700.0)
		var gain := 0.45 if beat == 0 else (0.32 if note else 0.12)
		var start := int(beat * Calibration.BEAT * rate)
		for i in int(0.04 * rate):
			var v := sin(TAU * hz * i / rate) * exp(-i / float(rate) * 90.0) * gain
			pcm.encode_s16((start + i) * 2, int(v * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = pcm
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n
	return wav


func _peeps() -> AudioStreamWAV:
	## Short slides up and down: easy to place exactly, for a microphone in a noisy room.
	var rate := 44100
	var pcm := PackedByteArray()
	pcm.resize(int((PEEPS + 1) * PEEP_EVERY * rate) * 2)
	for peep in PEEPS:
		var n := int(0.09 * rate)
		var phase := 0.0
		for i in n:
			var along := float(i) / n
			phase += TAU * 400.0 * pow(6.0, along if peep % 2 == 0 else 1.0 - along) / rate
			var v := sin(phase) * 0.45 * minf(1.0, i / (0.003 * rate)) * pow(1.0 - along, 1.5)
			pcm.encode_s16((int(peep_at(peep) * rate) + i) * 2, int(v * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = pcm
	return wav


static func peep_at(peep: int) -> float:
	return (peep + 0.5) * PEEP_EVERY


func clock() -> float:
	## Seconds since the clicks started, as heard (like Transport.now()).
	if _player == null or not _player.playing:
		return _clock_last
	var pos := _player.get_playback_position()
	if pos < _last_pos - LOOP / 2.0:
		_loops += 1
	_last_pos = pos
	var t := _loops * LOOP + pos + AudioServer.get_time_since_last_mix() - SoundDelay.output()
	_clock_last = maxf(t, _clock_last)
	return _clock_last


func _time_of(t_usec: int) -> float:
	return clock() - (Time.get_ticks_usec() - t_usec) / 1e6


# ---- running --------------------------------------------------------------------------------

func start() -> void:
	_close_panel()
	groups.clear()
	for i in inputs.size():
		groups.append(i)
	notes.clear()
	readings.clear()
	tries.clear()
	skipped.clear()
	_evaluated.clear()
	_made_loops = 0
	_loops = 0
	_last_pos = 0.0
	_clock_last = -INF
	if instrument in ["guitar", "bass", "vocals"] and not main.live_audio.active:
		main.settings.data["audio_input"] = true
		main.apply_input_settings()
	_player = QuietPlayer.new()
	_player.stream = _click_track()
	_player.bus = "Click" if AudioServer.get_bus_index("Click") >= 0 else "Master"
	add_child(_player)
	_player.play()
	state = "running"
	_add_running_buttons()


func start_alone() -> void:
	## The loudspeakers play, the microphone listens, and nobody has to do anything.
	_close_panel()
	if not main.live_audio.active:
		main.settings.data["audio_input"] = true
		main.apply_input_settings()
	main.live_audio.listen_with(_ear)  # (afresh, if it's tried again)
	_ear_done = -1
	_loops = 0
	_last_pos = 0.0
	_clock_last = -INF
	_player = QuietPlayer.new()
	_player.stream = _peeps()
	_player.bus = "Click" if AudioServer.get_bus_index("Click") >= 0 else "Master"
	add_child(_player)
	_player.play()
	state = "alone"
	_add_running_buttons()


func _wait_for_peeps() -> void:
	_player.stream_paused = main.live_audio.asking()  # (the phone wants to know first whether the game may listen)
	if _player.stream_paused:
		return
	if main.live_audio.ear != _ear:  # it was allowed, or plugged in again: the microphone has started afresh
		main.live_audio.listen_with(_ear)
	var late: float = main.live_audio.late()
	if _player.playing and (is_nan(late) or clock() < peep_at(6)):
		return
	state = "results"
	_player.stop()
	result = {"delay_ms": 0.0 if is_nan(late) else maxf(0.0, roundf(late * 1000.0)), "spread_ms": 0.0, "detail": {},
		"count": 0 if is_nan(late) else main.live_audio.loop.compared, "alone": true}
	_show_results()


func _process(_delta: float) -> void:
	if state == "alone":
		_wait_for_peeps()
	if state != "running":
		queue_redraw()
		return
	var now := clock()
	var loop := int(floor(now / LOOP))
	while _made_loops <= loop + 1:  # notes for the loop after this one are already falling
		var g := _made_loops - 1
		if g >= 0 and g < groups.size():
			for j in Calibration.READINGS:
				notes.append({"t": _made_loops * LOOP + j * Calibration.BEAT, "input": inputs[groups[g]],
					"group": g, "got": false, "offset": 0.0})
		_made_loops += 1
	for g in groups.size():
		var last := (g + 1) * LOOP + (Calibration.READINGS - 1) * Calibration.BEAT
		if not _evaluated.has(g) and now > last + Calibration.LATE:
			_evaluate(g)
	if instrument in ["guitar", "bass", "vocals"]:
		_listen()
	if loop - 1 >= groups.size() and _evaluated.size() >= groups.size():
		finish()
	queue_redraw()


func _evaluate(g: int) -> void:
	## After an input's group: if it has too few readings, it comes round again (after the next one).
	_evaluated[g] = true
	var input: Dictionary = inputs[groups[g]]
	var id: String = input["id"]
	tries[id] = tries.get(id, 0) + 1
	if skipped.has(id) or readings.get(id, []).size() >= Calibration.READINGS:
		return
	if tries[id] >= Calibration.MAX_TRIES:
		skipped[id] = true
		_say(tr("Skipping %s: it wasn't heard enough") % input["label"], false)
		return
	groups.insert(mini(g + 2, groups.size()), groups[g])
	_say(tr("%s again: %d of %d readings so far") % [input["label"], readings.get(id, []).size(), Calibration.READINGS], false)


func _on_note(midi: int, _velocity: float, on: bool, time_usec: int, _source: String) -> void:
	if not on or state != "running":
		return
	var id := ""
	match instrument:
		"keys":
			id = str(midi)
		"drums":
			id = Instruments.lane_for_note(main.settings.data["drum_map"], midi)
		"pads":
			id = Calibration.pad_id(midi)
	if id != "":
		_record(id, _time_of(time_usec), Instruments.note_with_octave(midi) if instrument == "keys" else id)


func takes_controller() -> bool:
	## While it measures, a strum is a reading and doesn't move through the buttons on screen.
	return state == "running"


func _on_button(part: String, down: bool, time_usec: int, _device: int) -> void:
	if instrument == "buttons" and down and state == "running" and part in ["up", "down"]:
		_record(part, _time_of(time_usec), part)


func _listen_for_string() -> void:
	## Guitar/bass: whether the string that was asked for has just been struck, though it or the others may still ring.
	var live: Node = main.live_audio
	if live.ear != _ear:
		live.listen_with(_ear)
		_ear_done = -1
	for attack in _ear.attacks.duplicate():
		if int(attack[0]) <= _ear_done or not _ear.ready_for(attack, StringInput.LATE):
			continue
		_ear_done = attack[0]
		var usec: int = live.usec_of(_ear.sample_of(attack))
		var t := _time_of(usec)
		var due := {}
		for n in notes:
			var d: float = t - n["t"]
			if not n["got"] and not skipped.has(n["input"]["id"]) and d >= -Calibration.EARLY and d <= Calibration.LATE \
					and (due.is_empty() or absf(d) < absf(t - due["t"])):
				due = n
		if due.is_empty() or absi(usec - _recorded_usec) < int(StringInput.SAME * 1e6):
			continue
		var brought := _ear.brought(attack, StringInput.LATE)
		var midi := int(due["input"]["midi"])
		if NoteCheck.likely(brought, [midi], NoteCheck.all_strings(brought["new"]), false, instrument == "bass") >= StringInput.NEED:
			_recorded_usec = usec
			_record(due["input"]["id"], t, "", float(midi))


func _listen() -> void:
	## Guitar/bass: each attack, once its pitch is known, is a reading for the nearest open string.
	if instrument in ["guitar", "bass"]:
		_listen_for_string()
	var heard: Dictionary = main.live_audio.analyse(440.0)
	var onset: int = heard["last_onset_usec"]
	if onset != _onset_usec:
		_onset_usec = onset
		_onset_done = onset < 0
	if _onset_done or heard["clarity"] < 0.8 or is_nan(heard["midi"]):
		return
	if (Time.get_ticks_usec() - onset) / 1e6 > 0.4:
		_onset_done = true
		return
	_onset_done = true
	if absi(onset - _recorded_usec) < int(StringInput.SAME * 1e6):
		return
	_recorded_usec = onset
	var id := Calibration.string_for_pitch(instrument, heard["midi"]) if instrument != "vocals" else ""
	_record(id, _time_of(onset), Instruments.note_with_octave(roundi(heard["midi"])), heard["midi"])


func _record(id: String, t: float, heard_as: String, midi := NAN) -> void:
	## A reading for input `id` at time t. Vocals pass "": any sung "ta" counts for the note due.
	var best := {}
	var wanted := {}
	for n in notes:
		var d: float = t - n["t"]
		if n["got"] or d < -Calibration.EARLY or d > Calibration.LATE or skipped.has(n["input"]["id"]):
			continue
		if n["input"]["id"] == id or id == "":
			if best.is_empty() or absf(d) < absf(t - best["t"]):
				best = n
		elif wanted.is_empty():
			wanted = n
	if not best.is_empty():
		id = best["input"]["id"]
		best["got"] = true
		best["offset"] = t - best["t"]
		if not is_nan(midi):
			if not _sung.has(id):
				_sung[id] = []
			_sung[id].append(midi)
		if not readings.has(id):
			readings[id] = []
		readings[id].append(best["offset"])
		_say(tr("%+d ms") % roundi(best["offset"] * 1000.0), true)
	elif not wanted.is_empty():
		_say(tr("That was %s: play %s") % [heard_as if id != "" else tr("something else"), wanted["input"]["label"]], false)


func skip_current() -> void:
	var n := _current_note()
	if n.is_empty():
		return
	skipped[n["input"]["id"]] = true
	_say(tr("Skipped %s") % n["input"]["label"], false)


func finish() -> void:
	if state != "running":
		return
	state = "results"
	if _player:
		_player.stop()
	result = Calibration.summarise(readings)
	_show_results()


func save() -> void:
	var s: Dictionary = main.settings.data
	s["input_delay"][instrument] = result["delay_ms"]
	s["input_delay_found"][instrument] = result["delay_ms"] if result.has("alone") else Calibration.BY_HAND
	main.award(main.achievements.on_tune())
	var detail: Dictionary = result["detail"]
	if instrument == "vocals":  # keyed by the pitch actually sung, so the delay can follow pitch
		var by_pitch := {}
		for id in detail:
			if _sung.has(id):
				by_pitch["pitch:%d" % roundi(Calibration.median(_sung[id]))] = detail[id]
		detail = by_pitch
	s["input_delay_detail"][instrument] = detail
	main.settings.save()
	main.show_settings()
	main.notify(tr("%s input delay set to %d ms") % [Instruments.name_of(instrument), roundi(result["delay_ms"])])


func _current_note() -> Dictionary:
	var now := clock()
	for n in notes:
		if n["t"] + Calibration.LATE >= now and not skipped.has(n["input"]["id"]):
			return n
	return {}


func _say(text: String, good: bool) -> void:
	_feedback = text
	_feedback_good = good
	_feedback_until = Time.get_ticks_msec() + 1600


# ---- panels ---------------------------------------------------------------------------------

func _close_panel() -> void:
	if _panel:
		_panel.queue_free()
		_panel = null


func _panel_box(width := 760.0) -> VBoxContainer:
	_close_panel()
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(minf(width, get_viewport_rect().size.x - 40.0), 0)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	panel.add_child(UI.margin(box, 24))
	center.add_child(panel)
	add_child(center)
	_panel = center
	return box


func _show_intro() -> void:
	var box := _panel_box()
	var name: String = Instruments.name_of(instrument)
	box.add_child(UI.label(tr("Tune input delay: %s") % name, 28, D.TEXT, true))
	var what: String = tr("drum and cymbal") if instrument == "drums" else Instruments.input_word(instrument)
	var minutes := inputs.size() * LOOP / 60.0
	box.add_child(UI.label((tr("Notes fall down a track in time with a click. Play each one as it reaches the line, "
		+ "on the click. Every %s is played %d times, then you move to the next; anything that isn't heard "
		+ "comes round again. The game then knows how late your %s reaches it, and corrects for it."))
		% [what, Calibration.READINGS, Words.in_sentence(name)], 16, D.MUTED, false, true))
	box.add_child(UI.label(tr("%d to play · about %s") % [inputs.size(),
		tr("%d min") % ceili(minutes) if minutes >= 1.0 else tr("%d seconds") % ceili(minutes * 60.0)], 16, D.TEXT, true))
	if instrument in ["guitar", "bass"]:
		box.add_child(UI.label(tr("Play the open strings. Tune up first (Learn this song has a tuner), and keep the "
			+ "other strings quiet."), 15, D.MUTED, false, true))
	elif instrument == "vocals":
		box.add_child(UI.label(tr("To sing along to the click, use headphones, so the microphone doesn't hear it."), 15, D.MUTED, false, true))
	box.add_child(UI.label(tr("You can skip one you don't have, or finish early: what's been measured is kept."),
		15, D.MUTED, false, true))
	var row := HBoxContainer.new()
	if instrument in ["guitar", "bass", "vocals"]:
		box.add_child(UI.label(tr("With a microphone that hears your loudspeakers, the game can measure by itself: it plays a few "
			+ "peeps, and you don't play anything."), 15, D.TEXT, false, true))
	var go := UI.button(tr("Start"), start, true, Vector2(0, 56))
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(go)
	if instrument in ["guitar", "bass", "vocals"]:
		var alone := UI.button(tr("Measure by itself"), start_alone, false, Vector2(0, 56))
		alone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(alone)
	var back := UI.button(tr("Cancel"), main.show_settings, false, Vector2(0, 56))
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(back)
	box.add_child(row)


func _add_running_buttons() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	row.offset_left = -560
	row.offset_top = -70
	row.offset_right = -20
	row.offset_bottom = -16
	for b in [[tr("Skip this one"), skip_current], [tr("Finish now"), finish], [tr("Cancel"), main.show_settings]].slice(2 if state == "alone" else 0):
		var button := UI.button(b[0], b[1], false, Vector2(170, 50))
		row.add_child(button)
	add_child(row)
	_panel = row


func _show_results() -> void:
	var box := _panel_box(820.0)
	var name: String = Instruments.name_of(instrument)
	if result["count"] == 0 and result.has("alone"):
		box.add_child(UI.label(tr("The microphone didn't hear the loudspeakers"), 28, D.TEXT, true))
		box.add_child(UI.label(tr("Turn them up, or bring the microphone closer. With headphones or a cable, measure by playing along to "
			+ "the click."), 16, D.MUTED, false, true))
	elif result["count"] == 0:
		box.add_child(UI.label(tr("Nothing was heard"), 28, D.TEXT, true))
		box.add_child(UI.label(tr("Check that your %s is connected (Settings shows what's found) and try again.")
			% Words.in_sentence(name), 16, D.MUTED, false, true))
	else:
		var subject: String = {"keys": tr("Your keys reach the game %d ms late"), "drums": tr("Your drums reach the game %d ms late"),
			"pads": tr("Your pads reach the game %d ms late"), "guitar": tr("Your guitar reaches the game %d ms late"),
			"bass": tr("Your bass reaches the game %d ms late"), "vocals": tr("Your voice reaches the game %d ms late")}[instrument]
		box.add_child(UI.label(subject % roundi(result["delay_ms"]), 26, D.TEXT, true))
		if result.has("alone"):
			box.add_child(UI.label(tr("That's how long sound takes out of your loudspeakers and back in through the microphone. Saving takes it "
				+ "off every note you play."), 16, D.MUTED, false, true))
			_add_result_buttons(box)
			return
		box.add_child(UI.label(tr("From %d readings, give or take %d ms. Saving takes this off every note you play, with a correction for each %s that differs.")
			% [result["count"], roundi(result["spread_ms"]), Instruments.input_word(instrument)], 16, D.MUTED, false, true))
		var list := ItemList.new()
		list.accessibility_name = tr("Input delay")
		list.custom_minimum_size = Vector2(0, 220)
		list.max_columns = 2
		list.same_column_width = true
		for input in inputs:
			var id: String = input["id"]
			if result["detail"].has(id):
				var dev: float = result["detail"][id]
				list.add_item(tr("%s   %d ms%s") % [input["label"], roundi(result["delay_ms"] + dev),
					("   (%+d)" % roundi(dev)) if absf(dev) >= 5.0 else ""])
			else:
				list.add_item(tr("%s   skipped") % input["label"])
		box.add_child(list)
	_add_result_buttons(box)


func _add_result_buttons(box: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	var buttons := [[tr("Try again"), func(): _restart_intro()], [tr("Cancel"), main.show_settings]]
	if result["count"] > 0:
		buttons.push_front([tr("Save"), save])
	for b in buttons:
		var button := UI.button(b[0], b[1], b[1] == save, Vector2(0, 54))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)
	box.add_child(row)


func _restart_intro() -> void:
	state = "intro"
	_show_intro()


# ---- drawing --------------------------------------------------------------------------------

func _draw() -> void:
	var w := size.x
	var h := size.y
	draw_rect(Rect2(Vector2.ZERO, size), D.BG)
	if state == "alone":
		_draw_alone(w, h)
	if state != "running":
		return
	var now := clock()
	var name: String = Instruments.name_of(instrument)
	D.glow_text(self, Vector2(24, 20), (tr("Tune input delay: %s") % name).to_upper(), 34, D.TEXT, "left", "top", D.display(), 0.5,
		D.ACCENT)
	var lane := Rect2(w * 0.5 - 150.0, 70.0, 300.0, h * 0.74 - 70.0)
	var hit_y := lane.end.y
	draw_rect(lane, D.ROAD)
	for b in range(int(floor((now - 0.5) / Calibration.BEAT)), int(ceil((now + LOOKAHEAD) / Calibration.BEAT)) + 1):
		var y := hit_y - (b * Calibration.BEAT - now) / LOOKAHEAD * (hit_y - lane.position.y)
		if y >= lane.position.y and y <= hit_y:
			draw_line(Vector2(lane.position.x, y), Vector2(lane.end.x, y), Color(1, 1, 1, 0.12), 1.0)
	D.glow_line(self, Vector2(lane.position.x - 30, hit_y), Vector2(lane.end.x + 30, hit_y), D.TEXT, 3.0, 1.0)
	D.text(self, Vector2(lane.end.x + 40, hit_y), tr("play on the click"), 14, D.MUTED, "left", "middle")
	for n in notes:
		var dt: float = n["t"] - now
		if dt > LOOKAHEAD or dt < -0.6:
			continue
		var y := hit_y - dt / LOOKAHEAD * (hit_y - lane.position.y)
		var color := D.ACCENT
		if skipped.has(n["input"]["id"]):
			color = Color8(70, 76, 100)
		elif n["got"]:
			color = D.GOOD
		elif dt < -Calibration.LATE:
			color = D.judgement_color("miss")
		var r := Rect2(lane.position.x + 30, y - 22, lane.size.x - 60, 44)
		D.box(self, r, color, 10)
		var text: String = n["input"]["label"]
		if n["got"]:
			text = tr("%+d ms") % roundi(n["offset"] * 1000.0)
		D.text(self, r.get_center(), text, 17, D.BG, "center", "middle", true)
	# The side panel: what to play now and next, and the readings so far.
	var x := lane.end.x + 60
	if now < LOOP:
		D.text(self, Vector2(w * 0.5, h * 0.36), tr("Get ready: play on the clicks"), 24, D.TEXT, "center", "middle", true)
		D.text(self, Vector2(w * 0.5, h * 0.36 + 50), str(ceili(LOOP - now)), 60, D.TEXT, "center", "middle", true)
	var current := _current_note()
	if not current.is_empty():
		var id: String = current["input"]["id"]
		D.text(self, Vector2(x, 110), tr("Now"), 15, D.MUTED)
		D.text(self, Vector2(x, 132), current["input"]["label"], 30, D.TEXT, "left", "top", true)
		var got: int = readings.get(id, []).size()
		for i in Calibration.READINGS:
			var c := Vector2(x + 12 + i * 30, 196)
			if i < got:
				draw_circle(c, 10, D.GOOD)
			else:
				draw_arc(c, 10, 0, TAU, 24, D.MUTED, 2.0, true)
		var done := 0
		for input in inputs:
			if readings.get(input["id"], []).size() >= Calibration.READINGS or skipped.has(input["id"]):
				done += 1
		D.text(self, Vector2(x, 228), tr("%d of %d done") % [done, inputs.size()], 15, D.MUTED)
		var next_label := ""
		for n in notes:
			if n["t"] > current["t"] and n["input"]["id"] != id:
				next_label = n["input"]["label"]
				break
		if next_label != "":
			D.text(self, Vector2(x, 258), tr("Next: %s") % next_label, 16, D.MUTED)
	var so_far := Calibration.summarise(readings)
	if so_far["count"] > 0:
		D.text(self, Vector2(24, 70), tr("So far: %d ms late") % roundi(so_far["delay_ms"]), 18, D.TEXT, "left", "top", true)
		D.text(self, Vector2(24, 98), tr("give or take %d ms, from %d readings") % [roundi(so_far["spread_ms"]), so_far["count"]],
			14, D.MUTED)
	if Time.get_ticks_msec() < _feedback_until:  # beside the track, clear of notes sliding past the line
		D.text(self, Vector2(x, 300), _feedback, 18, D.GOOD if _feedback_good else D.judgement_color("good"),
			"left", "top", true)


func _draw_alone(w: float, h: float) -> void:
	D.glow_text(self, Vector2(24, 20), (tr("Tune input delay: %s") % Instruments.name_of(instrument)).to_upper(), 34, D.TEXT, "left", "top",
		D.display(), 0.5, D.ACCENT)
	D.text(self, Vector2(w * 0.5, h * 0.4), tr("Listening to the loudspeakers…"), 26, D.TEXT, "center", "middle", true)
	D.text(self, Vector2(w * 0.5, h * 0.4 + 36), tr("You don't have to play anything."), 16, D.MUTED, "center", "middle")
	var now := clock()
	for i in PEEPS:
		var at := Vector2(w * 0.5 + (i - (PEEPS - 1) / 2.0) * 34.0, h * 0.4 + 90)
		if now >= peep_at(i):
			draw_circle(at, 10, D.ACCENT if now < peep_at(i) + 0.2 else D.GOOD)
		else:
			draw_arc(at, 10, 0, TAU, 24, D.MUTED, 2.0, true)
