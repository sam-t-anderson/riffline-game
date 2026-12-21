## A singer's microphone, heard by the judge: pitch for sung notes, syllables for rapped ones. Shared by the play
## screen and band mode (each player has their own).
##
## Whatever comes out of the loudspeakers is told from the singer by voice_ear.gd, which takes a moment: everything is
## judged by when it was sung, not by when it was recognised.
extends RefCounted

const Calibration := preload("res://scripts/calibration.gd")
const VoiceEar := preload("res://scripts/voice_ear.gd")

const LATE := 0.1  ## seconds it takes to recognise a pitch, at most: the judge has to wait that much longer

var ear := VoiceEar.new()
var on := false  ## on the note now
var points: Array = []  ## [song time, pitch to draw or NAN] of what was recognised this frame
var _spans: Array = []  ## when there was sound, until it's known whose...
var _attacks: Array = []  ## ...and when syllables began


func drop(live: Node) -> void:
	## While the song is paused: what's heard then is for no note (it would be counted at times before the pause).
	ear.take_looks()
	live.take_sounding()
	live.take_syllables()


func listen(live: Node, judge, settings: Dictionary, speed: float, moving: bool, song_time: Callable, rap_row: float) -> Dictionary:
	## Every frame. `song_time(usec)`: the song time of a moment; `moving`: the song isn't waiting. `rap_row`: where
	## the voice is drawn while rapping, which has no pitch. Returns what was heard: {"midi", "clarity", "level"}.
	if live.voice != ear:
		live.listen_to_singer(ear)
		_spans.clear()
		_attacks.clear()
	ear.a4 = 440.0
	_spans.append_array(live.take_sounding())
	_attacks.append_array(live.take_syllables())
	points.clear()
	for look in ear.take_looks():
		var at: int = live.usec_of(look[0])
		var delay := Calibration.audio_delay_seconds(settings, "vocals", look[1]) * speed
		var time: float = float(song_time.call(at)) - delay
		var until := at + int(0.5e6 / ear.PER_SECOND)
		var spans := []
		while not _spans.is_empty() and _spans[0][0] < until:
			var span: Array = _spans.pop_front()
			if look[2]:
				spans.append(Vector2(float(song_time.call(span[0])) - delay, float(song_time.call(span[1])) - delay))
		var attacks := []
		while not _attacks.is_empty() and _attacks[0] < until:
			var attack: int = _attacks.pop_front()
			if look[2]:
				attacks.append(float(song_time.call(attack)) - delay)
		if judge.speak(time, spans, attacks)["active"]:
			on = look[2]
			points.append([time, rap_row if on else NAN])
			continue
		var sung: Dictionary = judge.sing(time, (speed if moving else 1.0) / ear.PER_SECOND, look[1], 0.0 if is_nan(look[1]) else 1.0)
		on = sung["on"]
		points.append([time, sung["shown"]])
	return {"level": live.level, "midi": ear.midi, "clarity": 0.0 if is_nan(ear.midi) else 1.0}
