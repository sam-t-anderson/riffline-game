## Progress: how much you've practised, how each instrument is going, songs a nudge away from a
## better grade, and the way to the achievements.
extends Control

const Words := preload("res://scripts/words.gd")
const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Songs := preload("res://scripts/songs.gd")
const Progress := preload("res://scripts/progress.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Achievements := preload("res://scripts/achievements.gd")
const Calendar := preload("res://scripts/practice_calendar.gd")
const Trend := preload("res://scripts/trend_chart.gd")
const Covers := preload("res://scripts/covers.gd")
const Backup := preload("res://scripts/backup.gd")

const TREND_WEEKS := 12

var _choice: HBoxContainer  ## the instruments for the weekly chart
var main: Node
var today := ""  ## a date to pretend it is (tests and screenshots)
var _instrument := ""
var _trend_box: VBoxContainer


func _ready() -> void:
	var small := UI.compact()
	if today == "":
		today = Time.get_date_string_from_system()
	var data: Dictionary = main.scores.data
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 16)
	var heading := UI.heading(tr("Progress"), 40)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(heading)
	top.add_child(UI.button(tr("Achievements  %d / %d") % [main.achievements.count(), Achievements.LIST.size()],
		func(): main.show_achievements(), false, Vector2(220, 46)))
	top.add_child(UI.button(tr("Back"), func(): main.show_menu(), false, Vector2(120, 46)))
	root.add_child(top)
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true  # (moving through it with keys, a pad or a screen reader shows what's chosen)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 16)
	scroll.add_child(UI.slant_room(page))
	root.add_child(scroll)
	var streak: int = main.scores.day_streak(today)
	var facts := HBoxContainer.new()
	facts.add_theme_constant_override("separation", 14)
	var songs := Songs.list_songs()
	for f in [[str(streak), tr_n("day in a row", "days in a row", streak), D.GOLD],
			["%d" % roundi(main.scores.week_seconds(today) / 60.0), tr("minutes this week"), D.ACCENT2],
			["%.1f" % Progress.hours(data["days"]), tr("hours in all"), D.GOOD],
			[str(songs.filter(func(s): return main.scores.last_played(s["id"]) > 0).size()), tr("songs played"), D.ACCENT]]:
		facts.add_child(_fact(f[0], f[1], f[2]))
	page.add_child(facts)
	page.add_child(_panel(tr("Practice, day by day"), func(box: VBoxContainer):
		var cal := Calendar.new()
		cal.days = data["days"]
		cal.today = today
		box.add_child(cal)))
	var columns: BoxContainer = VBoxContainer.new() if small else HBoxContainer.new()
	columns.add_theme_constant_override("separation", 16)
	_instrument = main.settings.data["play_as"]
	for p in Instruments.PLAY_AS:  # one there's something to show for
		if Progress.runs_of(data["history"], _instrument).is_empty() and not Progress.runs_of(data["history"], p).is_empty():
			_instrument = p
	columns.add_child(_panel(tr("Accuracy, week by week"), func(box: VBoxContainer):
		_trend_box = VBoxContainer.new()
		_trend_box.add_theme_constant_override("separation", 10)
		var options := Instruments.PLAY_AS.map(func(p): return [p, Instruments.name_of(p), not Progress.runs_of(data["history"], p).is_empty()])
		_choice = UI.segmented(options, _instrument, func(v):
			_instrument = v
			_show_trend())
		box.add_child(_choice)
		box.add_child(_trend_box)))
	columns.add_child(_panel(tr("Within reach"), func(box: VBoxContainer): _reach(box, Progress.within_reach(data["bests"], songs))))
	page.add_child(columns)
	page.add_child(_panel(tr("Keep it safe"), func(box: VBoxContainer):
		box.add_child(UI.label(tr("One file with your scores, practice, achievements, setlists and settings (not the songs). "
			+ "Bring it in on another computer or phone, or after reinstalling: it adds to what's there, and the better score always stays."),
			15, D.MUTED, false, true))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		for spec in [[tr("Save a backup…"), _save_backup], [tr("Bring one in…"), _open_backup]]:
			var b := UI.button(spec[0], spec[1], false, Vector2(0, 48))
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(b)
		box.add_child(row)))
	_show_trend()
	add_child(UI.margin(root, 12 if small else 20))


func _fact(number: String, words: String, color: Color) -> PanelContainer:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UI._style(Color(D.SURFACE_HI, 0.6), 14, Color(color, 0.5), 2))
	var box := VBoxContainer.new()
	var big := UI.heading(number, 36 if UI.compact() else 46, color)
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(big)
	var small := UI.label(words, 15, D.MUTED)
	small.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(small)
	card.add_child(UI.margin(box, 10))
	return card


func _panel(title: String, fill: Callable) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	box.add_child(UI.label(title, 18, D.TEXT, true))
	fill.call(box)
	panel.add_child(UI.margin(box, 16))
	return panel


func _show_trend() -> void:
	for c in _trend_box.get_children():
		c.queue_free()
	var runs := Progress.runs_of(main.scores.data["history"], _instrument)
	var chart := Trend.new()
	chart.weeks = Progress.weekly(runs, today, TREND_WEEKS)
	_trend_box.add_child(chart)
	var words := tr("No finished songs on %s yet.") % Words.in_sentence(Instruments.name_of(_instrument))
	if not runs.is_empty():
		words = tr_n("%d finished run.", "%d finished runs.", runs.size()) % runs.size() + " " + tr_n("%d song played.", "%d songs played.", _count_songs(runs)) % _count_songs(runs)
	_trend_box.add_child(UI.label(words, 14, D.MUTED, false, true))


func _dialog(mode: FileDialog.FileMode) -> FileDialog:
	var dialog := FileDialog.new()
	dialog.file_mode = mode
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.filters = PackedStringArray(["*.json ; Riffline backups"])
	dialog.current_file = "riffline-backup-%s.json" % Time.get_date_string_from_system()
	add_child(dialog)
	return dialog


func _save_backup() -> void:
	var dialog := _dialog(FileDialog.FILE_MODE_SAVE_FILE)
	dialog.file_selected.connect(func(path: String):
		var error := Backup.save(main, path if path.get_extension() != "" else path + ".json")
		main.notify(error if error != "" else tr("Backup saved.")))
	dialog.popup_centered_ratio(0.7)


func _open_backup() -> void:
	var dialog := _dialog(FileDialog.FILE_MODE_OPEN_FILE)
	dialog.current_file = ""
	dialog.file_selected.connect(func(path: String):
		var backup := Backup.read(FileAccess.get_file_as_string(path))
		if backup.is_empty():
			main.notify(tr("That isn't a Riffline backup."))
		else:
			_ask_bring_in(backup))
	dialog.popup_centered_ratio(0.7)


func _ask_bring_in(backup: Dictionary) -> void:
	var ask := ConfirmationDialog.new()
	ask.cancel_button_text = tr("Cancel")
	ask.title = tr("Bring in this backup?")
	ask.ok_button_text = tr("Bring it in")
	var box := UI.dialog_column(560.0)
	box.add_child(UI.label(tr("Made on %s. Best scores: %d. Setlists: %d. It's added to what's here: nothing is lost.") % [
		str(backup.get("made", "?")), backup["scores"].get("bests", {}).size(), backup["setlists"].size()], 16, D.TEXT, false, true))
	var settings := CheckBox.new()
	settings.text = tr("Use its settings too (not this device's sound or screen)")
	settings.button_pressed = main.scores.data["history"].is_empty()  # a fresh start: probably a new device
	box.add_child(settings)
	ask.add_child(box)
	ask.confirmed.connect(func():
		Backup.bring_in(main, backup, settings.button_pressed)
		main.apply_look_and_sound()
		main.notify(tr("Backup brought in."))
		main.show_progress())
	ask.visibility_changed.connect(func(): if not ask.visible: ask.queue_free())
	add_child(ask)
	ask.popup_centered()


static func _count_songs(runs: Array) -> int:
	var ids := {}
	for r in runs:
		ids[r["song"]] = true
	return ids.size()


func _reach(box: VBoxContainer, list: Array) -> void:
	if list.is_empty():
		box.add_child(UI.label(tr("Songs that are close to a better grade show up here, ready to play."), 15, D.MUTED, false, true))
		return
	for o in list:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var cover := TextureRect.new()
		cover.texture = Covers.of(o["song"], 40)
		cover.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		row.add_child(cover)
		var words := VBoxContainer.new()
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var title := UI.label(Songs.title(o["song"]), 17, D.TEXT, true)
		title.clip_text = true
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		words.add_child(title)
		var how := UI.label(tr("%s %s  ·  %d%%, grade %s at %d%%") % [Instruments.name_of(o["play_as"]), Instruments.level_name(o["difficulty"] - 1),
			floori(o["accuracy"] * 100.0), o["grade"], roundi((o["accuracy"] + o["short"]) * 100.0)], 14, D.MUTED)
		how.clip_text = true
		how.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		words.add_child(how)
		row.add_child(words)
		row.add_child(UI.button(tr("Play"), func():
			main.settings.data["play_as"] = o["play_as"]
			main.settings.data["difficulty"] = o["difficulty"]
			main.show_play(o["song"], o["play_as"]), false, Vector2(90, 42)))
		box.add_child(row)


func focus_here() -> Control:
	## Keys and gamepads start on the instrument chosen for the chart (main.focus_first).
	for b in _choice.get_children() if _choice else []:
		if b is BaseButton and b.button_pressed:
			return b
	return null
