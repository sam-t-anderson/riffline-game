## The end of a setlist: a grade for the whole set, and how each song went.
extends Control

const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Songs := preload("res://scripts/songs.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Playfield := preload("res://scripts/playfield.gd")
const GradeBadge := preload("res://scripts/grade_badge.gd")
const Covers := preload("res://scripts/covers.gd")

var main: Node
var run  ## setlists.gd's Run


func _ready() -> void:
	var small := UI.compact()
	var total: Dictionary = run.total()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10 if small else 18)
	var title := UI.heading(run.name, 40)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 26)
	var badge := GradeBadge.new()
	badge.grade = GradeBadge.of(total["accuracy"])
	main.play_sound("grade_" + badge.grade)
	badge.full_combo = total["full_combo"]
	badge.custom_minimum_size = Vector2(110, 110) if not small else Vector2(84, 84)
	row.add_child(badge)
	row.add_child(UI.heading("%d%%" % roundi(total["accuracy"] * 100.0), 84 if not small else 64, D.GOOD))
	var facts := VBoxContainer.new()
	facts.alignment = BoxContainer.ALIGNMENT_CENTER
	facts.add_child(UI.label(tr("Score %s") % Playfield._thousands(total["score"]), 26, D.TEXT, true))
	facts.add_child(UI.label(tr("%d of %d songs  ·  %s") % [total["songs"], run.songs.size(), Instruments.name_of(run.play_as)], 17, D.MUTED))
	row.add_child(facts)
	box.add_child(row)
	var panel := PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true  # (moving through it with keys, a pad or a screen reader shows what's chosen)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var lines := VBoxContainer.new()
	lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lines.add_theme_constant_override("separation", 10)
	for i in run.songs.size():
		lines.add_child(_line(i))
	scroll.add_child(UI.slant_room(lines))
	panel.add_child(UI.margin(scroll, 14 if small else 22))
	box.add_child(panel)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 14)
	for spec in [[tr("Play the set again"), func(): main.start_setlist(run.again()), true], [tr("Setlists"), main.show_setlists, false],
			[tr("Songs"), main.show_library, false]]:
		var b := UI.button(spec[0], spec[1], spec[2], Vector2(0, 54))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buttons.add_child(b)
	box.add_child(buttons)
	add_child(UI.margin(box, 16 if small else 28))


func _line(i: int) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 14)
	var number := UI.label(str(i + 1), 20, D.MUTED, true)
	number.custom_minimum_size = Vector2(28, 0)
	line.add_child(number)
	var cover := TextureRect.new()
	cover.texture = Covers.of(run.songs[i], 36)
	cover.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	line.add_child(cover)
	var name := UI.label(Songs.title(run.songs[i]), 20, D.TEXT, true)
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name.clip_text = true
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.add_child(name)
	if not run.results.has(i):
		line.add_child(UI.label(tr("not played"), 16, D.MUTED))
		return line
	var r: Dictionary = run.results[i]
	line.add_child(UI.label(tr("stopped early") if r.get("failed", false) else (tr("full combo") if int(r["miss"]) == 0 else tr("%d missed") % int(r["miss"])),
		16, D.GOLD if int(r["miss"]) == 0 and not r.get("failed", false) else D.MUTED))
	var score := UI.label(Playfield._thousands(int(r["score"])), 18, D.TEXT)
	score.custom_minimum_size = Vector2(90, 0)
	score.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.add_child(score)
	var percent := UI.label("%d%%" % roundi(float(r["accuracy"]) * 100.0), 22, GradeBadge.COLORS[GradeBadge.of(float(r["accuracy"]))], true)
	percent.custom_minimum_size = Vector2(74, 0)
	percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.add_child(percent)
	return line
