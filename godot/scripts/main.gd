## Riffline: owns the shared services (settings, audio, input) and switches screens.
## Run with `-- --screenshots=DIR` to render every screen to PNG and quit (with --in-language=ja in that language, also
## one that's still a draft).
extends Control

const SongFolders := preload("res://scripts/song_folders.gd")
const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Settings := preload("res://scripts/settings.gd")
const Songs := preload("res://scripts/songs.gd")
## Screens that use the keys themselves (to play, to edit): Esc and the first button are theirs to handle.
const HEADING := 90.0  ## how far down a screen's heading row reaches (its Back and the like), in the screen's units
const KEYS_OF_THEIR_OWN := ["res://scripts/screens/play.gd", "res://scripts/screens/band.gd", "res://scripts/screens/editor.gd"]
## Screens and the rest are loaded when they're first needed: all of them at once made the game take a second to start.
const TakeFile := "res://scripts/take_file.gd"
const TransportScript := preload("res://scripts/transport.gd")
const InputHubScript := preload("res://scripts/input_hub.gd")
const LiveAudioScript := preload("res://scripts/live_audio.gd")
const ControllersScript := preload("res://scripts/controllers.gd")
const ControllerSetupScreen := "res://scripts/screens/controller_setup.gd"
const ImporterScript := preload("res://scripts/importer.gd")
const EngineDownloadScript := preload("res://scripts/engine_download.gd")
const WelcomeScreen := "res://scripts/screens/welcome.gd"
const LessonsScreen := "res://scripts/screens/lessons.gd"
const PlaytestScript := "res://scripts/playtest.gd"
const EditorScreen := "res://scripts/screens/editor.gd"
const Lessons := "res://scripts/lessons.gd"
const Targets := "res://scripts/targets.gd"
const MenuScreen := preload("res://scripts/screens/menu.gd")
const LibraryScreen := "res://scripts/screens/library.gd"
const NotesDialog := "res://scripts/screens/notes_dialog.gd"
const PlayScreen := "res://scripts/screens/play.gd"
const SelfCheck := "res://scripts/self_check.gd"
const SettingsScreen := "res://scripts/screens/settings_screen.gd"
const KitEditorScreen := "res://scripts/screens/kit_editor.gd"
const CalibrateScreen := "res://scripts/screens/calibrate.gd"
const BandScreen := "res://scripts/screens/band.gd"
const Scores := preload("res://scripts/scores.gd")
const Achievements := preload("res://scripts/achievements.gd")
const Setlists := preload("res://scripts/setlists.gd")
const SetlistsScreen := "res://scripts/screens/setlists_screen.gd"
const UISounds := preload("res://scripts/ui_sounds.gd")
const CreditsScreen := "res://scripts/screens/credits_screen.gd"
const DailyScreen := "res://scripts/screens/daily_screen.gd"
const SafeFile := preload("res://scripts/safe_file.gd")
const Daily := "res://scripts/daily.gd"
const ProgressScreen := "res://scripts/screens/progress_screen.gd"
const SetlistResults := "res://scripts/screens/setlist_results.gd"
const AchievementsScreen := "res://scripts/screens/achievements.gd"
const Mixer := preload("res://scripts/mixer.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Backdrop := preload("res://scripts/backdrop.gd")
const DeviceScale := preload("res://scripts/device_scale.gd")
const Words := preload("res://scripts/words.gd")

var _told_cue_headphones := false  ## (main.cue_headphones)
var heard_for := {}  ## instrument -> seconds a microphone has listened to songs playing, since the game started
var _fallback_fonts := {}  ## path -> FontFile: Noto Sans for other alphabets (D.set_fallbacks)
var _fallbacks_due := false
var settings: Settings
var scores  ## personal bests and favourites (scores.gd)
var achievements  ## achievements.gd: unlocked once, shown as a toast (and on Steam when it's there)
var setlists  ## setlists.gd: saved lists of songs
var setlist_run = null  ## the setlist being played (setlists.gd Run), or null
var sounds: Node  ## ui_sounds.gd, or null for screenshots and the test bot
var daily_step := -1  ## the step of today's practice being played, or -1
var transport: Node
var input_hub: Node
var live_audio: Node
var _newcomers := {}  ## the names of controllers it has told the player about
var controllers: Node  ## guitars and drum kits that are game controllers (controllers.gd)
var importer: Node
var engine_download: Node  ## the song analyser as a download (engine_download.gd)
var current: Control
var backdrop: Control  ## the stage behind every screen (backdrop.gd)
var screenshot_dir := ""
var pretend_view := Vector2.ZERO  ## --view=1126x520: screenshots of a phone's canvas
var pretend_notch := 0.0  ## --notch=44: with a camera notch on the left
var insets := Vector4.ZERO  ## left, top, right, bottom: kept clear of a notch and rounded corners

# Shown above every screen: notifications and import progress.
var _overlay: CanvasLayer
var _toast: PanelContainer
var folders := SongFolders.new()  ## copies many songs to a folder or from one, in the background
var _themed: Array = []  ## what has its own copy of the theme (on a CanvasLayer)
var pretend_system := {}
var showing_focus := false  ## the last thing pressed was a key or a gamepad button: the chosen control shows  ## tests: "motion" / "contrast" -> what the computer asks for
var _toast_label: Label
var _undo_button: Button  ## in the message, while something just done can be undone
var _undo := Callable()
var _toast_until := 0
var _unsaved_told := 0  ## not again before this (ms)
var _import_panel: PanelContainer
var _import_label: Label
var _import_bar: ProgressBar


func _ready() -> void:
	RenderingServer.set_default_clear_color(D.BG)
	theme = UI.make_theme()
	backdrop = Backdrop.new()
	add_child(backdrop)
	settings = Settings.new()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshots="):
			screenshot_dir = arg.split("=", true, 1)[1]
		elif arg.begins_with("--view="):
			var wh := arg.split("=", true, 1)[1].split("x")
			pretend_view = Vector2(float(wh[0]), float(wh[1]))
		elif arg.begins_with("--notch="):
			pretend_notch = float(arg.split("=", true, 1)[1])
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--in-language=") and not screenshot_dir.is_empty():
			settings.data["language"] = arg.split("=", true, 1)[1]
	if pretend_view != Vector2.ZERO:
		get_window().size = Vector2i(pretend_view)
	scores = Scores.new()
	achievements = Achievements.new()
	setlists = Setlists.new()
	if screenshot_dir.is_empty():
		settings.load_file()
		scores.load_file()
		achievements.load_file()
		setlists.load_file()
	else:
		settings.persist = false
		scores.persist = false
		achievements.persist = false
		setlists.persist = false
	transport = TransportScript.new()
	add_child(transport)
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED  # a song called "Drums" keeps its name (words.gd)
	Words.use(Words.choose(settings.data["language"]))
	_load_fallback_fonts()
	apply_look_and_sound()
	get_window().size_changed.connect(apply_scale)
	input_hub = InputHubScript.new()
	add_child(input_hub)
	controllers = ControllersScript.new()
	controllers.hub = input_hub
	controllers.settings = settings
	controllers.button.connect(_on_controller)
	controllers.connected_changed.connect(_on_controller_plugged)
	add_child(controllers)
	live_audio = LiveAudioScript.new()
	add_child(live_audio)
	engine_download = EngineDownloadScript.new()
	engine_download.terms_accepted = settings.data["nvidia_terms"]
	engine_download.changed.connect(func():
		if engine_download.state == "done":
			importer.check_engine())
	add_child(engine_download)
	importer = ImporterScript.new()
	importer.custom_command = settings.data["engine_command"]
	add_child(importer)
	_build_overlay()
	if not screenshot_dir.is_empty():
		transport.silent = true
		AudioServer.set_bus_mute(0, true)
		_screenshots.call_deferred()
		return
	var playtest := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--playtest"):
			var kv := arg.trim_prefix("--").split("=", true, 1)
			playtest[kv[0]] = kv[1] if kv.size() > 1 else ""
	if playtest.has("playtest"):
		var bot: Variant = load(PlaytestScript).new()
		bot.main = self
		bot.given_delay = float(playtest.get("playtest-delay", "0")) / 1000.0
		bot.song_folder = playtest.get("playtest-song", "")
		bot.level = clampi(int(playtest.get("playtest-level", "4")), 1, 4)
		bot.cues = float(playtest.get("playtest-cues", "0"))
		if playtest.has("playtest-undrawn"):
			RenderingServer.render_loop_enabled = false
		add_child(bot)
		bot.run.call_deferred(Array(playtest["playtest"].split(",")),
			Array(playtest.get("playtest-skill", "good").split(",")), playtest.get("playtest-fail", "off"),
			playtest.get("playtest-out", ""))
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--self-check="):  # a finished build tries itself out
			var checker: Variant = load(SelfCheck).new()
			checker.main = self
			add_child(checker)
			var song := ""
			for other in OS.get_cmdline_user_args():
				if other.begins_with("--self-check-song="):
					song = other.split("=", true, 1)[1]
			checker.run.call_deferred(arg.split("=", true, 1)[1], song)
			return
	SongFolders.clear_leftovers(Songs.library_dir(), false)  # copies cut off last time (the library is the game's own)
	Songs.empty_bin()  # songs removed more than a month ago
	_put_window_back()
	Songs.warm_index()
	sounds = UISounds.new()
	sounds.main = self
	add_child(sounds)
	apply_input_settings()
	importer.progress.connect(_on_import_progress)
	importer.imported.connect(_on_imported)
	importer.failed.connect(_on_import_failed)
	importer.notes_ready.connect(func(id, result): _notes_done(id, load(NotesDialog).result_text(result)))
	importer.notes_failed.connect(func(id, message, wrong_song): _notes_done(id,
		tr("Those notes don't fit this recording. Is it the same song, and the same version of it?") if wrong_song else
		tr("Couldn't use those notes: %s") % message))
	importer.remembers = settings.persist
	importer.left_over.connect(_offer_left_over)
	importer.engine_checked.connect(func(info):
		if info.is_empty() and importer.waiting() > 0:  # (they were added while it was being looked for)
			_no_analyser())
	importer.check_engine()
	live_audio.input_lost.connect(func():
		if current and current.has_method("on_input_lost"):
			current.call("on_input_lost")
		else:
			notify(tr("Your audio input was disconnected."), 6.0))
	live_audio.input_back.connect(func(): notify(tr("Your audio input is back.")))
	live_audio.not_allowed.connect(no_microphone)
	live_audio.nothing_heard.connect(nothing_heard)
	get_window().files_dropped.connect(_on_files_dropped)
	if settings.data["onboarded"]:
		show_menu()
	else:
		show_welcome()
	_warm_up.call_deferred()


func _warm_up() -> void:
	## The screens most likely to come next, loaded meanwhile, without holding up the one that's showing.
	for path in [LibraryScreen, PlayScreen, EditorScreen, SettingsScreen, LessonsScreen]:
		ResourceLoader.load_threaded_request(path, "", false)


func system_asks(what: String) -> bool:
	## What the computer's own accessibility settings ask for: "motion" (less of it) or "contrast" (more).
	if pretend_system.has(what):
		return pretend_system[what]
	var said := DisplayServer.accessibility_should_reduce_animation() if what == "motion" else DisplayServer.accessibility_should_increase_contrast()
	return said == 1  # (0: no; -1: it can't tell)


func less_motion() -> bool:
	## Windows' "animation effects" off is followed while it asks, not kept as the player's choice.
	return settings.data["reduce_motion"] or (settings.data["follow_system"] and system_asks("motion"))


func more_contrast() -> bool:
	## The same for a contrast theme.
	return settings.data["high_contrast"] or (settings.data["follow_system"] and system_asks("contrast"))


func chosen_look(what: String, on: bool) -> void:
	## The player has chosen one of the two: the computer isn't followed any more, and the other stays as it is now.
	var now := {"reduce_motion": less_motion(), "high_contrast": more_contrast()}
	now[what] = on
	settings.data.merge(now, true)
	settings.data["follow_system"] = false
	apply_look_and_sound()


func apply_look_and_sound() -> void:
	## Colour-blind colours, volumes, UI size and the window (called at start and from Settings).
	var s: Dictionary = settings.data
	var motion := less_motion()
	var contrast := more_contrast()
	if D.high_contrast != contrast:
		D.set_contrast(contrast)
		theme = UI.make_theme()
		for layer in _themed:
			layer.theme = theme
	D.colour_blind = s["colour_blind"]
	Instruments.colour_blind = s["colour_blind"]
	Instruments.apply_kit_layout(s["kit_layout"])
	Instruments.own_kind = s["own_instrument"].duplicate()
	if backdrop:
		backdrop.still = motion or not screenshot_dir.is_empty()
		backdrop.queue_redraw()
	Mixer.apply(s["volume"])
	apply_scale()
	if screenshot_dir.is_empty() and DisplayServer.get_name() != "headless" and not OS.get_name() in ["Android", "iOS"]:
		var full := DisplayServer.WINDOW_MODE_FULLSCREEN if s["fullscreen"] else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != full and not (full == DisplayServer.WINDOW_MODE_WINDOWED
				and DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MAXIMIZED):
			DisplayServer.window_set_mode(full)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if s["vsync"] else DisplayServer.VSYNC_DISABLED)


func set_language(code: String) -> void:
	## From Settings or the welcome: the screen that asks shows itself again.
	settings.data["language"] = code
	settings.save()
	Words.use(Words.choose(code))
	for path in D.fonts_for(Words.current):  # (a language in another alphabet: its font now, it's been asked for)
		if not _fallback_fonts.has(path):
			_fallback_fonts[path] = load(path)
	D.set_fallbacks(_fallback_fonts, Words.current)


func handheld() -> bool:
	return OS.get_name() in ["Android", "iOS"] or pretend_view != Vector2.ZERO


func apply_scale() -> void:
	## The size of everything: the player's setting, and on phones big enough to read and tap.
	var window := Vector2(get_window().size)
	var wanted := clampf(float(settings.data["ui_scale"]), 0.75, 1.5)
	if pretend_view != Vector2.ZERO:
		wanted = 1.0 / minf(window.x / DeviceScale.BASE.x, window.y / DeviceScale.BASE.y)
	elif handheld():
		wanted = DeviceScale.limit(window, wanted * DeviceScale.factor(window, DisplayServer.screen_get_dpi()))
	get_window().content_scale_factor = wanted
	if pretend_view != Vector2.ZERO:
		insets = Vector4(pretend_notch, 0, pretend_notch, 0)
	elif handheld():
		insets = DeviceScale.insets(Rect2(Vector2(get_window().position), window), Rect2(DisplayServer.get_display_safe_area()),
			get_viewport_rect().size)
	if current:
		_fit(current)


func _fit(screen: Control) -> void:
	## A screen fills the window, inside the notch and rounded corners.
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.offset_left = insets.x
	screen.offset_top = insets.y
	screen.offset_right = -insets.z
	screen.offset_bottom = -insets.w


# ---- controllers (Steam Deck, gamepads) -----------------------------------------------------------

func _input(event: InputEvent) -> void:
	## Keys or a gamepad show which control is chosen; the mouse or a finger hide it again.
	if (event is InputEventMouseButton or event is InputEventScreenTouch) and event.pressed:
		showing_focus = false
	elif (event is InputEventKey or event is InputEventJoypadButton) and event.pressed:
		showing_focus = true


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11:
		settings.data["fullscreen"] = not settings.data["fullscreen"]
		apply_look_and_sound()
		settings.save()
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_Z and event.is_command_or_control_pressed() \
			and not (current and _keys_its_own(current)) and undo_last():
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE and current \
			and not _keys_its_own(current):
		_go_back()  # Esc is Back (or Cancel) everywhere
		get_viewport().set_input_as_handled()
	elif event is InputEventJoypadButton and event.pressed and current:
		if event.button_index == JOY_BUTTON_START and current.has_method("toggle_pause"):
			current.call("toggle_pause")
		elif event.button_index == JOY_BUTTON_B:
			_go_back()
		elif get_viewport().gui_get_focus_owner() == null:
			focus_first(current)


func _on_controller_plugged() -> void:
	## One that looks like an instrument: say where it's set up, once for each time the game is open.
	var name: String = controllers.newcomer()
	if name == "" or _newcomers.has(name) or current == null or current.get_script().resource_path == ControllerSetupScreen:
		return
	_newcomers[name] = true
	notify(tr("%s: a guitar or a drum kit? Set it up in Settings, under Game controllers.") % name, 8.0)


func _on_controller(part: String, down: bool, _usec: int, _device: int) -> void:
	## A guitar that's a game controller gets around the menus as well: green chooses, red goes back, strumming moves.
	## (While a song plays, or it's being set up, what it does is for that screen.)
	if current == null:
		return
	if part == "pause":
		if down and current.has_method("toggle_pause"):
			current.call("toggle_pause")
		return
	if current.has_method("takes_controller") and current.call("takes_controller"):
		return
	showing_focus = true
	if part == "red":
		if down:
			_go_back()
		return
	if down and get_viewport().gui_get_focus_owner() == null:
		focus_first(current)
		return
	var event := InputEventAction.new()
	event.action = {"green": "ui_accept", "up": "ui_up", "down": "ui_down", "yellow": "ui_left", "blue": "ui_right"}.get(part, "ui_accept")
	event.pressed = down
	if part != "orange":
		Input.parse_input_event(event)


func _go_back() -> void:
	## Gamepad B, and Back on a phone: what Back, Cancel or Esc would do on this screen.
	if current.has_method("toggle_pause") and current.get("state") in [null, "playing"]:  # (band mode chooses its players first)
		current.call("toggle_pause")
		return
	if current.has_method("go_back"):
		current.call("go_back")
		return
	for b in current.find_children("*", "BaseButton", true, false):
		if b is Button and b.is_visible_in_tree() and b.text in [tr("Back"), tr("Cancel"), tr("Quit to songs"), tr("Back to songs")]:
			b.emit_signal("pressed")
			return


func _keys_its_own(screen: Node) -> bool:
	var script: Script = screen.get_script()
	return script != null and script.resource_path in KEYS_OF_THEIR_OWN


func _keep_focus() -> void:
	## A screen that builds part of itself again (Tune, a step that's done) can take away what was chosen: choose
	## again, so keys and gamepads aren't left with nothing.
	if current and is_instance_valid(current) and get_viewport().gui_get_focus_owner() == null \
			and not get_viewport().get_embedded_subwindows().any(func(w): return w.visible):  # (not behind a window or a list)
		focus_first(current)


func focus_first(screen: Variant) -> void:
	## Every screen opens with something chosen, so that keys, a gamepad or a screen reader start there: what
	## the screen says (its focus_here()), else its first button or list. Mouse players don't see it until they
	## press a key. Playing, band mode and the chart editor use the keys themselves, so a button there gets
	## them only with a gamepad.
	if not is_instance_valid(screen):  # (called a moment later, a screen may be gone again: a Node wouldn't take that)
		return
	var pad := not Input.get_connected_joypads().is_empty()
	var over: Variant = screen.get("_overlay")  # a window over the song (pause, how to play, results): its buttons
	if over is Control and is_instance_valid(over) and over.is_visible_in_tree():
		screen = over
	elif _keys_its_own(screen) and not pad:
		return
	var first: Control = screen.call("focus_here") if screen.has_method("focus_here") else null
	if first == null and screen == over:  # a window over the song: its main button (Resume, Play again)
		for c in screen.find_children("*", "BaseButton", true, false):
			if c.get_meta("primary", false) and c.is_visible_in_tree() and not c.disabled and c.focus_mode == Control.FOCUS_ALL:
				first = c
				break
	if first == null:  # a list, else the first control below the screen's heading (Back and the like are up there)
		var all := []
		var lists := []
		var below := []
		for c in screen.find_children("*", "Control", true, false):
			if c.focus_mode == Control.FOCUS_ALL and c.is_visible_in_tree() and (c is BaseButton and not c.disabled or c is ItemList):
				all.append(c)
				if c is ItemList:
					lists.append(c)
				if c.get_global_rect().get_center().y > HEADING:
					below.append(c)
		first = lists[0] if not lists.is_empty() else (below[0] if not below.is_empty() else (all[0] if not all.is_empty() else null))
	if first != null and first.is_visible_in_tree():
		first.grab_focus(not (showing_focus or pad))


func apply_input_settings() -> void:
	var s: Dictionary = settings.data
	input_hub.keyboard_enabled = s["computer_keyboard"]
	live_audio.gate = s["input_gate"]
	live_audio.channel = s["audio_channel"]
	if s["audio_input"] and not live_audio.active:
		live_audio.start(s["audio_input_device"])
	elif not s["audio_input"] and live_audio.active:
		live_audio.stop()


func _show(screen: Control) -> Control:
	if current:
		# Leave the tree now, not at the end of the frame: otherwise the old screen's clean-up
		# (a play screen pauses the song) runs after the new screen has started.
		remove_child(current)
		current.queue_free()
	current = screen
	if not screen.get_script().resource_path in [PlayScreen, SetlistResults]:
		setlist_run = null  # left the set
		daily_step = -1
	if backdrop:  # the stage dims behind the highway while playing
		backdrop.intensity = 0.3 if screen.get_script().resource_path in [PlayScreen, BandScreen, EditorScreen] else 1.0
		backdrop.react(0.0, 0.0)
	screen.set("main", self)
	add_child(screen)
	_fit(screen)
	if screenshot_dir.is_empty() and not less_motion():
		# Each screen fades in and settles up into place.
		screen.modulate.a = 0.0
		var top := screen.position.y
		screen.position.y = top + 14.0
		var tween := screen.create_tween().set_parallel(true)
		tween.tween_property(screen, "modulate:a", 1.0, 0.22)
		tween.tween_property(screen, "position:y", top, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	(func(): focus_first(current)).call_deferred()  # (this one may be gone again by then)
	return screen


func show_menu() -> void:
	_show(MenuScreen.new())


func show_library(select_id := "", open_import := false) -> void:
	var screen: Variant = load(LibraryScreen).new()
	screen.set("select_id", select_id)
	screen.set("open_import", open_import)
	_show(screen)


func show_welcome() -> void:
	_show(load(WelcomeScreen).new())


func show_achievements() -> void:
	_show(load(AchievementsScreen).new())


func award(ids: Array) -> void:
	## A toast for newly unlocked achievements.
	if ids.is_empty():
		return
	var titles := ids.map(func(id): return tr(str(Achievements.info(id).get("title", id))))
	notify(tr("Achievement unlocked: %s") % ", ".join(titles), 5.0, true)
	play_sound("achievement", 1.1)  # after the results' own


func job_done(worker: Thread, message: String, song_id: String) -> void:
	## A slow job on a song is finished (lyrics, harmonies, a background...). The song list shows the
	## song as it is now; anybody who has gone on to something else is only told.
	worker.wait_to_finish()
	notify(message)
	if current and current.get_script().resource_path == LibraryScreen:
		show_library(song_id)


func play_sound(name: String, wait := 0.0) -> void:
	if sounds == null:
		return
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	if is_instance_valid(sounds):
		sounds.play(name)


func show_settings() -> void:
	_show(load(SettingsScreen).new())


func show_controller_setup() -> Control:
	return _show(load(ControllerSetupScreen).new())


func show_kit_editor() -> Control:
	var screen: Variant = load(KitEditorScreen).new()
	_show(screen)
	return screen


func show_band(song: Dictionary, players := []) -> Control:
	## Band mode; with `players` given (the test bot), it starts straight away.
	song = Songs.full(song)
	var screen: Variant = load(BandScreen).new()
	screen.set("song", song)
	screen.set("players", players)
	return _show(screen)


func show_calibration(instrument: String) -> Control:
	var screen: Variant = load(CalibrateScreen).new()
	screen.set("instrument", instrument)
	return _show(screen)


func show_credits(back := Callable()) -> void:
	var screen: Variant = load(CreditsScreen).new()
	screen.back = back
	_show(screen)


func show_daily() -> void:
	_show(load(DailyScreen).new())


func todays_plan() -> Dictionary:
	## {"day", "play_as", "steps", "done"}: today's, made the first time it's asked for.
	var s: Dictionary = settings.data
	var day := Time.get_date_string_from_system()
	var made: Dictionary = load(Daily).today(s, day)
	if made.is_empty():
		var steps: Array = load(Daily).plan(scores.data, s["lessons_done"], load(Lessons).tutorials(), Songs.list_songs(), s["play_as"], int(s["difficulty"]))
		made = {"day": day, "play_as": s["play_as"], "steps": steps, "done": steps.map(func(_s): return false),
			"language": Words.current}
		s["daily"] = made
		settings.save()
	return made


func start_daily_step(i: int) -> void:
	var made := todays_plan()
	var step: Dictionary = made["steps"][i]
	if step["kind"] == "lesson":
		for lesson in load(Lessons).tutorials()[made["play_as"]]:
			if lesson["id"] == step["lesson"]:
				show_play(lesson["song"], lesson["play_as"], lesson)
	else:
		var found := Songs.list_songs().filter(func(song): return song["id"] == step["song"])
		if found.is_empty():
			notify(tr("That song isn't in your library any more, so this step is skipped."))
			made["done"][i] = true
			settings.save()
			show_daily()
			return
		settings.data["play_as"] = made["play_as"]
		settings.data["difficulty"] = int(step["difficulty"])
		var play := show_play(found[0], made["play_as"])
		if step["kind"] == "bars":
			play.call("practise_bars", step)
	daily_step = i


func daily_step_done() -> void:
	if daily_step < 0:
		return
	settings.data["daily"]["done"][daily_step] = true
	settings.save()


func show_progress() -> void:
	_show(load(ProgressScreen).new())


func show_setlists() -> void:
	_show(load(SetlistsScreen).new())


func start_setlist(run) -> void:
	setlist_run = run
	show_play(run.current(), run.play_as)


func next_in_setlist() -> void:
	## The next song, or the results of the set after the last one.
	if setlist_run == null:
		return
	if setlist_run.upcoming().is_empty():
		end_setlist()
		return
	setlist_run.index += 1
	show_play(setlist_run.current(), setlist_run.play_as)


func end_setlist() -> void:
	if setlist_run == null or setlist_run.results.is_empty():
		show_setlists()
		return
	var screen: Variant = load(SetlistResults).new()
	screen.set("run", setlist_run)
	_show(screen)


func song_gain(song: Dictionary) -> float:
	return Songs.gain_db(song) if settings.data["even_volume"] else 0.0


func show_play(song: Dictionary, play_as: String, lesson := {}) -> Control:
	song = Songs.full(song)
	var screen: Variant = load(PlayScreen).new()
	screen.set("song", song)
	screen.set("play_as", play_as)
	screen.set("lesson", lesson)
	return _show(screen)


func show_editor(song: Dictionary, play_as: String, at := 0.0) -> void:
	song = Songs.full(song)
	var screen: Variant = load(EditorScreen).new()
	screen.set("song", song)
	screen.set("play_as", play_as)
	screen.set("start_at", at)
	_show(screen)


func show_lessons(instrument := "", select_id := "") -> void:
	var screen: Variant = load(LessonsScreen).new()
	screen.set("instrument", instrument)
	screen.set("select_id", select_id)
	_show(screen)


# ---- importing (drag and drop works on every screen) ---------------------------------------

func _on_files_dropped(files: PackedStringArray) -> void:
	import_files(files)


func import_files(files: PackedStringArray) -> void:
	if not importer.supported():
		notify(tr("Importing audio works on computers. On this device, add song folders made on a computer."))
		return
	if files.size() == 1 and importer.is_notes(files[0]) and current and current.has_method("offer_notes") \
			and current.call("offer_notes", files[0]):
		return  # it asks whether the file is for the song that's showing
	var added: int = importer.add_files(files)
	if added == 0:
		notify(tr("Riffline can't import those. It takes audio, MIDI files, Guitar Pro tabs and MusicXML scores."))
	elif importer.engine.is_empty() and not importer.searching():
		_no_analyser()
	else:
		notify(tr_n("Importing %d song. Keep playing while it works.", "Importing %d songs. Keep playing while it works.", added) % added)


func _no_analyser() -> void:
	notify(tr("Riffline's song analyser isn't set up on this computer yet. See \"Importing songs\" in the README, or set its command in Settings."), 8.0)


func no_microphone() -> void:
	## The player told the phone not to let the game listen.
	notify(tr("Riffline isn't allowed to use the microphone. You can change that in the phone's settings, under Apps."), 8.0)


func nothing_heard() -> void:
	## Not even hiss: a cable, or the computer doesn't let the game listen. It doesn't say which.
	var look := tr("Check the cable and the computer's sound settings.")
	match OS.get_name():
		"macOS":
			look = tr("Check the cable, and in System Settings, Privacy & Security, Microphone, that Riffline may listen.")
		"Windows":
			look = tr("Check the cable, and in Windows Settings, Privacy & security, Microphone, that desktop apps may listen.")
	notify(tr("Nothing at all comes in from your microphone or audio interface, not even hiss.") + " " + look, 10.0)


func _on_import_progress(file: String, fraction: float, stage: String, waiting: int) -> void:
	_import_panel.visible = true
	var what := tr("Importing %s%s\n%s") if importer.notes_for == "" else tr("Notes from %s%s\n%s")
	_import_label.text = what % [file, (tr("   (+%d waiting)") % waiting) if waiting else "", tr(stage)]
	_import_bar.value = fraction


func copying(text: String, fraction: float) -> void:
	## song_folders.gd's progress, in the panel imports use (when none is going on).
	if importer.busy:
		return
	_import_panel.visible = text != ""
	_import_label.text = tr("Copying %s") % text
	_import_bar.value = fraction


func _on_imported(song_id: String, summary: String) -> void:
	_import_panel.visible = importer.busy
	var song := Songs.load_song(Songs.library_dir().path_join(song_id), "library")
	notify(tr("Added %s:  %s") % [Songs.title(song) if not song.is_empty() else song_id, summary], 6.0)
	var unlocked: Array = achievements.on_library(true, Songs.list_songs().filter(func(s): return s["origin"] == "library").size())
	if not unlocked.is_empty():
		award(unlocked)
	if current and current.has_method("on_song_imported"):
		current.call("on_song_imported", song_id)


func _offer_left_over(files: Array) -> void:
	## Songs that were waiting when the game was closed, or went down.
	var dialog := ConfirmationDialog.new()
	dialog.title = "Riffline"
	dialog.dialog_autowrap = true
	dialog.min_size = Vector2i(520, 0)
	var names := files.slice(0, 6).map(func(f): return f.get_file())
	if files.size() > 6:
		names.append(tr("and %d more") % (files.size() - 6))
	dialog.dialog_text = tr("The game was closed before these songs were ready:\n\n%s\n\nImport them now?") % "\n".join(names)
	dialog.ok_button_text = tr("Import")
	dialog.cancel_button_text = tr("Not now")
	dialog.confirmed.connect(func():
		importer.forget()
		import_files(PackedStringArray(files)))
	dialog.get_cancel_button().pressed.connect(importer.forget)  # (closing the question isn't an answer)
	add_child(dialog)
	dialog.popup_centered()


func _notes_done(song_id: String, message: String) -> void:
	_import_panel.visible = importer.busy
	notify(message, 8.0)
	if current and current.get_script().resource_path == LibraryScreen:
		show_library(song_id)


func _on_import_failed(file: String, message: String) -> void:
	_import_panel.visible = importer.busy
	notify(tr("Couldn't import %s: %s") % [file, message], 8.0)


func hear_part(on: bool, play_as: String) -> void:
	## The game plays the part too (part_sound.gd). A microphone would hear that, and score it as the player's.
	settings.data["hear_part"] = on
	if on and play_as in ["guitar", "bass"] and live_audio.active:
		notify(tr("Playing into a microphone? Use headphones: the game's notes are hard to tell from yours."), 6.0)


func note_cues(on: bool, play_as: String) -> void:
	## Note cues (note_cues.gd) on or off.
	settings.data["note_cues"] = on
	if on:
		cue_headphones(play_as)


func cue_headphones(play_as: String) -> void:
	## A guitar or bass microphone beside loudspeakers hears the cues too, and can take one for a note (a quarter beat
	## early, 8 of 64 notes nobody played were counted in the test with loudspeakers, against 3 without cues), so the
	## player is told about headphones, once while the game is open. Singing was the same with cues or without.
	if play_as in ["guitar", "bass"] and live_audio.active and not _told_cue_headphones:
		_told_cue_headphones = true
		notify(tr("Playing into a microphone? Headphones keep the cues out of it."), 6.0)


func notify_undo(text: String, undo: Callable, seconds := 10.0) -> void:
	## A message with an Undo button (Ctrl+Z does it too), for as long as it shows.
	notify(text, seconds)
	_undo = undo
	_undo_button.visible = true


func undo_last() -> bool:
	if not _undo.is_valid() or not _toast.visible:
		return false
	var undo := _undo
	_undo = Callable()
	_undo_button.visible = false
	_toast.visible = false
	undo.call()
	return true


func notify(text: String, seconds := 4.0, gold := false) -> void:
	## `gold`: a gold frame, for achievements.
	_undo = Callable()
	_undo_button.visible = false
	_toast_label.text = text
	var frame: StyleBoxFlat = _toast.get_theme_stylebox("panel")
	frame.border_color = D.GOLD if gold else Color(D.ACCENT, 0.8)
	frame.shadow_color = Color(D.GOLD, 0.25) if gold else Color(0, 0, 0, 0.5)
	_toast_label.add_theme_color_override("font_color", D.GOLD if gold else D.TEXT)
	_toast.visible = true
	_toast_until = Time.get_ticks_msec() + int(seconds * 1000)


func _exit_tree() -> void:
	folders.stop()
	scores.write_now()
	Songs.stop_index()
	if ResourceLoader.has_cached(TakeFile):  # (nothing was saved if it was never loaded)
		load(TakeFile).finish()


func _load_fallback_fonts() -> void:
	## Menus in a language in another alphabet: its Noto Sans, in the background (up to 18 MB): till then the system's.
	for path in D.fonts_for(Words.current):
		ResourceLoader.load_threaded_request(path, "FontFile")
		_fallbacks_due = true
	if OS.get_name() == "iOS" and not _fallbacks_due:
		D.set_fallbacks({}, Words.current)  # (its symbols: see D.SYMBOLS)


func _fallback_fonts_ready() -> void:
	for path in D.fonts_for(Words.current):
		if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
	_fallbacks_due = false
	for path in D.fonts_for(Words.current):
		var font: Resource = ResourceLoader.load_threaded_get(path)
		if font is FontFile:
			_fallback_fonts[path] = font
	D.set_fallbacks(_fallback_fonts, Words.current)
	get_tree().root.propagate_notification(Control.NOTIFICATION_THEME_CHANGED)  # (what's on screen is drawn with them)


func _process(_delta: float) -> void:
	if _fallbacks_due:
		_fallback_fonts_ready()
	if Engine.get_process_frames() % 4 == 0:
		_keep_focus()
	if _toast.visible and Time.get_ticks_msec() > _toast_until:
		_toast.visible = false
		_undo = Callable()  # (too late now)
		_undo_button.visible = false
	if SafeFile.unsaved != "":
		if Time.get_ticks_msec() > _unsaved_told:
			notify(tr("Couldn't save everything. Is the disk full?"), 8.0)
			_unsaved_told = Time.get_ticks_msec() + 120000
		SafeFile.unsaved = ""
	if not SafeFile.trouble.is_empty() and current and not current.get_script().resource_path in [PlayScreen, BandScreen, EditorScreen]:
		tell(trouble_text(SafeFile.take_trouble()))


func tell(text: String) -> void:
	## Something the player should read in peace.
	var dialog := AcceptDialog.new()
	dialog.title = "Riffline"
	dialog.dialog_text = text
	dialog.dialog_autowrap = true
	dialog.min_size = Vector2i(520, 0)
	dialog.ok_button_text = tr("OK")
	add_child(dialog)
	dialog.visibility_changed.connect(func(): if not dialog.visible: dialog.queue_free())
	dialog.popup_centered()


static func trouble_text(trouble: Array) -> String:
	## What was damaged, and what has become of it (safe_file.gd, Songs.load_song).
	var out := []
	for t in trouble:
		if t.has("song"):
			out.append((Words.t("\"%s\" was damaged. The analyser's version is back, without the fixes made to it.") if t["original"]
				else Words.t("\"%s\" was damaged. Its chart is back as it was saved the time before.") if t["back"]
				else Words.t("\"%s\" can't be opened any more: its chart is damaged. Please import it again.")) % t["song"])
			continue
		var what: String = {"scores.json": Words.t("Your scores"), "settings.json": Words.t("Your settings"),
			"achievements.json": Words.t("Your achievements"), "setlists.json": Words.t("Your setlists")}.get(t["file"], t["file"])
		if t["back"]:
			out.append(Words.t("%s: the file was damaged. The copy from just before is back, so at most the latest change is missing.") % what)
		else:
			out.append(Words.t("%s: the file is damaged and can't be read. It's kept as %s, and a new one is begun.") % [what, t["kept"]])
	return "\n\n".join(out)


func _build_overlay() -> void:
	_overlay = CanvasLayer.new()
	_overlay.layer = 50
	add_child(_overlay)
	var bottom := VBoxContainer.new()
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	bottom.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.offset_left = -480
	bottom.offset_right = -20
	bottom.offset_top = -20
	bottom.offset_bottom = -20
	bottom.alignment = BoxContainer.ALIGNMENT_END
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom.add_theme_constant_override("separation", 8)
	_overlay.add_child(bottom)
	_toast = PanelContainer.new()
	_toast_label = UI.label("", 16, D.TEXT, true, true)
	_toast_label.accessibility_live = AccessibilityServer.LIVE_POLITE  # a screen reader says what comes up here
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(_toast_label)
	_undo_button = UI.button(tr("Undo"), undo_last, false, Vector2(90, 40))
	_undo_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_undo_button.visible = false
	line.add_child(_undo_button)  # (the one thing in a message that takes a click)
	_toast.add_child(UI.margin(line, 14))
	_toast.visible = false
	_toast.add_theme_stylebox_override("panel", UI._glow(UI._style(Color(D.SURFACE_HI, 0.96), 12, Color(D.ACCENT, 0.8), 1),
		Color(0, 0, 0, 0.5), 18))
	# Messages show at the top, and clicks go through them: they come just as results and menus
	# do, and must never cover or block a button.
	var top := VBoxContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	top.grow_horizontal = Control.GROW_DIRECTION_BOTH
	top.offset_left = -260
	top.offset_right = 260
	top.offset_top = 12
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.theme = theme
	_themed.append(top)
	for part in [_toast, _toast.get_child(0), _toast_label]:
		part.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_undo_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_child(_toast)
	_overlay.add_child(top)
	_import_panel = PanelContainer.new()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	_import_label = UI.label("", 14, D.TEXT, true, true)
	_import_bar = ProgressBar.new()
	_import_bar.accessibility_name = tr("Progress")
	_import_bar.max_value = 1.0
	_import_bar.show_percentage = false
	_import_bar.custom_minimum_size = Vector2(0, 10)
	box.add_child(_import_label)
	box.add_child(_import_bar)
	_import_panel.add_child(UI.margin(box, 12))
	_import_panel.visible = false
	bottom.add_child(_import_panel)
	bottom.theme = theme  # a CanvasLayer breaks theme inheritance, so pass it on
	_themed.append(bottom)


func _keep_window_place() -> void:
	## Where the window is, to open there next time (computers only; not full screen).
	if not _places_window():
		return
	var mode := DisplayServer.window_get_mode()
	if mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_MINIMIZED:
		return
	var at := DisplayServer.window_get_position()
	var size := DisplayServer.window_get_size()
	if mode == DisplayServer.WINDOW_MODE_MAXIMIZED:  # the size it had before, for when it's made smaller again
		var was: Array = settings.data["window_place"]
		settings.data["window_place"] = was.slice(0, 4) + [1] if was.size() == 5 else \
			[at.x + size.x / 8, at.y + size.y / 8, size.x * 3 / 4, size.y * 3 / 4, 1]
		return
	settings.data["window_place"] = [at.x, at.y, size.x, size.y, 0]


func _places_window() -> bool:
	return screenshot_dir.is_empty() and DisplayServer.get_name() != "headless" and not OS.get_name() in ["Android", "iOS", "Web"]


static func place_fits(place: Array, screens: Array) -> bool:
	## Whether a kept window place is still on a screen (one may have been unplugged since): most of its title bar.
	if place.size() != 5 or place[2] < 320 or place[3] < 200:
		return false
	var bar := Rect2(place[0], place[1], place[2], 40)
	for screen in screens:
		var r: Rect2 = screen
		if r.intersection(bar).get_area() >= 0.5 * bar.get_area():
			return true
	return false


static func on_screen(place: Array, screens: Array) -> Rect2:
	## The kept place, no larger than the screen most of its title bar is on, and moved onto that screen whole (a larger
	## screen may have been unplugged since).
	var bar := Rect2(place[0], place[1], place[2], 40)
	var best: Rect2 = screens[0]
	for screen in screens:
		var r: Rect2 = screen
		if r.intersection(bar).get_area() > best.intersection(bar).get_area():
			best = r
	var size := Vector2(minf(place[2], best.size.x), minf(place[3], best.size.y))
	var at := Vector2(clampf(place[0], best.position.x, best.end.x - size.x), clampf(place[1], best.position.y, best.end.y - size.y))
	return Rect2(at, size)


func _put_window_back() -> void:
	## Where it was last time (once, at the start).
	var place: Array = settings.data["window_place"]
	if not _places_window() or settings.data["fullscreen"]:
		return
	var screens := range(DisplayServer.get_screen_count()).map(func(i): return Rect2(DisplayServer.screen_get_usable_rect(i)))
	if not place_fits(place, screens):
		return
	var rect := on_screen(place, screens)
	DisplayServer.window_set_size(Vector2i(rect.size))
	DisplayServer.window_set_position(Vector2i(rect.position))
	if int(place[4]) == 1:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED] and settings and settings.data["pause_away"] \
			and current and current.has_method("pause_away"):
		current.call("pause_away")  # another window in front, or a phone call: the song waits
	if what in [NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_PAUSED]:  # (a phone may end a paused game any time)
		keep_all()
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and current:  # Android's Back; on the menu it leaves the game, as it does on a phone
		if current.get_script() and current.get_script().resource_path == "res://scripts/screens/menu.gd":
			keep_all()
			get_tree().quit()
		else:
			_go_back()


func keep_all() -> void:
	## Before the game closes (or a phone may close it): settings, the window's place, scores, an editor's draft.
	_keep_window_place()
	settings.save()
	scores.write_now()
	if current and current.has_method("keep_draft"):
		current.call("keep_draft")


# ---- screenshots ---------------------------------------------------------------------------

func _capture(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png(screenshot_dir.path_join(name + ".png"))
	print("wrote ", name)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _screenshots() -> void:
	DirAccess.make_dir_recursive_absolute(screenshot_dir)
	show_menu()
	await _frames(4)
	await _capture("01-menu")
	show_library()
	await _frames(4)
	await _capture("02-library")
	show_settings()
	await _frames(4)
	await _capture("03-settings")
	var kit_editor := show_kit_editor()
	await _frames(4)
	kit_editor.call("move", "ride", Vector2(0.9, 0.3))
	await _frames(3)
	await _capture("03b-kit-layout")
	kit_editor.call("_back")
	await _frames(2)
	var welcome: Variant = load(WelcomeScreen).new()
	_show(welcome)
	await _frames(4)
	await _capture("04-welcome-instrument")
	settings.data["play_as"] = "drums"
	welcome.call("_go", 1)
	await _frames(4)
	await _capture("05-welcome-connect")
	settings.data["play_as"] = "keys"
	welcome.call("_go", 1)
	await _frames(4)
	await _capture("06-welcome-connect-keys")
	welcome.call("_go", 2)
	await _frames(4)
	await _capture("07-welcome-song")
	show_library()
	_on_import_progress("My Song.flac", 0.6, "Detecting key and chords", 2)
	notify(tr_n("Importing %d song. Keep playing while it works.", "Importing %d songs. Keep playing while it works.", 3) % 3)
	await _frames(4)
	await _capture("08-library-importing")
	_import_panel.visible = false
	_toast.visible = false
	var demo := Songs.load_song("res://songs/demo", "builtin")
	var hint: Control = show_play(demo, "drums")
	await _frames(2)
	hint.call("freeze_at", 0.5)
	hint.call("_show_hint")
	await _frames(3)
	await _capture("09-play-first-time-hint")
	var n := 10
	var play: Control
	for cfg in [["drums", "names", "fan"], ["drums", "diagram", "fan"], ["keys", "diagram", "fan"],
			["guitar", "names", "fan"], ["guitar", "diagram", "fan"], ["bass", "diagram", "fan"],
			["pads", "diagram", "fan"], ["drums", "diagram", "lanes"], ["drums", "diagram", "kit"],
			["vocals", "names", "fan"]]:
		show_menu()  # leaving a play screen saves its view to Settings: leave it before choosing the next one
		await _frames(1)
		settings.data["mode"] = cfg[1]
		settings.data["drum_style"] = cfg[2]
		settings.data["key_labels"] = cfg[0] == "keys"
		settings.data["difficulty"] = 3
		play = show_play(demo, cfg[0])
		await _frames(2)
		play.call("freeze_at", 12.3)
		if cfg[0] == "vocals":
			play.call("pretend_voice", 12.3)
		await _frames(3)
		await _capture("%02d-play-%s-%s%s" % [n, cfg[0], cfg[1], "-" + cfg[2] if cfg[0] == "drums" else ""])
		n += 1
	play.call("toggle_pause")
	await _frames(3)
	await _capture("%02d-pause" % n)
	await _lesson_screenshots(n + 1)
	await _controller_screenshots(demo)
	get_tree().quit()


func _controller_screenshots(demo: Dictionary) -> void:
	ControllersScript.pretend = {900: "Guitar controller", 901: "Drum kit controller"}
	var setup: Control = show_controller_setup()
	await _frames(3)
	await _capture("60-controllers")
	setup.begin(900, "guitar")
	setup._map = {"green": "b0", "red": "b1"}
	setup.step = 2
	setup._ask()
	await _frames(3)
	await _capture("61-controllers-step")
	setup._map = {"green": "b0", "red": "b1", "yellow": "b2", "blue": "b3", "orange": "b4", "up": "b5", "down": "b6"}
	setup._done()
	setup._show_lit("red", true)
	await _frames(3)
	await _capture("62-controllers-try")
	setup._songs_on_buttons(true)
	for cfg in [[2, false], [4, true]]:
		show_menu()
		await _frames(1)
		settings.data["difficulty"] = cfg[0]
		D.colour_blind = cfg[1]
		var play: Control = show_play(demo, "guitar")
		await _frames(2)
		for b in [0, 2] if cfg[1] else []:
			controllers.take_button(900, b, true, 1000)
		play.call("freeze_at", 12.3)
		await _frames(3)
		await _capture("63-buttons-%d" % cfg[0])
	D.colour_blind = settings.data["colour_blind"]
	show_library("demo")
	await _frames(4)
	await _capture("64-library-buttons")
	show_menu()
	setup = null
	settings.data["controllers"] = {}
	for own in Instruments.OWN_DEFAULT:
		settings.data["own_instrument"][own] = Instruments.OWN_DEFAULT[own]
	Instruments.own_kind = Instruments.OWN_DEFAULT.duplicate()
	ControllersScript.pretend = {}
	await _frames(1)


func _lesson_screenshots(n: int) -> void:
	## Tutorials, plus an end-to-end check of the lesson flow (printed as "lesson check").
	show_lessons("keys")
	await _frames(4)
	await _capture("%02d-tutorials" % n)
	var keys_lesson: Dictionary = load(Lessons).tutorials()["keys"][0]
	var end: float = Songs.duration(keys_lesson["song"])
	settings.data["mode"] = "diagram"
	var lp: Control = show_play(keys_lesson["song"], "keys", keys_lesson)
	await _frames(2)
	lp.call("freeze_at", 9.0)
	await _frames(3)
	await _capture("%02d-lesson-step" % (n + 1))
	lp.call("freeze_at", end + 0.5)  # every note played
	lp.guide.finish_pass(0.0, end)
	print("lesson check: step 1 passed = %s, wait mode = %s" % [lp.guide.passed, lp.get("judge").wait_mode])
	await _frames(3)
	await _capture("%02d-lesson-step-passed" % (n + 2))
	lp.guide.next_step()
	print("lesson check: step 2 = %d, trainer = %s, speed = %.2f" % [lp.guide.index, lp.get("trainer"),
		transport.speed])
	lp.call("freeze_at", end + 0.5)
	lp.guide.finish_pass(0.0, end)
	print("lesson check: clean pass at 75%% -> speed %.2f, passed = %s" % [transport.speed, lp.guide.passed])
	lp.guide.next_step()
	await _frames(3)
	print("lesson check: finished = %s" % settings.data["lessons_done"].get("keys-c", false))
	await _capture("%02d-lesson-complete" % (n + 3))
	var tune: Dictionary = load(Lessons).tutorials()["guitar"][0]
	var tp: Control = show_play(tune["song"], "guitar", tune)
	await _frames(3)
	var tuner := tp.find_child("Tuner", true, false)
	print("lesson check: tuning step shows a tuner = %s" % (tuner != null))
	if tuner:
		tuner.set("preview_midi", 44.8)
	await _frames(3)
	await _capture("%02d-lesson-tune" % (n + 4))
	var demo := Songs.load_song("res://songs/demo", "builtin")
	var probe: Array = load(Targets).build(demo, "guitar", 2)["targets"]
	show_play(demo, "guitar", load(Lessons).learn_song(demo, "guitar", probe))
	await _frames(4)
	await _capture("%02d-learn-this-song" % (n + 5))
	var rock: Dictionary = load(Lessons).tutorials()["drums"][2]
	settings.data["drum_style"] = "fan"
	var dp: Control = show_play(rock["song"], "drums", rock)
	await _frames(2)
	dp.call("freeze_at", 7.0)
	await _frames(3)
	await _capture("%02d-lesson-drums" % (n + 6))
	show_editor(demo, "guitar", 12.3)
	await _frames(5)
	await _capture("%02d-chart-editor" % (n + 7))
	var pad_song := Songs.load_song(OS.get_environment("RIFFLINE_PAD_SONG"), "library")
	if not pad_song.is_empty() and pad_song["chart"].has("pads"):
		for level in [2, 4]:
			settings.data["difficulty"] = level
			var pp: Control = show_play(pad_song, "pads")
			await _frames(2)
			pp.call("freeze_at", 12.35)
			await _frames(3)
			await _capture("%02d-pads-level%d" % [n + 8 + level / 2, level])
	# The keys part on the pads, and parts on the player's own instruments.
	settings.data["difficulty"] = 3
	settings.data["pads_layout"] = "melodic"
	settings.data["mode"] = "diagram"
	var mp: Control = show_play(demo, "pads")
	await _frames(2)
	mp.call("freeze_at", 12.3)
	await _frames(3)
	await _capture("50-pads-melodic")
	settings.data["pads_layout"] = "kit"
	for own in [["guitar", "7"], ["guitar", "ukulele"], ["bass", "5"]]:
		show_menu()
		await _frames(1)
		settings.data["mode"] = "diagram"
		settings.data["own_instrument"][own[0]] = own[1]
		Instruments.own_kind = settings.data["own_instrument"].duplicate()
		var op: Control = show_play(demo, own[0])
		await _frames(2)
		op.call("freeze_at", 12.3)
		await _frames(3)
		await _capture("51-own-%s-%s" % own)
		settings.data["own_instrument"][own[0]] = Instruments.OWN_DEFAULT[own[0]]
	Instruments.own_kind = Instruments.OWN_DEFAULT.duplicate()
	show_menu()
	await _frames(1)
	settings.data["play_as"] = "pads"
	show_library()
	await _frames(4)
	await _capture("52-library-pads-choice")
	settings.data["play_as"] = "drums"
	# Achievements (a few earned), the Wi-Fi windows, and techniques on a bass line.
	for id in ["FIRST_SONG", "FULL_COMBO", "STREAK_100", "FIRST_LESSON", "TUNED"]:
		achievements.unlock(id)
	show_achievements()
	await _frames(4)
	await _capture("53-achievements")
	show_library()
	await _frames(3)
	for script in [preload("res://scripts/screens/send_songs.gd"), preload("res://scripts/screens/get_songs.gd")]:
		var window: AcceptDialog = script.new()
		window.set("main", self)
		add_child(window)
		window.popup_centered()
		await _frames(6)
		await _capture("54-send-to-phone" if script.resource_path.ends_with("send_songs.gd") else "55-get-songs")
		window.queue_free()
		await _frames(1)
	var legato := demo.duplicate(true)
	var bass_notes: Array = legato["chart"]["tracks"]["bass"]["notes"]
	for i in range(1, bass_notes.size()):
		var step := int(bass_notes[i]["midi"]) - int(bass_notes[i - 1]["midi"])
		if step != 0:
			bass_notes[i]["tech"] = "slide" if absi(step) >= 5 else ("hammer" if step > 0 else "pull")
	for note in bass_notes:  # one bend in view, a little after the slide
		if float(note["t"]) > 15.0 and not note.has("tech"):
			note["tech"] = "bend"
			note["bend"] = 2.0
			break
	show_menu()
	await _frames(1)
	settings.data["mode"] = "names"
	var bp: Control = show_play(legato, "bass")
	await _frames(2)
	bp.call("freeze_at", 13.6)
	await _frames(3)
	await _capture("56-bass-techniques")
