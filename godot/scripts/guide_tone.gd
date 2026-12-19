## A soft, steady tone that sings a part for you to follow: notes as one track along the song.
extends RefCounted

const RATE := 22050
const LONGEST := 8.0


static func sample(midi: int, seconds: float) -> PackedByteArray:
	## A held note, like a quiet organ pipe: it doesn't die away as a piano's would.
	var n := int(minf(seconds, LONGEST) * RATE)
	var out := PackedByteArray()
	out.resize(n * 2)
	var step := TAU * 440.0 * pow(2.0, (midi - 69) / 12.0) / RATE
	for i in n:
		var p := step * i
		out.encode_s16(i * 2, int((sin(p) + 0.32 * sin(2.0 * p) + 0.12 * sin(3.0 * p)) * 7800.0))
	return out


static func _shaped(pcm: PackedByteArray) -> PackedByteArray:
	## In over 15 ms and out over 50: no clicks.
	var n := pcm.size() / 2
	var rise := mini(330, n / 2)
	var fall := mini(1100, n / 2)
	for i in rise:
		pcm.encode_s16(i * 2, int(pcm.decode_s16(i * 2) * float(i) / rise))
	for k in fall:
		var i := (n - 1 - k) * 2
		pcm.encode_s16(i, int(pcm.decode_s16(i) * float(k) / fall))
	return pcm


static func wav(pcm: PackedByteArray) -> AudioStreamWAV:
	var out := AudioStreamWAV.new()
	out.format = AudioStreamWAV.FORMAT_16_BITS
	out.mix_rate = RATE
	out.data = pcm
	return out


static func note(midi: int, seconds := 4.0) -> AudioStreamWAV:
	return wav(_shaped(sample(midi, seconds)))


static func track(notes: Array) -> AudioStreamWAV:
	## `notes`: [{"t", "d", "midi"}] in order. Takes a moment: call it on a thread.
	var longest := {}
	for n in notes:
		longest[int(n["midi"])] = maxf(longest.get(int(n["midi"]), 0.0), float(n["d"]))
	var samples := {}
	for midi in longest:
		samples[midi] = sample(midi, longest[midi])
	var pcm := PackedByteArray()
	for n in notes:
		pcm.resize(maxi(0, roundi(float(n["t"]) * RATE)) * 2)
		pcm.append_array(_shaped(samples[int(n["midi"])].slice(0, int(minf(float(n["d"]), LONGEST) * RATE) * 2)))
	return wav(pcm)
