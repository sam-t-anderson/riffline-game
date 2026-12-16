## Live pitch and chord detection for guitar and bass. Mirrors src/riffline/game/pitch.py.
extends RefCounted


static func decimate(x: PackedFloat32Array, factor: int) -> PackedFloat32Array:
	if factor <= 1:
		return x
	var n := x.size() / factor
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var sum := 0.0
		for j in factor:
			sum += x[i * factor + j]
		out[i] = sum / factor
	return out


static func yin(x: PackedFloat32Array, sr: float, min_hz: float, max_hz: float, threshold := 0.15) -> Vector2:
	## YIN fundamental frequency -> Vector2(hz, clarity); hz = 0 when unclear.
	var tau_max := mini(int(sr / min_hz), x.size() / 2)
	var tau_min := maxi(2, int(sr / max_hz))
	var w := x.size() - tau_max
	if tau_max <= tau_min or w <= 0:
		return Vector2.ZERO
	var cmnd := PackedFloat32Array()
	cmnd.resize(tau_max + 1)
	cmnd[0] = 1.0
	var running := 0.0
	for tau in range(1, tau_max + 1):
		var sum := 0.0
		for j in w:
			var diff := x[j] - x[j + tau]
			sum += diff * diff
		running += sum
		cmnd[tau] = sum * tau / running if running > 0.0 else 1.0
	var tau := -1
	for t in range(tau_min, tau_max + 1):
		if cmnd[t] < threshold:
			while t + 1 <= tau_max and cmnd[t + 1] < cmnd[t]:
				t += 1
			tau = t
			break
	if tau < 0:
		var best := tau_min
		for t in range(tau_min, tau_max + 1):
			if cmnd[t] < cmnd[best]:
				best = t
		if cmnd[best] > 0.35:
			return Vector2(0.0, maxf(0.0, 1.0 - cmnd[best]))
		tau = best
	var refined := float(tau)
	if tau > 1 and tau < tau_max:
		var a := cmnd[tau - 1]
		var b := cmnd[tau]
		var c := cmnd[tau + 1]
		var denom := a + c - 2.0 * b
		if denom != 0.0:
			refined = tau + (a - c) / (2.0 * denom)
	return Vector2(sr / refined, maxf(0.0, 1.0 - cmnd[tau]))


static func hz_to_midi(hz: float, a4 := 440.0) -> float:
	return 69.0 + 12.0 * log(hz / a4) / log(2.0) if hz > 0.0 else NAN


const CHORD_FIT := 0.45  ## share of a strum's sound on the chord's notes that counts as playing it


static func chord_fit(chroma: Array, pitches: Array) -> float:
	## Share of the sound on the chord's pitch classes. A strum's overtones are mostly its own
	## chord tones (octaves, fifths, thirds), so the right chord scores ~0.6-0.9 and one a
	## semitone off ~0.3 or less, where counting which notes are present can't tell them apart.
	var pcs := {}
	for p in pitches:
		pcs[posmod(int(p), 12)] = true
	var total := 0.0
	for v in chroma:
		total += float(v)
	if pcs.is_empty() or chroma.size() < 12 or total <= 0.0:
		return 0.0
	var on := 0.0
	for pc in pcs:
		on += float(chroma[pc])
	return on / total


static func chord_presence(chroma: Array, pitches: Array, level := 0.35) -> float:
	var pcs := {}
	for p in pitches:
		pcs[posmod(int(p), 12)] = true
	if pcs.is_empty() or chroma.size() < 12:
		return 0.0
	var present := 0
	for pc in pcs:
		if chroma[pc] >= level:
			present += 1
	return present / float(pcs.size())
