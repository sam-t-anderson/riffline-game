## What the stage does while you play: callouts for streaks and multipliers, and how hot the
## lights are. The play screen and each band player own one; the playfield draws the callout
## and the backdrop (backdrop.gd) follows the heat and the beat.
extends RefCounted

const D := preload("res://scripts/draw.gd")

const CALLOUT_SECONDS := 1.5
const FASTEST_PULSE := 0.36  ## beats closer than this (s) pulse every other time: under three flashes a second

var callout := {}  ## {text, color, born} or empty
var _level := 1
var _finished := false


static func is_milestone(streak: int) -> bool:
	return streak == 50 or (streak > 0 and streak % 100 == 0)


func judged(judgement: String, stats: Dictionary, multiplier: int, notes: int) -> void:
	## Call after every judged note; `notes`: how many the part has.
	var done: int = stats["perfect"] + stats["great"] + stats["good"] + stats["miss"]
	if judgement != "miss":
		if notes >= 10 and done >= notes and stats["miss"] == 0 and not _finished:
			_finished = true
			say(tr("Full combo"), D.GOLD)
		elif is_milestone(stats["streak"]):
			say(tr("%d in a row") % stats["streak"], D.GOLD)
		elif multiplier > _level:
			say("×%d" % multiplier, D.MULTIPLIER_COLORS[clampi(multiplier, 1, 4)])
	_level = multiplier


func reset() -> void:
	callout = {}
	_level = 1
	_finished = false


func say(text: String, color: Color) -> void:
	callout = {"text": text.to_upper(), "color": color, "born": Time.get_ticks_usec()}


static func heat(multiplier: float) -> float:
	## 0 at x1 to 1 at x4: how far the lights come up.
	return clampf((multiplier - 1.0) / 3.0, 0.0, 1.0)


static func pulse(now: float, beats: Array, downbeats: Dictionary) -> float:
	## 1 on the beat, falling away before the next; softer between downbeats.
	var i := beats.bsearch(now, false) - 1
	if i < 0 or i + 1 >= beats.size():
		return 0.0
	var gap: float = beats[i + 1] - beats[i]
	if gap <= 0.0:
		return 0.0
	if gap < FASTEST_PULSE and i % 2 == 1:
		return 0.0
	var left := 1.0 - clampf((now - float(beats[i])) / gap, 0.0, 1.0)
	return left * left * left * (1.0 if downbeats.has(beats[i]) else 0.6)
