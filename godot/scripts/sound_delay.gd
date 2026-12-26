## How late sound is: from the game to the player's ears, and from a microphone to the game.
##
## Godot knows on computers and on Android. On iPhone and iPad it says 0, so there the system is asked, through the
## RifflineMidi plugin (plugins/apple): some 20 ms for the speaker, and far more for Bluetooth headphones.
extends RefCounted

const ASK_EVERY := 500  ## ms: headphones come and go while the game runs
const MOST := 1.0  ## seconds: nothing sensible is later than this

static var _asked_at := -ASK_EVERY
static var _out := 0.0
static var _in := 0.0


static func output() -> float:
	## Seconds until what's mixed now is heard.
	if OS.get_name() != "iOS":
		return AudioServer.get_output_latency()
	_ask()
	return _out


static func input() -> float:
	## Seconds ago that what comes in now was played or sung. (Elsewhere Godot tells only the way out: about the same.)
	if OS.get_name() != "iOS":
		return AudioServer.get_output_latency()
	_ask()
	return _in


static func _ask() -> void:
	var now := Time.get_ticks_msec()
	if now - _asked_at < ASK_EVERY:
		return
	_asked_at = now
	var plugin: Object = Engine.get_singleton("RifflineMidi") if Engine.has_singleton("RifflineMidi") else null
	if plugin == null or not plugin.has_method("get_output_delay"):
		_out = AudioServer.get_output_latency()
		_in = _out
		return
	_out = clampf(plugin.call("get_output_delay"), 0.0, MOST)
	_in = clampf(plugin.call("get_input_delay"), 0.0, MOST)
