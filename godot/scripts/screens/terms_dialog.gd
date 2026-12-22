## Somebody else's terms, to be accepted before their files are fetched (NVIDIA's libraries: engine_download.gd).
extends ConfirmationDialog

const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")

var terms := ""  ## their text, as they give it out
var packages := 0  ## how many packages come...
var size_text := ""  ## ...and how much that is


func _ready() -> void:
	title = tr("NVIDIA's terms")
	ok_button_text = tr("I accept: download")
	cancel_button_text = tr("No, thanks")
	var room := UI.view_size()
	var box := UI.dialog_column(760)
	box.add_child(UI.label(tr("To separate songs on your graphics card, Riffline needs %d packages of NVIDIA's (%s). They come from NVIDIA's own pages on pypi.org, under NVIDIA's terms, which only an adult can accept. Without them everything works as before, on the processor.")
		% [packages, size_text], 15, D.TEXT, false, true))
	var text := RichTextLabel.new()  # (plain text: licences are full of square brackets)
	text.accessibility_name = title
	text.focus_mode = Control.FOCUS_ALL  # (to scroll with the keys)
	text.selection_enabled = true
	text.threaded = true  # it's very long
	text.custom_minimum_size = Vector2(0, clampf(room.y - 330.0, 120.0, 420.0))
	text.add_theme_font_size_override("normal_font_size", 14)
	text.add_theme_color_override("default_color", D.mix(D.TEXT, D.MUTED, 0.35))
	text.text = terms
	box.add_child(text)
	add_child(box)
	about_to_popup.connect(func(): get_cancel_button().grab_focus.call_deferred())  # (Enter by mistake accepts nothing)
