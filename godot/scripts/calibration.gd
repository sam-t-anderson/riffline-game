## Input delay: what Tune measures and how the game applies it.
##
## Every key, string, drum or pad is played at least READINGS times against a click. An
## instrument's delay is the median of all its readings; each input also keeps its own
## difference from that (a slow cymbal pad, a low string that's read later), stored as
## settings "input_delay_detail"[instrument][input id] in ms.
##
## Input ids: keys "60" (MIDI note), drums "snare" (lane), pads "2,5" (column,row from the
## bottom), guitar/bass "string:40" (the open string's MIDI note). Guitar and bass are
## heard, not sent, so a played note's id isn't known: its delay follows its pitch,
## between the open strings' measurements (low notes take longer to recognise).
extends RefCounted

const Instruments := preload("res://scripts/instruments.gd")
const Words := preload("res://scripts/words.gd")

const READINGS := 5  ## at least this many per key, string, drum or pad
const BEAT := 0.6  ## 100 bpm
const GROUP_BEATS := 7  ## 5 notes on one input, then 2 beats to move to the next
const EARLY := 0.25  ## a reading counts from this far before the note...
const LATE := 0.35  ## ...to this far after it
const BY_HAND := 9999.0  ## "input_delay_found" of an instrument whose delay the player has set or tuned: it's left alone
const MAX_TRIES := 3  ## an input that still has too few readings after this is skipped


static func inputs(instrument: String, keyboard: Vector2i) -> Array:
	## [{id, label}] in the order Tune asks for them.
	var out := []
	match instrument:
		"keys":
			for m in range(keyboard.x, keyboard.y + 1):
				out.append({"id": str(m), "label": Instruments.note_with_octave(m), "midi": m})
		"drums":
			for lane in Instruments.DRUM_LANES:
				out.append({"id": lane["id"], "label": Words.t(lane["label"])})
		"pads":
			for row in 8:
				for col in 8:
					out.append({"id": "%d,%d" % [col, row], "label": Words.t("Row %d, pad %d") % [row + 1, col + 1],
						"cell": Vector2i(col, row)})
		"vocals":
			# Sing a short "ta" on each click: low, middle and high in your range.
			for r in [["low", Words.t("a low note"), 50], ["mid", Words.t("a middle note"), 57], ["high", Words.t("a high note"), 64]]:
				out.append({"id": "voice:" + r[0], "label": Words.t("Sing \"ta\": %s") % r[1], "midi": r[2]})
		"buttons":
			out = [{"id": "down", "label": Words.t("Strum down")}, {"id": "up", "label": Words.t("Strum up")}]
		"guitar", "bass":
			var strings: Array = Instruments.player_tuning(instrument)["strings"]
			for i in strings.size():
				var m: int = strings[i]
				out.append({"id": "string:%d" % m, "midi": m,
					"label": Words.t("%s string (open)") % Instruments.note_with_octave(m)})
	return out


static func pad_id(midi: int) -> String:
	## A pad press's id, from the Launchpad's Drum layout or its Programmer mode.
	var cell := Instruments.launchpad_pad(midi)
	if cell.x < 0:
		cell = Instruments.programmer_cell(midi)
	return "%d,%d" % [cell.x, cell.y] if cell.x >= 0 else ""


static func string_for_pitch(instrument: String, midi: float) -> String:
	## The open string nearest a heard pitch (within 2.5 semitones, so drop and
	## half-step-down tunings still count), or "".
	if is_nan(midi):
		return ""
	var best := ""
	var best_d := 2.5
	for m in Instruments.player_tuning(instrument)["strings"]:
		var d := absf(midi - m)
		if d <= best_d:
			best_d = d
			best = "string:%d" % m
	return best


static func summarise(readings: Dictionary) -> Dictionary:
	## readings: input id -> [offset seconds]. Returns {"delay_ms", "spread_ms",
	## "detail": {id: ms relative to delay_ms}, "count"}.
	var all := []
	for id in readings:
		all.append_array(readings[id])
	if all.is_empty():
		return {"delay_ms": 0.0, "spread_ms": 0.0, "detail": {}, "count": 0}
	var delay := median(all)
	var deviations := []
	for v in all:
		deviations.append(absf(v - delay))
	var detail := {}
	for id in readings:
		if readings[id].size() > 0:
			detail[id] = roundf((median(readings[id]) - delay) * 1000.0)
	return {"delay_ms": roundf(delay * 1000.0), "spread_ms": roundf(median(deviations) * 1000.0 * 1.4826),
		"detail": detail, "count": all.size()}


static func median(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var v := values.duplicate()
	v.sort()
	var n := v.size()
	return float(v[n / 2]) if n % 2 == 1 else (float(v[n / 2 - 1]) + float(v[n / 2])) / 2.0


static func delay_seconds(settings: Dictionary, instrument: String, input_id := "") -> float:
	var ms := float(settings["input_delay"].get(instrument, 0.0))
	var detail: Dictionary = settings["input_delay_detail"].get(instrument, {})
	if input_id != "" and detail.has(input_id):
		ms += float(detail[input_id])
	return ms / 1000.0


static func by_midi(settings: Dictionary, instrument: String) -> String:
	## Whose delay a MIDI note has. A voice, guitar or bass part played on a keyboard has the keyboard's, not that of the
	## microphone they're usually heard through (unless nothing listens, and the player has set one for it).
	if instrument in ["drums", "keys", "pads"] or (not settings["audio_input"]
			and settings["input_delay_found"].get(instrument, 0.0) == BY_HAND):
		return instrument
	return "keys"


static func audio_delay_seconds(settings: Dictionary, instrument: String, midi: float) -> float:
	## Guitar/bass: between the measured open strings the extra delay follows the pitch.
	var ms := float(settings["input_delay"].get(instrument, 0.0))
	var detail: Dictionary = settings["input_delay_detail"].get(instrument, {})
	var points := []
	for key in detail:  # "string:40" (an open string) or "pitch:57" (a sung note): MIDI -> extra ms
		for prefix in ["string:", "pitch:"]:
			if str(key).begins_with(prefix):
				points.append(Vector2(float(str(key).trim_prefix(prefix)), float(detail[key])))
	if points.is_empty() or is_nan(midi):
		return ms / 1000.0
	points.sort_custom(func(a, b): return a.x < b.x)
	var extra: float = points[0].y
	if midi >= points[-1].x:
		extra = points[-1].y
	else:
		for i in range(points.size() - 1):
			if midi >= points[i].x and midi < points[i + 1].x:
				extra = lerpf(points[i].y, points[i + 1].y, (midi - points[i].x) / (points[i + 1].x - points[i].x))
	return (ms + extra) / 1000.0


static func set_aside(settings: Dictionary, instrument: String) -> bool:
	## No loudspeakers now (headphones, a cable): a delay the game found beside them goes back to none. One the player
	## set or tuned stays. Returns whether it changed.
	var found: Dictionary = settings["input_delay_found"]
	if not found.has(instrument) or float(found[instrument]) == BY_HAND or not settings["input_delay_detail"].get(instrument, {}).is_empty() \
			or float(settings["input_delay"].get(instrument, 0.0)) != float(found[instrument]):
		return false
	settings["input_delay"][instrument] = 0.0
	found.erase(instrument)
	return true


static func find_out(settings: Dictionary, instrument: String, late: float) -> bool:
	## The delay as the microphone heard it from the loudspeakers (live_audio.late()) goes into the settings, unless the
	## player has seen to that, or it's there already. Returns whether it changed.
	if is_nan(late):
		return false
	var found: Dictionary = settings["input_delay_found"]
	var now := float(settings["input_delay"].get(instrument, 0.0))
	if now != float(found.get(instrument, 0.0)) or not settings["input_delay_detail"].get(instrument, {}).is_empty():
		return false
	var ms := clampf(roundf(late * 1000.0), 0.0, 400.0)
	if absf(ms - now) < 8.0:
		return false
	settings["input_delay"][instrument] = ms
	found[instrument] = ms
	return true
