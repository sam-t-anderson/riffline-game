## Volume per kind of sound, as audio buses: Music (the song, through the speed-change
## pitch fix), Click (metronomes and Tune), Effects (pad sounds, previews' fade aside).
## Settings "volume" holds linear levels for master, music, click and effects.
extends RefCounted

const BUSES := {"music": "Music", "click": "Click", "effects": "Effects"}


static func ensure_buses() -> void:
	for name in ["Click", "Effects"]:
		if AudioServer.get_bus_index(name) < 0:
			AudioServer.add_bus()
			var bus := AudioServer.bus_count - 1
			AudioServer.set_bus_name(bus, name)
			AudioServer.set_bus_send(bus, "Master")


static func apply(volume: Dictionary) -> void:
	ensure_buses()
	_set_level(0, float(volume.get("master", 1.0)))
	for key in BUSES:
		var bus := AudioServer.get_bus_index(BUSES[key])
		if bus >= 0:
			_set_level(bus, float(volume.get(key, 1.0)))


static func _set_level(bus: int, level: float) -> void:
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(level, 0.0001)))
	if bus != 0:  # the master's mute is left alone (screenshots and the test bot use it)
		AudioServer.set_bus_mute(bus, level <= 0.001)
