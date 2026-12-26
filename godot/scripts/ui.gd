## The look of every menu (dark, large touch targets) and small builders for
## the screens, which are made in code rather than in the editor.
extends RefCounted

const D := preload("res://scripts/draw.gd")
const Words := preload("res://scripts/words.gd")


const SKEW := Vector2(0.16, 0.0)  ## buttons lean forward, like the logo


static func _style(color: Color, radius := 10, border := Color(0, 0, 0, 0), border_w := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(border_w)
	s.content_margin_left = 16
	s.content_margin_right = 16
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	s.anti_aliasing = true
	return s


static func _glow(s: StyleBoxFlat, color: Color, size := 12) -> StyleBoxFlat:
	s.shadow_color = color
	s.shadow_size = size
	return s


static func _button_style(state: String) -> StyleBoxFlat:
	## Slanted, glassy buttons; hover and focus light up in the accent colour.
	var s: StyleBoxFlat
	match state:
		"hover":
			s = _glow(_style(D.mix(D.SURFACE_HI, D.ACCENT, 0.12), 9, Color(D.ACCENT, 0.7), 1), Color(D.ACCENT, 0.25), 10)
		"pressed":
			s = _glow(_style(D.mix(D.SURFACE_HI, D.ACCENT, 0.45), 9, D.ACCENT, 2), Color(D.ACCENT, 0.35), 12)
		"disabled":
			s = _style(Color(D.SURFACE_HI, 0.45), 9, Color(D.LINE, 0.35), 1)
		"focus":
			s = _glow(_style(Color(0, 0, 0, 0), 9, D.ACCENT2, 2), Color(D.ACCENT2, 0.3), 10)
		_:
			s = _style(Color(D.SURFACE_HI, 0.92), 9, Color(D.LINE, 0.9), 1)
	_lean(s)
	return s


static func _lean(s: StyleBoxFlat, height := 50.0) -> void:
	## Slant a box forward without letting it poke out of its rectangle (or get clipped).
	s.skew = SKEW
	s.expand_margin_left = -height * SKEW.x * 0.5
	s.expand_margin_right = -height * SKEW.x * 0.5


static func primary_style(state := "normal") -> StyleBoxFlat:
	## The main action: magenta fading to coral (a thick blended bottom border), glowing.
	var s := _style(D.mix(D.ACCENT, Color.WHITE, 0.12) if state == "hover" else D.ACCENT, 9)
	s.border_color = D.ACCENT_WARM
	s.border_width_bottom = 22
	s.border_blend = true
	s.content_margin_bottom = 10
	_glow(s, Color(D.ACCENT, 0.5 if state == "hover" else 0.32), 10 if state == "hover" else 7)
	_lean(s, 58.0)
	return s


static func _texture(w: int, h: int, paint: Callable) -> ImageTexture:
	## A small texture painted pixel by pixel, anti-aliased (toggles, slider knob, check boxes).
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			img.set_pixel(x, y, paint.call(Vector2(x + 0.5, y + 0.5)))
	return ImageTexture.create_from_image(img)


static func _over(under: Color, top: Color) -> Color:
	var a := top.a + under.a * (1.0 - top.a)
	if a <= 0.0:
		return Color(0, 0, 0, 0)
	return Color((top.r * top.a + under.r * under.a * (1.0 - top.a)) / a,
		(top.g * top.a + under.g * under.a * (1.0 - top.a)) / a,
		(top.b * top.a + under.b * under.a * (1.0 - top.a)) / a, a)


static func _capsule(p: Vector2, a: Vector2, b: Vector2, r: float) -> float:
	## Signed distance from p to a capsule (negative inside).
	var pa := p - a
	var ba := b - a
	var h := clampf(pa.dot(ba) / maxf(ba.dot(ba), 1e-6), 0.0, 1.0)
	return (pa - ba * h).length() - r


static func _switch(on: bool, enabled := true) -> ImageTexture:
	var w := 52
	var h := 30
	var track := D.ACCENT if on else D.LINE
	var knob := Color.WHITE if on else D.mix(D.MUTED, Color.WHITE, 0.2)
	if not enabled:
		track = Color(track, 0.4)
		knob = Color(knob, 0.5)
	return _texture(w, h, func(p: Vector2) -> Color:
		var c := Color(0, 0, 0, 0)
		var d := _capsule(p, Vector2(15, 15), Vector2(37, 15), 12.0)
		c = _over(c, Color(track, track.a * clampf(0.5 - d, 0.0, 1.0)))
		var k := Vector2(37 if on else 15, 15)
		var dk := p.distance_to(k) - 9.0
		c = _over(c, Color(0, 0, 0, 0.25 * clampf(0.5 - (p.distance_to(k + Vector2(0, 1.5)) - 9.5), 0.0, 1.0)))
		return _over(c, Color(knob, knob.a * clampf(0.5 - dk, 0.0, 1.0))))


static func _check(on: bool) -> ImageTexture:
	var size := 26
	return _texture(size, size, func(p: Vector2) -> Color:
		var q := (p - Vector2(13, 13)).abs() - Vector2(8.5, 8.5)
		var d := Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - 3.5
		var c := Color(0, 0, 0, 0)
		if on:
			c = _over(c, Color(D.ACCENT, clampf(0.5 - d, 0.0, 1.0)))
			var tick := minf(_capsule(p, Vector2(8, 13.5), Vector2(11.5, 17), 1.4),
				_capsule(p, Vector2(11.5, 17), Vector2(18.5, 9), 1.4))
			return _over(c, Color(1, 1, 1, clampf(0.5 - tick, 0.0, 1.0)))
		var ring := absf(d + 1.0) - 1.0
		return _over(c, Color(D.MUTED, clampf(0.5 - ring, 0.0, 1.0))))


static func _list_mark() -> ImageTexture:
	## Three short lines: this button opens a list.
	return _texture(16, 14, func(p: Vector2) -> Color:
		var away := INF
		for y in [2.5, 7.0, 11.5]:
			away = minf(away, _capsule(p, Vector2(3, y), Vector2(13, y), 1.0))
		return Color(D.MUTED, clampf(0.5 - away, 0.0, 1.0)))


static func _knob(hover := false, chosen := false) -> ImageTexture:
	var size := 30
	return _texture(size, size, func(p: Vector2) -> Color:
		var d := p.distance_to(Vector2(15, 15))
		var c := Color(D.ACCENT, (0.35 if hover else 0.2) * clampf(1.0 - (d - 8.0) / 7.0, 0.0, 1.0))
		c = _over(c, Color(D.ACCENT, clampf(0.5 - (d - 9.0), 0.0, 1.0)))
		if chosen:  # with keys or a gamepad: a blue ring, as the other controls' glow
			c = _over(c, Color(D.ACCENT2, clampf(1.0 - absf(d - 12.5) / 1.5, 0.0, 1.0)))
		return _over(c, Color(1, 1, 1, clampf(0.5 - (d - 5.5), 0.0, 1.0))))


static func make_theme() -> Theme:
	var t := Theme.new()
	t.default_font = D.FONT_REGULAR
	t.default_font_size = 18
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		t.set_stylebox(state, "Button", _button_style(state))
	t.set_stylebox("hover_pressed", "Button", _button_style("pressed"))
	t.set_font("font", "Button", D.condensed())
	t.set_font_size("font_size", "Button", 21)
	t.set_color("font_color", "Button", D.TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_hover_pressed_color", "Button", Color.WHITE)
	t.set_color("font_focus_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(D.MUTED, 0.5))
	t.set_constant("h_separation", "Button", 8)
	for name in ["OptionButton", "CheckButton", "CheckBox"]:
		var row := _style(Color(D.SURFACE_HI, 0.7), 9, Color(D.LINE, 0.6), 1)
		t.set_stylebox("normal", name, row)
		t.set_stylebox("hover", name, _glow(_style(D.mix(D.SURFACE_HI, D.ACCENT, 0.1), 9, Color(D.ACCENT, 0.6), 1), Color(D.ACCENT, 0.18), 8))
		t.set_stylebox("pressed", name, row)
		t.set_stylebox("hover_pressed", name, _style(D.mix(D.SURFACE_HI, D.ACCENT, 0.1), 9, Color(D.ACCENT, 0.6), 1))
		t.set_stylebox("disabled", name, _style(Color(D.SURFACE_HI, 0.35), 9))
		t.set_stylebox("focus", name, _glow(_style(Color(0, 0, 0, 0), 9, D.ACCENT2, 2), Color(D.ACCENT2, 0.25), 8))
		t.set_color("font_color", name, D.TEXT)
		t.set_color("font_hover_color", name, Color.WHITE)
		t.set_color("font_pressed_color", name, D.TEXT)
		t.set_color("font_hover_pressed_color", name, Color.WHITE)
		t.set_font("font", name, D.FONT_SEMIBOLD)
	t.set_stylebox("normal", "CheckBox", StyleBoxEmpty.new())
	t.set_stylebox("pressed", "CheckBox", StyleBoxEmpty.new())
	t.set_icon("arrow", "OptionButton", _list_mark())
	t.set_icon("checked", "CheckButton", _switch(true))
	t.set_icon("unchecked", "CheckButton", _switch(false))
	t.set_icon("checked_disabled", "CheckButton", _switch(true, false))
	t.set_icon("unchecked_disabled", "CheckButton", _switch(false, false))
	t.set_icon("checked", "CheckBox", _check(true))
	t.set_icon("unchecked", "CheckBox", _check(false))
	t.set_stylebox("panel", "PanelContainer", _glow(_style(Color(D.SURFACE, 0.94), 16, Color(D.LINE, 0.8), 1),
		Color(0, 0, 0, 0.45), 22))
	t.set_stylebox("background", "ProgressBar", _style(D.SURFACE_HI, 6))
	var fill := _style(D.ACCENT, 6)
	fill.border_color = D.ACCENT_WARM
	fill.border_width_right = 40
	fill.border_blend = true
	t.set_stylebox("fill", "ProgressBar", fill)
	t.set_color("font_color", "ProgressBar", D.TEXT)
	var list := _style(Color(D.SURFACE, 0.9), 16, Color(D.LINE, 0.8), 1)
	list.content_margin_left = 10
	list.content_margin_right = 10
	t.set_stylebox("panel", "ItemList", list)
	var picked := _glow(_style(D.mix(D.SURFACE_HI, D.ACCENT, 0.4), 10, D.ACCENT, 0), Color(D.ACCENT, 0.2), 8)
	picked.border_width_left = 4
	t.set_stylebox("selected", "ItemList", picked)
	t.set_stylebox("selected_focus", "ItemList", picked)
	t.set_stylebox("hovered", "ItemList", _style(D.SURFACE_HI, 10))
	t.set_stylebox("hovered_selected", "ItemList", picked)
	t.set_stylebox("hovered_selected_focus", "ItemList", picked)
	t.set_stylebox("cursor", "ItemList", StyleBoxEmpty.new())
	t.set_stylebox("cursor_unfocused", "ItemList", StyleBoxEmpty.new())
	# Chosen with keys or a gamepad: the same blue glow as a button's (Godot hides it after a click).
	t.set_stylebox("focus", "ItemList", _style(Color(0, 0, 0, 0), 16, D.ACCENT2, 2))  # (a glow would tint the whole list)
	t.set_stylebox("focus", "HSlider", _glow(_style(Color(0, 0, 0, 0), 9, D.ACCENT2, 2), Color(D.ACCENT2, 0.25), 8))
	t.set_color("font_color", "ItemList", D.TEXT)
	t.set_color("font_selected_color", "ItemList", Color.WHITE)
	t.set_color("font_hovered_color", "ItemList", Color.WHITE)
	t.set_font("font", "ItemList", D.FONT_SEMIBOLD)
	t.set_constant("v_separation", "ItemList", 16)
	t.set_color("font_color", "Label", D.TEXT)
	t.set_stylebox("panel", "PopupMenu", _glow(_style(D.SURFACE, 10, D.LINE, 1), Color(0, 0, 0, 0.5), 16))
	t.set_stylebox("hover", "PopupMenu", _style(D.mix(D.SURFACE_HI, D.ACCENT, 0.35), 8))
	t.set_color("font_color", "PopupMenu", D.TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_font("font", "PopupMenu", D.FONT_SEMIBOLD)
	for name in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", name, _style(Color(D.BG, 0.7), 9, D.LINE, 1))
		t.set_stylebox("focus", name, _glow(_style(Color(D.BG, 0.8), 9, D.ACCENT, 2), Color(D.ACCENT, 0.2), 8))
		t.set_stylebox("read_only", name, _style(Color(D.BG, 0.4), 9, Color(D.LINE, 0.5), 1))
		t.set_color("font_color", name, D.TEXT)
		t.set_color("font_placeholder_color", name, Color(D.MUTED, 0.75))
		t.set_color("caret_color", name, D.ACCENT)
		t.set_color("selection_color", name, Color(D.ACCENT, 0.35))
	var track := _style(D.SURFACE_HI, 4, Color(D.LINE, 0.8), 1)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var done := _style(D.ACCENT, 4)
	done.border_color = D.ACCENT_WARM
	done.border_width_left = 24
	done.border_blend = true
	done.content_margin_top = 3
	done.content_margin_bottom = 3
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", done)
	t.set_stylebox("grabber_area_highlight", "HSlider", done)
	t.set_icon("grabber", "HSlider", _knob())
	t.set_icon("grabber_highlight", "HSlider", _knob(true))
	for bar in ["VScrollBar", "HScrollBar"]:
		var gutter := _style(Color(0, 0, 0, 0), 4)
		gutter.set_content_margin_all(3)
		t.set_stylebox("scroll", bar, gutter)
		t.set_stylebox("scroll_focus", bar, gutter)
		t.set_stylebox("grabber", bar, _style(Color(D.LINE, 0.9), 4))
		t.set_stylebox("grabber_highlight", bar, _style(Color(D.ACCENT, 0.7), 4))
		t.set_stylebox("grabber_pressed", bar, _style(D.ACCENT, 4))
	# Pop-up windows and dialogs: the game's own panels with a lit top edge, not the engine's grey.
	var frame := _glow(_style(D.SURFACE, 14, Color(D.LINE, 0.9), 1), Color(0, 0, 0, 0.6), 30)
	frame.border_width_top = 3
	frame.border_color = D.ACCENT
	frame.expand_margin_top = 44
	frame.expand_margin_left = 2
	frame.expand_margin_right = 2
	frame.expand_margin_bottom = 2
	t.set_stylebox("embedded_border", "Window", frame)
	var unfocused := frame.duplicate()
	unfocused.border_color = D.LINE
	t.set_stylebox("embedded_unfocused_border", "Window", unfocused)
	t.set_font("title_font", "Window", D.condensed())
	t.set_font_size("title_font_size", "Window", 22)
	t.set_color("title_color", "Window", D.TEXT)
	t.set_constant("title_height", "Window", 42)
	var inner := StyleBoxFlat.new()
	inner.bg_color = D.SURFACE
	inner.set_content_margin_all(18)
	t.set_stylebox("panel", "AcceptDialog", inner)
	t.set_stylebox("panel", "ConfirmationDialog", inner)
	t.set_stylebox("panel", "TooltipPanel", _style(D.SURFACE_HI, 8, D.LINE, 1))
	t.set_color("font_color", "TooltipLabel", D.TEXT)
	return t


static func label(text: String, size := 18, color := D.TEXT, bold := false, wrap := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if bold:
		l.add_theme_font_override("font", D.font(true))
	if wrap:  # only where asked: in a row with no width, wrapping breaks after every letter
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(120, 0)
	return l


static func card_style(selected := false) -> Dictionary:
	## Big two-line choice tiles (the welcome's instruments): upright, not slanted.
	var normal := _style(Color(D.SURFACE_HI, 0.85), 14, Color(D.LINE, 0.9), 1)
	var hover := _glow(_style(D.mix(D.SURFACE_HI, D.ACCENT, 0.12), 14, Color(D.ACCENT, 0.7), 1), Color(D.ACCENT, 0.2), 8)
	var chosen := _glow(_style(D.mix(D.SURFACE_HI, D.ACCENT, 0.35), 14, D.ACCENT, 2), Color(D.ACCENT, 0.28), 10)
	var focus := _glow(_style(Color(0, 0, 0, 0), 14, D.ACCENT2, 2), Color(D.ACCENT2, 0.25), 8)
	return {"normal": chosen if selected else normal, "hover": chosen if selected else hover, "pressed": chosen,
		"focus": focus}


static func shorten(l: Label) -> void:
	## Beside buttons: it takes the room that's left, and ends in "…" when that isn't enough.
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.tooltip_text = l.text
	l.mouse_filter = Control.MOUSE_FILTER_PASS


static func heading(text: String, size := 40, color := D.TEXT) -> Label:
	## Screen titles: Barlow Condensed ExtraBold Italic, capitals, spaced a little.
	var l := Label.new()
	l.text = text.to_upper()
	var f := FontVariation.new()
	f.base_font = D.display()
	f.spacing_glyph = 1
	l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(D.ACCENT, 0.35))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 0)
	l.add_theme_constant_override("shadow_outline_size", 12)
	return l


static func button(text: String, on_press: Callable, primary := false, min_size := Vector2(0, 52)) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	if primary:
		b.set_meta("primary", true)  # (its own sound: ui_sounds.gd)
		b.add_theme_stylebox_override("normal", primary_style())
		b.add_theme_stylebox_override("hover", primary_style("hover"))
		b.add_theme_stylebox_override("pressed", primary_style("hover"))
		var focus := _glow(_style(Color(0, 0, 0, 0), 9, Color.WHITE, 2), Color(D.ACCENT, 0.4), 8)
		_lean(focus, 58.0)
		b.add_theme_stylebox_override("focus", focus)
		b.add_theme_font_size_override("font_size", 23)
	b.pressed.connect(on_press)
	return b


static func segmented(options: Array, current, on_change: Callable) -> HBoxContainer:
	## options: [[value, text, enabled]]. Toggle buttons in a group (spaced for their slant).
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var group := ButtonGroup.new()
	for opt in options:
		var b := Button.new()
		b.text = opt[1]
		b.toggle_mode = true
		b.button_group = group
		b.disabled = not opt[2]
		b.button_pressed = opt[0] == current
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 46)
		b.clip_text = true  # a long option shortens with "…" rather than widening the screen
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.tooltip_text = opt[1]
		b.add_theme_font_size_override("font_size", 16 if compact() else 18)
		var value = opt[0]
		b.pressed.connect(func(): on_change.call(value))
		row.add_child(b)
	row.resized.connect(_fit_words.bind(row))
	return row


static func _fit_words(row: HBoxContainer) -> void:
	## One size for the whole row, small enough for its longest word (some languages need it), and slimmer edges
	## where the words would be hard to read otherwise.
	var usual := 16 if compact() else 18
	var count := row.get_child_count()
	var share := (row.size.x - row.get_theme_constant("separation") * (count - 1)) / count  # (they haven't been told their size yet)
	for slim in [false, true]:
		var fits := usual
		for b in row.get_children():
			for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
				b.remove_theme_stylebox_override(state)
				if slim:
					var style: StyleBox = b.get_theme_stylebox(state).duplicate()
					style.content_margin_left = 4
					style.content_margin_right = 4
					b.add_theme_stylebox_override(state, style)
			var edge: StyleBox = b.get_theme_stylebox("normal")
			var room := share - edge.get_margin(SIDE_LEFT) - edge.get_margin(SIDE_RIGHT)
			var wide: float = b.get_theme_font("font").get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, usual).x
			if wide > room and wide > 0.0:
				fits = mini(fits, int(usual * room / wide))
		for b in row.get_children():
			b.add_theme_font_size_override("font_size", maxi(12, fits))
		if fits >= 12:
			return


static var _chosen_knob: ImageTexture


static func slider(text: String, value: float, lo: float, hi: float, step: float, fmt: Callable,
		on_change: Callable) -> VBoxContainer:
	var box := VBoxContainer.new()
	var head := HBoxContainer.new()
	var name := label(text, 15, D.MUTED)
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var shown := label(fmt.call(value), 15, D.TEXT, true)
	head.add_child(name)
	head.add_child(shown)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(0, 32)
	s.accessibility_name = text  # (what a screen reader says, with the value as the game shows it)
	s.focus_entered.connect(func():  # Godot shows nothing when a slider is chosen with keys: a ringed knob does
		if s.has_focus(true):
			if _chosen_knob == null:
				_chosen_knob = _knob(true, true)
			s.add_theme_icon_override("grabber", _chosen_knob)
			s.add_theme_icon_override("grabber_highlight", _chosen_knob))  # (what a focused slider draws)
	s.focus_exited.connect(func():
		s.remove_theme_icon_override("grabber")
		s.remove_theme_icon_override("grabber_highlight"))
	s.accessibility_description = fmt.call(value)
	s.value_changed.connect(func(v):
		shown.text = fmt.call(v)
		s.accessibility_description = shown.text
		on_change.call(v))
	box.add_child(head)
	box.add_child(s)
	return box


static func toggle(text: String, value: bool, on_change: Callable) -> CheckButton:
	var c := CheckButton.new()
	c.text = text
	c.button_pressed = value
	c.custom_minimum_size = Vector2(0, 44)
	c.clip_text = true
	c.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	c.tooltip_text = text
	c.toggled.connect(on_change)
	return c


static func view_size() -> Vector2:
	return (Engine.get_main_loop() as SceneTree).root.get_visible_rect().size


static func compact() -> bool:
	## True on a phone-sized canvas: short screens fold their extra buttons away.
	return view_size().y < 640.0


static func dialog_column(width: float) -> VBoxContainer:
	## The contents of a pop-up window, `width` across if the screen has room. Labels added to it
	## are told that width: a window measures itself before it lays them out, and would otherwise
	## make room for text wrapped into a narrow, very tall column.
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(minf(width, view_size().x - 80.0), 0)
	v.add_theme_constant_override("separation", 10)
	v.child_entered_tree.connect(func(c):
		if c is Label:
			c.custom_minimum_size.x = v.custom_minimum_size.x
			c.size = Vector2(v.custom_minimum_size.x, 0))
	return v


static func language_choice(main: Node, changed: Callable) -> OptionButton:
	## Every language the game has, by its own name.
	var pick := OptionButton.new()
	pick.fit_to_longest_item = false
	pick.clip_text = true
	pick.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	pick.custom_minimum_size = Vector2(0, 46)
	var codes := [""]
	pick.add_item(Words.t("The computer's language"))
	for language in Words.available():
		codes.append(language[0])
		pick.add_item(language[1] if language[2] else Words.t("%s (first draft)") % language[1])
	pick.select(maxi(0, codes.find(main.settings.data["language"])))
	pick.item_selected.connect(func(i):
		main.set_language(codes[i])
		changed.call_deferred())
	return pick


static func file_dialog(parent: Node, mode: FileDialog.FileMode, filters: Array) -> FileDialog:
	var dialog := FileDialog.new()
	dialog.file_mode = mode
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.filters = PackedStringArray(filters.map(func(f): return "%s ; %s" % [str(f).get_slice(" ; ", 0), Words.t(str(f).get_slice(" ; ", 1))]))
	parent.add_child(dialog)
	return dialog


static func with_ending(path: String, ending: String) -> String:
	## The file somebody chose, with its ending if they left it off. (Android's "content://" names
	## aren't paths: they're used as they are.)
	return path if path.to_lower().ends_with(ending) or path.begins_with("content://") else path + ending


static func slant_room(child: Control) -> MarginContainer:
	## A little room at the sides of a scrolled column, so slanted buttons aren't clipped.
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 10)
	m.add_theme_constant_override("margin_right", 10)
	m.add_theme_constant_override("margin_top", 4)
	m.add_theme_constant_override("margin_bottom", 8)
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_child(child)
	return m


static func to_the_edges(shade: Control, content: Control, insets: Vector4) -> void:
	## A shade over a screen that keeps clear of rounded corners (main.gd's `insets`) covers those edges too; what's on it
	## stays clear of them.
	shade.offset_left = -insets.x
	shade.offset_top = -insets.y
	shade.offset_right = insets.z
	shade.offset_bottom = insets.w
	content.offset_left = insets.x
	content.offset_top = insets.y
	content.offset_right = -insets.z
	content.offset_bottom = -insets.w


static func margin(child: Control, px := 24) -> MarginContainer:
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, px)
	m.add_child(child)
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return m
