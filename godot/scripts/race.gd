## Racing your own best run: its score at every moment, next to the one being played.
extends RefCounted

const STEP := 2.0  ## seconds between the scores kept

var curve: Array = []  ## this run's score at 0, STEP, 2 * STEP... seconds
var best: Array = []  ## the best run's; [] when there's none to race


func start(best_run: Dictionary) -> void:
	curve = []
	best = best_run.get("curve", []) if typeof(best_run.get("curve", [])) == TYPE_ARRAY else []


func at(now: float, score: int) -> void:
	while curve.size() * STEP <= now:
		curve.append(score)


func ahead(now: float, score: int) -> int:
	## How far in front of the best run at this moment (negative: behind).
	return score - roundi(score_at(best, now))


static func score_at(scores: Array, now: float) -> float:
	if scores.is_empty() or now <= 0.0:
		return 0.0
	var i := int(now / STEP)
	if i >= scores.size() - 1:
		return float(scores[-1])
	return lerpf(float(scores[i]), float(scores[i + 1]), now / STEP - i)
