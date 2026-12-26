## Note cues: a short sound just before each note, saying what's coming, so a song can be played without seeing the
## highway. Each drum has a sound of its own, low for the kick and higher up the kit, heard from where it sits on the
## player's kit, left to right. Guitar, bass and keys sound the note itself (a chord as one sound), and a singer hears
## the first note of each line. One stereo track along the song, played on the Music bus so that it keeps its pitch at
## every speed (Transport.set_tracks).
extends RefCounted

const Instruments := preload("res://scripts/instruments.gd")
const FiveButtons := preload("res://scripts/five_buttons.gd")

const RATE := 11025  ## (the cues stay under 2.4 kHz, so this is plenty, and a long song's track stays small)
const CUED := ["guitar", "bass", "keys", "drums", "vocals"]  ## (pads play the song's own sounds)
const LEADS := [0.25, 0.5, 1.0]  ## how early, in beats (settings "cue_lead")
const LEVEL := -9.0  ## dB, against the song
const TOGETHER := 0.04  ## notes this close are one cue: a chord, drums hit at once
const LINE := 0.6  ## (singing) a rest this long starts a new line
const LONGEST := 0.16  ## seconds a cue lasts, at most...
const LONGEST_SUNG := 0.3  ## ...and a sung line's
const SHORTEST := 0.03
const HIGHEST := 2400.0  ## Hz: higher notes are cued an octave or more down
const LIFT := {"guitar": 12, "bass": 24}  ## semitones up, so that small loudspeakers play the lowest notes too
## Each drum's cue as a MIDI pitch: the kit as a chord, from the kick up to the crash.
const DRUMS := {"kick": 55, "tom3": 60, "tom2": 64, "tom1": 67, "snare": 72, "hihat": 84, "hihat-open": 84,
	"ride": 88, "crash": 91}
const NOISY := {"snare": 0.35, "hihat": 0.5, "hihat-open": 0.5, "crash": 0.4, "ride": 0.15}  ## how much hiss there is in it
const RINGS := {"hihat-open": 1.6, "crash": 1.8, "ride": 1.3}  ## cymbals ring longer than LONGEST, by this much
const SPOKEN := 81  ## a rapped line has no note to give: a high tick
const PEAK := 20000.0
const SINGLE := 0.7  ## about the highest a single note's cue goes in one ear (before PEAK)
const HEARD := ["guitar", "bass", "vocals"]  ## played into a microphone, which hears the cues too...
const HOLD := 8.0  ## ...so for the first seconds it listens each time the game is started, cues wait (voice_tone.gd)


static func pans(mirrored := false) -> Dictionary:
	## Where each drum is heard, -0.8 (left) to 0.8 (right), from where it sits on the player's kit; `mirrored` for a
	## left-handed kit, as the kit views draw it. Main thread only.
	var out := {}
	for piece in DRUMS:
		var at: Array = Instruments.kit_map.get("hihat" if piece == "hihat-open" else piece, [0.5])
		out[piece] = clampf((float(at[0]) - 0.5) * 1.6, -0.8, 0.8) * (-1.0 if mirrored else 1.0)
	return out


static func notes_of(targets: Array, play_as: String) -> Array:
	## [{"t", "parts"}] in time order, copied out of the targets (they change while the song runs, and the track is
	## made on a thread). Drums: the pieces. Singing: the first note of each line (its MIDI note, or 0 if rapped).
	## Others: MIDI notes.
	var sorted := targets.duplicate()
	sorted.sort_custom(func(a, b): return float(a["t"]) < float(b["t"]))
	var out := []
	var sung_until := -INF
	for t in sorted:
		if play_as == "vocals":
			if not t["kind"] in ["sung", "spoken"]:
				continue
			if float(t["t"]) - sung_until >= LINE:
				var midi := 0 if t["kind"] == "spoken" or t["parts"].is_empty() else int(t["parts"][0].get("midi", 0))
				out.append({"t": float(t["t"]), "parts": [midi]})
			sung_until = maxf(sung_until, float(t["t"]) + float(t["d"]))
			continue
		var parts := []
		for p in t["parts"]:
			if play_as == "drums":
				parts.append("hihat-open" if t.get("open", false) else str(p["lane"]))
			elif t["kind"] == "buttons":  # which button, not which note
				parts.append(FiveButtons.CUES[p["lane"]])
			elif p.has("midi"):
				parts.append(int(p["midi"]))
		if not parts.is_empty():
			out.append({"t": float(t["t"]), "parts": parts})
	return out


static func beat_at(beats: Array, t: float) -> float:
	## Seconds from one beat to the next where `t` is.
	if beats.size() < 2:
		return 0.5
	var i := clampi(beats.bsearch(t), 1, beats.size() - 1)
	return clampf(float(beats[i]) - float(beats[i - 1]), 0.2, 2.0)


static func cues(notes: Array, beats: Array, lead: float, play_as: String) -> Array:
	## [[song time, what (sorted), seconds]]: each note, or notes together, `lead` beats early and as long as it can be
	## before the next. A cue that would come before the song begins is left out.
	var groups := []
	for n in notes:
		if not groups.is_empty() and float(n["t"]) - groups[-1][0] < TOGETHER:
			for p in n["parts"]:
				if not p in groups[-1][1]:
					groups[-1][1].append(p)
		else:
			groups.append([float(n["t"]), n["parts"].duplicate()])
	var out := []
	for g in groups:
		var at: float = g[0] - lead * beat_at(beats, g[0])
		if at >= 0.0:
			g[1].sort()
			out.append([at, g[1], 0.0])
	out.sort_custom(func(a, b): return a[0] < b[0])
	for i in out.size():
		var longest := LONGEST_SUNG if play_as == "vocals" else LONGEST
		if play_as == "drums":
			longest *= out[i][1].map(func(p): return RINGS.get(p, 1.0)).max()
		var room: float = out[i + 1][0] - out[i][0] - 0.005 if i + 1 < out.size() else longest
		out[i][2] = snappedf(clampf(minf(longest, room), SHORTEST, longest), 0.01)
	return out


static func pitch_of(part, play_as: String) -> int:
	## The MIDI pitch a part is cued at.
	var midi: int
	if play_as == "drums":
		midi = int(DRUMS.get(str(part), 72))
	elif play_as == "vocals":
		midi = SPOKEN if int(part) <= 0 else int(part)
		while midi < 48:
			midi += 12
	else:
		midi = int(part) + int(LIFT.get(play_as, 0))
	while 440.0 * pow(2.0, (midi - 69) / 12.0) > HIGHEST:
		midi -= 12
	return midi


static func sound(parts: Array, seconds: float, play_as: String, pans: Dictionary) -> PackedByteArray:
	## One cue, as 16-bit stereo: a soft blip at each part's pitch, together no louder than one alone (the parts start
	## together, so a chord's peaks add up: it's brought down to a single note's).
	var n := maxi(1, int(seconds * RATE))
	var left := PackedFloat32Array()
	left.resize(n)
	var right := PackedFloat32Array()
	right.resize(n)
	var gain := 1.0 / sqrt(float(maxi(1, parts.size())))
	var hiss := RandomNumberGenerator.new()
	hiss.seed = 7
	var rise := int((0.012 if play_as == "vocals" else 0.004) * RATE)
	for part in parts:
		var step := TAU * 440.0 * pow(2.0, (pitch_of(part, play_as) - 69) / 12.0) / RATE
		var pan: float = pans.get(str(part), 0.0) if play_as == "drums" else 0.0
		var rough: float = NOISY.get(str(part), 0.0) if play_as == "drums" else 0.0
		var to_left := gain * sqrt(0.5 * (1.0 - pan))  # (as loud wherever it is)
		var to_right := gain * sqrt(0.5 * (1.0 + pan))
		var fall := n * 0.35
		for i in n:
			var p := step * i
			var v := ((sin(p) + 0.25 * sin(2.0 * p)) * (1.0 - rough) + hiss.randf_range(-1.0, 1.0) * rough) \
				* minf(1.0, float(i) / rise) * exp(-i / fall)
			left[i] += v * to_left
			right[i] += v * to_right
	var peak := 0.0
	for i in n:
		peak = maxf(peak, maxf(absf(left[i]), absf(right[i])))
	var down := minf(1.0, SINGLE / peak) if parts.size() > 1 and peak > 0.0 else 1.0
	var out := PackedByteArray()
	out.resize(n * 4)
	var fade := mini(n, int(0.008 * RATE))
	for i in n:
		var f := minf(1.0, float(n - 1 - i) / fade) * PEAK
		out.encode_s16(i * 4, int(clampf(left[i] * down, -1.0, 1.0) * f))
		out.encode_s16(i * 4 + 2, int(clampf(right[i] * down, -1.0, 1.0) * f))
	return out


static func track(cue_list: Array, play_as: String, pans: Dictionary) -> AudioStreamWAV:
	## The cues (from cues()) as one track. Takes a moment for a long song: call it on a thread.
	var made := {}  # (a song has a few dozen different ones, each heard many times)
	var pcm := PackedByteArray()
	for c in cue_list:
		var key := "%s %.2f" % [c[1], c[2]]
		if not made.has(key):
			made[key] = sound(c[1], c[2], play_as, pans)
		pcm.resize(maxi(0, roundi(float(c[0]) * RATE)) * 4)  # (each one ends before the next begins)
		pcm.append_array(made[key])
	var out := AudioStreamWAV.new()
	out.format = AudioStreamWAV.FORMAT_16_BITS
	out.stereo = true
	out.mix_rate = RATE
	out.data = pcm
	return out
