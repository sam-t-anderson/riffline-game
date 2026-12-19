## The results screen's timing chart: how early or late each hit was, as bars from
## -140 ms (early, left) to +140 ms (late, right), with the Perfect window shaded.
extends Control

const D := preload("res://scripts/draw.gd")
const Words := preload("res://scripts/words.gd")

const RANGE := 0.14
const STEP := 0.01

var offsets: Array = []  ## seconds, hit time minus note time


func _ready() -> void:
	custom_minimum_size = Vector2(0, 120)


static func bins(values: Array, half_range := RANGE, step := STEP) -> Array:
	## Counts per bucket, left (earliest) to right; values outside the range go in the end buckets.
	var n := int(round(2.0 * half_range / step))
	var out := []
	out.resize(n)
	out.fill(0)
	for v in values:
		var i := clampi(int(floor((float(v) + half_range) / step)), 0, n - 1)
		out[i] += 1
	return out


static func summary(values: Array) -> Dictionary:
	## {"mean_ms", "spread_ms", "tendency": "early" | "late" | "on time"}.
	if values.is_empty():
		return {"mean_ms": 0.0, "spread_ms": 0.0, "tendency": "on time"}
	var mean := 0.0
	for v in values:
		mean += float(v)
	mean /= values.size()
	var sd := 0.0
	for v in values:
		sd += (float(v) - mean) * (float(v) - mean)
	sd = sqrt(sd / values.size())
	var tendency := "on time"
	if absf(mean) >= 0.012:
		tendency = "late" if mean > 0.0 else "early"
	return {"mean_ms": mean * 1000.0, "spread_ms": sd * 1000.0, "tendency": tendency}


func _draw() -> void:
	var r := Rect2(Vector2(0, 0), size - Vector2(0, 22))
	D.box(self, r, Color(D.BG, 0.55), 10, Color(D.LINE, 0.6), 1)
	var counts := bins(offsets)
	var peak := 1
	for c in counts:
		peak = maxi(peak, c)
	var w := r.size.x / counts.size()
	var x_of := func(sec: float) -> float: return r.position.x + (sec + RANGE) / (2.0 * RANGE) * r.size.x
	# The Perfect window, then the bars, coloured by the judgement they'd get.
	var p0: float = x_of.call(-0.045)
	var p1: float = x_of.call(0.045)
	draw_rect(Rect2(p0, r.position.y, p1 - p0, r.size.y), Color(D.judgement_color("perfect"), 0.08))
	for i in counts.size():
		if counts[i] == 0:
			continue
		var centre := -RANGE + (i + 0.5) * STEP
		var j: String = "perfect" if absf(centre) <= 0.045 else ("great" if absf(centre) <= 0.09 else "good")
		var h: float = (r.size.y - 10.0) * counts[i] / float(peak)
		draw_rect(Rect2(r.position.x + i * w + 1.0, r.end.y - h - 2.0, w - 2.0, h), D.judgement_color(j))
	var mid: float = x_of.call(0.0)
	draw_line(Vector2(mid, r.position.y + 4), Vector2(mid, r.end.y - 4), D.TEXT, 1.5)
	for label in [[-0.1, tr("100 ms early")], [0.0, tr("on time")], [0.1, tr("100 ms late")]]:
		D.text(self, Vector2(x_of.call(label[0]), size.y - 2), label[1], 12, D.MUTED, "center", "bottom")
