## Needle tuner against the strings of a tuning (chromatic when it has none).
## Listens to the audio interface through live_audio. Mirrors draw_tuner in the
## Python game.
extends Control

const Unspoken := preload("res://scripts/unspoken.gd")
const D := preload("res://scripts/draw.gd")
const Instruments := preload("res://scripts/instruments.gd")

var live_audio: Node
var tuning: Dictionary = {}
var a4 := 440.0
var flats := false
var preview_midi := NAN  ## for screenshots and tests: pretend this pitch is heard



func _notification(what: int) -> void:
	if what == NOTIFICATION_ACCESSIBILITY_UPDATE:
		Unspoken.picture(self)  # (for a screen reader)

func _ready() -> void:
	custom_minimum_size = Vector2(0, 200)


func _process(_delta: float) -> void:
	queue_redraw()


static func nearest_string(strings: Array, midi: float) -> int:
	## The open string closest to `midi`, or -1.
	var best := -1
	for s in strings:
		if best < 0 or absf(int(s) - midi) < absf(best - midi):
			best = int(s)
	return best


static func cents_off(midi: float, target: int) -> float:
	return clampf((midi - target) * 100.0, -50.0, 50.0)


func _draw() -> void:
	var w := size.x
	var m := preview_midi
	var clear := not is_nan(m)
	if not clear:
		if live_audio == null or not live_audio.active:
			D.text(self, Vector2(0, 20), tr("Turn on your audio interface (above, or in Settings) to use the tuner."), 16, D.MUTED)
			_say(tr("Turn on your audio interface (above, or in Settings) to use the tuner."))
			return
		var heard: Dictionary = live_audio.analyse(a4)
		m = heard["midi"]
		clear = heard["clarity"] > 0.8 and not is_nan(m)
	var strings: Array = tuning.get("strings", [])
	var target := -1
	if clear:
		target = nearest_string(strings, m) if not strings.is_empty() else roundi(m)
	var sw := w / maxf(1.0, strings.size())
	for i in strings.size():
		var s := int(strings[i])
		var r := Rect2(i * sw + 4, 0, sw - 8, 44)
		var on := s == target
		if on:
			D.box(self, r.grow(4), Color(D.ACCENT, 0.2), 12)
		D.box(self, r, D.mix(D.SURFACE_HI, D.ACCENT, 0.45 if on else 0.0), 10, D.ACCENT if on else Color(D.LINE, 0.9),
			2 if on else 1)
		D.text(self, r.get_center(), Instruments.note_with_octave(s, flats), 20, D.TEXT, "center", "middle", false, D.condensed())
	var cy := 120.0
	draw_line(Vector2(20, cy), Vector2(w - 20, cy), Color(D.LINE, 0.9), 2)
	D.glow_line(self, Vector2(w / 2.0, cy - 30), Vector2(w / 2.0, cy + 30), D.GOOD, 3.0, 0.8)
	for c in [-50, -25, 25, 50]:
		var x: float = w / 2.0 + c / 50.0 * (w / 2.0 - 30)
		draw_line(Vector2(x, cy - 8), Vector2(x, cy + 8), Color8(70, 76, 104), 2)
	if clear and target >= 0:
		var cents := cents_off(m, target)
		var x := w / 2.0 + cents / 50.0 * (w / 2.0 - 30)
		var color := D.GOOD if absf(cents) < 5 else (Color8(255, 211, 107) if absf(cents) < 15 else Color8(255, 122, 122))
		draw_line(Vector2(x, cy - 36), Vector2(x, cy + 36), color, 6)
		var word := tr("in tune") if absf(cents) < 5 else (tr("tune up (flat)") if cents < 0 else tr("tune down (sharp)"))
		var reading := tr("%s  %+d cents  ·  %s") % [Instruments.note_with_octave(target, flats), roundi(cents), word]
		D.text(self, Vector2(w / 2.0, cy + 60), reading, 20, color, "center", "middle", true)
		_say(reading)
	else:
		D.text(self, Vector2(w / 2.0, cy + 60), tr("Play one open string and let it ring"), 18, D.MUTED, "center", "middle")
		_say(tr("Play one open string and let it ring"))


func _say(reading: String) -> void:
	## For a screen reader: the tuner and what it hears.
	if accessibility_name != tr("Tuner"):
		accessibility_name = tr("Tuner")
	if accessibility_description != reading:
		accessibility_description = reading
