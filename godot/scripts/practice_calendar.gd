## Practice day by day: a column per week, a flat block per day, brighter the more you played. Shows
## as many weeks as there's room for, up to a year.
extends Control

const Unspoken := preload("res://scripts/unspoken.gd")
const D := preload("res://scripts/draw.gd")
const Progress := preload("res://scripts/progress.gd")
const LEVELS := [1.0, 10.0, 20.0, 40.0]  ## minutes for each step of brightness

const STEP := Vector2(21, 17)
const LEFT := 40.0  ## room for the days' names

var days: Dictionary = {}  ## scores.gd's "days"
var today := ""
var weeks: Array = []  ## progress.gd's calendar()



func _notification(what: int) -> void:
	if what == NOTIFICATION_ACCESSIBILITY_UPDATE:
		Unspoken.picture(self)  # (for a screen reader)

func _ready() -> void:
	custom_minimum_size = Vector2(0, 7 * STEP.y + 20)
	resized.connect(_fit)
	_fit()


func _fit() -> void:
	weeks = Progress.calendar(days, today, clampi(int((size.x - LEFT) / STEP.x), 8, 53))
	queue_redraw()


static func step_of(minutes: float) -> int:
	var step := 0
	for m in LEVELS:
		step += int(minutes >= m)
	return step


func _cell(w: int, d: int) -> Rect2:
	var wide := minf(STEP.x * 1.5, (size.x - LEFT) / maxf(1.0, weeks.size()))  # fills the width
	return Rect2(Vector2(LEFT + w * wide, 20.0 + d * STEP.y), Vector2(wide - 3.0, STEP.y - 3.0))


func _get_tooltip(at: Vector2) -> String:
	for w in weeks.size():
		for d in 7:
			if not weeks[w][d].is_empty() and _cell(w, d).has_point(at):
				return "%s  ·  %s" % [weeks[w][d]["day"], tr("%d min") % roundi(weeks[w][d]["minutes"]) if weeks[w][d]["minutes"] >= 0.5 else tr("no practice")]
	return ""


func _draw() -> void:
	var played := 0
	for week in weeks:
		for day in week:
			played += int(not day.is_empty() and float(day["minutes"]) >= 0.5)
	var said := tr_n("Practised on %d day of the last %d weeks", "Practised on %d days of the last %d weeks", played) % [played, weeks.size()]
	if accessibility_name != said:  # (for a screen reader)
		accessibility_name = said
	const MONTHS := ["", "JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
	for d in [0, 2, 4, 6]:
		D.text(self, Vector2(32, 20.0 + d * 17.0 + 7.0), [tr("MON"), "", tr("WED"), "", tr("FRI"), "", tr("SUN")][d], 12, D.MUTED, "right", "middle", false, D.condensed())
	var month := -1
	var free_from := 0.0
	for w in weeks.size():
		var m := int(str(weeks[w][0]["day"]).substr(5, 2))
		var x := _cell(w, 0).position.x
		if m != month and x >= free_from:  # (never over the last one's name)
			D.text(self, Vector2(x, 6), tr(MONTHS[m]), 12, D.MUTED, "left", "middle", false, D.condensed())
			free_from = x + 30.0
		month = m
		for d in 7:
			if weeks[w][d].is_empty():
				continue
			var step := step_of(weeks[w][d]["minutes"])
			D.box(self, _cell(w, d), D.mix(D.SURFACE_HI, D.GOOD, [0.0, 0.3, 0.5, 0.72, 0.95][step]) if step else Color(D.SURFACE_HI, 0.7), 4)
