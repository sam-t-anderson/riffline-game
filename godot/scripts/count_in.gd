## The count before a song: one bar of clicks at the song's own tempo, ending where its first
## full bar begins, so you come in on the beat. Also builds click tracks (this and the metronome).
extends RefCounted

const D := preload("res://scripts/draw.gd")

const RATE := 44100
const READY := 0.6  ## seconds between the screen opening and the first click, at least


static func beat_gap(beats: Array) -> float:
	## The tempo at the start of the song: the middle one of its first eight beat lengths.
	var gaps := []
	for i in mini(8, beats.size() - 1):
		gaps.append(float(beats[i + 1]) - float(beats[i]))
	gaps.sort()
	return gaps[gaps.size() / 2] if not gaps.is_empty() else 0.0


static func clicks(tempo: Dictionary) -> Array:
	## [[song time, number in the bar]] of the count, or [] when the beat isn't known. The bar lines
	## run back from the first downbeat at the opening tempo to the first one after the start.
	var beats: Array = tempo.get("beats", [])
	var gap := beat_gap(beats)
	if gap < 0.15 or gap > 2.5:
		return []
	var per_bar := clampi(int(tempo.get("beatsPerBar", 4)), 2, 8)
	var downbeats: Array = tempo.get("downbeats", [])
	var bar := gap * per_bar
	var landing: float = fposmod(float(downbeats[0] if not downbeats.is_empty() else beats[0]), bar)
	if bar - landing < 0.06:  # a hair before the start: it is the start
		landing = 0.0
	var out := []
	for i in per_bar:
		out.append([landing - bar + i * gap, i + 1])
	return out


static func lead_in(count: Array, shortest: float) -> float:
	## How long before the song to start, so the whole count is heard.
	return maxf(shortest, READY - float(count[0][0])) if not count.is_empty() else shortest


static func current(count: Array, now: float) -> Array:
	## [number, how long ago it sounded (s)] of the click at `now`, or [] before and after the count.
	var out := []
	for c in count:
		if now >= float(c[0]):
			out = [c[1], now - float(c[0])]
	if not out.is_empty() and count.size() > 1 and out[1] > float(count[1][0]) - float(count[0][0]):
		return []
	return out


static func draw_number(ci: CanvasItem, size: Vector2, count: Array, now: float, gap: float) -> void:
	## Each number lands big on its click, settles, and fades before the next.
	var at := current(count, now)
	if at.is_empty():
		return
	var age: float = at[1]
	D.glow_text(ci, Vector2(size.x / 2.0, size.y * 0.62), str(at[0]), int(92.0 * (1.0 + 0.6 * (1.0 - D.ease_out(age / 0.2)))),
		Color(D.TEXT, clampf((gap - age) / maxf(0.05, gap * 0.35), 0.0, 1.0)), "center", "middle", D.display(), 1.2, D.ACCENT2)


static var _sounds := {}


static func _sound(kind: String) -> PackedByteArray:
	## A click as 16-bit samples: "stick" and "stick1" for the count (a drummer's sticks; the first
	## is brighter), "beat" and "bar" for the metronome.
	if _sounds.has(kind):
		return _sounds[kind]
	var tones: Array = {"stick": [1850.0, 2900.0, 0.5], "stick1": [2350.0, 3700.0, 0.62], "beat": [1000.0, 2000.0, 0.28],
		"bar": [1600.0, 3200.0, 0.42]}[kind]
	var fall := 75.0 if kind.begins_with("stick") else 90.0
	var n := int(0.05 * RATE)
	var out := PackedByteArray()
	out.resize(n * 2)
	var noise := RandomNumberGenerator.new()
	noise.seed = 5
	for i in n:
		var t := i / float(RATE)
		var v: float = sin(TAU * tones[0] * t) + 0.5 * sin(TAU * tones[1] * t)
		if kind.begins_with("stick"):
			v += noise.randf_range(-1.0, 1.0) * exp(-t * 500.0)  # wood on wood
		out.encode_s16(i * 2, int(clampf(v * 0.6 * exp(-t * fall) * float(tones[2]), -1.0, 1.0) * 32767.0))
	_sounds[kind] = out
	return out


static func track(times: Array, seconds: float) -> AudioStreamWAV:
	## A click track: `times` is [[second, sound]] in order.
	var pcm := PackedByteArray()
	for entry in times:
		var start := maxi(0, roundi(float(entry[0]) * RATE)) * 2
		if start < pcm.size():
			pcm.resize(start)  # closer than a click is long: the new one cuts the last short
		else:
			pcm.resize(start)
		pcm.append_array(_sound(entry[1]))
	pcm.resize(maxi(pcm.size(), int(seconds * RATE) * 2))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = pcm
	return wav
