## Title screen.
extends Control

const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")

var main: Node
var _status: Label


func _ready() -> void:
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 12)
	box.custom_minimum_size = Vector2(340, 0)
	var title := UI.label("RIFFLINE", 84, D.TEXT, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sub := UI.label("A rhythm game for your real instruments", 20, D.MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	box.add_child(sub)
	var streak: int = main.scores.day_streak()
	var minutes := roundi(main.scores.week_seconds() / 60.0)
	if streak > 0 or minutes > 0:
		var practice := UI.label("%s%d min practised this week" % ["%d day%s in a row  ·  " % [streak, "" if streak == 1 else "s"]
			if streak > 0 else "", minutes], 16, D.GOOD)
		practice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(practice)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 30)
	box.add_child(spacer)
	box.add_child(UI.button("Play", func(): main.show_library(), true))
	box.add_child(UI.button("Tutorials", func(): main.show_lessons()))
	box.add_child(UI.button("Set up my instrument", func(): main.show_welcome()))
	box.add_child(UI.button("Achievements  (%d)" % main.achievements.count(), func(): main.show_achievements()))
	box.add_child(UI.button("Settings", func(): main.show_settings()))
	if not OS.get_name() in ["iOS", "Android", "Web"]:  # phones close apps themselves
		box.add_child(UI.button("Quit", func():
			main.settings.save()
			get_tree().quit()))
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.add_child(box)
	add_child(center)
	_status = UI.label("", 14, D.MUTED)
	_status.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_status.position = Vector2(16, -34)
	_status.autowrap_mode = TextServer.AUTOWRAP_OFF
	add_child(_status)


func _process(_delta: float) -> void:
	var devices: PackedStringArray = main.input_hub.devices()
	var midi := "MIDI: " + (", ".join(devices) if not devices.is_empty() else "nothing connected")
	if not main.input_hub.midi_available():
		midi = "MIDI: needs the Riffline MIDI plugin on this device"
	_status.text = midi + "      Audio input: " + ("on" if main.live_audio.active else "off (Settings)")
	_status.position = Vector2(16, size.y - 34)
	queue_redraw()


func _draw() -> void:
	# A slow highway behind the title.
	var t := Time.get_ticks_msec() / 1000.0
	var w := size.x
	var h := size.y - 40
	var cx := w / 2.0
	var top_w := w * 0.18
	var bottom_w := w * 0.6
	draw_colored_polygon(PackedVector2Array([Vector2(cx - top_w / 2, 0), Vector2(cx + top_w / 2, 0),
		Vector2(cx + bottom_w / 2, h), Vector2(cx - bottom_w / 2, h)]), Color8(20, 24, 40))
	for i in 14:
		var z := fmod(i * 0.37 - t * 0.25, 3.0) / 3.0
		if z < 0:
			z += 1.0
		var lane := (i * 5) % 6
		var y := h * (1.0 - z)
		var lane_w := lerpf(bottom_w, top_w, z) / 6.0
		var x := cx - lerpf(bottom_w, top_w, z) / 2.0 + (lane + 0.5) * lane_w
		var color := D.mix(Color8(20, 24, 40), [Color8(255, 93, 93), Color8(255, 178, 56), Color8(123, 211, 79),
			Color8(63, 193, 255), Color8(180, 124, 255), Color8(255, 111, 181)][lane], minf(1.0, (1.0 - z) * 2.0) * 0.5)
		D.box(self, Rect2(x - lane_w * 0.35, y - 9 * (1.2 - z), lane_w * 0.7, 18 * (1.2 - z)), color, 6)
