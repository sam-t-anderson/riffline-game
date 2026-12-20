## Accuracy week by week on one instrument: a point for each week with a finished song.
extends Control

const Unspoken := preload("res://scripts/unspoken.gd")
const D := preload("res://scripts/draw.gd")

var weeks: Array = []  ## average accuracy per week, -1 without one



func _notification(what: int) -> void:
	if what == NOTIFICATION_ACCESSIBILITY_UPDATE:
		Unspoken.picture(self)  # (for a screen reader)

func _ready() -> void:
	custom_minimum_size = Vector2(0, 150)


func _draw() -> void:
	var known := weeks.filter(func(a): return float(a) >= 0.0)
	var said := tr("Accuracy week by week: %s") % ", ".join(known.map(func(a): return "%d%%" % roundi(float(a) * 100.0))) \
		if not known.is_empty() else tr("Accuracy, week by week")
	if accessibility_name != said:  # (for a screen reader)
		accessibility_name = said
	var r := Rect2(Vector2.ZERO, size)
	D.box(self, r, Color(D.BG, 0.55), 10, Color(D.LINE, 0.6), 1)
	var inner := Rect2(r.position + Vector2(48, 14), r.size - Vector2(64, 40))
	for level in [0.5, 0.7, 0.8, 0.9, 1.0]:
		var y: float = inner.end.y - inner.size.y * (level - 0.4) / 0.6
		draw_line(Vector2(inner.position.x, y), Vector2(inner.end.x, y), Color(D.LINE, 0.45), 1.0)
		D.text(self, Vector2(inner.position.x - 8, y), "%d%%" % roundi(level * 100.0), 12, D.MUTED, "right", "middle", false, D.condensed())
	D.text(self, Vector2(inner.position.x, r.end.y - 6), tr("%d WEEKS AGO") % (weeks.size() - 1), 12, D.MUTED, "left", "bottom", false, D.condensed())
	D.text(self, Vector2(inner.end.x, r.end.y - 6), tr("THIS WEEK"), 12, D.MUTED, "right", "bottom", false, D.condensed())
	var points := PackedVector2Array()
	var last := -1
	for i in weeks.size():
		if weeks[i] < 0.0:
			continue
		points.append(Vector2(inner.position.x + inner.size.x * i / maxf(1.0, weeks.size() - 1),
			inner.end.y - inner.size.y * clampf((float(weeks[i]) - 0.4) / 0.6, 0.0, 1.0)))
		last = i
	if points.is_empty():
		D.text(self, inner.get_center(), tr("Finish a song to start your chart"), 16, D.MUTED, "center", "middle")
		return
	if points.size() > 1:
		draw_polyline(points, D.mix(D.GOOD, D.BG, 0.3), 2.5, true)
	for p in points:
		draw_circle(p, 5.0, D.GOOD, true, -1.0, true)
	var label := points[-1] + Vector2(0, -10)
	D.text(self, Vector2(clampf(label.x, inner.position.x + 20, inner.end.x - 20), maxf(label.y, r.position.y + 20)), "%d%%" % roundi(float(weeks[last]) * 100.0),
		16, D.TEXT, "center", "bottom", false, D.condensed())
