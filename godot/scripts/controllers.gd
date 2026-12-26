## Guitars and drum kits that are game controllers: the plastic ones for music games, or a real pad's adapter.
##
## No two of them say the same thing for the same button, so nothing is assumed: the player shows the game each part once
## (screens/controller_setup.gd) and what the controller sent is kept in the settings, by the controller's own id:
##   {"name": "...", "kind": "guitar" | "drums", "map": {"green": "b0", "down": "b12", "crash": "b3+b10", "kick": "a5>0.50"}}
## b3: button 3 is down; a5>0.50 or a5<-0.40: axis 5 is past that point; +: together (a cymbal often sends its pad's
## button and one more). Drums go on as MIDI notes (input_hub.gd), so everything a MIDI kit can do works with them.
extends Node

signal button(id: String, down: bool, time_usec: int)  ## a guitar: a FRETS or STRUMS part
signal connected_changed

const FRETS := ["green", "red", "yellow", "blue", "orange"]
const STRUMS := ["up", "down"]
const DRUMS := ["snare", "kick", "hihat", "tom1", "tom2", "tom3", "crash", "ride", "kick2"]
## A kit without this piece: what's hit instead.
const STAND_INS := {"hihat": "tom1", "ride": "tom2", "crash": "tom3", "tom1": "hihat", "tom2": "ride", "tom3": "crash"}
const TOGETHER := 0.08  ## while learning: seconds in which everything one hit sends has come

var hub: Node  ## input_hub.gd
var known := {}  ## the settings' "controllers"
var drum_map := {}  ## the settings' "drum_map": what a drum is called in MIDI
var _down := {}  ## device -> {code: true} of what's pressed now
var _rest := {}  ## device -> {axis: where it was when it was first heard of}
var _axes := {}  ## device -> {axis: value}
var _fresh := {}  ## device -> codes pressed since the last flush, with the time of the first
var _parts_down := {}  ## device -> {part: true}, a guitar's
var _learner := Callable()
var _learning := {}  ## {"device", "codes", "until"} while the parts of one hit come in


func _ready() -> void:
	Input.joy_connection_changed.connect(func(device: int, _on: bool):
		for kept in [_down, _rest, _axes, _fresh, _parts_down]:
			kept.erase(device)
		connected_changed.emit())


static func id_of(device: int) -> String:
	var guid := Input.get_joy_guid(device)
	return guid if guid != "" else Input.get_joy_name(device)


func connected() -> Array:
	## [{"device", "id", "name", "kind" ("" when it hasn't been set up)}] of the controllers plugged in.
	return Input.get_connected_joypads().map(func(device):
		var id := id_of(device)
		return {"device": device, "id": id, "name": Input.get_joy_name(device), "kind": str(known.get(id, {}).get("kind", ""))})


func has(kind: String) -> bool:
	return connected().any(func(c): return c["kind"] == kind)


func plays(device: int) -> bool:
	## Whether this controller has been set up as an instrument.
	return known.has(id_of(device))


func learn(callback: Callable) -> void:
	## The next thing pressed on any controller goes to `callback(device, code)` instead of the game.
	_learner = callback
	_learning = {}


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton:
		take_button(event.device, event.button_index, event.pressed, Time.get_ticks_usec())
	elif event is InputEventJoypadMotion:
		take_axis(event.device, event.axis, event.axis_value, Time.get_ticks_usec())


func take_button(device: int, index: int, pressed: bool, usec: int) -> void:
	_change(device, "b%d" % index, pressed, usec)


func take_axis(device: int, axis: int, value: float, usec: int) -> void:
	var rest: Dictionary = _rest.get_or_add(device, {})
	if not rest.has(axis):  # (a whammy bar rests at one end, not in the middle)
		rest[axis] = value if absf(value) < 0.2 or absf(value) > 0.8 or _learner.is_valid() else 0.0
	_axes.get_or_add(device, {})[axis] = value
	if _learner.is_valid():
		var moved: float = value - float(rest[axis])
		if absf(moved) >= 0.5:
			_change(device, "a%d%s%.2f" % [axis, ">" if moved > 0.0 else "<", float(rest[axis]) + moved / 2.0], true, usec)
		return
	for code in _codes_of(device):
		if code.begins_with("a") and axis_of(code) == axis:
			_change(device, code, _past(code, value), usec)


static func axis_of(code: String) -> int:
	return int(code.trim_prefix("a").split(">")[0].split("<")[0])


static func _past(code: String, value: float) -> bool:
	return value > float(code.get_slice(">", 1)) if code.contains(">") else value < float(code.get_slice("<", 1))


static func is_code(code: String) -> bool:
	## Whether a saved code makes sense.
	return code != "" and Array(code.split("+")).all(func(c): return RegEx.create_from_string("^(b\\d{1,3}|a\\d{1,2}[<>]-?\\d\\.\\d\\d)$").search(c) != null)


func _codes_of(device: int) -> Array:
	var out := {}
	for code in known.get(id_of(device), {}).get("map", {}).values():
		for c in str(code).split("+"):
			out[c] = true
	return out.keys()


func _change(device: int, code: String, pressed: bool, usec: int) -> void:
	var down: Dictionary = _down.get_or_add(device, {})
	if down.has(code) == pressed:
		return
	if not pressed:
		down.erase(code)
		_frets(device, usec)
		return
	down[code] = true
	if _learner.is_valid():
		if _learning.is_empty():
			_learning = {"device": device, "codes": [], "until": usec + int(TOGETHER * 1e6)}
		if _learning["device"] == device and not _same_axis(_learning["codes"], code):
			_learning["codes"].append(code)
		return
	if kind_of(device) == "drums":
		_fresh.get_or_add(device, {"codes": [], "usec": usec})["codes"].append(code)
	else:
		_frets(device, usec)


static func _same_axis(codes: Array, code: String) -> bool:
	return code.begins_with("a") and codes.any(func(c): return c.begins_with("a") and axis_of(c) == axis_of(code))


func kind_of(device: int) -> String:
	return str(known.get(id_of(device), {}).get("kind", ""))


func _process(_delta: float) -> void:
	flush(Time.get_ticks_usec())


func flush(usec: int) -> void:
	## What one hit sends comes in several events, but in the same moment: only now is it clear which drum it was.
	if not _learning.is_empty() and usec >= int(_learning["until"]):
		var codes: Array = _learning["codes"]
		var device: int = _learning["device"]
		var learner := _learner
		learn(Callable())
		_down.erase(device)
		codes.sort()
		if learner.is_valid():
			learner.call(device, "+".join(codes))
	for device in _fresh:
		var map: Dictionary = known.get(id_of(device), {}).get("map", {})
		for piece in pieces_hit(map, _down.get(device, {}), _fresh[device]["codes"]):
			_hit(piece, _fresh[device]["usec"])
	_fresh.clear()


static func pieces_hit(map: Dictionary, down: Dictionary, fresh: Array) -> Array:
	## Which drums a set of buttons means: as few as explain the most of them. (Two pads hit at once share what says
	## "a pad"; a cymbal and a pad of the same colour share the colour.)
	var could := []
	for piece in map:
		var codes: PackedStringArray = str(map[piece]).split("+")
		if Array(codes).all(func(c): return down.has(c)) and Array(codes).any(func(c): return c in fresh):
			could.append([piece, codes])
	var best := []
	var best_score := 0.0
	for pick in 1 << mini(could.size(), 10):
		var chosen := []
		var covered := {}
		for i in mini(could.size(), 10):
			if pick & (1 << i):
				chosen.append(could[i][0])
				for c in could[i][1]:
					if c in fresh:
						covered[c] = true
		var score := covered.size() - 0.1 * chosen.size()
		if score > best_score:
			best_score = score
			best = chosen
	return best


func _hit(piece: String, usec: int) -> void:
	var lane := "kick" if piece == "kick2" else piece
	var notes: Array = drum_map.get(lane, [])
	if hub and not notes.is_empty():
		hub.play_at(int(notes[0]), 0.8, true, usec, "Controller")
		hub.play_at(int(notes[0]), 0.0, false, usec, "Controller")


func _frets(device: int, usec: int) -> void:
	## A guitar: which frets are held and which way it's strummed, after something changed.
	if kind_of(device) != "guitar":
		return
	var map: Dictionary = known[id_of(device)]["map"]
	var down: Dictionary = _down.get(device, {})
	var was: Dictionary = _parts_down.get_or_add(device, {})
	for part in FRETS + STRUMS:  # frets first: pressed and strummed in the same moment counts as held
		if not map.has(part):
			continue
		var now := Array(str(map[part]).split("+")).all(func(c): return down.has(c))
		if now != was.has(part):
			if now:
				was[part] = true
			else:
				was.erase(part)
			button.emit(part, now, usec)


func held() -> Array:
	## The frets held now, on any guitar, the lowest first.
	return FRETS.filter(func(f): return _parts_down.values().any(func(parts): return parts.has(f)))


func stand_in(lane: String) -> String:
	## Drums: another lane a hit on this one may be meant for, on a kit that hasn't got it. "" when it has everything.
	var other: String = STAND_INS.get(lane, "")
	for id in known:
		if known[id].get("kind", "") == "drums" and other != "" and not known[id]["map"].has(other):
			return other
	return ""
