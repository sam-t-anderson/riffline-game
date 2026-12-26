## Instruments: note names, drum lanes and the kit layout, keyboard sizes.
## Mirrors src/riffline/game/instruments.py and kit.py.
extends RefCounted

const Words := preload("res://scripts/words.gd")

const PLAY_AS := ["guitar", "bass", "keys", "drums", "pads", "vocals"]
const PLAY_AS_LABEL := {"guitar": "Guitar", "bass": "Bass", "keys": "Keys", "drums": "Drums", "pads": "Pads",
	"vocals": "Vocals", "buttons": "Controller guitar",
	"guitar-buttons": "Guitar on five buttons", "bass-buttons": "Bass on five buttons"}
## Vocals: how many semitones off still counts as in tune, Easy to Expert.
const VOCAL_TOLERANCE := [2.0, 1.25, 0.8, 0.5]
const SYLLABLE_WINDOW := [0.16, 0.13, 0.11, 0.09]  ## rap: how far off (s) a syllable is still perfect, by difficulty
## What one input is called, per instrument ("every key", "each string"...).
const INPUT_WORD := {"keys": "key", "drums": "drum", "pads": "pad", "guitar": "string", "bass": "string",
	"vocals": "note", "buttons": "strum"}
const DIFFICULTIES := ["Easy", "Medium", "Hard", "Expert"]

const SHARPS := ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
const FLATS := ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]

const DEFAULT_TUNINGS := {
	"guitar": {"id": "e-standard", "name": "E Standard", "strings": [40, 45, 50, 55, 59, 64]},
	"bass": {"id": "e-standard", "name": "E Standard", "strings": [28, 33, 38, 43]},
}

const STRING_COLORS := [Color8(255, 93, 93), Color8(255, 178, 56), Color8(123, 211, 79),
	Color8(63, 193, 255), Color8(180, 124, 255), Color8(255, 111, 181)]
## Extra low strings (7-string B, 8-string F#, 5-string bass B) get their own colours,
## so the strings a standard instrument has keep theirs.
const EXTRA_STRING_COLORS := [Color8(46, 211, 183), Color8(205, 205, 215)]

## The instrument the player owns: guitar parts and bass parts are re-placed on it
## (Fretting) when it isn't the standard 6-string or 4-string. "low_extra": strings
## below the standard instrument's lowest.
const OWN_INSTRUMENTS := {
	"guitar": {
		"6": {"label": "6-string", "name": "6-string, E standard", "strings": [40, 45, 50, 55, 59, 64],
			"max_fret": 22, "low_extra": 0},
		"7": {"label": "7-string", "name": "7-string, B standard", "strings": [35, 40, 45, 50, 55, 59, 64],
			"max_fret": 24, "low_extra": 1},
		"8": {"label": "8-string", "name": "8-string, F♯ standard", "strings": [30, 35, 40, 45, 50, 55, 59, 64],
			"max_fret": 24, "low_extra": 2},
		"ukulele": {"label": "Ukulele", "name": "Ukulele, G C E A", "strings": [67, 60, 64, 69],
			"max_fret": 15, "low_extra": -2, "by_tone": true},
		"buttons": {"label": "Buttons", "name": "Game controller, five buttons", "strings": [40, 45, 50, 55, 59, 64],
			"max_fret": 22, "low_extra": 0, "buttons": true},
	},
	"bass": {
		"4": {"label": "4-string", "name": "4-string, E standard", "strings": [28, 33, 38, 43],
			"max_fret": 20, "low_extra": 0},
		"5": {"label": "5-string", "name": "5-string, B standard", "strings": [23, 28, 33, 38, 43],
			"max_fret": 24, "low_extra": 1},
		"6": {"label": "6-string", "name": "6-string, B standard", "strings": [23, 28, 33, 38, 43, 48],
			"max_fret": 24, "low_extra": 1},
		"buttons": {"label": "Buttons", "name": "Game controller, five buttons", "strings": [28, 33, 38, 43],
			"max_fret": 20, "low_extra": 0, "buttons": true},
	},
}
const OWN_DEFAULT := {"guitar": "6", "bass": "4"}
static var own_kind: Dictionary = OWN_DEFAULT.duplicate()


static func player_tuning(instrument: String, kind := "") -> Dictionary:
	## The player's own guitar or bass as a tuning ({id: "own", name, strings, max_fret...}).
	var kinds: Dictionary = OWN_INSTRUMENTS.get(instrument, {})
	if kinds.is_empty():
		return {}
	if kind == "":
		kind = own_kind.get(instrument, OWN_DEFAULT[instrument])
	var out: Dictionary = kinds.get(kind, kinds[OWN_DEFAULT[instrument]]).duplicate(true)
	out["id"] = "own"
	out["kind"] = kind
	return out


static func string_name(tuning: Dictionary, i: int, flats: bool) -> String:
	## What players call a string: its open note, or under a capo what it would be without one.
	return pc_name(int(tuning.get("named", tuning["strings"])[i]), flats)


static func owns_standard(instrument: String) -> bool:
	return own_kind.get(instrument, OWN_DEFAULT.get(instrument, "")) == OWN_DEFAULT.get(instrument, "")


static func on_buttons(instrument: String) -> bool:
	## Whether the player's guitar or bass is a game controller with five buttons (five_buttons.gd).
	return own_kind.get(instrument, "") == "buttons"


static func scored_as(instrument: String) -> String:
	## Under what a run is kept (scores.gd): five buttons and six strings have nothing to do with each other.
	return instrument + "-buttons" if on_buttons(instrument) else instrument


## The five buttons, along the neck. "mark": told apart without the colours too.
const BUTTON_LANES := [
	{"id": "green", "label": "Green", "color": Color8(88, 200, 92), "mark": "1"},
	{"id": "red", "label": "Red", "color": Color8(240, 82, 82), "mark": "2"},
	{"id": "yellow", "label": "Yellow", "color": Color8(244, 206, 70), "mark": "3"},
	{"id": "blue", "label": "Blue", "color": Color8(74, 144, 245), "mark": "4"},
	{"id": "orange", "label": "Orange", "color": Color8(246, 146, 52), "mark": "5"},
]


static func button_lane(id: String) -> Dictionary:
	for lane in BUTTON_LANES:
		if lane["id"] == id:
			return lane
	return BUTTON_LANES[0]


## Left to right as a right-handed drummer sees the kit.
const DRUM_LANES := [
	{"id": "hihat", "label": "Hi-hat", "color": Color8(255, 211, 77)},
	{"id": "crash", "label": "Crash", "color": Color8(46, 211, 183)},
	{"id": "snare", "label": "Snare", "color": Color8(255, 93, 93)},
	{"id": "tom1", "label": "Tom 1", "color": Color8(63, 193, 255)},
	{"id": "kick", "label": "Kick", "color": Color8(255, 138, 61)},
	{"id": "tom2", "label": "Tom 2", "color": Color8(79, 139, 255)},
	{"id": "tom3", "label": "Floor", "color": Color8(123, 211, 79)},
	{"id": "ride", "label": "Ride", "color": Color8(180, 124, 255)},
]
const KIT_WIDTHS := {"hihat": 1.0, "crash": 1.1, "snare": 1.0, "tom1": 0.85, "kick": 1.3, "tom2": 0.85,
	"tom3": 1.1, "ride": 1.2}

## The kit from above (an Alesis Nitro Max-style 5-piece with three cymbals):
## piece -> [x across 0..1, depth from the drummer, radius, shape].
## Where each piece sits, seen from the throne: [across 0..1, depth (front 0 .. back), radius, kind].
## The default is the Alesis Nitro Max as set up in the photo; players can move pieces in the
## kit layout editor (Settings), and the kit and fan views follow `kit_map`.
const KIT_MAP := {
	"hihat": [0.20, 0.34, 0.105, "cymbal"],
	"crash": [0.39, 0.53, 0.105, "cymbal"],
	"ride": [0.83, 0.42, 0.105, "cymbal"],
	"tom1": [0.41, 0.25, 0.082, "drum"],
	"tom2": [0.62, 0.25, 0.082, "drum"],
	"snare": [0.31, 0.03, 0.105, "drum"],
	"tom3": [0.80, 0.03, 0.092, "drum"],
	"kick": [0.52, 0.10, 0.048, "kick"],
}
const KIT_PRESETS := {
	"nitro": {"label": "Alesis Nitro Max", "map": KIT_MAP},
	"acoustic": {"label": "Acoustic 5-piece", "map": {
		"hihat": [0.16, 0.30, 0.10, "cymbal"], "crash": [0.30, 0.50, 0.11, "cymbal"],
		"ride": [0.86, 0.38, 0.12, "cymbal"], "tom1": [0.42, 0.30, 0.08, "drum"],
		"tom2": [0.58, 0.30, 0.08, "drum"], "snare": [0.32, 0.06, 0.105, "drum"],
		"tom3": [0.75, 0.06, 0.10, "drum"], "kick": [0.50, 0.12, 0.05, "kick"]}},
	"compact": {"label": "Compact e-kit", "map": {
		"hihat": [0.24, 0.28, 0.09, "cymbal"], "crash": [0.36, 0.46, 0.09, "cymbal"],
		"ride": [0.76, 0.40, 0.09, "cymbal"], "tom1": [0.43, 0.24, 0.07, "drum"],
		"tom2": [0.58, 0.24, 0.07, "drum"], "snare": [0.34, 0.05, 0.09, "drum"],
		"tom3": [0.70, 0.06, 0.08, "drum"], "kick": [0.50, 0.10, 0.045, "kick"]}},
}
const KIT_LIMITS := {"u": Vector2(0.04, 0.96), "depth": Vector2(0.0, 0.6), "r": Vector2(0.035, 0.15)}
static var kit_map: Dictionary = KIT_MAP.duplicate(true)


static func clean_kit_layout(saved: Dictionary) -> Dictionary:
	## The default kit with the saved pieces' places and sizes (checked and kept in range).
	var out: Dictionary = KIT_MAP.duplicate(true)
	for piece in KIT_MAP:
		var v = saved.get(piece)
		if not (v is Array) or v.size() < 3:
			continue
		var ok := true
		for i in 3:
			ok = ok and (v[i] is float or v[i] is int)
		if not ok:
			continue
		out[piece] = [clampf(float(v[0]), KIT_LIMITS["u"].x, KIT_LIMITS["u"].y),
			clampf(float(v[1]), KIT_LIMITS["depth"].x, KIT_LIMITS["depth"].y),
			clampf(float(v[2]), KIT_LIMITS["r"].x, KIT_LIMITS["r"].y), KIT_MAP[piece][3]]
	return out


static func apply_kit_layout(saved: Dictionary) -> void:
	kit_map = clean_kit_layout(saved)

## General MIDI drum notes first (Alesis Nitro Max and Launchpad Drum layout);
## the rest cover rims, edges and bells. Players can re-learn any pad.
const DEFAULT_DRUM_MAP := {
	"kick": [36, 35], "snare": [38, 40, 37, 39], "hihat": [42, 46, 44, 22, 26], "tom1": [48, 50],
	"tom2": [45, 47], "tom3": [43, 41, 58], "crash": [49, 55, 57, 52], "ride": [51, 59, 53],
}

## Keyboard size -> MIDI note of its lowest key by default.
const KEYBOARD_SIZES := {25: 48, 32: 53, 37: 48, 49: 36, 61: 36, 76: 28, 88: 21}


static func pc_name(midi: int, flats := false) -> String:
	var names: Array = FLATS if flats else SHARPS
	return names[posmod(midi, 12)]


static func note_with_octave(midi: int, flats := false) -> String:
	return "%s%d" % [pc_name(midi, flats), floori(midi / 12.0) - 1]


## Colour-blind friendly lane colours (Okabe-Ito), used when Settings asks for them.
const STRING_COLORS_SAFE := [Color8(213, 94, 0), Color8(230, 159, 0), Color8(240, 228, 66),
	Color8(0, 158, 115), Color8(86, 180, 233), Color8(204, 121, 167)]
const EXTRA_STRING_COLORS_SAFE := [Color8(0, 114, 178), Color8(200, 200, 200)]
const DRUM_COLORS_SAFE := {"hihat": Color8(240, 228, 66), "crash": Color8(0, 158, 115), "snare": Color8(213, 94, 0),
	"tom1": Color8(86, 180, 233), "kick": Color8(230, 159, 0), "tom2": Color8(0, 114, 178),
	"tom3": Color8(204, 121, 167), "ride": Color8(220, 220, 220)}
static var colour_blind := false


static func string_color(index: int, low_extra := 0) -> Color:
	## Colour of string `index` (0 = lowest). With extra low strings the standard
	## strings keep their colours and the extra ones get their own.
	var colours: Array = STRING_COLORS_SAFE if colour_blind else STRING_COLORS
	var i := index - low_extra
	if i < 0:
		var extra: Array = EXTRA_STRING_COLORS_SAFE if colour_blind else EXTRA_STRING_COLORS
		return extra[mini(-i - 1, extra.size() - 1)]
	return colours[posmod(i, colours.size())]


static func name_of(play_as: String) -> String:
	return Words.t(PLAY_AS_LABEL[play_as])


static func level_name(level: int) -> String:
	return Words.t(DIFFICULTIES[level])


static func input_word(play_as: String) -> String:
	return Words.t(INPUT_WORD[play_as])


static func drum_name(id: String) -> String:
	return Words.t(drum_lane(id)["label"])


static func drum_lane(id: String) -> Dictionary:
	var found: Dictionary = DRUM_LANES[4]
	for lane in DRUM_LANES:
		if lane["id"] == id:
			found = lane
	if colour_blind:
		found = found.duplicate()
		found["color"] = DRUM_COLORS_SAFE.get(found["id"], found["color"])
	return found


static func lane_of_piece(piece: String) -> String:
	return "hihat" if piece.begins_with("hihat") else piece


static func lane_for_note(drum_map: Dictionary, midi: int) -> String:
	for lane in drum_map:
		if midi in drum_map[lane]:
			return lane
	return ""


static func launchpad_pad(midi: int) -> Vector2i:
	## (column, row from the bottom) in the Launchpad Drum layout, or (-1, -1).
	if midi >= 36 and midi <= 67:
		return Vector2i((midi - 36) % 4, (midi - 36) / 4)
	if midi >= 68 and midi <= 99:
		return Vector2i(4 + (midi - 68) % 4, (midi - 68) / 4)
	return Vector2i(-1, -1)


static func drum_layout_note(cell: Vector2i) -> int:
	## The Launchpad Drum-layout note of a pad (column, row from the bottom): the inverse of launchpad_pad.
	if cell.x < 4:
		return 36 + cell.y * 4 + cell.x
	return 68 + cell.y * 4 + (cell.x - 4)


static func programmer_cell(midi: int) -> Vector2i:
	## A pad in a Launchpad's Programmer layout (11 bottom-left .. 88 top-right), or (-1, -1).
	var row := midi / 10 - 1
	var col := midi % 10 - 1
	if row < 0 or row > 7 or col < 0 or col > 7:
		return Vector2i(-1, -1)
	return Vector2i(col, row)


# ---- keyboards -------------------------------------------------------------------------------

static func keyboard_range(size: int, lowest: int = -1) -> Vector2i:
	var low: int = KEYBOARD_SIZES.get(size, 36) if lowest < 0 else lowest
	return Vector2i(low, low + size - 1)


static func best_octave_shift(pitches: Array, low: int, high: int) -> int:
	var best := 0
	var best_cost := Vector2i(1 << 30, 1 << 30)
	for k in range(-5, 6):
		var outside := 0
		for p in pitches:
			if p + 12 * k < low or p + 12 * k > high:
				outside += 1
		var cost := Vector2i(outside, absi(k))
		if cost.x < best_cost.x or (cost.x == best_cost.x and cost.y < best_cost.y):
			best_cost = cost
			best = k
	return best


static func _fold(pitches: Array, shift: int, low: int, high: int) -> Array:
	var out := []
	for p in pitches:
		var q: int = p + shift
		while q < low:
			q += 12
		while q > high:
			q -= 12
		if not q in out:
			out.append(q)
	return out


static func fit_to_keyboard(pitches: Array, low: int, high: int) -> Array:
	## Move a chord or note by octaves onto the keyboard: whole shape first, then
	## stragglers. Prefer shifts that lose no notes, then fewest off the ends.
	var unique := {}
	for p in pitches:
		unique[p] = true
	var best_k := 0
	var best_cost := Vector3i(1 << 30, 1 << 30, 1 << 30)
	for k in range(-5, 6):
		var lost: int = unique.size() - _fold(pitches, 12 * k, low, high).size()
		var outside := 0
		for p in pitches:
			if p + 12 * k < low or p + 12 * k > high:
				outside += 1
		var cost := Vector3i(lost, outside, absi(k))
		if cost < best_cost:
			best_cost = cost
			best_k = k
	return _fold(pitches, 12 * best_k, low, high)


static func is_black(midi: int) -> bool:
	return posmod(midi, 12) in [1, 3, 6, 8, 10]


static func keyboard_geometry(low: int, high: int) -> Array:
	## [{midi, x, w, black}] across 0..1.
	while is_black(low):
		low -= 1
	while is_black(high):
		high += 1
	var whites := 0
	for m in range(low, high + 1):
		if not is_black(m):
			whites += 1
	var ww := 1.0 / whites
	var keys := []
	var wi := 0
	for m in range(low, high + 1):
		if is_black(m):
			keys.append({"midi": m, "x": wi * ww - ww * 0.3, "w": ww * 0.6, "black": true})
		else:
			keys.append({"midi": m, "x": wi * ww, "w": ww, "black": false})
			wi += 1
	return keys
