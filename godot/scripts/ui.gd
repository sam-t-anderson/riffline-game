## The look of every menu (dark, large touch targets) and small builders for
## the screens, which are made in code rather than in the editor.
extends RefCounted

const D := preload("res://scripts/draw.gd")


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
	return s


static func make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 18
	var button := Color8(38, 44, 70)
	t.set_stylebox("normal", "Button", _style(button))
	t.set_stylebox("hover", "Button", _style(Color8(52, 60, 96)))
	t.set_stylebox("pressed", "Button", _style(D.mix(D.ACCENT, button, 0.35), 10, D.ACCENT, 2))
	t.set_stylebox("disabled", "Button", _style(Color8(30, 33, 48)))
	t.set_stylebox("focus", "Button", _style(Color(0, 0, 0, 0), 10, D.ACCENT, 2))
	t.set_color("font_color", "Button", D.TEXT)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color8(100, 106, 130))
	t.set_constant("h_separation", "Button", 8)
	for name in ["OptionButton", "CheckButton"]:
		t.set_stylebox("normal", name, _style(button))
		t.set_stylebox("hover", name, _style(Color8(52, 60, 96)))
		t.set_stylebox("pressed", name, _style(Color8(52, 60, 96)))
		t.set_stylebox("focus", name, _style(Color(0, 0, 0, 0), 10, D.ACCENT, 2))
		t.set_color("font_color", name, D.TEXT)
	t.set_stylebox("panel", "PanelContainer", _style(Color8(20, 24, 40), 12, Color8(50, 56, 84), 1))
	t.set_stylebox("background", "ProgressBar", _style(Color8(44, 50, 78), 5))
	t.set_stylebox("fill", "ProgressBar", _style(D.ACCENT, 5))
	t.set_stylebox("panel", "ItemList", _style(Color8(20, 24, 40), 12, Color8(50, 56, 84), 1))
	t.set_stylebox("selected", "ItemList", _style(D.mix(D.ACCENT, Color8(20, 24, 40), 0.5), 8))
	t.set_stylebox("selected_focus", "ItemList", _style(D.mix(D.ACCENT, Color8(20, 24, 40), 0.4), 8))
	t.set_stylebox("hovered", "ItemList", _style(Color8(40, 46, 72), 8))
	t.set_stylebox("focus", "ItemList", StyleBoxEmpty.new())
	t.set_color("font_color", "ItemList", D.TEXT)
	t.set_constant("v_separation", "ItemList", 14)
	t.set_color("font_color", "Label", D.TEXT)
	t.set_stylebox("panel", "PopupMenu", _style(Color8(28, 32, 52), 10))
	var track := _style(Color8(50, 56, 84), 4)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var fill := _style(D.ACCENT, 4)
	fill.content_margin_top = 3
	fill.content_margin_bottom = 3
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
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


static func button(text: String, on_press: Callable, primary := false, min_size := Vector2(0, 52)) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	if primary:
		b.add_theme_stylebox_override("normal", _style(D.ACCENT))
		b.add_theme_stylebox_override("hover", _style(D.mix(D.ACCENT, Color.WHITE, 0.15)))
		b.add_theme_font_override("font", D.font(true))
	b.pressed.connect(on_press)
	return b


static func segmented(options: Array, current, on_change: Callable) -> HBoxContainer:
	## options: [[value, text, enabled]]. Toggle buttons in a group.
	var row := HBoxContainer.new()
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
		var value = opt[0]
		b.pressed.connect(func(): on_change.call(value))
		row.add_child(b)
	return row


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
	s.value_changed.connect(func(v):
		shown.text = fmt.call(v)
		on_change.call(v))
	box.add_child(head)
	box.add_child(s)
	return box


static func toggle(text: String, value: bool, on_change: Callable) -> CheckButton:
	var c := CheckButton.new()
	c.text = text
	c.button_pressed = value
	c.custom_minimum_size = Vector2(0, 44)
	c.toggled.connect(on_change)
	return c


static func margin(child: Control, px := 24) -> MarginContainer:
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, px)
	m.add_child(child)
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return m
