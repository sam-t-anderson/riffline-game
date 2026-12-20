## Today's practice: the steps, what's done, and one button to carry on.
extends Control

const Words := preload("res://scripts/words.gd")
const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Songs := preload("res://scripts/songs.gd")
const Daily := preload("res://scripts/daily.gd")
const Instruments := preload("res://scripts/instruments.gd")

var main: Node


func _ready() -> void:
	var small := UI.compact()
	var made: Dictionary = main.todays_plan()
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8 if small else 14)
	var top := HBoxContainer.new()
	var heading := UI.heading(tr("Today's practice"), 40)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(heading)
	top.add_child(UI.button(tr("Back"), func(): main.show_menu(), false, Vector2(120, 46)))
	root.add_child(top)
	var none: bool = not true in made["done"]
	if none:  # not started: any instrument
		root.add_child(UI.segmented(Instruments.PLAY_AS.map(func(p): return [p, Instruments.name_of(p), true]), made["play_as"], func(v):
			main.settings.data["play_as"] = v
			main.show_daily()))
	var next := Daily.next_step(made)
	var streak: int = main.scores.day_streak()
	var words := tr("About ten minutes on %s.") % Words.in_sentence(Instruments.name_of(made["play_as"]))
	if made["steps"].is_empty():
		words = tr("Nothing to suggest for %s yet: add a song with that part.") % Words.in_sentence(Instruments.name_of(made["play_as"]))
	elif next < 0:
		words = (tr("That's today done. %d days in a row!") % streak) if streak > 1 else tr("That's today done. See you tomorrow.")
	root.add_child(UI.label(words, 16 if small else 19, D.GOOD if next < 0 and not made["steps"].is_empty() else D.MUTED, true, true))
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true  # (moving through it with keys, a pad or a screen reader shows what's chosen)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6 if small else 12)
	for i in made["steps"].size():
		list.add_child(_card(i, made["steps"][i], made["done"][i], i == next))
	scroll.add_child(UI.slant_room(list))
	root.add_child(scroll)
	if next >= 0:
		root.add_child(UI.button(tr("Start") if none else tr("Next step"), main.start_daily_step.bind(next), true, Vector2(0, 50 if small else 60)))
	else:
		root.add_child(UI.button(tr("Choose a song"), func(): main.show_library(), true, Vector2(0, 50 if small else 60)))
	add_child(UI.margin(root, 14 if small else 24))


func _card(i: int, step: Dictionary, done: bool, next: bool) -> PanelContainer:
	var card := PanelContainer.new()
	var tint := D.GOOD if done else (D.ACCENT if next else D.LINE)
	card.add_theme_stylebox_override("panel", UI._style(Color(D.SURFACE_HI, 0.75 if next else 0.45), 14, Color(tint, 0.9), 2))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	var small := UI.compact()  # phones: all three steps fit without scrolling
	var number := UI.heading(tr("Done") if done else str(i + 1), 20 if done else 34, tint if tint != D.LINE else D.MUTED)
	number.custom_minimum_size = Vector2(62, 0)
	number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(number)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if small:
		words.add_theme_constant_override("separation", 0)
	else:
		words.add_child(UI.label({"lesson": tr("Warm-up"), "bars": tr("The hard part"), "song": tr("Play a song")}[step["kind"]], 14, D.MUTED, true))
	var title := UI.label(step["title"], 19 if small else 22, D.TEXT, true)
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	words.add_child(title)
	words.add_child(UI.label(step["why"], 15, D.MUTED, false, true))
	row.add_child(words)
	if not next:
		var b := UI.button(tr("Again") if done else tr("Start"), main.start_daily_step.bind(i), false, Vector2(110, 42 if small else 46))
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(b)
	card.add_child(UI.margin(row, 8 if small else 18))
	return card
