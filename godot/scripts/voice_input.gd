## A singer's microphone, heard by the judge: pitch for sung notes, syllables for rapped ones.
## Shared by the play screen and band mode.
extends RefCounted


static func listen(live: Node, heard: Dictionary, judge, at: float, dt: float,
		heard_at: Callable, rap_row: float) -> Dictionary:
	## `heard`: what `live` makes of the sound now; `at`: the song time that's being heard now; `heard_at(usec)`: the song time of a moment.
	## Returns {"shown": the pitch to draw or NAN, "on": on the note now}. `rap_row`: where the
	## voice is drawn while rapping, which has no pitch.
	var clear: bool = heard["clarity"] >= 0.6 and not is_nan(heard["midi"])
	var attacks: Array = live.take_syllables().map(func(usec): return heard_at.call(usec))
	var spans: Array = live.take_sounding().map(func(b): return Vector2(heard_at.call(b[0]), heard_at.call(b[1])))
	var loud: bool = live.level > live.gate
	var rap: Dictionary = judge.speak(at, spans, attacks)
	if rap["active"]:
		return {"shown": rap_row if loud else NAN, "on": loud}
	var sung: Dictionary = judge.sing(at, dt, heard["midi"], heard["clarity"])
	return {"shown": sung["shown"] if clear else NAN, "on": sung["on"]}
