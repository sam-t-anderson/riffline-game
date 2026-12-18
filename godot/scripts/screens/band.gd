## Band mode: two to four players on one computer, each on their own instrument and input,
## playing the same song side by side. Every player's part is turned down in the backing.
##
## Inputs: a MIDI device by name, "any MIDI", the drum channel (10, where e-kits send) or the
## other channels (keyboards), audio input 1 or 2 (guitar, bass or a microphone; each gets its
## own listener), or the computer keyboard. Pads (the Launchpad pad kit) stay single-player.
extends Control

const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Songs := preload("res://scripts/songs.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Targets := preload("res://scripts/targets.gd")
const Judge := preload("res://scripts/judge.gd")
const Playfield := preload("res://scripts/playfield.gd")
const Calibration := preload("res://scripts/calibration.gd")
const LiveAudioScript := preload("res://scripts/live_audio.gd")

const BAND_INSTRUMENTS := ["guitar", "bass", "keys", "drums", "vocals"]
const LEAD_IN := 2.0
const COLORS := [Color8(91, 140, 255), Color8(255, 159, 67), Color8(124, 242, 192), Color8(204, 121, 167)]

var main: Node
var song: Dictionary
var players: Array = []  ## {play_as, difficulty, input} from setup (or the test bot); filled in by _start
var state := "setup"  ## setup | playing | results
var paused := false
var _overlay: Control
var _setup_box: VBoxContainer


func _ready() -> void:
	if players.is_empty():
		_show_setup()
	else:
		_start()


func _exit_tree() -> void:
	main.transport.pause()
	main.transport.extra_parts = []
	if main.input_hub.note.is_connected(_on_note):
		main.input_hub.note.disconnect(_on_note)
	for p in players:
		if p.get("live"):
			p["live"].stop()
			p["live"].queue_free()
	main.apply_input_settings()  # the usual listener comes back


# ---- setup ----------------------------------------------------------------------------------

static func input_options(devices: PackedStringArray) -> Array:
	## [[id, label]] for the input picker.
	var out := [["any-midi", "Any MIDI instrument"], ["midi-drums", "MIDI drum channel (10): e-kits"],
		["midi-other", "MIDI channels except 10: keyboards"]]
	for d in devices:
		out.append(["midi:" + d, "MIDI: " + d])
	out += [["audio1", "Audio input 1 (guitar, bass, mic)"], ["audio2", "Audio input 2"],
		["keyboard", "Computer keyboard"]]
	return out


static func accepts(input: String, source: String) -> bool:
	## Does a note from `source` belong to a player whose input is `input`?
	var parts := source.split("|")
	var is_midi := parts[0] == "MIDI" or parts[0] == "USB MIDI"
	match input:
		"any-midi":
			return is_midi
		"midi-drums":
			return is_midi and parts.size() > 2 and parts[2] == "10"
		"midi-other":
			return is_midi and (parts.size() < 3 or parts[2] != "10")
		"keyboard":
			return source == "Computer keyboard"
	if input.begins_with("midi:"):
		return is_midi and parts.size() > 1 and parts[1] == input.trim_prefix("midi:")
	if input.begins_with("bot:"):
		return source == "Bot" + input.trim_prefix("bot:")
	return false


func _show_setup() -> void:
	var playable := Songs.playable(song).filter(func(p): return p in BAND_INSTRUMENTS)
	if players.is_empty():
		var defaults := ["drums", "keys", "guitar", "vocals"].filter(func(p): return p in playable)
		for i in mini(2, defaults.size()):
			players.append({"play_as": defaults[i], "difficulty": 2,
				"input": "midi-drums" if defaults[i] == "drums" else ("midi-other" if defaults[i] == "keys" else "audio1")})
	for c in get_children():
		c.queue_free()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	_setup_box = box
	var top := HBoxContainer.new()
	var heading := UI.label("Band: %s" % Songs.title(song), 30, D.TEXT, true)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(heading)
	top.add_child(UI.button("Back", func(): main.show_library(song["id"]), false, Vector2(120, 46)))
	box.add_child(top)
	box.add_child(UI.label("Each player picks an instrument and where it comes in. Everyone hears the song; "
		+ "your parts are turned down in it.", 16, D.MUTED, false, true))
	var options := input_options(main.input_hub.devices())
	for i in players.size():
		var p: Dictionary = players[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row.add_child(UI.label("Player %d" % (i + 1), 18, COLORS[i], true))
		var inst := []
		for name in BAND_INSTRUMENTS:
			inst.append([name, Instruments.PLAY_AS_LABEL[name], name in playable])
		row.add_child(UI.segmented(inst, p["play_as"], func(v): p["play_as"] = v))
		var diffs := []
		for d in Instruments.DIFFICULTIES.size():
			diffs.append([d + 1, Instruments.DIFFICULTIES[d], true])
		row.add_child(UI.segmented(diffs, p["difficulty"], func(v): p["difficulty"] = v))
		var pick := OptionButton.new()
		for j in options.size():
			pick.add_item(options[j][1])
			if options[j][0] == p["input"]:
				pick.select(j)
		pick.item_selected.connect(func(j): p["input"] = options[j][0])
		pick.custom_minimum_size = Vector2(300, 44)
		row.add_child(pick)
		if players.size() > 2:
			row.add_child(UI.button("Remove", func():
				players.remove_at(i)
				_show_setup(), false, Vector2(110, 44)))
		box.add_child(row)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	if players.size() < 4:
		buttons.add_child(UI.button("Add a player", func():
			players.append({"play_as": playable[players.size() % playable.size()], "difficulty": 2, "input": "any-midi"})
			_show_setup(), false, Vector2(200, 52)))
	var go := UI.button("Start", _start, true, Vector2(0, 52))
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(go)
	box.add_child(buttons)
	add_child(UI.margin(box, 24))
	main.focus_first.call_deferred(self)


# ---- playing --------------------------------------------------------------------------------

func _start() -> void:
	for c in get_children():
		c.queue_free()
	state = "playing"
	var s: Dictionary = main.settings.data
	main.live_audio.stop()  # each audio player gets their own listener
	var stems := []
	var audio_inputs := 0
	for i in players.size():
		var p: Dictionary = players[i]
		var built: Dictionary = Targets.build(song, p["play_as"], p["difficulty"], main.settings.keyboard(), "")
		p["targets"] = built["targets"]
		p["judge"] = Judge.new(p["targets"])
		p["judge"].octave_lenient = s["vocals_any_octave"] if p["play_as"] == "vocals" else s["octave_lenient"]
		p["judge"].pitch_tolerance = Instruments.VOCAL_TOLERANCE[clampi(p["difficulty"], 1, 4) - 1]
		p["judge"].miss_delay = 0.25 if p["play_as"] in ["guitar", "bass"] else 0.0
		p["judge"].reference_cents = song["chart"]["reference"].get("offsetCents", 0.0)
		p["judge"].judged.connect(_on_judged.bind(i))
		p["bursts"] = []
		p["pressed"] = {}
		p["pressed_lanes"] = {}
		p["voice"] = []
		p["onset_usec"] = -1
		p["onset_t"] = NAN
		var field := Playfield.new()
		field.mouse_filter = Control.MOUSE_FILTER_IGNORE
		field.layout = Playfield.make_layout(p["play_as"], s["mode"], p["targets"], built["tuning"], main.settings.keyboard(),
			built["flats"], "lanes", s["left_handed"])
		add_child(field)
		p["field"] = field
		if p["play_as"] in ["guitar", "bass", "vocals"] and p["input"] in ["audio1", "audio2"]:
			var live := LiveAudioScript.new()
			live.bus_name = "Input" if audio_inputs == 0 else "Input%d" % (audio_inputs + 1)
			live.channel = 0 if p["input"] == "audio1" else 1
			live.profile = p["play_as"]
			live.gate = s["input_gate"]
			add_child(live)
			live.start(s["audio_input_device"])
			p["live"] = live
			audio_inputs += 1
		stems.append("drums" if p["play_as"] == "pads" else p["play_as"])
	_layout_fields()
	main.input_hub.note.connect(_on_note)
	main.input_hub.keyboard_mode = "drums" if players.any(func(p): return p["input"] == "keyboard" and p["play_as"] == "drums") else "keys"
	var t: Node = main.transport
	t.load_song(Songs.audio_files(song), Songs.duration(song), stems[0])
	t.extra_parts = stems.slice(1)
	t.part_volume = s["part_volume"]
	t.apply_volumes()
	if not t.ended.is_connected(_show_results):
		t.ended.connect(_show_results)
	t.set_speed(1.0)
	t.seek(-LEAD_IN)
	t.play()


func _layout_fields() -> void:
	var n := players.size()
	var w := size.x if size.x > 0 else get_viewport_rect().size.x
	var h := size.y if size.y > 0 else get_viewport_rect().size.y
	for i in n:
		var f: Control = players[i]["field"]
		f.position = Vector2(w * i / n, 0)
		f.size = Vector2(w / n - 4, h)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and state != "setup":
		_layout_fields()


func _song_time(t_usec: int) -> float:
	var speed: float = main.transport.speed
	return main.transport.now() - (Time.get_ticks_usec() - t_usec) / 1e6 * speed


func _on_note(midi: int, _velocity: float, on: bool, time_usec: int, source: String) -> void:
	if not on or paused or state != "playing":
		return
	for p in players:
		if not accepts(p["input"], source) or p.get("live"):
			continue
		var raw := _song_time(time_usec)
		var judge: Judge = p["judge"]
		if p["play_as"] == "drums":
			var lane := Instruments.lane_for_note(main.settings.data["drum_map"], midi)
			if lane != "":
				p["pressed_lanes"][lane] = Time.get_ticks_usec()
				judge.drum(lane, raw - Calibration.delay_seconds(main.settings.data, "drums", lane))
		elif p["play_as"] in ["keys", "guitar", "bass"]:  # MIDI guitars and basses play like keys
			p["pressed"][midi] = Time.get_ticks_usec()
			judge.note(midi, raw - Calibration.delay_seconds(main.settings.data, p["play_as"], str(midi)))


func _process(delta: float) -> void:
	if state != "playing":
		return
	var t: Node = main.transport
	var now: float = t.now()
	var tempo: Dictionary = song["chart"]["tempo"]
	var downbeats := {}
	for b in tempo["downbeats"]:
		downbeats[b] = true
	for i in players.size():
		var p: Dictionary = players[i]
		var judge: Judge = p["judge"]
		var arriving: float = now - Calibration.delay_seconds(main.settings.data, p["play_as"]) * t.speed
		if p.get("live") and not paused:
			_listen(p, now, delta)
		judge.update(arriving)
		p["field"].scene = {
			"now": now, "targets": p["targets"], "beats": tempo["beats"], "downbeats": downbeats,
			"sections": song["chart"]["sections"], "bursts": p["bursts"], "waiting": false, "loop": Vector2.ZERO,
			"play_as": p["play_as"], "mode": main.settings.data["mode"], "pressed": p["pressed"],
			"pressed_lanes": p["pressed_lanes"], "drum_map": main.settings.data["drum_map"], "perspective": false,
			"stats": judge.stats, "multiplier": judge.multiplier(), "accuracy": judge.accuracy(),
			"lyrics": Songs.track(song, "vocals").get("lyrics", []) if p["play_as"] == "vocals" else [],
			"voice": p["voice"], "voice_on": p.get("voice_on", false), "meter": -1.0,
			"duration": Songs.duration(song), "speed": t.speed,
			"lookahead": 2.4 / clampf(float(main.settings.data["note_speed"]), 0.5, 2.5),
			"key_labels": main.settings.data["key_labels"], "pad_grid": [], "reserve_right": 0.0,
			"title": "Player %d  ·  %s" % [i + 1, Instruments.PLAY_AS_LABEL[p["play_as"]]],
		}
	queue_redraw()


func _listen(p: Dictionary, now: float, delta: float) -> void:
	## Guitar, bass or a microphone on this player's own audio input (as on the play screen).
	var heard: Dictionary = p["live"].analyse(440.0)
	var speed: float = main.transport.speed
	var known: bool = heard["clarity"] >= 0.8 and not is_nan(heard["midi"])
	if p["play_as"] == "vocals":
		var clear: bool = heard["clarity"] >= 0.6 and not is_nan(heard["midi"])
		var at: float = now - Calibration.audio_delay_seconds(main.settings.data, "vocals", heard["midi"] if clear else NAN) * speed
		var r: Dictionary = p["judge"].sing(at, delta * speed, heard["midi"], heard["clarity"])
		p["voice_on"] = r["on"]
		p["voice"].append([at, r["shown"] if clear else NAN])
		while p["voice"].size() > 400 or (not p["voice"].is_empty() and p["voice"][0][0] < at - 1.5):
			p["voice"].pop_front()
		return
	var onset: int = heard["last_onset_usec"]
	if onset != p["onset_usec"]:
		p["onset_usec"] = onset
		p["onset_t"] = NAN
	if onset >= 0 and is_nan(p["onset_t"]) and (known or heard["chroma"].max() > 0.0):
		p["onset_t"] = _song_time(onset) - Calibration.audio_delay_seconds(main.settings.data, p["play_as"],
			heard["midi"] if known else NAN) * speed
	var arriving: float = now - Calibration.delay_seconds(main.settings.data, p["play_as"]) * speed
	p["judge"].audio(arriving, p["onset_t"] if not is_nan(p["onset_t"]) else -INF, heard["midi"], heard["clarity"],
		heard["chroma"])


func _on_judged(target: Dictionary, judgement: String, time: float, i: int) -> void:
	var p: Dictionary = players[i]
	var field: Control = p["field"]
	var spots := []
	for part in target["parts"]:
		var li: int = field.lane_of(part)
		if li >= 0:
			var lane: Dictionary = field.layout["lanes"][li]
			spots.append([lane["x"] + lane["w"] / 2.0, lane["w"]])
	if spots.is_empty():
		spots = [[0.5, 0.3]]
	var part: Dictionary = target["parts"][0]
	p["bursts"].append({"u": spots[0][0], "lanes": spots, "color": field.color_of(part), "judgement": judgement,
		"key": part["lane"], "born": Time.get_ticks_usec(), "t": time, "offset": time - float(target["t"]),
		"midi": part["midi"], "sung": target["kind"] == "sung"})
	if p["bursts"].size() > 16:
		p["bursts"].pop_front()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		toggle_pause()


func toggle_pause() -> void:
	if state != "playing":
		return
	paused = not paused
	if paused:
		main.transport.pause()
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 12)
		box.add_child(UI.label("Paused", 26, D.TEXT, true))
		box.add_child(UI.button("Resume", toggle_pause, true, Vector2(0, 52)))
		box.add_child(UI.button("Restart", func():
			_close_overlay()
			paused = false
			_restart(), false, Vector2(0, 48)))
		box.add_child(UI.button("Back to songs", func(): main.show_library(song["id"]), false, Vector2(0, 48)))
		_open_overlay(box)
	else:
		_close_overlay()
		main.transport.play()


func _restart() -> void:
	for p in players:
		p["judge"].reset(-LEAD_IN)
		p["judge"].reset_stats()
		p["bursts"].clear()
	state = "playing"
	main.transport.seek(-LEAD_IN)
	main.transport.play()


func _show_results() -> void:
	if state != "playing":
		return
	state = "results"
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	var title := UI.label("%s: the band" % Songs.title(song), 24, D.TEXT, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var total := 0
	var best := -1
	var best_acc := -1.0
	for i in players.size():
		var p: Dictionary = players[i]
		var judge: Judge = p["judge"]
		total += int(judge.stats["score"])
		if judge.accuracy() > best_acc:
			best_acc = judge.accuracy()
			best = i
		main.scores.log_run(song["id"], p["play_as"], p["difficulty"], judge.accuracy(), int(judge.stats["score"]), 1.0, true)
	for i in players.size():
		var p: Dictionary = players[i]
		var judge: Judge = p["judge"]
		var line := UI.label("Player %d  ·  %s %s:  %d%%   score %s   best streak %d%s" % [i + 1,
			Instruments.PLAY_AS_LABEL[p["play_as"]], Instruments.DIFFICULTIES[p["difficulty"] - 1],
			roundi(judge.accuracy() * 100.0), Playfield._thousands(int(judge.stats["score"])), judge.stats["best_streak"],
			"   ★ top of the band" if i == best and players.size() > 1 else ""], 18, COLORS[i], true)
		box.add_child(line)
	var sum := UI.label("Band score %s" % Playfield._thousands(total), 30, D.GOOD, true)
	sum.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sum)
	var buttons := HBoxContainer.new()
	var again := UI.button("Play again", func():
		_close_overlay()
		_restart(), true, Vector2(0, 52))
	again.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(again)
	var back := UI.button("Songs", func(): main.show_library(song["id"]), false, Vector2(0, 52))
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(back)
	box.add_child(buttons)
	_open_overlay(box)


func _open_overlay(content: Control) -> void:
	_close_overlay()
	var shade := ColorRect.new()
	shade.color = Color(0.03, 0.04, 0.07, 0.85)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(minf(900.0, get_viewport_rect().size.x - 40.0), 0)
	panel.add_child(UI.margin(content, 24))
	center.add_child(panel)
	shade.add_child(center)
	add_child(shade)
	_overlay = shade
	main.focus_first.call_deferred(shade)


func _close_overlay() -> void:
	if _overlay:
		_overlay.queue_free()
		_overlay = null
