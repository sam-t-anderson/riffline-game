## What the practice log says: days practised, how accuracy moves week by week, and which songs are
## closest to a better grade. (The data is scores.gd's "days" and "history".)
extends RefCounted

const GradeBadge := preload("res://scripts/grade_badge.gd")
const Songs := preload("res://scripts/songs.gd")

const DAY := 86400
const GRADES := [["C", 0.7], ["B", 0.8], ["A", 0.9], ["S", 0.95]]


static func noon(day: String) -> int:
	return int(Time.get_unix_time_from_datetime_string(day + "T12:00:00"))


static func calendar(days: Dictionary, today: String, weeks: int) -> Array:
	## [[{"day", "minutes"}, x7], ...] oldest week first, Monday to Sunday; days to come are {}.
	var t := noon(today)
	var weekday := posmod(int(Time.get_datetime_dict_from_unix_time(t)["weekday"]) - 1, 7)  # Monday is 0
	var start := t - (weekday + (weeks - 1) * 7) * DAY
	var out := []
	for w in weeks:
		var week := []
		for d in 7:
			var at := start + (w * 7 + d) * DAY
			var name := Time.get_date_string_from_unix_time(at)
			week.append({"day": name, "minutes": float(days.get(name, 0.0)) / 60.0} if at <= t else {})
		out.append(week)
	return out


static func runs_of(history: Dictionary, play_as: String) -> Array:
	## Every finished run on an instrument, oldest first, each with its song's id.
	var out := []
	for key in history:
		var parts := str(key).rsplit("|", true, 1)
		if parts.size() < 2 or parts[1] != play_as:
			continue
		for r in history[key]:
			if r.get("done", true):
				out.append({"song": parts[0], "when": int(r["when"]), "acc": float(r["acc"]), "speed": float(r.get("speed", 1.0)),
					"diff": int(r.get("diff", 1))})
	out.sort_custom(func(a, b): return a["when"] < b["when"])
	return out


static func weekly(runs: Array, today: String, weeks: int) -> Array:
	## Average accuracy per week, oldest first; -1 for weeks without a run.
	var end := noon(today) + DAY / 2
	var sum := []
	var n := []
	sum.resize(weeks)
	sum.fill(0.0)
	n.resize(weeks)
	n.fill(0)
	for r in runs:
		var back := int((end - int(r["when"])) / (7 * DAY))
		if back >= 0 and back < weeks:
			sum[weeks - 1 - back] += float(r["acc"])
			n[weeks - 1 - back] += 1
	return range(weeks).map(func(i): return sum[i] / n[i] if n[i] > 0 else -1.0)


static func next_grade(accuracy: float) -> Array:
	## [grade, how far off it is], or [] at the top.
	for g in GRADES:
		if accuracy < g[1]:
			return [g[0], g[1] - accuracy]
	return []


static func within_reach(bests: Dictionary, songs: Array, most := 5) -> Array:
	## Songs a little short of the next grade: [{"song", "play_as", "difficulty", "accuracy", "grade",
	## "short"}], closest first. Only songs still in the library, each once.
	var known := {}
	for s in songs:
		known[s["id"]] = s
	var out := []
	for key in bests:
		var parts := str(key).rsplit("|", true, 2)
		if parts.size() < 3 or not known.has(parts[0]) or not parts[1] in Songs.playable(known[parts[0]]):
			continue
		var accuracy := float(bests[key]["accuracy"])
		var next := next_grade(accuracy)
		if not next.is_empty() and next[1] <= 0.12:
			out.append({"song": known[parts[0]], "play_as": parts[1], "difficulty": int(parts[2]), "accuracy": accuracy, "grade": next[0],
				"short": next[1]})
	out.sort_custom(func(a, b): return a["short"] < b["short"])
	var seen := {}
	return out.filter(func(o):
		var first: bool = not seen.has(o["song"]["id"])
		seen[o["song"]["id"]] = true
		return first).slice(0, most)


static func hours(days: Dictionary) -> float:
	var total := 0.0
	for d in days:
		total += float(days[d])
	return total / 3600.0
