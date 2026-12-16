## Stands in for the native RifflineMidi plugin (plugins/android, plugins/apple)
## with exactly the same signals and method, to test the game's side of the contract.
extends Object

signal note_on(midi: int, velocity: int)
signal note_off(midi: int)
signal devices_changed


func get_devices() -> PackedStringArray:
	return PackedStringArray(["GO:KEYS", "Nitro Max"])
