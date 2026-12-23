## Lights a Launchpad's pads. Godot reads MIDI but can't send it, so messages go
## through the analysis engine's MIDI output bridge (`riffline midi-out`) on desktop,
## and through the phone MIDI plugin's send_to() on iPhone, iPad and Android.
##
## Launchpad Mini MK3, X and Pro MK3 are switched to Programmer mode and get full RGB
## colours (Novation's documented SysEx "LED lighting" message, type 3); other
## Launchpads get the nearest colour from the standard palette by note-on velocity.
## Only pads whose colour changed are sent, at most 30 times a second.
extends Node

const Instruments := preload("res://scripts/instruments.gd")
const InputHub := preload("res://scripts/input_hub.gd")

## Approximate colours of the Launchpad palette entries used for older models.
const PALETTE := {0: Color(0, 0, 0), 3: Color(1, 1, 1), 5: Color(1, 0, 0), 9: Color(1, 0.5, 0), 13: Color(1, 1, 0),
	21: Color(0, 1, 0), 37: Color(0, 1, 1), 45: Color(0, 0.3, 1), 53: Color(0.6, 0, 1), 57: Color(1, 0, 0.6)}

var protocol := ""  ## "mk3", "palette", or "" (off)
var device_byte := 0x0D
var programmer := false
var _stdio: FileAccess
var _pid := -1
var _plugin: Object  ## phones: the RifflineMidi plugin sends instead of the bridge
var _match := ""
var _there := false  ## a Launchpad was connected when last looked
var _last: Array = []
var _last_send := 0


static func detect(input_names: PackedStringArray) -> Dictionary:
	## Which Launchpad (if any) is connected, from its MIDI port names.
	for name in input_names:
		var l := name.to_lower()
		if "lpminimk3" in l or "launchpad mini mk3" in l:
			return {"protocol": "mk3", "device": 0x0D, "match": "LPMiniMK3|Launchpad Mini MK3"}
		if "lpx" in l or "launchpad x" in l:
			return {"protocol": "mk3", "device": 0x0C, "match": "LPX|Launchpad X"}
		if "lppromk3" in l or "launchpad pro mk3" in l:
			return {"protocol": "mk3", "device": 0x0E, "match": "LPProMK3|Launchpad Pro MK3"}
	for name in input_names:
		if "launchpad" in name.to_lower():
			return {"protocol": "palette", "device": 0, "match": "Launchpad"}
	return {}


func active() -> bool:
	return _stdio != null or _plugin != null


func start(engine: Array, input_names: PackedStringArray, plugin: Object = null) -> bool:
	stop()
	var kind := detect(input_names)
	_there = not kind.is_empty()
	if kind.is_empty():
		return false
	if plugin != null and InputHub.offers(plugin, "send_to"):
		_plugin = plugin
		_match = kind["match"]
	elif engine.is_empty() or not OS.has_feature("pc"):
		return false
	else:
		var pipe := OS.execute_with_pipe(engine[0], PackedStringArray(engine.slice(1) + ["midi-out"]), false)
		if pipe.is_empty():
			return false
		_pid = pipe["pid"]
		_stdio = pipe["stdio"]
		_line("open " + kind["match"])
	protocol = kind["protocol"]
	device_byte = kind["device"]
	if protocol == "mk3":
		_sysex([0x0E, 0x01])  # Programmer mode: pads send 11..88 and take RGB
		programmer = true
	_last = []
	return true


func follow(engine: Array, input_names: PackedStringArray, plugin: Object = null) -> void:
	## Call when a device came or went. A Launchpad that's plugged in again has forgotten its lights and that its pads
	## should send Programmer notes.
	var there := not detect(input_names).is_empty()
	if there and not _there:
		start(engine, input_names, plugin)
	elif not there:
		stop()
	_there = there


func cell_for_note(midi: int) -> Vector2i:
	## The pad a note came from: Programmer layout while lit, else the Drum layout.
	return Instruments.programmer_cell(midi) if programmer else Instruments.launchpad_pad(midi)


static func level(x: float) -> int:
	## LED brightness 0..127 with a gamma curve, so fades look even to the eye.
	return clampi(int(pow(clampf(x, 0.0, 1.0), 1.8) * 127.0 + 0.5), 0, 127)


static func nearest_palette(c: Color) -> int:
	if maxf(c.r, maxf(c.g, c.b)) < 0.08:
		return 0
	var best := 3
	var best_d := INF
	var unit := c / maxf(c.r, maxf(c.g, c.b))
	for index in PALETTE:
		var p: Color = PALETTE[index]
		var d := Vector3(unit.r - p.r, unit.g - p.g, unit.b - p.b).length_squared()
		if index != 0 and d < best_d:
			best = index
			best_d = d
	return best


static func rgb_message(device: int, changes: Array) -> PackedByteArray:
	## One SysEx "LED lighting" message for [[cell, Vector3i(r, g, b)], ...] (Programmer indices).
	var data := PackedByteArray([0xF0, 0x00, 0x20, 0x29, 0x02, device, 0x03])
	for ch in changes:
		var cell: Vector2i = ch[0]
		var rgb: Vector3i = ch[1]
		data.append_array([0x03, (cell.y + 1) * 10 + cell.x + 1, rgb.x, rgb.y, rgb.z])
	data.append(0xF7)
	return data


func show(grid: Array) -> void:
	## Send the grid (row-major from the bottom, 64 Colors) to the pads.
	if not active() or Time.get_ticks_msec() - _last_send < 33:
		return
	if _last.size() != grid.size():
		_last.resize(grid.size())
	var changes := []
	for i in grid.size():
		var c: Color = grid[i]
		var v := Vector3i(level(c.r), level(c.g), level(c.b))
		if _last[i] != v:
			changes.append([Vector2i(i % 8, i / 8), v])
			_last[i] = v
	if changes.is_empty():
		return
	_last_send = Time.get_ticks_msec()
	if protocol == "mk3":
		_bytes(rgb_message(device_byte, changes))
	else:
		for ch in changes:
			var rgb: Vector3i = ch[1]
			var c := Color(rgb.x / 127.0, rgb.y / 127.0, rgb.z / 127.0)
			_bytes(PackedByteArray([0x90, Instruments.drum_layout_note(ch[0]), nearest_palette(c)]))


func stop() -> void:
	if not active():
		return
	var dark := []
	for i in 64:
		dark.append(Color.BLACK)
	_last_send = 0
	show(dark)
	if protocol == "mk3":
		_sysex([0x0E, 0x00])  # back to Live mode
	_line("quit")
	_stdio = null
	_plugin = null
	programmer = false
	protocol = ""


func _sysex(body: Array) -> void:
	var data := PackedByteArray([0xF0, 0x00, 0x20, 0x29, 0x02, device_byte])
	data.append_array(PackedByteArray(body))
	data.append(0xF7)
	_bytes(data)


func _bytes(data: PackedByteArray) -> void:
	if _plugin != null:
		_plugin.call("send_to", _match, data)
		return
	var hex := []
	for b in data:
		hex.append("%02x" % b)
	_line("send " + " ".join(hex))


func _line(text: String) -> void:
	if _stdio:
		_stdio.store_string(text + "\n")
		_stdio.flush()


func _exit_tree() -> void:
	stop()
