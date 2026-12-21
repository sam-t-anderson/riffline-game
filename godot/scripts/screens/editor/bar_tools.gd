## The chart editor's tools for whole bars: copy, paste, empty or move them, and play them in on an instrument.
## What they do to the chart is in passage.gd; what's played is heard by recorder.gd.
extends RefCounted

const BarStrip := preload("res://scripts/bar_strip.gd")
const D := preload("res://scripts/draw.gd")
const Instruments := preload("res://scripts/instruments.gd")
const PartSound := preload("res://scripts/part_sound.gd")
const Passage := preload("res://scripts/passage.gd")
const Recorder := preload("res://scripts/recorder.gd")
const Songs := preload("res://scripts/songs.gd")
const TapSounds := preload("res://scripts/tap_sounds.gd")
const UI := preload("res://scripts/ui.gd")

var editor: Control
var first := -1  ## the bars chosen, or -1
var last := -1
var looping := false
var recorder: Recorder  ## while a passage is played in
var snap := -1  ## what's played in moves to the nearest: 4 sixteenth, 3 triplet, 0 stays (-1: not chosen yet)
var strums = null  ## guitar, by its sound: strums are played in (true) or single notes; null: like what's there
var _kinds: Control  ## the choice between them, when it's shown
var _bars: Array = []
var _clip := {}  ## the bars copied
var _paste: Button
var _chosen: Label
var _swap := ["hihat", "ride"]
var pressed := {}  ## while recording: key or drum -> when it was played, for the highway to light up
var _taps: Node
var _outside: Array = []  ## while recording: the targets that stay
var _speaking: Label
var _writer: Thread  ## makes notes of what was played


func _init(screen: Control) -> void:
	editor = screen


func ready() -> bool:
	## Whether there are bars to work on (a song whose bars aren't known has none).
	return not _bars.is_empty() and first >= 0 and last < _bars.size()


func start() -> float:
	return float(_bars[first]["start"])


func end() -> float:
	return float(_bars[last]["end"])


# ---- what's shown -----------------------------------------------------------------------------------------

func show(list: VBoxContainer) -> void:
	if snap < 0:
		snap = 0 if editor.play_as == "vocals" else 4  # singers lean on the beat: they're written down as they are
	_bars = BarStrip.measure(editor._song_copy(), editor.targets)
	list.add_theme_constant_override("separation", 10)
	if _bars.is_empty():
		list.add_child(UI.label(editor.tr("This song's bars aren't known. Put its beat right first (Beat and bars)."), 15, D.MUTED, false, true))
		return
	if first < 0 or last >= _bars.size():
		choose(_bar_at(editor.playhead), _bar_at(editor.playhead))
	if not UI.compact():
		list.add_child(UI.label(editor.tr("Click a bar, then another to take all between them."), 15, D.MUTED, false, true))
	var strip := BarStrip.new()
	strip.bars = _bars
	strip.from = first
	strip.to = last
	strip.picked.connect(func(a, b):
		choose(a, b)
		editor._seek(start()))
	list.add_child(strip)
	if editor.play_as in PartSound.PLAYED or editor.play_as == "vocals":
		list.add_child(_record_row())
	var row: HFlowContainer = editor._row("")
	_chosen = row.get_child(0)
	_chosen.custom_minimum_size.x = 130
	row.add_child(editor._small(editor.tr("Copy"), copy))
	_paste = editor._small(editor.tr("Paste here"), paste)
	row.add_child(_paste)
	row.add_child(editor._small(editor.tr("Empty them"), empty))
	if editor.play_as in ["guitar", "bass", "keys", "vocals"]:
		row.add_child(editor._small(editor.tr("Octave lower"), octave.bind(-1)))
		row.add_child(editor._small(editor.tr("Octave higher"), octave.bind(1)))
	if editor.play_as in ["guitar", "keys"] and not editor._track().get("chords", []).is_empty():
		var strum: Button = editor._small(editor.tr("Only its chords"), strum_chords)
		strum.tooltip_text = editor.tr("The notes go, and the chords written there are strummed on the beat.")
		row.add_child(strum)
	var loop := UI.toggle(editor.tr("Loop them"), looping, func(on): looping = on)
	loop.custom_minimum_size = Vector2(200, 40)
	row.add_child(loop)
	list.add_child(row)
	if editor.play_as in ["drums", "pads"]:
		list.add_child(_swap_row())
	_say()


func _swap_row() -> HFlowContainer:
	var row: HFlowContainer = editor._row(editor.tr("Change every"))
	row.get_child(0).custom_minimum_size.x = 130
	for i in 2:
		var pick := OptionButton.new()
		for lane in Instruments.DRUM_LANES:
			pick.add_item(editor.tr(lane["label"]))
		pick.select(Instruments.DRUM_LANES.map(func(l): return l["id"]).find(_swap[i]))
		pick.item_selected.connect(func(k): _swap[i] = Instruments.DRUM_LANES[k]["id"])
		row.add_child(pick)
		if i == 0:
			row.add_child(UI.label(editor.tr("to"), 15, D.MUTED))
	row.add_child(editor._small(editor.tr("Change"), swap_pieces))
	return row


func _record_row() -> HFlowContainer:
	var sings: bool = editor.play_as == "vocals"
	var row: HFlowContainer = editor._row(editor.tr("Sing them in") if sings else editor.tr("Play them in"))
	row.get_child(0).custom_minimum_size.x = 130
	var go := UI.button(editor.tr("Stop") if recorder else editor.tr("Record"), func():
		if recorder:
			cancel()
		else:
			record(), true, Vector2(110, 34))
	go.disabled = _writer != null
	row.add_child(go)
	var snaps := UI.segmented([[4, editor.tr("To sixteenths"), true], [3, editor.tr("To triplets"), true], [0, editor.tr("As I sing") if sings else editor.tr("As I play"), true]], snap,
		func(v): snap = v)
	snaps.custom_minimum_size = Vector2(400, 0)
	row.add_child(snaps)
	if editor.play_as == "guitar" and editor.main.live_audio.active and not editor._track().get("chords", []).is_empty():
		var kinds := UI.segmented([[false, editor.tr("Single notes"), true], [true, editor.tr("Strums"), true]], _strums(), func(v): strums = v)
		_kinds = kinds
		kinds.tooltip_text = editor.tr("What you're going to play. A strum becomes the chord it sounds like, out of the ones in this part.")
		kinds.custom_minimum_size = Vector2(260, 0)
		row.add_child(kinds)
	_speaking = UI.label(_how(), 14, D.MUTED, false, true)
	_speaking.custom_minimum_size.x = 300
	_speaking.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_speaking)
	return row


func _strums() -> bool:
	if strums != null:
		return strums
	var there: Array = editor.targets.filter(func(t): return Passage.inside(editor._beats(), t, start(), end()))
	return there.filter(func(t): return t["kind"] == "chord").size() * 2 > there.size() or there.is_empty()


func _how() -> String:
	if _writer:
		return editor.tr("Writing it down…")
	if recorder:
		return editor.tr("Get ready: a bar of the song comes first.")
	if editor.play_as == "vocals":
		return editor.tr("The song plays a bar before these, then sing along. Your tune replaces what's there (Undo brings it back); the words stay.") + " " \
			+ (editor.tr("Loudspeakers are fine: the song is taken out of the recording.") if editor.main.live_audio.active
			else editor.tr("To sing, turn the audio input on in Settings. You can also play the tune on a MIDI keyboard."))
	var text: String = editor.tr("The song plays a bar before these, then play along. What you play replaces what's there (Undo brings it back).")
	if editor.play_as in ["guitar", "bass"]:
		text += " " + (editor.tr("Loudspeakers are fine: the song is taken out of the recording.") if editor.main.live_audio.active
			else editor.tr("For a guitar or bass, turn the audio input on in Settings; a MIDI keyboard works too."))
	return text


func _say() -> void:
	if is_instance_valid(_chosen) and first >= 0:
		_chosen.text = editor.tr("Bar %d") % (first + 1) if first == last else editor.tr("Bars %d–%d") % [first + 1, last + 1]
	if is_instance_valid(_paste):
		_paste.disabled = _clip.is_empty()


func _bar_at(t: float) -> int:
	for i in _bars.size():
		if t < float(_bars[i]["end"]) - 0.03:
			return i
	return _bars.size() - 1


func choose(a: int, b: int) -> void:
	if busy():
		return
	first = a
	last = b
	if strums == null and is_instance_valid(_kinds):  # what's shown is what will be used, for the bars chosen now
		for button in _kinds.find_children("*", "BaseButton", true, false):
			button.set_pressed_no_signal(button.text == (editor.tr("Strums") if _strums() else editor.tr("Single notes")))
	_say()


# ---- what they do ------------------------------------------------------------------------------------------

func _do(change: Callable, nothing: String) -> int:
	## `change` returns how many notes it was about. With none, the chart is as it was.
	if busy() or not ready():
		return 0
	var was: bool = editor.dirty
	editor._remember()
	var n: int = change.call()
	if n == 0:
		editor._undo()
		editor.dirty = was
		if not was:
			editor._draft_due = 0  # (nothing to keep)
		editor.main.notify(nothing)
		return 0
	editor._changed()
	return n


func copy() -> void:
	if not ready():
		return
	_clip = Passage.copy(editor._track(), editor._beats(), start(), end())
	_say()
	var n := Passage.count(_clip)
	editor.main.notify(editor.tr("Copied. Click the bar where they should go, then Paste here.") if n > 0
		else editor.tr("Those bars are empty. Pasting them empties others."))


func paste() -> void:
	if _clip.is_empty() or not ready():
		return
	var beats: Array = editor._beats()
	_do(func():
		Passage.paste(editor._track(), beats, _clip, start(), Songs.duration(editor.song))
		return 1, "")
	var to := Passage.time_of(beats, Passage.beat_of(beats, start()) + float(_clip["beats"]))
	choose(first, maxi(first, _bar_at(to - 0.1)))
	editor._refresh_list(true)


func empty() -> void:
	_do(func(): return Passage.silence(editor._track(), editor._beats(), start(), end()), editor.tr("There was nothing in them."))


func octave(step: int) -> void:
	var strings: Array = editor.tuning.get("strings", []) if editor.play_as in ["guitar", "bass"] else []
	_do(func(): return Passage.by_octaves(editor._track(), editor._beats(), start(), end(), step, strings),
		editor.tr("No notes there can go that way."))


func strum_chords() -> void:
	_do(func(): return Passage.only_chords(editor._track(), editor._beats(), start(), end()), editor.tr("No chords are written there."))


func swap_pieces() -> void:
	var midi := int(editor.main.settings.data["drum_map"].get(_swap[1], [38])[0])
	_do(func(): return Passage.change_piece(editor._track(), editor._beats(), start(), end(), _swap[0], _swap[1], midi) if _swap[0] != _swap[1] else 0,
		editor.tr("There's none in those bars."))


# ---- playing it in --------------------------------------------------------------------------------------------

func record() -> void:
	if editor.playing:
		editor._toggle_play()
	var chart: Dictionary = editor.chart
	recorder = Recorder.new(editor.main, editor.play_as, editor._track(), float(chart.get("reference", {}).get("offsetCents", 0.0)))
	recorder.strums = _strums() and not editor._track().get("chords", []).is_empty()
	_taps = TapSounds.create(editor.main, "drums" if editor.play_as == "drums" else "keys")
	if _taps:
		editor.add_child(_taps)
	editor.main.input_hub.note.connect(_on_note)
	_outside = editor.targets.filter(func(t): return not Passage.inside(editor._beats(), t, start(), end()))
	var transport: Node = editor.main.transport
	transport.set_tempo(chart["tempo"], true, true)  # clicks all along
	transport.apply_volumes()
	var lead := start() - Passage.time_of(editor._beats(), Passage.beat_of(editor._beats(), start()) - _beats_in_bar())
	editor.playhead = start() - lead if start() - lead >= 0.0 else -maxf(1.0, lead - start())
	editor._toggle_play()
	editor._refresh_list(true)


func _beats_in_bar() -> float:
	return clampf(float(editor.chart["tempo"].get("beatsPerBar", 4)), 2.0, 8.0)


func _on_note(midi: int, velocity: float, on: bool, _usec: int, source: String) -> void:
	## Seen on the highway; and heard, where an instrument has no sound of its own (the computer keyboard).
	if not on:
		return
	if editor.play_as != "drums":
		pressed[midi] = Time.get_ticks_usec()
		if _taps:
			_taps.key(midi, velocity, source)
		return
	var lane := Instruments.lane_for_note(editor.main.settings.data["drum_map"], midi)
	if lane != "":
		pressed[lane] = Time.get_ticks_usec()
		_taps.drum("hihat-open" if lane == "hihat" and midi == 46 else lane, velocity, source)


func shown() -> Array:
	## The targets on the highway: while recording, not the ones that are about to go.
	return _outside if recorder else editor.targets


func tick(now: float) -> void:
	## Every frame.
	if _writer and not _writer.is_alive():
		_write(_writer.wait_to_finish())
	if recorder:
		if now >= start() and is_instance_valid(_speaking):
			_speaking.text = editor.tr_n("Recording: %d note so far", "Recording: %d notes so far", recorder.strokes) % recorder.strokes
		if now >= minf(end() + 0.12, Songs.duration(editor.song) - 0.02):
			_writer = Thread.new()
			_writer.start(recorder.finish(end()))
			_stop()
			editor._seek(start())
			editor._refresh_list(true)
	elif looping and first >= 0 and editor.playing and now >= end():
		editor._seek(start())


func _write(played: Array) -> void:
	_writer = null
	var strings: Array = editor.tuning.get("strings", [])
	var n := _do(func(): return Passage.write(editor.chart, editor.play_as, played, start(), end(), snap, strings),
		editor.tr("I heard nothing in those bars, so they're as they were."))
	if n > 0:
		editor.main.notify(editor.tr_n("%d note written down. Undo brings the old ones back.", "%d notes written down. Undo brings the old ones back.", n) % n)
	else:
		editor._refresh_list(true)


func cancel() -> void:
	## Stopped halfway: nothing changes.
	if recorder == null:
		return
	_stop()
	editor.main.notify(editor.tr("Stopped. Nothing was changed."))
	editor._seek(start())
	editor._refresh_list(true)


func _stop() -> void:
	recorder.leave()
	recorder = null
	pressed.clear()
	editor.main.input_hub.note.disconnect(_on_note)
	if _taps:
		_taps.queue_free()
		_taps = null
	if editor.playing:
		editor._toggle_play()
	editor.main.transport.count_in = []
	editor._click()


func busy() -> bool:
	return recorder != null or _writer != null


func leave() -> void:
	if _writer:
		_writer.wait_to_finish()
		_writer = null
	if recorder:
		_stop()
