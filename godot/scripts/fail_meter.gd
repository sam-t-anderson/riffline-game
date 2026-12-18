## The optional fail meter: hits fill it, misses and stray notes drain it, and the song
## stops when it runs out. Off by default. It never runs in lessons, section loops, wait
## mode or autoplay, where the point is practice.
##
## Each level is a break-even hit rate: below it the meter drains on average.
##   Forgiving  about half the notes is enough to get through
##   Normal     about two notes in three
##   Strict     about three notes in four
extends RefCounted

const LEVELS := {
	"forgiving": {"gain": 0.05, "miss": 0.045, "stray": 0.012, "label": "Forgiving"},
	"normal": {"gain": 0.03, "miss": 0.055, "stray": 0.02, "label": "Normal"},
	"strict": {"gain": 0.025, "miss": 0.07, "stray": 0.03, "label": "Strict"},
}
const JUDGEMENT_GAIN := {"perfect": 1.0, "great": 0.85, "good": 0.6}
const START := 0.6
const LOW := 0.25  ## below this the meter warns

var level := "normal"
var health := START
var failed := false
var failed_at := 0.0  ## song time the meter ran out
var lowest := START  ## the lowest the meter has been this run


func _init(strictness := "normal") -> void:
	level = strictness if LEVELS.has(strictness) else "normal"


func reset() -> void:
	health = START
	lowest = START
	failed = false
	failed_at = 0.0


func judged(judgement: String, time: float) -> void:
	## A note or chord was hit (perfect/great/good) or went by unplayed (miss).
	if failed:
		return
	var p: Dictionary = LEVELS[level]
	if judgement == "miss":
		health -= p["miss"]
	else:
		health += p["gain"] * JUDGEMENT_GAIN.get(judgement, 0.6)
	_settle(time)


func stray(time: float) -> void:
	## A note, drum or pad played when nothing like it was due.
	if failed:
		return
	health -= LEVELS[level]["stray"]
	_settle(time)


func low() -> bool:
	return health < LOW


func _settle(time: float) -> void:
	health = clampf(health, 0.0, 1.0)
	lowest = minf(lowest, health)
	if health <= 0.0:
		failed = true
		failed_at = time
