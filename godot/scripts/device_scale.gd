## How big the interface is drawn on phones and tablets, and where it may draw.
##
## The game is laid out on a 1280 x 760 canvas stretched to the window. That suits a monitor
## or a tablet, but a phone is a few centimetres tall: text would be about half the size other
## apps use. So on a phone the canvas gets smaller (and everything on it bigger), until one unit
## is UNIT_DP density-independent pixels, but never shorter than MIN_VIEW: every screen must fit that.
extends RefCounted

const BASE := Vector2(1280, 760)  ## the project's window size
const UNIT_DP := 0.75  ## 14-unit text is then 10.5 dp, a 52-unit button 39 dp
const MIN_VIEW := Vector2(900, 520)  ## the smallest canvas the screens are made for


static func factor(window: Vector2, dpi: float) -> float:
	## The content scale factor for a handheld screen of `window` pixels.
	if window.x <= 0.0 or window.y <= 0.0 or dpi <= 0.0:
		return 1.0
	var stretch := minf(window.x / BASE.x, window.y / BASE.y)
	var unit_dp := stretch * 160.0 / dpi
	return limit(window, maxf(1.0, UNIT_DP / unit_dp))


static func limit(window: Vector2, wanted: float) -> float:
	## `wanted`, or the most that still leaves a canvas of MIN_VIEW (never under 0.75).
	var stretch := minf(window.x / BASE.x, window.y / BASE.y)
	var view := window / stretch
	return clampf(wanted, 0.75, maxf(0.75, minf(view.x / MIN_VIEW.x, view.y / MIN_VIEW.y)))


static func insets(window: Rect2, safe: Rect2, view: Vector2) -> Vector4:
	## Left, top, right and bottom margins, in canvas units, that keep clear of a camera notch
	## and rounded corners. `safe` is the part of the screen the system calls safe, in pixels.
	if safe.size.x <= 0.0 or safe.size.y <= 0.0 or window.size.x <= 0.0 or window.size.y <= 0.0:
		return Vector4.ZERO
	var k := view / window.size
	return Vector4(maxf(0.0, safe.position.x - window.position.x) * k.x, maxf(0.0, safe.position.y - window.position.y) * k.y,
		maxf(0.0, window.end.x - safe.end.x) * k.x, maxf(0.0, window.end.y - safe.end.y) * k.y)
