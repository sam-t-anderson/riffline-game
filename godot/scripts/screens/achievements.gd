## The Achievements screen: every achievement, unlocked ones first with the day they were earned.
extends Control

const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Achievements := preload("res://scripts/achievements.gd")

var main: Node


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	margin.add_child(root)
	var top := HBoxContainer.new()
	var got: int = main.achievements.count()
	var heading := UI.heading(tr("Achievements  ·  %d of %d") % [got, Achievements.LIST.size()], 40)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(heading)
	top.add_child(UI.button(tr("Back"), func(): main.show_progress(), false, Vector2(120, 46)))
	root.add_child(top)
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true  # (moving through it with keys, a pad or a screen reader shows what's chosen)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(grid)
	var order: Array = Achievements.LIST.duplicate()
	order.sort_custom(func(a, b): return int(main.achievements.is_unlocked(a["id"])) > int(main.achievements.is_unlocked(b["id"])))
	for a in order:
		grid.add_child(_card(a))


func _card(a: Dictionary) -> Control:
	var done: bool = main.achievements.is_unlocked(a["id"])
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = D.mix(D.SURFACE_HI, D.GOLD, 0.08) if done else Color(D.SURFACE, 0.9)
	style.border_color = D.GOLD if done else Color(D.LINE, 0.8)
	if done:
		style.shadow_color = Color(D.GOLD, 0.15)
		style.shadow_size = 8
	style.set_border_width_all(2 if done else 1)
	style.set_corner_radius_all(10)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)
	box.add_child(UI.label(("★  " if done else "") + tr(str(a["title"])), 20, D.GOLD if done else D.MUTED, true))
	box.add_child(UI.label(tr(str(a["text"])), 15, D.TEXT if done else D.MUTED, false, true))
	if done:
		var when := Time.get_date_string_from_unix_time(int(main.achievements.data["unlocked"][a["id"]]))
		box.add_child(UI.label(tr("Earned %s") % when, 13, Color(D.GOLD, 0.8)))
	return panel
