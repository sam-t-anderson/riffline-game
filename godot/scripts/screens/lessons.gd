## Tutorials: built-in lessons per instrument, with a tick for each one finished.
extends Control

const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Lessons := preload("res://scripts/lessons.gd")

const HOW_TO_CONNECT := {
	"guitar": "Plug your guitar into your audio interface and turn on listening in Settings.",
	"bass": "Plug your bass into your audio interface and turn on listening in Settings.",
	"keys": "Connect your keyboard by USB (MIDI). No keyboard? Turn on the computer keyboard in Settings.",
	"drums": "Connect your e-kit by USB (MIDI). Re-map pads in Settings if a drum doesn't register.",
	"pads": "Connect your Launchpad by USB and switch it to its Drum layout.",
	"vocals": "Plug in a microphone and turn on listening in Settings. Loudspeakers are fine; headphones are better.",
}

var main: Node
var instrument := ""
var select_id := ""
var all: Dictionary = {}
var _list: ItemList
var _details: VBoxContainer
var _footer: HBoxContainer  ## the Start button, always in reach under the details
var _picker: Control


func _ready() -> void:
	all = Lessons.tutorials()
	if instrument == "":
		instrument = main.settings.data["play_as"]
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	var top := HBoxContainer.new()
	var heading := UI.heading(tr("Tutorials"), 40)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(heading)
	top.add_child(UI.button(tr("Back"), func(): main.show_menu(), false, Vector2(120, 46)))
	root.add_child(top)
	var picker_row := HBoxContainer.new()
	_picker = Control.new()
	picker_row.add_child(_picker)
	root.add_child(picker_row)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 20)
	root.add_child(body)
	_list = ItemList.new()
	_list.accessibility_name = tr("Tutorials")
	_list.custom_minimum_size = Vector2(350 if UI.compact() else 420, 0)
	_list.add_theme_font_size_override("font_size", 18)
	_list.item_selected.connect(_show)
	_list.item_activated.connect(func(i): _start(all[instrument][i]))
	body.add_child(_list)
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true  # (moving through it with keys, a pad or a screen reader shows what's chosen)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_details = VBoxContainer.new()
	_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_details.add_theme_constant_override("separation", 10)
	scroll.add_child(UI.slant_room(_details))
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	column.add_child(scroll)
	_footer = HBoxContainer.new()
	column.add_child(UI.slant_room(_footer))
	panel.add_child(UI.margin(column, 12 if UI.compact() else 20))
	body.add_child(panel)
	add_child(UI.margin(root, 20))
	_fill()


func _fill() -> void:
	var options := []
	for p in Instruments.PLAY_AS:
		options.append([p, Instruments.name_of(p), true])
	var picker := UI.segmented(options, instrument, func(v):
		instrument = v
		select_id = ""
		_fill())
	picker.custom_minimum_size = Vector2(minf(700.0, get_viewport_rect().size.x - 40.0), 0)
	_picker.replace_by(picker)
	_picker = picker
	var done: Dictionary = main.settings.data["lessons_done"]
	var lessons: Array = all[instrument]
	_list.clear()
	var pick := -1
	for i in lessons.size():
		var l: Dictionary = lessons[i]
		_list.add_item("%s  %d. %s" % ["✓" if done.get(l["id"], false) else "   ", i + 1, tr(l["title"])])
		if l["id"] == select_id or (pick < 0 and select_id == "" and not done.get(l["id"], false)):
			pick = i
	pick = maxi(0, pick)
	_list.select(pick)
	_show(pick)


func _show(index: int) -> void:
	for child in _details.get_children() + _footer.get_children():
		child.queue_free()
	var l: Dictionary = all[instrument][index]
	select_id = l["id"]
	var done: bool = main.settings.data["lessons_done"].get(l["id"], false)
	_details.add_child(UI.label(tr(l["title"]) + (tr("   ✓ done") if done else ""), 26, D.TEXT, true))
	_details.add_child(UI.label(tr(l["description"]), 17, D.TEXT, false, true))
	for i in l["steps"].size():
		var s: Dictionary = l["steps"][i]
		_details.add_child(UI.label("%d. %s" % [i + 1, tr(s["title"])], 16, D.TEXT, true))
		var text := UI.label(tr(s["text"]), 14, D.MUTED, false, true)
		var indent := MarginContainer.new()
		indent.add_theme_constant_override("margin_left", 22)
		indent.add_child(text)
		_details.add_child(indent)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 8)
	_details.add_child(spacer)
	_details.add_child(UI.label(tr(HOW_TO_CONNECT[instrument]), 14, D.MUTED, false, true))
	var start := UI.button(tr("Start lesson") if not done else tr("Play it again"), _start.bind(l), true, Vector2(0, 56))
	start.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer.add_child(start)


func _start(l: Dictionary) -> void:
	main.settings.data["play_as"] = instrument
	main.show_play(l["song"], l["play_as"], l)
