## Band mode: two to four players on one computer, each on their own instrument and input,
## playing the same song side by side. Every player's part is turned down in the backing.
##
## Inputs: a MIDI device by name, "any MIDI", the drum channel (10, where e-kits send) or the
## other channels (keyboards), audio input 1 or 2 (guitar, bass or a microphone; each gets its
## own listener), a guitar or drum kit that's a game controller, or the computer keyboard. Pads
## play the song's pad kit (with its sounds, and the Launchpad's lights for the first pads
## player); without a kit they play the drum part.
extends Control

const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Songs := preload("res://scripts/songs.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Targets := preload("res://scripts/targets.gd")
const Judge := preload("res://scripts/judge.gd")
const Playfield := preload("res://scripts/playfield.gd")
const StageFx := preload("res://scripts/stage_fx.gd")
const GradeBadge := preload("res://scripts/grade_badge.gd")
const IntroCard := preload("res://scripts/intro_card.gd")
const Covers := preload("res://scripts/covers.gd")
const CountIn := preload("res://scripts/count_in.gd")
const VoiceInput := preload("res://scripts/voice_input.gd")
const StringInput := preload("res://scripts/string_input.gd")
const Controllers := preload("res://scripts/controllers.gd")
const Strummer := preload("res://scripts/strummer.gd")
const Calibration := preload("res://scripts/calibration.gd")
const LiveAudioScript := preload("res://scripts/live_audio.gd")
const PadLights := preload("res://scripts/pad_lights.gd")
const PadSampler := preload("res://scripts/pad_sampler.gd")
const Harmony := preload("res://scripts/harmony.gd")
const TapSounds := preload("res://scripts/tap_sounds.gd")
const LedOut := preload("res://scripts/led_out.gd")
const Words := preload("res://scripts/words.gd")

const BAND_INSTRUMENTS := ["guitar", "bass", "keys", "drums", "pads", "vocals"]
const LEAD_IN := 2.0
const STILL_PLAYING := 1500  ## ms (as on the play screen)
const COLORS := [Color8(91, 140, 255), Color8(255, 159, 67), Color8(124, 242, 192), Color8(204, 121, 167)]

var main: Node
var song: Dictionary
var players: Array = []  ## {play_as, difficulty, input} from setup (or the test bot); filled in by _start
var state := "setup"  ## setup | playing | results
var paused := false
var _overlay: Control
var _cover: Texture2D  ## the album's cover, when the song has one
var _front: Control  ## over the players' highways: the title card and the lines between them
var _setup_box: VBoxContainer
var _pause_note := ""  ## why the game paused by itself
var _still_playing_until := 0  ## (by the clock, ms) what a guitar controller sends isn't meant for the window that has just opened


func _ready() -> void:
	main.controllers.button.connect(_on_button)
	main.controllers.connected_changed.connect(_on_controllers_changed)
	if players.is_empty():
		_show_setup()
	else:
		_start()


func _exit_tree() -> void:
	main.transport.pause()
	main.transport.extra_parts = []
	if main.input_hub.note.is_connected(_on_note):
		main.input_hub.note.disconnect(_on_note)
	main.controllers.button.disconnect(_on_button)
	main.controllers.connected_changed.disconnect(_on_controllers_changed)
	for p in players:
		if p.get("live"):
			p["live"].stop()
			p["live"].queue_free()
	main.apply_input_settings()  # the usual listener comes back


# ---- setup ----------------------------------------------------------------------------------

static func input_options(devices: PackedStringArray, told_apart := true, kit := false, guitars := []) -> Array:
	## [[id, label]] for the input picker. `told_apart`: a note says which device and channel it's from
	## (InputHub.tells_apart). `kit`: there's a drum kit that's a game controller; `guitars`: those that are (Controllers.guitars).
	var out := [["any-midi", Words.t("Any MIDI instrument")]]
	if told_apart:
		out += [["midi-drums", Words.t("MIDI drum channel (10): e-kits")], ["midi-other", Words.t("MIDI channels except 10: keyboards")]]
		for d in devices:
			out.append(["midi:" + d, "MIDI: " + d])
	if kit:
		out.append(["controller", Words.t("Drum kit (game controller)")])
	for g in guitars:  # each is one player's: with several, their names say whose is whose
		out.append(["guitar:" + g["id"], Words.t("Guitar (game controller)") if guitars.size() == 1 else Words.t("Guitar: %s") % _short(g["name"])])
	out += [["audio1", Words.t("Audio input 1 (guitar, bass, mic)")], ["audio2", Words.t("Audio input 2")],
		["keyboard", Words.t("Computer keyboard")]]
	return out


static func _short(name: String) -> String:
	## A controller's name may be a long one: how it starts, and which of two just alike it is ("(2)").
	if name.length() <= 26:
		return name
	return name.left(20).strip_edges() + "…" + (" " + name.right(3) if name.ends_with(")") else "")


static func fits(input: String, play_as: String) -> bool:
	## A game controller is one instrument only; what comes in by MIDI or sound may be anything.
	if on_buttons(input):
		return play_as in ["guitar", "bass"]
	return input != "controller" or play_as in ["drums", "pads"]


static func on_buttons(input: String) -> bool:
	## A guitar that's a game controller: the part is on five buttons (five_buttons.gd).
	return input.begins_with("guitar:")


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
		"controller":
			return source == Controllers.SOURCE
	if input.begins_with("midi:"):
		return is_midi and parts.size() > 1 and parts[1] == input.trim_prefix("midi:")
	if input.begins_with("bot:"):
		return source == "Bot" + input.trim_prefix("bot:")
	return false


func _show_setup() -> void:
	var playable := Songs.playable(song).filter(func(p): return p in BAND_INSTRUMENTS)
	if players.is_empty():
		var held: Array = (["drums"] if main.controllers.has("drums") else []) + ["guitar", "bass"].slice(0, main.controllers.guitars().size())
		held = held.filter(func(p): return p in playable)  # whoever has a game controller is in
		var defaults: Array = held + ["drums", "keys", "guitar", "vocals"].filter(func(p): return p in playable and not p in held)
		for i in mini(maxi(2, held.size()), defaults.size()):
			players.append({"play_as": defaults[i], "difficulty": 2, "input": _usual_input(defaults[i])})
	for c in get_children():
		c.queue_free()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	_setup_box = box
	var top := HBoxContainer.new()
	var heading := UI.heading(tr("Band: %s") % Songs.title(song), 40)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(heading)
	top.add_child(UI.button(tr("Back"), func(): main.show_library(song["id"]), false, Vector2(120, 46)))
	box.add_child(top)
	box.add_child(UI.label(tr("Each player picks an instrument and where it comes in. Everyone hears the song; "
		+ "your parts are turned down in it."), 16, D.MUTED, false, true))
	var cards := VBoxContainer.new()
	cards.add_theme_constant_override("separation", 12)
	for i in players.size():
		var p: Dictionary = players[i]
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UI._style(Color(D.SURFACE_HI, 0.55), 14, Color(COLORS[i], 0.5), 2))
		var rows := VBoxContainer.new()
		rows.add_theme_constant_override("separation", 8)
		var first := HBoxContainer.new()
		first.add_theme_constant_override("separation", 14)
		var name := UI.heading(tr("Player %d") % (i + 1), 24, COLORS[i])
		name.custom_minimum_size = Vector2(110, 0)
		first.add_child(name)
		var pick := OptionButton.new()
		var inst := []
		for part in BAND_INSTRUMENTS:
			inst.append([part, Instruments.name_of(part), part in playable])
		var choose := UI.segmented(inst, p["play_as"], func(v):
			var sang: bool = p["play_as"] == "vocals"
			p["play_as"] = v
			_fill_inputs(pick, p)
			if sang != (v == "vocals"):  # singers choose a voice too
				p.erase("sings")
				_show_setup.call_deferred())
		choose.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		first.add_child(choose)
		rows.add_child(first)
		var second := HBoxContainer.new()
		second.add_theme_constant_override("separation", 14)
		var diffs := []
		for d in Instruments.DIFFICULTIES.size():
			diffs.append([d + 1, Instruments.level_name(d), true])
		var hard := UI.segmented(diffs, p["difficulty"], func(v): p["difficulty"] = v)
		hard.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		second.add_child(hard)
		if p["play_as"] == "vocals":
			var voices := Harmony.available(song)
			if not p.get("sings", "") in voices:
				p["sings"] = _free_voice(voices, i)
			var voice := OptionButton.new()
			voice.fit_to_longest_item = not UI.compact()
			for v in voices:
				voice.add_item(Harmony.name_of(v) if UI.compact() else tr("Sings: %s") % Words.in_sentence(Harmony.name_of(v)))
			voice.select(voices.find(p["sings"]))
			voice.item_selected.connect(func(j): p["sings"] = voices[j])
			voice.custom_minimum_size = Vector2(165 if UI.compact() else 230, 44)
			voice.clip_text = true
			second.add_child(voice)
		pick.fit_to_longest_item = not UI.compact()
		_fill_inputs(pick, p)
		pick.item_selected.connect(func(j):
			p["input"] = pick.get_item_metadata(j)
			p.erase("rather"))
		pick.custom_minimum_size = Vector2(190 if UI.compact() and p["play_as"] == "vocals" else 320, 44)
		pick.clip_text = true
		second.add_child(pick)
		if players.size() > 2:
			second.add_child(UI.button(tr("Remove"), func():
				players.remove_at(i)
				_show_setup(), false, Vector2(110, 44)))
		rows.add_child(second)
		card.add_child(UI.margin(rows, 12))
		cards.add_child(card)
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true  # (moving through it with keys, a pad or a screen reader shows what's chosen)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(UI.slant_room(cards))
	box.add_child(scroll)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	if players.size() < 4:
		buttons.add_child(UI.button(tr("Add a player"), func():
			var part: String = playable[players.size() % playable.size()]
			players.append({"play_as": part, "difficulty": 2, "input": _usual_input(part) if part in ["guitar", "bass"] else "any-midi"})
			_show_setup(), false, Vector2(200, 52)))
	var go := UI.button(tr("Start"), _start, true, Vector2(0, 52))
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(go)
	box.add_child(buttons)
	add_child(UI.margin(box, 14 if UI.compact() else 24))
	main.focus_first.call_deferred(self)


func _fill_inputs(pick: OptionButton, p: Dictionary) -> void:
	## What this player's part can be played on. The one they had may not be, or may have been unplugged: they get
	## another, and theirs ("rather") again as soon as they can have it.
	var options := input_options(main.input_hub.devices(), main.input_hub.tells_apart(), main.controllers.has("drums"),
		main.controllers.guitars()).filter(func(o): return fits(o[0], p["play_as"]))
	var rather: String = p.get("rather", "")
	if options.any(func(o): return o[0] == rather) and not players.any(func(o): return not is_same(o, p) and o["input"] == rather):
		p["input"] = rather
		p.erase("rather")
	if not options.any(func(o): return o[0] == p["input"]):
		if rather == "":
			p["rather"] = p["input"]
		p["input"] = _usual_input(p["play_as"])
	pick.clear()
	for o in options:
		pick.add_item(o[1])
		pick.set_item_metadata(-1, o[0])
		if o[0] == p["input"]:
			pick.select(pick.item_count - 1)


func _usual_input(play_as: String) -> String:
	## What a new player of this part most likely has: a controller that's plugged in, unless another player has it.
	var midi: bool = main.input_hub.tells_apart()
	match play_as:
		"drums":
			return "controller" if main.controllers.has("drums") else ("midi-drums" if midi else "any-midi")
		"keys":
			return "midi-other" if midi else "any-midi"
		"pads":
			return "any-midi"
		"guitar", "bass":
			for g in main.controllers.guitars():
				var input: String = "guitar:" + g["id"]
				if not players.any(func(p): return p["input"] == input and fits(input, p["play_as"])):
					return input
	return "audio1"


func _free_voice(voices: Array, i: int) -> String:
	## The first singer gets the tune, the next a harmony: the song's own if it has one.
	var taken := []
	for k in players.size():
		if k != i and players[k]["play_as"] == "vocals":
			taken.append(players[k].get("sings", ""))
	for v in voices:
		if not v in taken:
			return v
	return "tune"


# ---- playing --------------------------------------------------------------------------------

func _start() -> void:
	for c in get_children():
		c.queue_free()
	state = "playing"
	_pause_note = ""
	var s: Dictionary = main.settings.data
	main.live_audio.stop()  # each audio player gets their own listener
	var stems := []
	var audio_inputs := 0
	for i in players.size():
		var p: Dictionary = players[i]
		for k in ["kit", "sampler", "taps", "lights", "led", "live"]:  # from an earlier start: those nodes are gone
			p.erase(k)
		p["buttons"] = on_buttons(p["input"])
		p["strummer"] = Strummer.new()
		p["had_controller"] = _controller_here(p)
		var sings: String = p.get("sings", "tune") if p["play_as"] == "vocals" else ""
		var built: Dictionary = Targets.build(song, p["play_as"], p["difficulty"], main.settings.keyboard(),
			"voice:" + sings if sings != "" else ("buttons" if p["buttons"] else ""))
		p["other"] = built.get("other", [])
		p["targets"] = built["targets"]
		p["judge"] = Judge.new(p["targets"])
		p["judge"].octave_lenient = s["vocals_any_octave"] if p["play_as"] == "vocals" else s["octave_lenient"]
		p["judge"].pitch_tolerance = Instruments.VOCAL_TOLERANCE[clampi(p["difficulty"], 1, 4) - 1]
		p["judge"].syllable_window = Instruments.SYLLABLE_WINDOW[clampi(p["difficulty"], 1, 4) - 1]
		p["judge"].miss_delay = {"guitar": 0.25, "bass": 0.25, "vocals": VoiceInput.LATE}.get(p["play_as"], 0.0) if not p["buttons"] else 0.0
		p["judge"].reference_cents = song["chart"]["reference"].get("offsetCents", 0.0)
		p["judge"].judged.connect(_on_judged.bind(i))
		p["bursts"] = []
		p["fx"] = StageFx.new()
		p["pressed"] = {}
		p["pressed_lanes"] = {}
		p["voice"] = []
		p["strings_in"] = StringInput.new(p["play_as"])
		p["voice_in"] = VoiceInput.new()
		var field := Playfield.new()
		field.accessibility_name = tr("Highway: %s") % Instruments.name_of(p["play_as"])
		field.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var kit: Dictionary = song["chart"].get("pads", {}) if p["play_as"] == "pads" else {}
		if not kit.is_empty():
			field.layout = Playfield.make_pad_layout(kit, s["mode"], built["flats"])
			_setup_pads(p, kit)
		else:
			field.layout = Playfield.make_layout(p["play_as"], s["mode"], p["targets"], built["tuning"],
				main.settings.keyboard(), built["flats"], "lanes", s["left_handed"], p["other"])
			if p["input"] in ["keyboard", "controller"]:  # the computer's keys are silent; guitar and bass parts play like keys
				p["taps"] = TapSounds.create(main, p["play_as"] if p["play_as"] in ["drums", "pads"] else "keys")
				add_child(p["taps"])
		add_child(field)
		p["field"] = field
		if p["play_as"] in ["guitar", "bass", "vocals"] and p["input"] in ["audio1", "audio2"]:
			var live := LiveAudioScript.new()
			live.bus_name = "Input" if audio_inputs == 0 else "Input%d" % (audio_inputs + 1)
			live.channel = 0 if p["input"] == "audio1" else 1
			live.profile = p["play_as"]
			live.listen_for(built["tuning"].get("strings", []) if p["play_as"] != "vocals" else [])
			live.gate = s["input_gate"]
			live.not_allowed.connect(main.no_microphone)
			live.nothing_heard.connect(main.nothing_heard)
			add_child(live)
			live.start(s["audio_input_device"])
			p["live"] = live
			audio_inputs += 1
		if sings in ["", "tune"]:  # a harmony is sung against the tune, so that stays up
			stems.append("drums" if p["play_as"] == "pads" else p["play_as"])
		if not kit.is_empty():  # as on the play screen: bass on Hard, harmony on Expert
			stems.append_array((["bass"] if p["difficulty"] >= 3 else []) + (["guitar", "keys", "other"] if p["difficulty"] >= 4 else []))
	var unique := []
	for stem in stems:
		if stem not in unique:
			unique.append(stem)
	stems = unique
	_layout_fields()
	if not main.input_hub.note.is_connected(_on_note):  # (playing again)
		main.input_hub.note.connect(_on_note)
		main.input_hub.devices_changed.connect(_on_devices_changed)
	main.input_hub.keyboard_mode = "drums" if players.any(func(p): return p["input"] == "keyboard" and p["play_as"] in ["drums", "pads"]) else "keys"
	var t: Node = main.transport
	t.load_song(Songs.audio_files(song), Songs.duration(song), stems[0] if not stems.is_empty() else "", main.song_gain(song))
	t.extra_parts = stems.slice(1)
	t.set_tempo(song["chart"]["tempo"], s["count_in"], s["metronome"])
	t.part_volume = s["part_volume"]
	t.apply_volumes()
	if not t.ended.is_connected(_show_results):
		t.ended.connect(_show_results)
	t.set_speed(1.0)
	_cover = Covers.of(song, 264) if Covers.path_of(song) != "" else null
	_front = Control.new()
	_front.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_front.draw.connect(_draw_front)
	add_child(_front)
	t.seek(-CountIn.lead_in(t.count_in, LEAD_IN))
	t.play()


func _setup_pads(p: Dictionary, kit: Dictionary) -> void:
	## A pads player with the song's pad kit: its sounds, the lit-up picture, and (for the first
	## pads player only, since there is one set of lights per Launchpad) the Launchpad's LEDs.
	var s: Dictionary = main.settings.data
	p["kit"] = kit
	if song.get("folder"):
		var sampler := PadSampler.new()
		add_child(sampler)
		sampler.load_kit(song["folder"], kit)
		p["sampler"] = sampler
	var lights := PadLights.new()
	for key in s["pad_colors"]:
		lights.colors[key] = Color(s["pad_colors"][key])
	lights.effects_on = s["pad_effects"]
	lights.effect_set = s["pad_effect_set"]
	for sound in kit["sounds"]:
		lights.base[Targets.pad_cell(sound)] = Color(sound["color"])
	p["lights"] = lights
	if s["pad_lights"] and main.screenshot_dir.is_empty() and not players.any(func(o): return o.has("led")):
		var led := LedOut.new()
		add_child(led)
		if led.start(main.importer.engine, main.input_hub.devices(), main.input_hub.midi_plugin()):
			p["led"] = led
		else:
			led.queue_free()


func _pad_picture(p: Dictionary, now: float, speed: float) -> Array:
	## The pads' colours now: the next pads fade in, hits flash, misses go red (as on the play screen).
	if not p.has("lights"):
		return []
	var upcoming := []
	var cells: Dictionary = p["field"].layout["cells"]
	for t in p["targets"]:
		if t["state"] != "pending":
			continue
		var dt: float = (t["t"] - now) / maxf(speed, 0.1)
		if dt > PadLights.LOOKAHEAD:
			break
		for part in t["parts"]:
			upcoming.append([cells.get(part["lane"], Vector2i(-1, -1)), dt])
	var grid: Array = p["lights"].frame(Time.get_ticks_msec() / 1000.0, upcoming, PadLights.counting(speed))
	if p.has("led") and p["led"].active():
		p["led"].show(grid)
	return grid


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
		if p.has("kit"):  # the song's pad kit: a pad is a sound, not a drum
			var cell: Vector2i = p["led"].cell_for_note(midi) if p.has("led") and p["led"].active() \
				else Instruments.launchpad_pad(midi)
			var sound: Dictionary = p["field"].layout["by_cell"].get(cell, {})
			if sound.is_empty():
				continue
			if p.has("sampler"):
				p["sampler"].play(sound["id"], _velocity)
			p["pressed_lanes"][sound["id"]] = Time.get_ticks_usec()
			judge.pad(sound["id"], raw - Calibration.delay_seconds(main.settings.data, "pads", "%d,%d" % [cell.x, cell.y]))
		elif p["play_as"] in ["drums", "pads"]:  # pads without a kit play the drum part
			var lane := Instruments.lane_for_note(main.settings.data["drum_map"], midi)
			if lane != "":
				p["pressed_lanes"][lane] = Time.get_ticks_usec()
				if p.get("taps"):
					p["taps"].drum(lane, _velocity, source)
				var id: String = Calibration.pad_id(midi) if p["play_as"] == "pads" else lane
				var at := raw - Calibration.delay_seconds(main.settings.data, p["play_as"], id)
				var other: String = main.controllers.stand_in(lane) if source == Controllers.SOURCE else ""
				if other == "":
					judge.drum(lane, at)
				else:
					judge.drum_either(lane, other, at)
		elif p["play_as"] in ["keys", "guitar", "bass"]:  # MIDI guitars and basses play like keys
			p["pressed"][midi] = Time.get_ticks_usec()
			if p.get("taps"):
				p["taps"].key(midi, _velocity, source)
			judge.note(midi, raw - Calibration.delay_seconds(main.settings.data, Calibration.by_midi(main.settings.data, p["play_as"]), str(midi)))


func _on_button(part: String, down: bool, time_usec: int, device: int) -> void:
	## Guitars that are game controllers: the frets held when one is strummed say what its player plays.
	if paused or state != "playing":
		return
	for p in players:
		if p["buttons"] and p["input"] == "guitar:" + Controllers.id_of(device):
			var at := _song_time(time_usec) - _delay(p)
			p["strummer"].button(p["judge"], part, down, main.controllers.held(device), at, time_usec)


func _delay(p: Dictionary) -> float:
	return Calibration.delay_seconds(main.settings.data, "buttons" if p["buttons"] else p["play_as"]) * main.transport.speed


func _held(p: Dictionary) -> Array:
	## The frets this player is holding, for the picture.
	for g in main.controllers.guitars() if p["buttons"] else []:
		if p["input"] == "guitar:" + g["id"]:
			return main.controllers.held(g["device"])
	return []


func takes_controller() -> bool:
	## Whether what a guitar controller sends is for the song now, and not for the menus (main.gd).
	return (state == "playing" and not paused) or Time.get_ticks_msec() < _still_playing_until


func _song_stopped() -> void:
	## It's over, or somebody paused it, with the others' hands still going: their next strums mustn't press a button.
	if players.any(func(p): return p["buttons"]):
		_still_playing_until = Time.get_ticks_msec() + STILL_PLAYING


func go_back() -> void:
	## (red on a guitar controller, B on a gamepad: while playing they pause)
	main.show_library(song["id"])


func _controller_here(p: Dictionary) -> bool:
	## Whether the game controller this player has is plugged in.
	if on_buttons(p["input"]):
		return main.controllers.guitars().any(func(g): return p["input"] == "guitar:" + g["id"])
	return p["input"] == "controller" and main.controllers.has("drums")


func _on_controllers_changed() -> void:
	## Choosing: there's more, or less, to choose from. Playing: one unplugged pauses the song rather than counting misses.
	if state == "setup":
		_show_setup()
		return
	for p in players:
		var here := _controller_here(p)
		if p.get("had_controller", false) and not here and not paused and state == "playing" and main.transport.playing:
			_pause_note = tr("The controller was disconnected. Plug it back in, then resume.")
			toggle_pause()
		p["had_controller"] = here


func _process(_delta: float) -> void:
	if state != "playing":
		return
	var t: Node = main.transport
	var now: float = t.now()
	var tempo: Dictionary = song["chart"]["tempo"]
	var downbeats := {}
	for b in tempo["downbeats"]:
		downbeats[b] = true
	if main.backdrop:
		var together := 0.0  # the lights follow the whole band
		for p in players:
			together += StageFx.heat(p["judge"].multiplier()) / players.size()
		var live: bool = t.playing and not paused
		main.backdrop.react(together if live else 0.0, StageFx.pulse(now, tempo["beats"], downbeats) if live else 0.0)
	if _front:
		_front.queue_redraw()
	for i in players.size():
		var p: Dictionary = players[i]
		var judge: Judge = p["judge"]
		var arriving: float = now - _delay(p)
		p["strummer"].settle(Time.get_ticks_usec())
		if p.get("live") and not paused:
			_listen(p, now)
		elif p.get("live") and p["play_as"] == "vocals":
			p["voice_in"].drop(p["live"])
		judge.update(arriving)
		p["field"].scene = {
			"now": now, "callout": p["fx"].callout, "targets": p["targets"], "beats": tempo["beats"], "downbeats": downbeats,
			"sections": song["chart"]["sections"], "bursts": p["bursts"], "waiting": false, "loop": Vector2.ZERO,
			"play_as": p["play_as"], "mode": main.settings.data["mode"], "pressed": p["pressed"],
			"pressed_lanes": p["pressed_lanes"], "held": _held(p), "drum_map": main.settings.data["drum_map"], "perspective": false,
			"stats": judge.stats, "multiplier": judge.multiplier(), "accuracy": judge.accuracy(),
			"lyrics": Songs.track(song, "vocals").get("lyrics", []) if p["play_as"] == "vocals" else [], "other_voice": p["other"],
			"voice": p["voice"], "voice_on": p.get("voice_on", false), "meter": -1.0,
			"duration": Songs.duration(song), "speed": t.speed,
			"lookahead": 2.4 / clampf(float(main.settings.data["note_speed"]), 0.5, 2.5),
			"key_labels": main.settings.data["key_labels"], "pad_grid": _pad_picture(p, now, t.speed), "reserve_right": 0.0,
			"title": tr("Player %d  ·  %s") % [i + 1, Instruments.name_of(p["play_as"])],
		}
	queue_redraw()


func _listen(p: Dictionary, now: float) -> void:
	## Guitar, bass or a microphone on this player's own audio input (as on the play screen).
	var speed: float = main.transport.speed
	if p["play_as"] != "vocals":
		p["strings_in"].listen(p["live"], p["judge"], main.settings.data, now, speed, _song_time)
		return
	var singer: VoiceInput = p["voice_in"]
	singer.listen(p["live"], p["judge"], main.settings.data, speed, main.transport.playing, _song_time,
		(p["field"].layout["low"] + p["field"].layout["high"]) / 2.0)
	p["voice_on"] = singer.on
	p["voice"].append_array(singer.points)
	while p["voice"].size() > 400 or (not p["voice"].is_empty() and p["voice"][0][0] < now - 1.7):
		p["voice"].pop_front()


func _on_judged(target: Dictionary, judgement: String, time: float, i: int) -> void:
	var p: Dictionary = players[i]
	var field: Control = p["field"]
	p["fx"].judged(judgement, p["judge"].stats, p["judge"].multiplier(), p["targets"].size())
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
		"midi": part["midi"], "sung": target["kind"] == "sung" or (target["kind"] == "spoken" and judgement == "good")})
	if p["bursts"].size() > 16:
		p["bursts"].pop_front()
	if p.has("lights"):
		var real := Time.get_ticks_msec() / 1000.0
		for pt in target["parts"]:
			var cell: Vector2i = field.layout["cells"].get(pt["lane"], Vector2i(-1, -1))
			if judgement == "miss":
				p["lights"].miss(cell, real)
			else:
				p["lights"].hit(cell, real, field.color_of(pt))
		if judgement != "miss" and p["judge"].stats["streak"] > 0 and p["judge"].stats["streak"] % 25 == 0:
			p["lights"].streak(real)


func _on_devices_changed() -> void:
	for p in players:
		if p.has("led"):
			p["led"].follow(main.importer.engine, main.input_hub.devices(), main.input_hub.midi_plugin())


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		toggle_pause()


func pause_away() -> void:
	## (see play.gd)
	if state == "playing" and not paused:
		toggle_pause()


func toggle_pause() -> void:
	if state != "playing":
		return
	paused = not paused
	if paused:
		_song_stopped()
		main.transport.pause()
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 12)
		box.add_child(UI.label(tr("Paused"), 26, D.TEXT, true))
		if _pause_note != "":
			box.add_child(UI.label(_pause_note, 17, D.GOLD, false, true))
			_pause_note = ""
		box.add_child(UI.button(tr("Resume"), toggle_pause, true, Vector2(0, 52)))
		box.add_child(UI.button(tr("Restart"), func():
			_close_overlay()
			paused = false
			_restart(), false, Vector2(0, 48)))
		box.add_child(UI.button(tr("Back to songs"), func(): main.show_library(song["id"]), false, Vector2(0, 48)))
		_open_overlay(box)
	else:
		_close_overlay()
		main.transport.play()


func _draw_front() -> void:
	for i in range(1, players.size()):  # a thin line between players, fading at both ends
		var x := size.x * i / players.size() - 2.0
		for half in [[0.0, 0.5], [1.0, 0.5]]:
			_front.draw_polyline_colors(PackedVector2Array([Vector2(x, size.y * half[0]), Vector2(x, size.y * half[1])]),
				PackedColorArray([Color(D.LINE, 0.0), Color(D.LINE, 0.9)]), 2.0)
	var now: float = main.transport.now()
	if main.transport.playing and not paused and now < IntroCard.GONE:
		IntroCard.draw(_front, size, now, Songs.title(song), players.map(func(p): return Instruments.name_of(p["play_as"])),
			main.transport.count_in, _cover)
	if main.transport.playing and not paused:
		CountIn.draw_number(_front, size, main.transport.count_in, now, CountIn.beat_gap(song["chart"]["tempo"]["beats"]))


func _restart() -> void:
	for p in players:
		p["judge"].reset(-CountIn.lead_in(main.transport.count_in, LEAD_IN))
		p["judge"].reset_stats()
		p["strummer"].clear()
		p["fx"].reset()
		p["bursts"].clear()
		if p.has("lights"):
			p["lights"].reset()
	state = "playing"
	main.transport.seek(-CountIn.lead_in(main.transport.count_in, LEAD_IN))
	main.transport.play()


func _show_results() -> void:
	if state != "playing":
		return
	state = "results"
	_song_stopped()
	main.award(main.achievements.on_band())
	main.play_sound("grade_A")
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10 if UI.compact() else 16)
	var title := UI.heading(Songs.title(song), 34)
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
		main.scores.log_run(song["id"], p["play_as"] + ("-buttons" if p["buttons"] else ""), p["difficulty"], judge.accuracy(), int(judge.stats["score"]), 1.0, true)
	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 14)
	for i in players.size():
		cards.add_child(_player_card(i, i == best and players.size() > 1))
	box.add_child(cards)
	var sum := UI.heading(tr("Band score  %s") % Playfield._thousands(total), 40, D.GOLD)
	sum.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sum)
	var buttons := HBoxContainer.new()
	var again := UI.button(tr("Play again"), func():
		_close_overlay()
		_restart(), true, Vector2(0, 52))
	again.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(again)
	var back := UI.button(tr("Songs"), func(): main.show_library(song["id"]), false, Vector2(0, 52))
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(back)
	box.add_child(buttons)
	_open_overlay(box)


func _player_card(i: int, top: bool) -> PanelContainer:
	var p: Dictionary = players[i]
	var judge: Judge = p["judge"]
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UI._style(Color(D.SURFACE_HI, 0.7), 14, Color(COLORS[i], 1.0 if top else 0.45), 2))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var name := UI.heading(tr("Player %d") % (i + 1), 24, COLORS[i])
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(name)
	var badge := GradeBadge.new()
	badge.grade = GradeBadge.of(judge.accuracy())
	badge.full_combo = int(judge.stats["miss"]) == 0
	badge.custom_minimum_size = Vector2(72, 72)
	badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(badge)
	var gap := Control.new()  # room for "FULL COMBO" under the badge
	gap.custom_minimum_size = Vector2(0, 18)
	box.add_child(gap)
	var lines := [["%d%%" % roundi(judge.accuracy() * 100.0), 30, D.TEXT],
			["%s  ·  %s" % [Instruments.name_of(p["play_as"]), Instruments.level_name(p["difficulty"] - 1)], 15, D.MUTED],
			[tr("Score %s") % Playfield._thousands(int(judge.stats["score"])), 16, D.TEXT],
			[tr("Best streak %d") % judge.stats["best_streak"], 15, D.MUTED],
			[tr("★ Top of the band") if top else " ", 16, D.GOLD]]
	if UI.compact():
		lines.remove_at(3)
	for line in lines:
		var l := UI.label(line[0], line[1], line[2], line[1] > 15)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(l)
	card.add_child(UI.margin(box, 8 if UI.compact() else 14))
	return card


func _open_overlay(content: Control) -> void:
	_close_overlay()
	var shade := ColorRect.new()
	shade.color = Color(D.BG, 0.84)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(minf(900.0, get_viewport_rect().size.x - 40.0), 0)
	panel.add_child(UI.margin(content, 12 if UI.compact() else 24))
	center.add_child(panel)
	shade.add_child(center)
	UI.to_the_edges(shade, center, main.insets)
	add_child(shade)
	_overlay = shade
	main.focus_first.call_deferred(shade)


func _close_overlay() -> void:
	if _overlay:
		_overlay.queue_free()
		_overlay = null
