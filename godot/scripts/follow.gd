## Difficulty that follows how you're playing: after every few bars played (nearly) clean the song
## steps up a level, and after a rough patch it eases off. A step waits for a bar line that isn't on
## screen yet, so notes never appear or vanish in front of you.
extends RefCounted

const UP := 0.94  ## share of the notes hit to step up...
const UP_BARS := 8  ## ...in up to this many bars
const UP_NOTES := 24  ## ...with at least this many notes (a few good ones may be luck)
const UP_CLEAN := 12  ## ...or this many, when none was missed
const DOWN := 0.70  ## below this share it eases off...
const DOWN_BARS := 4  ## ...quickly
const DOWN_NOTES := 8

var levels: Array = []  ## the part's targets on Easy, Medium, Hard and Expert
var level := 1
var steps: Array = []  ## [[song time, level]] since the start
var _bars: Array = []
var _too_hard := {}  ## level -> how often it has eased off from there: each time, it takes longer to try again
var _bar := -1  ## the bar being played
var _since := -INF  ## nothing before this says anything about the level now


func _init(part_levels: Array, start: int, downbeats: Array) -> void:
	levels = part_levels
	level = clampi(start, 1, levels.size())
	steps = [[-INF, level]]
	_bars = downbeats


func update(targets: Array, now: float, ahead: float) -> int:
	## Call every frame. Looks at the last bars as each new one starts, and when it's time changes
	## `targets` from a bar more than `ahead` seconds away. Returns the new level, or 0 for no change.
	var bar := _bars.bsearch(now, false) - 1
	if bar == _bar:
		return 0
	var moved_on := bar > _bar
	_bar = bar
	if bar < 1 or not moved_on:
		return 0
	var care: int = 1 + 2 * int(_too_hard.get(level + 1, 0))
	var long := _share(targets, bar, UP_BARS * care)
	var short := _share(targets, bar, DOWN_BARS)
	var to := level
	if (long.x >= UP * long.y and long.y >= UP_NOTES * care) or (long.x == long.y and long.y >= UP_CLEAN * care):
		to += 1
	elif short.x < DOWN * short.y and short.y >= DOWN_NOTES:
		to -= 1
	if to == level or to < 1 or to > levels.size():
		return 0
	var next := _bars.bsearch(now + ahead, true)
	if next >= _bars.size():
		return 0  # the song is nearly over
	var at := float(_bars[next]) - 0.05
	if to < level:
		_too_hard[level] = int(_too_hard.get(level, 0)) + 1
	level = to
	steps.append([at, level])
	_since = at
	splice(targets, levels[level - 1], at)
	return level


func _share(targets: Array, bar: int, bars: int) -> Vector2i:
	## (hit, played) in the last `bars` bars, on the level there is now.
	var from := maxf(_since, float(_bars[maxi(0, bar - bars)]) - 0.05)
	var out := Vector2i.ZERO
	for i in range(_index(targets, from), _index(targets, float(_bars[bar]) - 0.45)):  # the newest may not be judged yet
		if targets[i]["state"] != "pending":
			out += Vector2i(int(targets[i]["state"] == "hit"), 1)
	return out


static func _index(targets: Array, t: float) -> int:
	var lo := 0
	var hi := targets.size()
	while lo < hi:
		var mid := (lo + hi) / 2
		if targets[mid]["t"] < t:
			lo = mid + 1
		else:
			hi = mid
	return lo


static func splice(targets: Array, other: Array, at: float) -> void:
	## `targets` up to `at`, then `other`'s. The same list, changed: the judge is using it.
	targets.resize(_index(targets, at))
	for i in range(_index(other, at), other.size()):
		var t: Dictionary = other[i].duplicate(true)
		t["id"] = targets.size()
		targets.append(t)


func mostly(targets: Array) -> int:
	## The level most of the notes were played on.
	var count := {}
	for t in targets:
		var l := level_at(float(t["t"]))
		count[l] = count.get(l, 0) + 1
	var most := level
	for l in count:
		if count[l] > count.get(most, 0):
			most = l
	return most


func level_at(t: float) -> int:
	var l: int = steps[0][1]
	for s in steps:
		if s[0] <= t:
			l = s[1]
	return l
