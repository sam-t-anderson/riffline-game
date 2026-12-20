## Exact notes from a MIDI file or a score: which of its parts each instrument plays.
## The analyser (src/riffline/engine/written.py) then lines them up with the song's recording.
extends ConfirmationDialog

const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Songs := preload("res://scripts/songs.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Words := preload("res://scripts/words.gd")
const PARTS := ["guitar", "bass", "keys", "drums", "vocals"]

var song := {}
var about := {}  ## what's in the file: {title, kind, parts: [...], suggest: {instrument: [part numbers]}}
var file := ""
var picks := {}  ## instrument -> its OptionButton; an item's metadata is a list of part numbers

signal chosen(use: Dictionary)


static func summary(chart: Dictionary) -> String:
	## Where a song's notes come from, for the song list.
	var from: Dictionary = chart.get("analysis", {}).get("from", {})
	var files := []
	for name in from:
		if not from[name]["file"] in files:
			files.append(from[name]["file"])
	return ", ".join(files)


static func result_text(result: Dictionary) -> String:
	## What happened, from the analyser's answer.
	var names := []
	for name in result.get("notes", {}):
		names.append(Instruments.name_of(name))
	var text: String = Words.t("Exact notes are in: %s.") % ", ".join(names)
	var shift := int(result.get("shift", 0))
	if shift != 0:
		text += " " + TranslationServer.translate_plural("The file is in another key, so its notes moved %d semitone to match.",
			"The file is in another key, so its notes moved %d semitones to match.", absi(shift)) % absi(shift)
	if not result.get("sure", true):
		text += " " + Words.t("There were only drums to go by, so check that they line up.")
	return text


func _ready() -> void:
	var name_of_song := Songs.title(song)
	title = tr("Exact notes: %s") % (name_of_song if name_of_song.length() <= 44 else name_of_song.left(42).strip_edges() + "…")
	ok_button_text = tr("Line them up")
	cancel_button_text = tr("Cancel")
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(560, 0)
	box.add_theme_constant_override("separation", 10)
	box.add_child(UI.label(tr("Which part of %s is for which instrument? Riffline finds when each note is played in your recording. Instruments you leave out stay as they are.")
		% file.get_file(), 15, D.TEXT, false, true))
	if song["chart"].get("analysis", {}).get("edited", false):
		box.add_child(UI.label(tr("You've fixed this chart by hand. The parts you choose here lose those fixes."), 14, D.GOLD, false, true))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 8)
	for name in PARTS:
		grid.add_child(UI.label(Instruments.name_of(name), 16))
		var pick := _options(name)
		picks[name] = pick
		grid.add_child(pick)
	box.add_child(grid)
	var scroll := ScrollContainer.new()  # (a phone's screen is too low for it all)
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(580, 250 if UI.compact() else 360)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	add_child(scroll)
	confirmed.connect(func(): chosen.emit(use()))


func _options(name: String) -> OptionButton:
	var pick := OptionButton.new()
	pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pick.custom_minimum_size = Vector2(0, 40)
	pick.clip_text = true
	pick.fit_to_longest_item = false
	pick.add_item(tr("Leave as it is"))
	pick.set_item_metadata(0, [])
	var fitting := []
	var same := []  # parts for this very instrument: two hands of a piano, a kit in pieces
	for i in about["parts"].size():
		var part: Dictionary = about["parts"][i]
		if bool(part["drums"]) == (name == "drums"):
			fitting.append([i])
			if part["role"] == name:
				same.append(i)
	var wanted: Array = about["suggest"].get(name, []).map(func(n): return int(n))
	if name in ["keys", "drums"] and same.size() > 1:
		fitting.append(same)
	if wanted.size() > 1 and not wanted in fitting:
		fitting.append(wanted)
	for numbers in fitting:
		var notes := 0
		var names := []
		for i in numbers:
			notes += int(about["parts"][i]["notes"])
			names.append(str(about["parts"][i]["name"]))
		pick.add_item(tr_n("%s (%d note)", "%s (%d notes)", notes) % [" + ".join(names), notes])
		pick.set_item_metadata(pick.item_count - 1, numbers)
		if numbers == wanted:
			pick.select(pick.item_count - 1)
	pick.disabled = pick.item_count == 1
	return pick


func use() -> Dictionary:
	## {instrument: [part numbers]} for those that get new notes.
	var out := {}
	for name in picks:
		var numbers: Array = picks[name].get_selected_metadata()
		if not numbers.is_empty():
			out[name] = numbers
	return out
