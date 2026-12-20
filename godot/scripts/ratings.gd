## How hard a song's part is to play, 1 to 5, for an instrument at a difficulty. Worked out from
## what your hands do: how fast it gets (its busiest passages, not the average), then how much
## coordination, stretching, jumping or range it takes. Read straight from the chart, so rating a
## whole library is quick.
extends RefCounted

const Targets := preload("res://scripts/targets.gd")
const ChordShapes := preload("res://scripts/chord_shapes.gd")
const Songs := preload("res://scripts/songs.gd")

const WINDOW := 2.0  ## seconds over which speed is judged
## Events a second that make a part a 1, 2, 3, 4 or 5 on speed alone.
const SPEED := {"drums": [1.5, 3.0, 5.0, 8.0, 12.0], "pads": [1.5, 3.0, 5.0, 8.0, 12.0], "keys": [1.0, 2.0, 3.5, 6.0, 9.0],
	"guitar": [0.5, 1.5, 3.0, 5.0, 8.0], "bass": [0.8, 1.8, 3.2, 5.0, 8.0], "vocals": [0.4, 1.2, 2.2, 3.6, 5.5]}

static var _known := {}


static func of(song: Dictionary, play_as: String, difficulty: int) -> float:
	## 1.0 to 5.0, or 0.0 when the song has no such part.
	if song.has("ratings"):  # from the song index
		return float(song["ratings"][play_as][clampi(difficulty, 1, 4) - 1])
	var stamp := FileAccess.get_modified_time(str(song["folder"]).path_join("chart.json")) if song.get("folder") else 0
	var key := "%s|%s|%d|%d" % [song["id"], play_as, difficulty, stamp]
	if not _known.has(key) or stamp == 0:
		_known[key] = rate(song, play_as, difficulty)
	return _known[key]


static func rate(song: Dictionary, play_as: String, difficulty: int) -> float:
	## Worked out afresh. Never easier than an easier difficulty: there is only more to play.
	return range(1, difficulty + 1).map(func(d): return _rate(song, play_as, d)).max()


static func all_levels(song: Dictionary, play_as: String) -> Array:
	## rate() for Easy to Expert, each worked out once.
	var out := []
	var most := 0.0
	for d in range(1, 5):
		most = maxf(most, _rate(song, play_as, d))
		out.append(snappedf(most, 0.01))
	return out


static func dots(rating: float) -> int:
	return clampi(roundi(rating), 1, 5) if rating > 0.0 else 0


static func _rate(song: Dictionary, play_as: String, difficulty: int) -> float:
	var events := _events(song, play_as, difficulty)  # [[time, hands' work]]
	if events.is_empty():
		return 0.0
	var times: Array = events.map(func(e): return e[0])
	var extra := 0.0
	for e in events:
		extra += float(e[1])
	return clampf(_speed_level(busiest(times), SPEED[play_as]) + extra / events.size() + _whole_part(song, play_as, difficulty), 1.0, 5.0)


static func busiest(times: Array) -> float:
	## Events a second in the song's busiest passages: the rate nineteen in twenty windows stay under.
	var rates := []
	var j := 0
	for i in times.size():
		j = maxi(j, i)
		while j < times.size() and float(times[j]) < float(times[i]) + WINDOW:
			j += 1
		rates.append((j - i) / WINDOW)
	rates.sort()
	return rates[mini(rates.size() - 1, int(rates.size() * 0.95))]


static func _speed_level(rate: float, steps: Array) -> float:
	if rate <= steps[0]:
		return 1.0
	for i in range(1, steps.size()):
		if rate < steps[i]:
			return i + (rate - steps[i - 1]) / (steps[i] - steps[i - 1])
	return 5.0


static func _together(notes: Array, difficulty: int) -> Array:
	## The notes of this difficulty in groups that start together: [[time, [notes]]].
	var kept := notes.filter(func(n): return int(n.get("diff", 1)) <= difficulty)
	kept.sort_custom(func(a, b): return float(a["t"]) < float(b["t"]))
	var out := []
	for n in kept:
		if not out.is_empty() and float(n["t"]) - float(out[-1][0]) <= Targets.GROUP_WINDOW:
			out[-1][1].append(n)
		else:
			out.append([float(n["t"]), [n]])
	return out


static func _events(song: Dictionary, play_as: String, difficulty: int) -> Array:
	var track := Songs.track(song, play_as)
	if play_as == "pads" and song["chart"].has("pads"):
		return _together(song["chart"]["pads"].get("notes", []), difficulty).map(func(g): return [g[0], 0.3 * (g[1].size() - 1)])
	if track.is_empty():
		return []
	match play_as:
		"drums", "pads":  # two limbs at once, and leaving the hi-hat and snare for the toms and cymbals
			return _together(track.get("notes", []), difficulty).map(func(g): return [g[0], 0.6 * (g[1].size() - 1)
				+ (0.5 if g[1].any(func(n): return not str(n["piece"]) in ["kick", "snare", "hihat"]) else 0.0)])
		"vocals":
			var said: Array = track.get("notes", []).map(func(n): return [float(n["t"]), 0.0]) \
				+ track.get("spoken", []).map(func(n): return [float(n["t"]), 0.0])
			said.sort_custom(func(a, b): return a[0] < b[0])
			return said
	var groups := _together(track.get("notes", []), difficulty)
	var out := []
	var before := -1.0
	for g in groups:
		var pitches: Array = g[1].map(func(n): return int(n["midi"]))
		var middle := (float(pitches.min()) + float(pitches.max())) / 2.0
		var work := 0.25 * (pitches.size() - 1)  # more fingers
		if play_as == "keys":
			work += 0.04 * maxf(0.0, pitches.max() - pitches.min() - 7)  # wider than a relaxed hand
			work += 0.05 * minf(12.0, absf(middle - before)) if before >= 0.0 else 0.0
		else:
			work += 0.06 * minf(7.0, float(g[1][0].get("fret", 0))) + (0.4 if str(g[1][0].get("tech", "")) != "" else 0.0)
		before = middle
		out.append([g[0], work])
	var strums := Songs.strummed(track, difficulty)
	if strums.is_empty():
		return out
	var beats: Array = song["chart"]["tempo"]["beats"]
	var last := ""
	for c in strums:
		if int(c.get("diff", 1)) > difficulty:
			continue
		var name := str(c.get("name", ""))
		var work := 0.0
		if play_as == "guitar":  # a barre chord, and getting to a new shape
			work = (0.0 if ChordShapes.is_open(ChordShapes.root_of(c), ChordShapes.suffix_of(c)) else 0.9) + (0.5 if name != last else 0.0)
		elif play_as == "keys":
			work = 0.5 + (0.3 if name != last else 0.0)
		last = name
		for t in Targets._strum_times(c, beats, difficulty):
			out.append([t, work])
			work = minf(work, 0.4)  # strumming the shape you're already holding
	out.sort_custom(func(a, b): return a[0] < b[0])
	return out


static func _whole_part(song: Dictionary, play_as: String, _difficulty: int) -> float:
	if play_as != "vocals":
		return 0.0
	var pitches: Array = Songs.track(song, "vocals").get("notes", []).map(func(n): return int(n["midi"]))
	if pitches.size() < 2:
		return 0.0
	return clampf((float(pitches.max()) - float(pitches.min()) - 9.0) / 10.0, 0.0, 1.5)  # a wide range to sing
