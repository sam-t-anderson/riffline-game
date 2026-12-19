## The stage behind every menu: a violet glow from above fading into near-black, a few
## spotlight beams sweeping slowly, dust drifting in the light, and a vignette. It moves
## gently enough to read text over, and stops moving when "Reduce motion" is set.
extends Control

const D := preload("res://scripts/draw.gd")

const BEAMS := [  # [where it hangs (0..1 across), swing (radians), speed, colour, width]
	[0.18, 0.22, 0.11, Color8(255, 64, 129), 0.20],
	[0.50, 0.30, 0.07, Color8(56, 216, 255), 0.16],
	[0.82, 0.24, 0.09, Color8(255, 122, 69), 0.20],
	[0.66, 0.18, 0.05, Color8(150, 92, 255), 0.13],
]
const DUST := 46

var intensity := 1.0:  ## 0..1: how bright the beams are (play screens use less)
	set(v):
		intensity = v
		queue_redraw()
var still := false  ## no movement ("Reduce motion")
var heat_goal := 0.0  ## while playing: 0..1, up with the multiplier; the lights ease towards it
var beat := 0.0  ## while playing: 1 on the beat, falling away after it
var heat := 0.0
var _dust: Array = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for i in DUST:
		_dust.append([rng.randf(), rng.randf(), rng.randf_range(0.6, 2.2), rng.randf_range(0.01, 0.04), rng.randf() * TAU])


func react(goal: float, pulse: float) -> void:
	## The stage follows the player: brighter beams as the multiplier climbs, swelling on the beat.
	heat_goal = goal
	beat = pulse


func _process(delta: float) -> void:
	if not still:
		heat = move_toward(heat, heat_goal, delta * (0.5 if heat_goal > heat else 1.6))
		queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	var t := 0.0 if still else Time.get_ticks_msec() / 1000.0
	# The room: light from above, darkness below.
	D.gradient_rect(self, Rect2(0, 0, w, h * 0.55), D.BG_TOP, D.BG)
	draw_rect(Rect2(0, h * 0.55, w, h * 0.45 + 1), D.BG)
	# Spotlight beams: wide, faint triangles from the top edge, swinging slowly.
	var lit := intensity + 0.5 * heat + beat * (0.12 + 0.3 * heat)
	for b in BEAMS:
		var top := Vector2(w * b[0], -h * 0.05)
		var angle: float = sin(t * b[2] + b[0] * 7.0) * b[1]
		var length := h * 1.25
		var spread: float = w * b[4]
		var dir := Vector2(sin(angle), cos(angle))
		var side := Vector2(dir.y, -dir.x)
		var end := top + dir * length
		var col: Color = b[3]
		var a := 0.085 * lit
		draw_polygon(PackedVector2Array([top - side * 6.0, top + side * 6.0, end + side * spread, end - side * spread]),
			PackedColorArray([Color(col, a * 1.6), Color(col, a * 1.6), Color(col, 0.0), Color(col, 0.0)]))
		draw_polygon(PackedVector2Array([top - side * 2.0, top + side * 2.0, end + side * spread * 0.4, end - side * spread * 0.4]),
			PackedColorArray([Color(col, a * 1.4), Color(col, a * 1.4), Color(col, 0.0), Color(col, 0.0)]))
		draw_circle(top + dir * 8.0, 26.0 + 10.0 * beat * heat, Color(col, 0.10 * lit))
	# Dust in the light.
	for d in _dust:
		var x: float = fposmod(d[0] + sin(t * 0.1 + d[4]) * 0.02, 1.0) * w
		var y: float = fposmod(d[1] - t * d[3], 1.0) * h
		var twinkle := 0.5 + 0.5 * sin(t * 1.3 + d[4])
		draw_circle(Vector2(x, y), d[2], Color(1, 1, 1, (0.05 + 0.1 * twinkle) * intensity))
	# A floor glow and a vignette to frame it.
	D.gradient_rect(self, Rect2(0, h * 0.78, w, h * 0.22), Color(D.ACCENT, 0.0), Color(D.ACCENT, 0.05 * intensity + 0.07 * heat + 0.05 * beat * heat))
	var edge := Color(0, 0, 0, 0.55)
	D.gradient_rect(self, Rect2(0, 0, w * 0.18, h), edge, Color(0, 0, 0, 0), true)
	D.gradient_rect(self, Rect2(w * 0.82, 0, w * 0.18, h), Color(0, 0, 0, 0), edge, true)
	D.gradient_rect(self, Rect2(0, h * 0.86, w, h * 0.14), Color(0, 0, 0, 0), Color(0, 0, 0, 0.5))
