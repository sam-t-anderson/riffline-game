## A performance (take.gd) as a file to keep: its sound as a WAV (or, with the analyser's help, an
## MP3), alone or with the song behind it, or its notes as MIDI. Every file starts where the song
## starts, so it lines up with the recording.
##
## The sound is the one Listen back plays, mixed straight into the file rather than played and
## recorded: a few seconds for a whole song, on any device. All of this can run on a thread, from a
## `job` put together beforehand (screens/play/saving.gd).
extends RefCounted

const MidiExport := preload("res://scripts/midi_export.gd")
const Words := preload("res://scripts/words.gd")

const BLOCK := 10.0  ## seconds mixed at a time
const PEAK := 0.89  ## the loudest moment in the file: 1 dB of room
const MOST_BOOST := 4.0
const SCRATCH := "user://performance"
## General MIDI drums, as in an exported chart.
const DRUM_NOTE := {"kick": 36, "snare": 38, "tom1": 48, "tom2": 45, "tom3": 43, "hihat": 42, "hihat-open": 46, "crash": 49, "ride": 51}

static var worker: Thread  ## saving a sound now


static func finish() -> void:
	## Waits for the sound being saved, if there is one: closing the game must not cut it short.
	if worker:
		worker.wait_to_finish()
		worker = null


# ---- sound -------------------------------------------------------------------------------------------

static func save_sound(job: Dictionary) -> String:
	## Returns "" or what went wrong. The job: "take", "path", "you" and "music", "effects" (dB); "backing"
	## (Transport.backing) and "length" with the song, "sounds" (PadSampler.sounds) for pads, and
	## "engine" and "title" for an MP3.
	var parts := parts_of(job)
	var mp3: bool = not job.get("engine", []).is_empty()
	var error := mix(parts["beds"], parts["hits"], parts["seconds"], SCRATCH + ".wav" if mp3 else job["path"])
	if mp3 and error == "":
		error = _as_mp3(job)
	if mp3:
		DirAccess.remove_absolute(SCRATCH + ".wav")
	return error


static func parts_of(job: Dictionary) -> Dictionary:
	## What to mix: "beds" [stream, dB, speed] that start with the song, "hits" [time, stream, dB, speed]
	## and how many "seconds" it all lasts.
	var take = job["take"]
	var backing: Array = job.get("backing", [])
	var tracks: Dictionary = take.tracks()
	# Sound recorded at half speed keeps its pitch only at half speed, where the song can't follow (and
	# so for any speed but the song's own).
	var speed: float = take.speed() if backing.is_empty() else 1.0
	var beds := []
	var hits := []
	for b in backing:
		beds.append([b[0], float(b[1]) + float(job["music"]), 1.0])
	var ends := 0.0
	for name in tracks:
		if not is_equal_approx(speed, 1.0) and name != "sound":
			continue
		var t: Array = tracks[name]
		beds.append([t[0], float(t[1]) + float(job["you"]) + (float(job["music"]) if t[2] == "Music" else 0.0), speed])
		ends = maxf(ends, t[0].get_length() / speed)
	for n in take.notes:
		var sound: Array = job.get("sounds", {}).get(n[1], [])
		if not sound.is_empty() and n[0] >= 0.0:
			hits.append([n[0], sound[0], linear_to_db(0.35 + 0.65 * clampf(n[2], 0.0, 1.0)) + float(job["you"]) + float(job["effects"]), sound[1]])
			ends = maxf(ends, float(n[0]) + sound[0].get_length() / float(sound[1]))
	if not backing.is_empty():
		ends = clampf(ends, job["length"], float(job["length"]) + 3.0)  # room for a last cymbal
	return {"beds": beds, "hits": hits, "seconds": ends}


static func mix(beds: Array, hits: Array, seconds: float, path: String) -> String:
	## First everything as it comes, into a scratch file; then, its loudest moment known, as the WAV.
	var rate := int(AudioServer.get_mix_rate())
	var total := int(seconds * rate)
	if total <= 0:
		return Words.t("There was no sound to save.")
	var raw := FileAccess.open(SCRATCH + ".raw", FileAccess.WRITE)
	if raw == null:
		return Words.t("Couldn't make room for the file.")
	hits.sort_custom(func(a, b): return a[0] < b[0])
	var poly := AudioStreamPolyphonic.new()
	poly.polyphony = clampi(beds.size() + hits.size(), 1, 128)
	var voices: AudioStreamPlaybackPolyphonic = poly.instantiate_playback()
	voices.start()
	for b in beds:
		voices.play_stream(b[0], 0.0, b[1], b[2])
	var at := 0
	var next := 0
	var peak := 0.0
	var fits := true
	while at < total and fits:
		while next < hits.size() and int(hits[next][0] * rate) <= at:
			voices.play_stream(hits[next][1], 0.0, hits[next][2], hits[next][3])
			next += 1
		var until := mini(total, at + int(BLOCK * rate))
		if next < hits.size():
			until = mini(until, int(hits[next][0] * rate))
		var bytes := voices.mix_audio(1.0, until - at).to_byte_array()
		bytes.resize((until - at) * 8)
		var levels := bytes.to_float32_array()
		levels.sort()  # (much quicker than looking at each)
		peak = maxf(peak, maxf(-levels[0], levels[-1]))
		fits = raw.store_buffer(bytes)
		at = until
	raw.close()
	var error := ""
	if not fits:
		error = Words.t("There isn't enough room on the disk.")
	elif peak < 0.0005:
		error = Words.t("There was no sound to save.")
	else:
		error = _write_wav(path, total, rate, minf(PEAK / peak, MOST_BOOST))
	DirAccess.remove_absolute(SCRATCH + ".raw")
	return error


static func _write_wav(path: String, frames: int, rate: int, gain: float) -> String:
	var raw := FileAccess.open(SCRATCH + ".raw", FileAccess.READ)
	var out := FileAccess.open(path, FileAccess.WRITE)
	if raw == null or out == null:
		return Words.t("Couldn't write %s (%s).") % [path.get_file(), error_string(FileAccess.get_open_error())]
	var fits := out.store_buffer(_header(1, 2, 16, rate, frames * 4))
	var louder := Transform2D.IDENTITY.scaled(Vector2(gain, gain))
	while fits and raw.get_position() < raw.get_length():
		var block := raw.get_buffer(int(BLOCK * rate) * 8)
		fits = out.store_buffer(_to_16_bits(louder * block.to_vector2_array(), rate))
	out.close()
	if not fits:
		DirAccess.remove_absolute(path)
		return Words.t("There isn't enough room on the disk for %s.") % path.get_file()
	return ""


static func _to_16_bits(samples: PackedVector2Array, rate: int) -> PackedByteArray:
	## The engine does this as it loads a WAV, many times faster than a loop here would.
	var bytes := samples.to_byte_array()
	var wav := _header(3, 2, 32, rate, bytes.size())
	wav.append_array(bytes)
	return AudioStreamWAV.load_from_buffer(wav, {"compress/mode": 0}).data


static func _header(format: int, channels: int, bits: int, rate: int, size: int) -> PackedByteArray:
	## A WAV file's first 44 bytes. `format`: 1 for whole numbers, 3 for floating point.
	var h := PackedByteArray()
	h.resize(44)
	var frame := channels * bits / 8
	for word in [[0, "RIFF"], [8, "WAVE"], [12, "fmt "], [36, "data"]]:
		for i in 4:
			h[word[0] + i] = word[1].unicode_at(i)
	h.encode_u32(4, 36 + size)
	h.encode_u32(16, 16)
	h.encode_u16(20, format)
	h.encode_u16(22, channels)
	h.encode_u32(24, rate)
	h.encode_u32(28, rate * frame)
	h.encode_u16(32, frame)
	h.encode_u16(34, bits)
	h.encode_u32(40, size)
	return h


static func _as_mp3(job: Dictionary) -> String:
	var engine: Array = job["engine"]
	var said := []
	var args: Array = engine.slice(1) + ["mp3", ProjectSettings.globalize_path(SCRATCH + ".wav"), job["path"], "--title", job["title"]]
	if OS.execute(engine[0], PackedStringArray(args), said, true) != 0:
		return Words.t("Couldn't make the MP3. A WAV file will work.")
	return ""


# ---- notes -------------------------------------------------------------------------------------------

static func save_midi(job: Dictionary) -> String:
	## The job: "take", "path", "chart", "play_as", "targets" and, for pads, their "kit".
	var f := FileAccess.open(job["path"], FileAccess.WRITE)
	if f == null:
		return Words.t("Couldn't write %s (%s).") % [String(job["path"]).get_file(), error_string(FileAccess.get_open_error())]
	var fits := f.store_buffer(midi(job))
	f.close()
	return "" if fits else Words.t("There isn't enough room on the disk.")


static func midi(job: Dictionary) -> PackedByteArray:
	## The song's tempo, bars and sections, then a track for each part that was played.
	var clock := MidiExport.TickMap.new(job["chart"].get("tempo", {}))
	var tracks := [MidiExport.conductor(job["chart"], clock)]
	var parts := notes_of(job)
	for part in MidiExport.PARTS:
		if not parts.has(part):
			continue
		var events: Array = MidiExport.part_start(part, _acoustic(job["chart"]))
		events.append_array(MidiExport.note_events(parts[part], MidiExport.CHANNEL[part], clock))
		if part == "keys":
			for p in job["take"].pedals:
				events.append([clock.tick(p[0]), 3, PackedByteArray([0xB0 | int(MidiExport.CHANNEL[part]), 64, 127 if p[1] else 0])])
		tracks.append(events)
	return MidiExport.file(tracks)


static func _acoustic(chart: Dictionary) -> bool:
	return str(chart.get("tracks", {}).get("guitar", {}).get("instrument", "")).contains("acoustic")


static func notes_of(job: Dictionary) -> Dictionary:
	## {part: [[start, end, MIDI note, velocity 1-127], ...]}: the notes from a MIDI instrument as they
	## were played; from a microphone or audio input, the notes sung, or the ones hit.
	var take = job["take"]
	var play_as: String = job["play_as"]
	var out := {}
	for n in take.notes:
		if n[0] < -0.02:  # during the count-in
			continue
		var start := maxf(0.0, n[0])
		var velocity := clampi(roundi(float(n[2]) * 127.0), 1, 127)
		if typeof(n[1]) == TYPE_INT:
			out.get_or_add(play_as if play_as in ["guitar", "bass"] else "keys", []).append([start, start + float(n[3]), n[1], velocity])
		elif DRUM_NOTE.has(n[1]):
			out.get_or_add("drums", []).append([start, start + 0.1, DRUM_NOTE[n[1]], velocity])
		else:
			var pad := _pad_notes(n[1], job)
			for m in pad[1]:
				out.get_or_add(pad[0], []).append([start, start + float(pad[2]), m, velocity])
	if not out.is_empty():
		return out
	if play_as == "vocals":
		var sung := sung_notes(take.voice)
		return {"vocals": sung} if not sung.is_empty() else {}
	if play_as in ["guitar", "bass"]:
		var hit := []
		for j in take.judged:
			if j[2] == "miss" or j[1] >= job["targets"].size():
				continue
			var target: Dictionary = job["targets"][j[1]]
			var start := maxf(0.0, j[3])
			for p in target["parts"]:
				if p.has("midi"):
					hit.append([start, start + maxf(0.1, float(target.get("d", 0.25))), int(p["midi"]), 100])
		return {play_as: hit} if not hit.is_empty() else {}
	return {}


static func _pad_notes(id: String, job: Dictionary) -> Array:
	## [part, MIDI notes, seconds] of one of the song's pads: a drum, a bass note or a chord.
	for s in job.get("kit", {}).get("sounds", []):
		if s["id"] != id:
			continue
		if s.has("midi"):  # melodic pads
			return ["keys", [int(s["midi"])], 0.4]
		var key: String = s.get("key", "")
		if key.begins_with("bass:"):
			return ["bass", [int(key.get_slice(":", 1))], 0.4]
		if key.begins_with("chord:"):
			for part in ["keys", "guitar"]:
				for c in job["chart"]["tracks"].get(part, {}).get("chords", []):
					if c.get("name", "") == key.substr(6):
						return ["keys", c.get("midi", []), 0.8]
		elif DRUM_NOTE.has(key):
			return ["drums", [DRUM_NOTE[key]], 0.1]
	return ["drums", [], 0.1]


static func sung_notes(voice: Array) -> Array:
	## The pitch of a voice from moment to moment, as notes to the nearest semitone. A new one starts
	## after a breath, or once the pitch has been somewhere else for a moment.
	var out := []
	var note := []  # [time, pitch] of the note being sung
	var away := []  # the same of the last few moments, if they're off it
	for v in voice + [[INF, NAN]]:
		if not note.is_empty() and v[0] - (note if away.is_empty() else away)[-1][0] > 0.08:
			_end_note(note, out)
			note = []
			away = []
		if is_nan(v[1]):
			continue
		if note.is_empty() or absf(float(v[1]) - _middle(note.slice(-40))) <= 0.7:
			note.append(v)
			away = []
			continue
		away.append(v)
		if away.size() >= 3 and float(v[0]) - float(away[0][0]) >= 0.06:
			_end_note(note, out)
			note = away
			away = []
	return out


static func _end_note(note: Array, out: Array) -> void:
	if note.size() >= 3 and float(note[-1][0]) - float(note[0][0]) >= 0.08:
		out.append([maxf(0.0, note[0][0]), note[-1][0], clampi(roundi(_middle(note)), 0, 127), 100])


static func _middle(points: Array) -> float:
	var pitches := points.map(func(p): return float(p[1]))
	pitches.sort()
	return pitches[pitches.size() / 2]
