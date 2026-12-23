## Stands in for the native RifflineMidi plugin (plugins/android, plugins/apple)
## with exactly the same signals and method, to test the game's side of the contract.
extends Object

signal note_on(midi: int, velocity: int)
signal note_off(midi: int)
signal note_from(midi: int, velocity: int, channel: int, device: String)  ## (tests: note_on as Android's plugin has it)
signal devices_changed


var sent: Array = []  ## [match, bytes] for each send_to()


func get_devices() -> PackedStringArray:
	return PackedStringArray(["GO:KEYS", "Nitro Max"])


func send_to(match: String, data: PackedByteArray) -> bool:
	sent.append([match, data])
	return true
