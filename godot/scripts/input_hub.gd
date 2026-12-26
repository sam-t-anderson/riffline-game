## Note input from every source, as one stream of note events.
##
## * Desktop and web: Godot's MIDI input (GO:KEYS, Nitro Max, Launchpad, MIDI
##   guitars are all USB class-compliant).
## * iPhone/iPad and Android: Godot has no MIDI there, so the native plugin
##   "RifflineMidi" (plugins/apple: CoreMIDI, plugins/android: android.media.midi)
##   is used when present. Its contract:
##     signal note_on(midi: int, velocity: int, channel: int, device: String)   velocity 1..127, channel 1..16
##     signal note_off(midi: int, channel: int, device: String)
##   (channel and device: Android's only, for band mode; CoreMIDI's half doesn't tell them yet)
##     signal devices_changed                     optional
##     func get_devices() -> PackedStringArray    optional
## * The computer keyboard, for trying the game without an instrument.
## * Touch: tapping a drum or key on screen (see play.gd).
extends Node

signal note(midi: int, velocity: float, on: bool, time_usec: int, source: String)
signal pedal(down: bool, time_usec: int)  ## a keyboard's sustain pedal (not through the phone plugin)
signal devices_changed

const PIANO_KEYS := {KEY_A: 0, KEY_W: 1, KEY_S: 2, KEY_E: 3, KEY_D: 4, KEY_F: 5, KEY_T: 6, KEY_G: 7,
	KEY_Y: 8, KEY_H: 9, KEY_U: 10, KEY_J: 11, KEY_K: 12, KEY_O: 13, KEY_L: 14, KEY_P: 15, KEY_SEMICOLON: 16}
const SUSTAIN := 64  ## the pedal's controller number
const DRUM_KEYS := {KEY_SPACE: 36, KEY_F: 38, KEY_J: 42, KEY_G: 48, KEY_H: 45, KEY_V: 43, KEY_K: 49, KEY_L: 51}

var keyboard_enabled := false
var keyboard_mode := "keys"  ## "keys" | "drums"
var octave := 4
var native_midi := false
var plugin_midi := false
var _learner := Callable()
var _plugin: Object
## Desktop: Godot reads the MIDI device list only when inputs are opened, so a refresh means
## reopening. It happens every REFRESH_EVERY seconds, and only after QUIET seconds without a
## note, so nothing being played is ever lost; a change in the list emits devices_changed.
const REFRESH_EVERY := 3.0
const QUIET := 1.5
var _known: PackedStringArray = PackedStringArray()
var _open := false
var _last_note_usec := 0
var _since_refresh := 0.0


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return  # tests and the test-play bot (which sends its notes directly)
	if OS.get_name() in ["Windows", "macOS", "Linux", "FreeBSD", "Web"]:
		native_midi = true
		refresh_devices()
	elif Engine.has_singleton("RifflineMidi"):
		# Only where Godot has no MIDI of its own, so notes never arrive twice.
		attach_plugin(Engine.get_singleton("RifflineMidi"))


func attach_plugin(plugin: Object) -> void:
	_plugin = plugin
	plugin.connect("note_on", _on_plugin_note_on)
	plugin.connect("note_off", _on_plugin_note_off)
	if plugin.has_signal("devices_changed"):
		plugin.connect("devices_changed", func(): devices_changed.emit())
	plugin_midi = true


static func offers(plugin: Object, method: String) -> bool:
	## Whether the phone plugin can do this. (On Android has_method() only knows Godot's own methods, not a plugin's;
	## the one that comes with the game has them all.)
	return OS.has_feature("android") or plugin.has_method(method)


func _on_plugin_note_on(midi: int, velocity: int, channel := 0, device := "") -> void:
	_emit(midi, velocity / 127.0, true, _source(channel, device))


func _on_plugin_note_off(midi: int, channel := 0, device := "") -> void:
	_emit(midi, 0.0, false, _source(channel, device))


static func _source(channel: int, device: String) -> String:
	return "MIDI|%s|%d" % [device, channel] if channel > 0 else "USB MIDI"


func tells_apart() -> bool:
	## Whether a note says which device and channel it came from.
	return not plugin_midi or OS.has_feature("mobile")


func devices() -> PackedStringArray:
	if native_midi:
		return OS.get_connected_midi_inputs()
	if plugin_midi and offers(_plugin, "get_devices"):
		return PackedStringArray(_plugin.call("get_devices"))
	return PackedStringArray()


func midi_plugin() -> Object:
	## The phone MIDI plugin, when there is one (it can also send: Launchpad lights).
	return _plugin


func midi_available() -> bool:
	return native_midi or plugin_midi


func learn_next(callback: Callable) -> void:
	## The next note-on goes to `callback(midi, source)` instead of the game.
	_learner = callback


func inject(midi: int, on: bool, source := "Touch") -> void:
	_emit(midi, 0.8 if on else 0.0, on, source)


func _emit(midi: int, velocity: float, on: bool, source: String) -> void:
	play_at(midi, velocity, on, Time.get_ticks_usec(), source)


func play_at(midi: int, velocity: float, on: bool, t: int, source: String) -> void:
	## A note played at `t` (usec): what a game controller sends is understood a moment after it came (controllers.gd).
	_last_note_usec = t
	if on and _learner.is_valid():
		var learner := _learner
		_learner = Callable()
		learner.call(midi, source)
		return
	note.emit(midi, velocity, on, t, source)


func _process(delta: float) -> void:
	if not native_midi:
		return
	_since_refresh += delta
	if _since_refresh < REFRESH_EVERY or (Time.get_ticks_usec() - _last_note_usec) < QUIET * 1e6:
		return
	_since_refresh = 0.0
	refresh_devices()


static func safe_to_open() -> bool:
	## Linux: Godot's MIDI crashes when it was started without sound (--audio-driver Dummy never loads ALSA, which it needs),
	## and where the system has no MIDI every try would only write errors to the terminal.
	if OS.get_name() != "Linux":
		return true
	return AudioServer.get_driver_name() != "Dummy" and DirAccess.dir_exists_absolute("/dev/snd") and "seq" in DirAccess.get_files_at("/dev/snd")


func refresh_devices() -> void:
	if not safe_to_open():
		return
	if _open:
		OS.close_midi_inputs()
	OS.open_midi_inputs()
	_open = true
	var now := OS.get_connected_midi_inputs()
	if now != _known:
		_known = now
		devices_changed.emit()


func _input(event: InputEvent) -> void:
	if event is InputEventMIDI:
		var e := event as InputEventMIDI
		if e.message == MIDI_MESSAGE_NOTE_ON or e.message == MIDI_MESSAGE_NOTE_OFF:
			var on := e.message == MIDI_MESSAGE_NOTE_ON and e.velocity > 0
			# "MIDI|device|channel": band mode sends each player's device (or channel) to them.
			var names := devices()
			var device: String = names[e.device] if e.device >= 0 and e.device < names.size() else ""
			_emit(e.pitch, e.velocity / 127.0, on, "MIDI|%s|%d" % [device, e.channel + 1])
		elif e.message == MIDI_MESSAGE_CONTROL_CHANGE and e.controller_number == SUSTAIN:
			_last_note_usec = Time.get_ticks_usec()
			pedal.emit(e.controller_value >= 64, _last_note_usec)
		return
	if keyboard_enabled and event is InputEventKey and not event.echo:
		var k := event as InputEventKey
		if handles_key(k.keycode) and not (k.pressed and (k.ctrl_pressed or k.alt_pressed or k.meta_pressed)):  # (Ctrl+Z and the
			# like are shortcuts; but a note let go of while Ctrl is down still ends)
			get_viewport().set_input_as_handled()
			if keyboard_mode == "keys" and k.keycode in [KEY_Z, KEY_X]:
				if k.pressed:
					octave = clampi(octave + (1 if k.keycode == KEY_X else -1), 1, 7)
				return
			var midi: int = 12 * (octave + 1) + PIANO_KEYS[k.keycode] if keyboard_mode == "keys" else DRUM_KEYS[k.keycode]
			_emit(midi, 0.8 if k.pressed else 0.0, k.pressed, "Computer keyboard")


func handles_key(keycode: int) -> bool:
	if not keyboard_enabled:
		return false
	if keyboard_mode == "keys":
		return PIANO_KEYS.has(keycode) or keycode in [KEY_Z, KEY_X]
	return DRUM_KEYS.has(keycode)
