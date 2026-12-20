## A song's practice history in the song list: accuracy of each run, oldest to newest.
extends Control

const Unspoken := preload("res://scripts/unspoken.gd")
const D := preload("res://scripts/draw.gd")

var runs: Array = []  ## {"acc": 0-1, "done": finished the song}



func _notification(what: int) -> void:
	if what == NOTIFICATION_ACCESSIBILITY_UPDATE:
		Unspoken.picture(self)  # (for a screen reader)

func _ready() -> void:
	custom_minimum_size = Vector2(0, 64)


func _draw() -> void:
	var said := tr("Accuracy of each run, oldest first: %s") % ", ".join(runs.map(func(run): return "%d%%" % roundi(float(run["acc"]) * 100.0))) \
		if runs.size() >= 2 else tr("Your progress shows here after a couple of plays")
	if accessibility_name != said:  # (for a screen reader)
		accessibility_name = said
	var r := Rect2(Vector2.ZERO, size)
	D.box(self, r, Color(D.BG, 0.55), 10, Color(D.LINE, 0.6), 1)
	if runs.size() < 2:
		D.text(self, r.get_center(), tr("Your progress shows here after a couple of plays"), 13, D.MUTED, "center", "middle")
		return
	var inner := r.grow(-8.0)
	for level in [0.5, 0.75, 1.0]:
		var y: float = inner.end.y - inner.size.y * level
		draw_line(Vector2(inner.position.x, y), Vector2(inner.end.x, y), Color(D.LINE, 0.5), 1.0)
	var points := PackedVector2Array()
	for i in runs.size():
		var x: float = inner.position.x + inner.size.x * i / float(runs.size() - 1)
		points.append(Vector2(x, inner.end.y - inner.size.y * clampf(float(runs[i]["acc"]), 0.0, 1.0)))
	draw_polyline(points, D.ACCENT, 2.0, true)
	for i in points.size():
		draw_circle(points[i], 3.5, D.GOOD if runs[i].get("done", true) else D.judgement_color("miss"), true, -1.0, true)
