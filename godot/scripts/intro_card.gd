## The title card over the count-in (play screen and band mode): the song's name big, what's
## being played under it, and the count. Gone just after the music starts.
extends RefCounted

const D := preload("res://scripts/draw.gd")
const GONE := 0.2  ## song time (s) when it has faded away


static func draw(ci: CanvasItem, size: Vector2, now: float, title: String, about: Array, count: Array, cover: Texture2D = null) -> void:
	## `count`: the transport's count-in, whose numbers land on its clicks ([]: seconds instead).
	var alpha := clampf((GONE - now) / 0.5, 0.0, 1.0)
	if alpha <= 0.0:
		return
	var c := Vector2(size.x / 2.0, size.y * 0.34)
	var dark := Color(D.BG, 0.75 * alpha)
	ci.draw_rect(Rect2(Vector2.ZERO, size), Color(D.BG, 0.45 * alpha))
	D.gradient_rect(ci, Rect2(0, c.y - 80, size.x / 2.0, 160), Color(D.BG, 0.0), dark, true)
	D.gradient_rect(ci, Rect2(size.x / 2.0, c.y - 80, size.x / 2.0, 160), dark, Color(D.BG, 0.0), true)
	var big := title.to_upper()
	var wide := D.display().get_string_size(big, HORIZONTAL_ALIGNMENT_LEFT, -1, 64).x
	var title_size := int(64 * minf(1.0, size.x * 0.8 / maxf(1.0, wide)))
	D.glow_text(ci, c - Vector2(0, 18), big, title_size, Color(D.TEXT, alpha), "center", "middle", D.display(), 1.4, D.ACCENT)
	D.text(ci, c + Vector2(0, title_size * 0.5 + 10), "   ·   ".join(about).to_upper(), 20, Color(D.MUTED, alpha), "center",
		"middle", false, D.condensed())
	if cover != null:
		var side := minf(132.0, size.y * 0.15)
		ci.draw_texture_rect(cover, Rect2(c + Vector2(-side / 2.0, -66.0 - side), Vector2(side, side)), false, Color(1, 1, 1, alpha))
	if count.is_empty() and now < 0.0:
		var left := ceili(-now)
		var into := float(left) + now
		D.glow_text(ci, Vector2(size.x / 2.0, size.y * 0.62), str(left), int(92.0 * (1.0 + 0.6 * (1.0 - D.ease_out(into / 0.25)))),
			Color(D.TEXT, clampf((1.0 - into) / 0.3, 0.0, 1.0)), "center", "middle", D.display(), 1.2, D.ACCENT2)
