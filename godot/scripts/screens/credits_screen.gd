## Credits: who made the parts of the game, with every licence text to read.
extends Control

const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Credits := preload("res://scripts/credits.gd")

var main: Node
var back := Callable()  ## where Back goes
var pages: Array = []
var _list: ItemList
var _title: Label
var _text: RichTextLabel


func _ready() -> void:
	pages = Credits.pages(Credits.find_third_party(main.importer.engine))
	var small := UI.compact()
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10 if small else 16)
	var top := HBoxContainer.new()
	var heading := UI.heading(tr("Credits and licences"), 40)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(heading)
	top.add_child(UI.button(tr("Back"), func(): (back if back.is_valid() else main.show_menu).call(), false, Vector2(120, 46)))
	root.add_child(top)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 20)
	root.add_child(body)
	_list = ItemList.new()
	_list.accessibility_name = tr("Credits")
	_list.custom_minimum_size = Vector2(290 if small else 360, 0)
	_list.add_theme_font_size_override("font_size", 17)
	for p in pages:
		_list.add_item(("      " if p["part"] else "") + p["title"])
		if p["part"]:
			_list.set_item_custom_fg_color(_list.item_count - 1, D.MUTED)
		_list.set_item_tooltip(_list.item_count - 1, p["title"])
	_list.item_selected.connect(show_page)
	body.add_child(_list)
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	_title = UI.label("", 24, D.TEXT, true)
	_title.clip_text = true
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	column.add_child(_title)
	_text = RichTextLabel.new()  # (plain text: licences are full of square brackets)
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text.selection_enabled = true
	_text.threaded = true  # some are very long
	_text.add_theme_font_size_override("normal_font_size", 15)
	_text.add_theme_color_override("default_color", D.mix(D.TEXT, D.MUTED, 0.35))
	column.add_child(_text)
	panel.add_child(UI.margin(column, 12 if small else 22))
	body.add_child(panel)
	add_child(UI.margin(root, 14 if small else 24))
	_list.select(0)
	show_page(0)


func show_page(i: int) -> void:
	_title.text = pages[i]["title"]
	_text.text = pages[i]["text"]
	_text.scroll_to_line(0)
