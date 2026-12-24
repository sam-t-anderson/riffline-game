## Title screen: the logo and the menu on the left, a highway playing itself on the right,
## and chips along the bottom for what's connected and how practice is going.
extends Control

const Unspoken := preload("res://scripts/unspoken.gd")
const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Shapes := preload("res://scripts/shapes.gd")

const LANE_COLORS := [Color8(255, 93, 93), Color8(255, 178, 56), Color8(123, 211, 79), Color8(63, 193, 255),
	Color8(180, 124, 255)]

var main: Node
var _menu: VBoxContainer
var _buttons: Array = []
var _chips := ""  ## the status line, redrawn when it changes
var _shapes := Shapes.new()


func _init() -> void:
	material = Shapes.material()


func _notification(what: int) -> void:
	if what == NOTIFICATION_ACCESSIBILITY_UPDATE:
		Unspoken.picture(self, AccessibilityServer.ROLE_PANEL)  # (for a screen reader)

func _ready() -> void:
	accessibility_name = "Riffline"
	var small := UI.compact()
	_menu = VBoxContainer.new()
	_menu.add_theme_constant_override("separation", 12)
	var rest := GridContainer.new()
	rest.columns = 2
	rest.add_theme_constant_override("h_separation", 16)
	rest.add_theme_constant_override("v_separation", 12)
	_buttons = [UI.button(tr("Play"), func(): main.show_library(), true, Vector2(0, 56 if small else 64)),
		UI.button(tr("Today's practice"), func(): main.show_daily(), false, Vector2(0, 46 if small else 58))]
	for b in _buttons:
		_menu.add_child(b)
	_menu.add_child(rest)
	var more := [[tr("Tutorials"), func(): main.show_lessons()], [tr("Set up my instrument"), func(): main.show_welcome()],
		[tr("Progress"), func(): main.show_progress()],
		[tr("Settings"), func(): main.show_settings()]]
	if not main.handheld() and OS.get_name() != "Web":  # phones close apps themselves
		more.append([tr("Credits"), func(): main.show_credits()])  # (on phones they're in Settings only)
		more.append([tr("Quit"), func():
			main.keep_all()
			get_tree().quit()])
	for item in more:
		var b := UI.button(item[0], item[1], false, Vector2(0, 46 if small else 54))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rest.add_child(b)
		_buttons.append(b)
	for b in _buttons:
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_constant_override("h_separation", 14)
	add_child(_menu)
	resized.connect(_place)
	_place()
	_intro()


func _place() -> void:
	var top := 212.0 if UI.compact() else clampf(size.y * 0.40, 230.0, 320.0)
	_menu.position = Vector2(clampf(size.x * 0.07, 40.0, 110.0), top)
	_menu.size = Vector2(minf(460.0, size.x * 0.46), 0)


func _intro() -> void:
	## The menu slides in from the left, one button after another.
	if main.less_motion() or not main.screenshot_dir.is_empty():
		return
	var k := 0
	for b in _buttons:
		b.modulate.a = 0.0
		var tween := create_tween()
		tween.tween_interval(0.05 * k)
		tween.tween_property(b, "modulate:a", 1.0, 0.25)
		k += 1
	var to := _menu.position.x
	_menu.position.x = to - 40.0
	create_tween().tween_property(_menu, "position:x", to, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _process(_delta: float) -> void:
	queue_redraw()


func _status_chips() -> Array:
	## [[text, lit?]]: the instruments connected, the audio input, the practice streak.
	var chips := []
	var devices: PackedStringArray = main.input_hub.devices()
	if not main.input_hub.midi_available():
		chips.append([tr("MIDI needs the Riffline plugin here"), false])
	elif devices.is_empty():
		chips.append([tr("No MIDI instrument"), false])
	else:
		for d in devices:
			chips.append([d, true])
	chips.append([tr("Audio input on") if main.live_audio.active else tr("Audio input off"), main.live_audio.active])
	var streak: int = main.scores.day_streak()
	var minutes := roundi(main.scores.week_seconds() / 60.0)
	if streak > 0:
		chips.append([tr_n("%d day in a row", "%d days in a row", streak) % streak, true])
	if minutes > 0:
		chips.append([tr("%d min this week") % minutes, true])
	return chips


func _draw() -> void:
	var w := size.x
	var h := size.y
	var t := 0.0 if main.less_motion() or not main.screenshot_dir.is_empty() \
		else Time.get_ticks_msec() / 1000.0
	_shapes.begin(self)
	_draw_highway(Rect2(w * 0.5, 0, w * 0.5, h), t)
	# The logo: RIFFLINE in Barlow Condensed ExtraBold Italic, lit from within, with a
	# magenta-to-coral stroke under it and the tagline in spaced capitals.
	var x := _menu.position.x - 6.0
	var size_px := int(clampf(h * 0.17, 80.0, 132.0))
	var logo_y := _menu.position.y - size_px * 0.62 - 64.0
	D.glow_text(self, Vector2(x, logo_y), "RIFFLINE", size_px, D.TEXT, "left", "middle", D.display(), 2.2, D.ACCENT, false)
	var bar_y := logo_y + size_px * 0.44
	var bar_w := D.display().get_string_size("RIFFLINE", HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x * 0.98
	var bar := PackedVector2Array([Vector2(x + 14, bar_y), Vector2(x + 14 + bar_w, bar_y),
		Vector2(x + 6 + bar_w, bar_y + 7), Vector2(x + 6, bar_y + 7)])
	draw_polygon(bar, PackedColorArray([D.ACCENT, D.ACCENT_WARM, D.ACCENT_WARM, D.ACCENT]))
	draw_polyline(PackedVector2Array([bar[0], bar[1]]), Color(1, 1, 1, 0.5), 1.0, true)
	var tag_font := D.condensed()
	D.text(self, Vector2(x + 8, bar_y + 20), tr("A  RHYTHM  GAME  FOR  YOUR  REAL  INSTRUMENTS"), 19, D.MUTED, "left",
		"top", false, tag_font)
	# Status chips along the bottom.
	var cx := x
	var cy := h - 46.0
	var chips := _status_chips()
	var said := ", ".join(chips.map(func(c): return c[0]))
	if accessibility_description != said:  # (for a screen reader: what the menu shows besides its buttons)
		accessibility_description = said
	for chip in chips:
		var label: String = chip[0]
		var tw := D.font().get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		var r := Rect2(cx, cy, tw + 42.0, 30.0)
		if r.end.x > w - 20.0:
			break
		D.box(self, r, Color(D.SURFACE, 0.85), 15, Color(D.LINE, 0.9), 1)
		var lit: bool = chip[1]
		draw_circle(Vector2(cx + 16, cy + 15), 5.0, D.GOOD if lit else Color(D.MUTED, 0.6))
		if lit:
			draw_circle(Vector2(cx + 16, cy + 15), 9.0, Color(D.GOOD, 0.18))
		D.text(self, Vector2(cx + 28, cy + 15), label, 15, D.TEXT if lit else D.MUTED, "left", "middle")
		cx = r.end.x + 10.0


func _draw_highway(area: Rect2, t: float) -> void:
	## A highway rushing towards the viewer, notes on five lanes, a glowing strike line.
	var vx := area.position.x + area.size.x * 0.62
	var top := area.position.y + area.size.y * 0.06
	var bottom := area.position.y + area.size.y * 0.90
	var near_w := area.size.x * 0.92
	var far_w := area.size.x * 0.10
	var center_near := area.position.x + area.size.x * 0.50
	var lane_count := 5
	var proj := func(u: float, z: float) -> Vector2:
		# z: 0 at the strike line (near), 1 far away; perspective squeezes the far end.
		var s := 1.0 / (1.0 + 3.2 * z)
		var y := lerpf(top, bottom, (s - 1.0 / 4.2) / (1.0 - 1.0 / 4.2))
		var cx := lerpf(vx, center_near, (s - 1.0 / 4.2) / (1.0 - 1.0 / 4.2))
		var width := lerpf(far_w, near_w, (s - 1.0 / 4.2) / (1.0 - 1.0 / 4.2))
		return Vector2(cx + (u - 0.5) * width, y)
	var road := PackedVector2Array([proj.call(0.0, 0.0), proj.call(0.0, 1.0), proj.call(1.0, 1.0), proj.call(1.0, 0.0)])
	D.gradient_quad(self, road, Color(D.ROAD, 0.92), Color(D.ROAD, 0.0))
	for i in lane_count:
		var u0 := float(i) / lane_count
		var lane := PackedVector2Array([proj.call(u0, 0.0), proj.call(u0, 1.0), proj.call(u0 + 1.0 / lane_count, 1.0),
			proj.call(u0 + 1.0 / lane_count, 0.0)])
		D.gradient_quad(self, lane, Color(LANE_COLORS[i], 0.07), Color(LANE_COLORS[i], 0.0))
	for i in range(lane_count + 1):
		var u := float(i) / lane_count
		var edge := 0.5 if i == 0 or i == lane_count else 0.16
		draw_line(proj.call(u, 0.0), proj.call(u, 0.97), Color(D.ACCENT if i == 0 or i == lane_count else Color.WHITE, edge * 0.6), 1.5, true)
	# Beat lines rushing in.
	for k in 8:
		var z := fposmod(k / 8.0 - t * 0.35, 1.0)
		var a: Vector2 = proj.call(0.0, z)
		var b: Vector2 = proj.call(1.0, z)
		draw_line(a, b, Color(1, 1, 1, 0.10 * (1.0 - z)), 1.0 if k % 4 else 2.0, true)
	# Notes.
	for k in 16:
		var lane := (k * 3 + k / 5) % lane_count
		var z := fposmod(k * 0.173 - t * 0.35, 1.0)
		var c: Vector2 = proj.call((lane + 0.5) / lane_count, z)
		var s := 1.0 / (1.0 + 3.2 * z)
		var gw := near_w / lane_count * 0.62 * (s - 1.0 / 4.2) / (1.0 - 1.0 / 4.2) + 6.0
		var gh := maxf(5.0, 24.0 * s)
		var fade := clampf((1.0 - z) * 2.2, 0.0, 1.0)
		D.gem(_shapes, Rect2(c - Vector2(gw / 2.0, gh / 2.0), Vector2(gw, gh)), LANE_COLORS[lane], int(5 + 6 * s), fade)
	_shapes.flush()
	# The strike line with its receptors, pulsing on the beat.
	var pulse := 0.75 + 0.25 * pow(1.0 - fposmod(t * 1.4, 1.0), 3.0)
	D.glow_line(self, proj.call(0.0, 0.0), proj.call(1.0, 0.0), Color(1, 1, 1, 0.9 * pulse), 3.0, 1.2)
	for i in lane_count:
		var p: Vector2 = proj.call((i + 0.5) / lane_count, 0.0)
		draw_arc(p, 15.0, 0, TAU, 40, Color(LANE_COLORS[i], 0.85), 3.0, true)
		draw_circle(p, 22.0, Color(LANE_COLORS[i], 0.08 * pulse))
