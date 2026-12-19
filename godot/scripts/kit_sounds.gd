## A plain drum kit made of sine waves and noise: for drums tapped on the screen, and for hearing
## back what was played on an e-kit (which keeps its own sounds to itself). 16-bit mono samples at RATE.
extends RefCounted

const RATE := 22050
## piece -> [seconds, pitch (Hz), how far above it starts, tone level, noise level, noise brightness, fall]
const PIECES := {
	"kick": [0.28, 50.0, 2.6, 0.95, 0.04, 0, 15.0],
	"snare": [0.22, 185.0, 0.4, 0.35, 0.55, 1, 20.0],
	"tom1": [0.35, 165.0, 0.5, 0.7, 0.05, 0, 11.0],
	"tom2": [0.40, 128.0, 0.5, 0.75, 0.05, 0, 10.0],
	"tom3": [0.48, 92.0, 0.5, 0.8, 0.05, 0, 9.0],
	"hihat": [0.08, 0.0, 0.0, 0.0, 0.42, 2, 55.0],
	"hihat-open": [0.40, 0.0, 0.0, 0.0, 0.36, 2, 9.0],
	"crash": [1.30, 0.0, 0.0, 0.0, 0.50, 1, 3.4],
	"ride": [0.55, 3140.0, 0.0, 0.16, 0.16, 2, 7.0],
}

static var _made := {}
static var _lock := Mutex.new()  ## a run can be turned into sound and into a file at once, on threads


static func sound(piece: String, level := 1.0) -> PackedByteArray:
	var key := "%s %.2f" % [piece, level]
	_lock.lock()
	if not _made.has(key):
		_made[key] = render(piece, level)
	var pcm: PackedByteArray = _made[key]
	_lock.unlock()
	return pcm


static func render(piece: String, level := 1.0) -> PackedByteArray:
	var p: Array = PIECES.get(piece, PIECES["snare"])
	var n := int(float(p[0]) * RATE)
	var out := PackedByteArray()
	out.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = piece.hash()
	var phase := 0.0
	var last := 0.0
	var last2 := 0.0
	for i in n:
		var t := i / float(RATE)
		phase += TAU * float(p[1]) * (1.0 + float(p[2]) * exp(-t * 38.0)) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		var hiss := noise
		if p[5] >= 1:  # the difference of neighbours: only the bright part is left
			hiss = (noise - last) * 0.7
		if p[5] >= 2:
			hiss = (noise - 2.0 * last + last2) * 0.45
		last2 = last
		last = noise
		var v := (sin(phase) * float(p[3]) + hiss * float(p[4])) * exp(-t * float(p[6])) * minf(1.0, (n - i) / 200.0)
		out.encode_s16(i * 2, int(clampf(v * level, -1.0, 1.0) * 32000.0))
	return out
