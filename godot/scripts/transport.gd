## Song playback and the game clock.
##
## Song time is seconds of the original recording, so it lines up with the chart
## at every speed. Speed changes keep the pitch (pitch_scale on the players plus
## a compensating pitch shift on the Music bus) so a slowed-down song stays in
## tune with the player's instrument. The clock follows Godot's audio mixer:
## playback position + time since the last mix - output latency.
extends Node

signal ended

const QuietPlayer := preload("res://scripts/quiet_player.gd")
const SoundDelay := preload("res://scripts/sound_delay.gd")
const CountIn := preload("res://scripts/count_in.gd")
const MUSIC_BUS := "Music"

var players := {}  ## stem name -> AudioStreamPlayer
var master: AudioStreamPlayer
var duration := 0.0
var speed := 1.0
var playing := false
var silent := false  ## no audio device output (tests, screenshots)
var part_stem := ""
var part_volume := 1.0
var count_in: Array = []  ## [[song time, number]] clicks before the song (count_in.gd); [] for none
var _tempo := {}
var _count_player: AudioStreamPlayer
var _own_gain := {}  ## player name -> its volume (dB), for a take played along with the song
var song_gain_db := 0.0  ## evens out the volume between songs

var _paused_at := 0.0
var _start_usec := 0
var _preroll := false
var _last_now := 0.0
var _pitch_fx: AudioEffectPitchShift


func _ready() -> void:
	var bus := AudioServer.get_bus_index(MUSIC_BUS)
	if bus < 0:
		AudioServer.add_bus()
		bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus, MUSIC_BUS)
		AudioServer.set_bus_send(bus, "Master")
		_pitch_fx = AudioEffectPitchShift.new()
		_pitch_fx.oversampling = 4
		AudioServer.add_bus_effect(bus, _pitch_fx)
	else:
		_pitch_fx = AudioServer.get_bus_effect(bus, 0) as AudioEffectPitchShift


func _clear() -> void:
	count_in = []
	_own_gain = {}
	_tempo = {}
	if _count_player:
		_count_player.stop()
	for p in players.values():
		p.stop()
		p.queue_free()
	players.clear()
	master = null


func _add_player(name: String, stream: AudioStream) -> void:
	var p: AudioStreamPlayer = QuietPlayer.new()
	p.stream = stream
	p.bus = MUSIC_BUS
	add_child(p)
	players[name] = p
	if master == null:
		master = p


func load_song(files: Dictionary, song_duration: float, part: String, gain_db := 0.0) -> void:
	## files: stem name -> path of an .ogg (res://, user:// or absolute). `gain_db`: Songs.gain_db.
	_clear()
	for name in files:
		var stream := AudioStreamOggVorbis.load_from_buffer(FileAccess.get_file_as_bytes(files[name]))
		if stream:
			_add_player(name, stream)
	duration = song_duration
	if master and master.stream:
		duration = maxf(duration, master.stream.get_length())
	part_stem = part if players.has(part) else ""
	song_gain_db = gain_db
	_reset()


func load_click(beats: Array, downbeats: Array, song_duration: float) -> void:
	## A metronome track for lessons, which have no recording.
	_clear()
	_add_player("click", CountIn.track(_beat_sounds(beats, downbeats), song_duration + 1.0))
	players["click"].bus = "Click"  # its own volume slider
	duration = song_duration
	part_stem = ""
	song_gain_db = 0.0
	_reset()


static func _beat_sounds(beats: Array, downbeats: Array) -> Array:
	var strong := {}
	for b in downbeats:
		strong[b] = true
	return beats.filter(func(b): return float(b) >= 0.0).map(func(b): return [b, "bar" if strong.has(b) else "beat"])


func set_tempo(tempo: Dictionary, count: bool, metronome: bool) -> void:
	## Call after loading a song: the beat its count-in and metronome follow.
	_tempo = tempo
	count_in = CountIn.clicks(tempo) if count else []
	set_metronome(metronome)


func set_metronome(on: bool) -> void:
	## Clicks on every beat along with the song, switched on or off at any time.
	if players.has("click"):  # a lesson's own metronome is the sound
		return
	if players.has("metronome"):
		players["metronome"].queue_free()
		players.erase("metronome")
	if not on or master == null or _tempo.get("beats", []).is_empty():
		return
	_add_player("metronome", CountIn.track(_beat_sounds(_tempo["beats"], _tempo.get("downbeats", [])), duration + 1.0))
	var p: AudioStreamPlayer = players["metronome"]
	p.bus = "Click"
	p.pitch_scale = speed
	if playing and not _preroll and not silent:
		p.play(master.get_playback_position())


func _take_away(prefix: String) -> void:
	for name in _own_gain.keys():
		if str(name).begins_with(prefix):
			players[name].queue_free()
			players.erase(name)
			_own_gain.erase(name)


func set_guides(streams: Array, gain_db := 0.0) -> void:
	## Tones that sing a part (guide_tone.gd) along with the song, at any time; [] for none.
	set_tracks("guide", streams, gain_db)


func set_tracks_gain(kind: String, gain_db: float) -> void:
	## Louder or quieter (-80: not heard) without making them again.
	for name in _own_gain.keys():
		if str(name).begins_with(kind + ":"):
			_own_gain[name] = gain_db
			players[name].volume_db = gain_db


func set_tracks(kind: String, streams: Array, gain_db := 0.0) -> void:
	## Sound the game makes along with the song, at any time: "guide" (the part sung or played) or "cue" (note cues,
	## note_cues.gd); [] for none.
	_take_away(kind + ":")
	if master == null:
		return
	for i in streams.size():
		var name := "%s:%d" % [kind, i]
		_add_player(name, streams[i])
		_own_gain[name] = gain_db
		players[name].pitch_scale = speed
		players[name].volume_db = gain_db
		if playing and not _preroll and not silent:
			players[name].play(master.get_playback_position())


func has_guides() -> bool:
	return players.has("guide:0")


func set_take(tracks: Dictionary, louder_db := 0.0) -> void:
	## What the player played, alongside the song: {name: [stream, gain in dB, bus]} (take.gd), or {}
	## to take it away again. Only while nothing is playing.
	_take_away("take:")
	for name in tracks:
		_add_player("take:" + name, tracks[name][0])
		players["take:" + name].bus = tracks[name][2]
	_apply_speed()
	set_take_level(tracks, louder_db)


func set_take_level(tracks: Dictionary, louder_db: float) -> void:
	## Turn what the player played up or down against the song.
	for name in tracks:
		_own_gain["take:" + name] = float(tracks[name][1]) + louder_db
	apply_volumes()


func backing() -> Array:
	## The recording without the player's part, as Listen back plays it: [[stream, gain in dB], ...]
	var out := []
	for name in players:
		if not _own_gain.has(name) and not name in ["metronome", "click", part_stem] and not name in extra_parts:
			out.append([players[name].stream, song_gain_db])
	return out


func _play_count() -> void:
	## The clicks still to come, as one piece of sound started with the clock: evenly spaced
	## whatever the frame rate. (The last ones can fall after the recording has begun.)
	var ahead := count_in.filter(func(c): return float(c[0]) >= _paused_at - 0.001)
	if ahead.is_empty() or silent:
		return
	if _count_player == null:
		_count_player = QuietPlayer.new()
		_count_player.bus = "Click"
		add_child(_count_player)
	var wait := AudioServer.get_time_to_next_mix()  # when this will really start sounding
	var times := ahead.map(func(c): return [(float(c[0]) - _paused_at) / speed - wait, "stick1" if c[1] == 1 else "stick"])
	_count_player.stream = CountIn.track(times, 0.0)
	_count_player.play()


func _reset() -> void:
	playing = false
	_paused_at = 0.0
	_last_now = 0.0
	speed = 1.0
	_apply_speed()
	apply_volumes()


var extra_parts: Array = []  ## more stems the player performs (pads: bass, harmony), turned down too


func apply_volumes() -> void:
	for name in players:
		var vol := part_volume if name == part_stem or name in extra_parts else 1.0
		players[name].volume_db = _own_gain[name] if _own_gain.has(name) else \
			linear_to_db(maxf(vol, 0.0001)) + (song_gain_db if name != "metronome" else 0.0)


func _apply_speed() -> void:
	for p in players.values():
		p.pitch_scale = speed
	if _pitch_fx:
		_pitch_fx.pitch_scale = 1.0 / speed


func now() -> float:
	if not playing:
		return _paused_at
	var t: float
	if _preroll or silent or master == null:
		t = _paused_at + (Time.get_ticks_usec() - _start_usec) / 1e6 * speed
	else:
		t = master.get_playback_position() + (AudioServer.get_time_since_last_mix()
			- SoundDelay.output()) * speed
	t = maxf(t, _last_now)  # never run backwards between mixes
	_last_now = t
	return t


func play() -> void:
	if playing:
		return
	if _paused_at >= duration:
		_paused_at = 0.0
	playing = true
	_start_usec = Time.get_ticks_usec()
	_last_now = _paused_at
	_preroll = _paused_at < 0.0
	if _preroll:
		_play_count()
	elif not silent:
		_start_players(_paused_at)


func _start_players(at: float) -> void:
	_apply_speed()
	for p in players.values():
		p.play(at)


func pause() -> void:
	if not playing:
		return
	_paused_at = now()
	playing = false
	_preroll = false
	if _count_player:
		_count_player.stop()
	for p in players.values():
		p.stop()


func seek(t: float) -> void:
	var was := playing
	pause()
	_paused_at = minf(t, duration)
	_last_now = _paused_at
	if was:
		play()


func set_speed(value: float) -> void:
	value = snappedf(clampf(value, 0.25, 1.5), 0.01)
	if is_equal_approx(value, speed):
		return
	var t := now()
	var was := playing
	pause()
	speed = value
	_apply_speed()
	_paused_at = t
	_last_now = t
	if was:
		play()


func _process(_delta: float) -> void:
	if not playing:
		return
	if _preroll and now() >= 0.0:
		# This frame comes a little after 0, and sound starts with the next block the sound card
		# takes: start that far into the song, so it lands exactly on the count.
		var late := clampf(now() + AudioServer.get_time_to_next_mix() * speed, 0.0, 0.1)
		_preroll = false
		_paused_at = late
		_last_now = late
		_start_usec = Time.get_ticks_usec()
		if not silent:
			_start_players(late)
		return
	if silent or master == null:
		if now() >= duration:
			_finish()
		return
	if not _preroll and not master.playing:
		_finish()
		return
	var at := master.get_playback_position()
	for p in players.values():  # keep stems together
		if p != master and absf(p.get_playback_position() - at) > 0.05:
			p.seek(at)


func _finish() -> void:
	playing = false
	_paused_at = duration
	for p in players.values():
		p.stop()
	ended.emit()
