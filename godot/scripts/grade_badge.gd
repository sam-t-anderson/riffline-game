## A run's letter (S to D) in a glowing, slanted frame; "FULL COMBO" under it when nothing was missed.
extends Control

const Unspoken := preload("res://scripts/unspoken.gd")
const D := preload("res://scripts/draw.gd")
const COLORS := {"S": Color8(255, 196, 70), "A": Color8(124, 242, 192), "B": Color8(56, 216, 255),
	"C": Color8(255, 122, 69), "D": Color8(165, 154, 200)}

var grade := "D"
var full_combo := false



func _notification(what: int) -> void:
	if what == NOTIFICATION_ACCESSIBILITY_UPDATE:
		Unspoken.picture(self)  # (for a screen reader)

static func of(accuracy: float) -> String:
	## The letter for a run: S from 95 %, then A, B, C (90, 80, 70) and D.
	for g in [[0.95, "S"], [0.9, "A"], [0.8, "B"], [0.7, "C"]]:
		if accuracy >= g[0]:
			return g[1]
	return "D"


func _draw() -> void:
	var said := (tr("Grade %s, full combo") if full_combo else tr("Grade %s")) % grade  # (for a screen reader)
	if accessibility_name != said:
		accessibility_name = said
	var c: Color = COLORS.get(grade, D.MUTED)
	var r := Rect2(Vector2.ZERO, size)
	var lean := size.y * 0.14
	var frame := PackedVector2Array([r.position + Vector2(lean, 0), Vector2(r.end.x, r.position.y),
		r.end - Vector2(lean, 0), Vector2(r.position.x, r.end.y)])
	draw_colored_polygon(frame, Color(c, 0.14))
	var outline := frame.duplicate()
	outline.append(frame[0])
	draw_polyline(outline, Color(c, 0.25), 9.0, true)
	draw_polyline(outline, c, 2.5, true)
	D.glow_text(self, r.get_center() + Vector2(0, -4), grade, int(size.y * 0.78), Color.WHITE, "center", "middle",
		D.display(), 1.4, c)
	if full_combo:
		D.text(self, Vector2(r.get_center().x, r.end.y + 6), tr("FULL COMBO"), 14, D.GOLD, "center", "top", false,
			D.condensed())
