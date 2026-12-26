## Guitars and drum kits that are game controllers: the plastic ones for music games, or a real pad's adapter.
##
## No two of them say the same thing for the same button, so nothing is assumed: the player shows the game each part once
## (screens/controller_setup.gd) and what the controller sent is kept in the settings, by the controller's own id:
##   {"name": "...", "kind": "guitar" | "drums", "map": {"green": "b0", "down": "b12", "crash": "b3+b10", "kick": "a5>0.50"}}
## b3: button 3 is down; a5>0.50 or a5<-0.40: axis 5 is past that point; +: together (a cymbal often sends its pad's
## button and one more). Drums go on as MIDI notes (input_hub.gd), so everything a MIDI kit can do works with them.
extends Node

signal button(id: String, down: bool, time_usec: int, device: int)  ## a guitar's FRETS or STRUMS part, or "pause"
signal connected_changed

const FRETS := ["green", "red", "yellow", "blue", "orange"]
const STRUMS := ["up", "down"]
const DRUMS := ["snare", "kick", "hihat", "tom1", "tom2", "tom3", "crash", "ride", "kick2"]
const LIKELY := ["guitar", "drum", "raphnet", "santroller", "wusbmote"]  ## in the names of controllers that are probably one of those
const SOURCE := "Controller"  ## where a note comes from, for those who ask (input_hub.gd)
## A kit without this piece: what's hit instead.
const STAND_INS := {"hihat": "tom1", "ride": "tom2", "crash": "tom3", "tom1": "hihat", "tom2": "ride", "tom3": "crash"}
const PUSHED := 0.5  ## while learning: how far an axis moves when it's pressed...
const BACK := 0.25  ## ...and how near its place at rest it has to come before it can be the next part
const TOGETHER := 0.08  ## while learning: seconds in which everything one hit sends has come

var hub: Node  ## input_hub.gd
var settings: Object  ## settings.gd: read each time, since the player changes them
var known := {}:  ## the settings' "controllers"
	get:
		return settings.data["controllers"] if settings else known
var drum_map := {}:  ## the settings' "drum_map": what a drum is called in MIDI
	get:
		return settings.data["drum_map"] if settings else drum_map
var _down := {}  ## device -> {code: true} of what's pressed now
var _rest := {}  ## device -> {axis: where it was when it was first heard of}
var _axes := {}  ## device -> {axis: value}
var _fresh := {}  ## device -> codes pressed since the last flush, with the time of the first
static var _ids := {}  ## device -> [its model, what it's remembered by]
static var pretend := {}  ## device -> its name: controllers that are plugged in as far as the tests are concerned
var _parts_down := {}  ## device -> {part: true}, a guitar's (and a kit's pause button)
var _ends := {}  ## device -> {axis: [value, when]}: only heard of once, at one end
var _out := {}  ## device -> {axis: true}: still pressed from the part before, while learning
var _learner := Callable()
var _learning := {}  ## {"device", "codes", "until"} while the parts of one hit come in


func _ready() -> void:
	Input.joy_connection_changed.connect(func(device: int, _on: bool):
		for kept in [_down, _rest, _axes, _fresh, _parts_down, _out, _ends]:
			kept.erase(device)
		_ids.erase(device)
		connected_changed.emit())


static func id_of(device: int) -> String:
	## What a controller is remembered by: its make and model, and "#2" for a second one just like it. It keeps that for
	## as long as it's plugged in, whatever happens to the first.
	var model := _model(device)
	if _ids.has(device) and _ids[device][0] == model:
		return _ids[device][1]
	var taken := {}
	for other in _ids:
		if other != device and _ids[other][0] == model and (pretend.has(other) or other in Input.get_connected_joypads()):
			taken[_ids[other][1]] = true
	var id := model
	var n := 1
	while taken.has(id):
		n += 1
		id = "%s#%d" % [model, n]
	_ids[device] = [model, id]
	return id


static func _model(device: int) -> String:
	if pretend.has(device):
		return pretend[device]
	var guid := Input.get_joy_guid(device)
	return guid if guid != "" else Input.get_joy_name(device)


static func name_of(device: int) -> String:
	var name: String = pretend[device] if pretend.has(device) else Input.get_joy_name(device)
	var id := id_of(device)
	return name + (" (%s)" % id.get_slice("#", 1) if id != _model(device) else "")


func connected() -> Array:
	## [{"device", "id", "name", "kind" ("" when it hasn't been set up)}] of the controllers plugged in.
	return (Array(Input.get_connected_joypads()) + pretend.keys()).map(func(device):
		var id := id_of(device)
		return {"device": device, "id": id, "name": name_of(device), "kind": str(known.get(id, {}).get("kind", ""))})


func newcomer() -> String:
	## The name of a controller that sounds like an instrument and hasn't been set up, or "".
	for c in connected():
		var words: String = c["name"].to_lower()
		if c["kind"] == "" and LIKELY.any(func(w): return w in words):
			return c["name"]
	return ""


func has(kind: String) -> bool:
	return connected().any(func(c): return c["kind"] == kind)


func plays(device: int) -> bool:
	## Whether this controller has been set up as an instrument.
	return known.has(id_of(device))


func learn(callback: Callable) -> void:
	## The next thing pressed on any controller goes to `callback(device, code)` instead of the game.
	_learner = callback
	_learning = {}
	_out.clear()
	for device in _axes if callback.is_valid() else {}:
		for axis in _axes[device]:
			if absf(_axes[device][axis] - _rest[device][axis]) >= BACK:
				_out.get_or_add(device, {})[axis] = true


func _input(event: InputEvent) -> void:
	var mine := false  # not for the menus: main.gd gets a guitar's buttons by their colours
	if event is InputEventJoypadButton:
		mine = _learner.is_valid() or "b%d" % event.button_index in _codes_of(event.device)
		take_button(event.device, event.button_index, event.pressed, Time.get_ticks_usec())
	elif event is InputEventJoypadMotion:
		mine = _learner.is_valid() or _codes_of(event.device).any(func(c): return c.begins_with("a") and axis_of(c) == event.axis)
		take_axis(event.device, event.axis, event.axis_value, Time.get_ticks_usec())
	if mine:
		get_viewport().set_input_as_handled()


func take_button(device: int, index: int, pressed: bool, usec: int) -> void:
	_change(device, "b%d" % index, pressed, usec)


func take_axis(device: int, axis: int, value: float, usec: int) -> void:
	var rest: Dictionary = _rest.get_or_add(device, {})
	var ends: Dictionary = _ends.get_or_add(device, {})
	if not rest.has(axis):
		rest[axis] = value if absf(value) < 0.2 else 0.0
		if absf(value) > 0.8:
			ends[axis] = [value, usec]
	elif ends.has(axis):
		# The first thing heard of an axis was that it's at one end. A whammy bar rests there: the computer says so just
		# before it says where it is now. A strum bar jumped there from the middle, and is back in it at once, if at all.
		if usec - int(ends[axis][1]) <= int(TOGETHER * 1e6) and absf(value) > 0.05:
			rest[axis] = ends[axis][0]
			_unlearn(device, axis)
		ends.erase(axis)
	_axes.get_or_add(device, {})[axis] = value
	if _learner.is_valid():
		var moved: float = value - float(rest[axis])
		if absf(moved) < BACK:
			_out.get(device, {}).erase(axis)
		if absf(moved) >= PUSHED and not _out.get(device, {}).has(axis):
			_change(device, "a%d%s%.2f" % [axis, ">" if moved > 0.0 else "<", float(rest[axis]) + moved / 2.0], true, usec)
		return
	for code in _codes_of(device):
		if code.begins_with("a") and axis_of(code) == axis:
			_change(device, code, _past(code, value), usec)


func _unlearn(device: int, axis: int) -> void:
	## An axis that only said where it rests wasn't pressed.
	var its := func(c): return c.begins_with("a") and axis_of(c) == axis
	for code in _down.get(device, {}).keys().filter(its):
		_down[device].erase(code)
	if not _learning.is_empty() and _learning["device"] == device:
		_learning["codes"] = _learning["codes"].filter(func(c): return not its.call(c))
		if _learning["codes"].is_empty():
			_learning = {}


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
		if codes.any(func(c): return c.begins_with("b")):  # an axis beside a button says how hard, or how it's held
			codes = codes.filter(func(c): return c.begins_with("b"))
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
		if piece == "pause":
			continue
		var codes: PackedStringArray = str(map[piece]).split("+")
		if Array(codes).all(func(c): return down.has(c) or c in fresh) and Array(codes).any(func(c): return c in fresh):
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
		hub.play_at(int(notes[0]), 0.8, true, usec, SOURCE)
		hub.play_at(int(notes[0]), 0.0, false, usec, SOURCE)


func _frets(device: int, usec: int) -> void:
	## A guitar: which frets are held and which way it's strummed, after something changed. (Of a kit: "pause".)
	var kind := kind_of(device)
	if kind == "":
		return
	var map: Dictionary = known[id_of(device)]["map"]
	var down: Dictionary = _down.get(device, {})
	var was: Dictionary = _parts_down.get_or_add(device, {})
	for part in (FRETS + STRUMS if kind == "guitar" else []) + ["pause"]:  # frets first: pressed and strummed in the same moment counts as held
		if not map.has(part):
			continue
		var now := Array(str(map[part]).split("+")).all(func(c): return down.has(c))
		if now != was.has(part):
			if now:
				was[part] = true
			else:
				was.erase(part)
			button.emit(part, now, usec, device)


func held(device := -1) -> Array:
	## The frets held now, on this guitar or on any, the lowest first.
	return FRETS.filter(func(f): return _parts_down.keys().any(func(d): return (device == -1 or d == device) and _parts_down[d].has(f)))


func guitars() -> Array:
	## The guitars plugged in and set up, as in connected().
	return connected().filter(func(c): return c["kind"] == "guitar")


func stand_in(lane: String) -> String:
	## Drums: another lane a hit on this one may be meant for, on a kit that hasn't got it. "" when it has everything.
	var other: String = STAND_INS.get(lane, "")
	for id in known:
		if known[id].get("kind", "") == "drums" and other != "" and not known[id]["map"].has(other):
			return other
	return ""
