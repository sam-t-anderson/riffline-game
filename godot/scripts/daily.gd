## Today's practice: ten minutes or so in three steps. Warm up with the next lesson, work on bars
## that went wrong lately, then play a song that's close to a better grade.
extends RefCounted

const Songs := preload("res://scripts/songs.gd")
const Progress := preload("res://scripts/progress.gd")
const Ratings := preload("res://scripts/ratings.gd")
const Instruments := preload("res://scripts/instruments.gd")
const Words := preload("res://scripts/words.gd")


static func plan(scores: Dictionary, lessons_done: Dictionary, tutorials: Dictionary, songs: Array, play_as: String,
		difficulty: int) -> Array:
	## Up to three steps: [{"kind": "lesson" | "bars" | "song", ...}].
	var out := []
	for lesson in tutorials.get(play_as, []):
		if not lessons_done.get(lesson["id"], false):
			out.append({"kind": "lesson", "lesson": lesson["id"], "title": Words.t(lesson["title"]), "why": Words.t("Warm up with your next lesson")})
			break
	var known := {}
	for s in songs:
		known[s["id"]] = s
	scores = scores.merged({"trouble": _as_played(scores.get("trouble", {}), play_as), "bests": _as_played(scores.get("bests", {}), play_as)}, true)
	var bars := _trouble(scores["trouble"], known, play_as)
	if not bars.is_empty():
		out.append(bars)
	var song := _song(scores, songs, play_as, difficulty, str(bars.get("song", "")))
	if not song.is_empty():
		out.append(song)
	return out


static func _as_played(kept: Dictionary, play_as: String) -> Dictionary:
	## What was kept (by "song|instrument" or "song|instrument|level") from playing the way it's played now: somebody whose
	## guitar has five buttons is helped by what went wrong on those, not on strings.
	var kept_as := Instruments.scored_as(play_as)
	if kept_as == play_as:
		return kept
	var out := {}
	for key in kept:
		if ("|%s|" % kept_as) in str(key) + "|":
			out[(str(key) + "|").replace("|%s|" % kept_as, "|%s|" % play_as).trim_suffix("|")] = kept[key]
	return out


static func _trouble(trouble: Dictionary, known: Dictionary, play_as: String) -> Dictionary:
	## The bars that went wrong most recently on this instrument.
	var best := {}
	for key in trouble:
		var parts := str(key).rsplit("|", true, 1)
		if parts.size() == 2 and parts[1] == play_as and known.has(parts[0]) and (best.is_empty() or int(trouble[key]["when"]) > int(best["when"])):
			best = trouble[key].duplicate()
			best["song"] = parts[0]
	if best.is_empty():
		return {}
	return {"kind": "bars", "song": best["song"], "title": "%s, %s" % [Songs.title(known[best["song"]]), Words.section(best["name"])], "name": best["name"],
		"start": float(best["start"]), "end": float(best["end"]), "difficulty": int(best["diff"]),
		"why": Words.t("These went wrong last time: slowly at first")}


static func _song(scores: Dictionary, songs: Array, play_as: String, difficulty: int, not_this: String) -> Dictionary:
	var mine := songs.filter(func(s): return play_as in Songs.playable(s))
	if mine.size() > 1:  # something other than the song whose bars you just worked on
		mine = mine.filter(func(s): return s["id"] != not_this)
	for o in Progress.within_reach(scores.get("bests", {}), mine, 50):
		if o["play_as"] == play_as:
			return {"kind": "song", "song": o["song"]["id"], "title": Songs.title(o["song"]), "difficulty": o["difficulty"],
				"why": Words.t("%d%% last time: grade %s is %d%%") % [floori(o["accuracy"] * 100.0), o["grade"],
					roundi((o["accuracy"] + o["short"]) * 100.0)]}
	if mine.is_empty():
		return {}
	var played: Dictionary = scores.get("played", {})
	var new := mine.filter(func(s): return not played.has(s["id"]))
	if not new.is_empty():  # the gentlest one you haven't tried
		new.sort_custom(func(a, b): return Ratings.of(a, play_as, difficulty) < Ratings.of(b, play_as, difficulty))
		return {"kind": "song", "song": new[0]["id"], "title": Songs.title(new[0]), "difficulty": difficulty, "why": Words.t("One you haven't played yet")}
	mine.sort_custom(func(a, b): return int(played[a["id"]]) < int(played[b["id"]]))
	return {"kind": "song", "song": mine[0]["id"], "title": Songs.title(mine[0]), "difficulty": difficulty, "why": Words.t("It's been a while")}


static func today(settings: Dictionary, day: String) -> Dictionary:
	## The plan already made for today, or {} when there's none (or it was for another instrument and
	## nothing in it has been done; or in another language, likewise).
	var made: Dictionary = settings.get("daily", {})
	if made.get("day", "") != day or not made.has_all(["play_as", "steps", "done"]) or made["steps"].size() != made["done"].size() or not true in made["done"] \
			and (made["play_as"] != settings["play_as"] or made.get("language", Words.ENGLISH) != Words.current):
		return {}
	return made


static func next_step(made: Dictionary) -> int:
	return made["done"].find(false)
