## A part's rating as five flat circles, filled up to how hard it is.
extends Control

const Unspoken := preload("res://scripts/unspoken.gd")
const D := preload("res://scripts/draw.gd")
const COLORS := [Color8(124, 242, 192), Color8(124, 242, 192), Color8(255, 206, 92), Color8(255, 150, 80), Color8(255, 96, 110)]

var rating := 0:
	set(v):
		rating = v
		accessibility_name = tr("How hard: %d of 5") % v  # (what a screen reader says)
		queue_redraw()



func _notification(what: int) -> void:
	if what == NOTIFICATION_ACCESSIBILITY_UPDATE:
		Unspoken.picture(self)  # (for a screen reader)

static func color_of(filled: int) -> Color:
	## Green for the gentle ones through amber to red. (How many are filled says it without colour.)
	return COLORS[clampi(filled, 1, 5) - 1]


func _ready() -> void:
	custom_minimum_size = Vector2(5 * 22, 20)


func _draw() -> void:
	for i in 5:
		var c := Vector2(10 + i * 22, size.y / 2.0)
		if i < rating:
			draw_circle(c, 8.0, D.mix(color_of(rating), D.BG, 0.45), true, -1.0, true)
			draw_circle(c, 6.4, D.mix(color_of(rating), D.BG, 0.06), true, -1.0, true)
		else:
			draw_arc(c, 7.0, 0, TAU, 28, D.LINE, 1.5, true)
