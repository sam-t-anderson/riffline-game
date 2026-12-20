## How much of each frequency there is in two sounds at once (a Fourier transform takes two for the price of one).
## Used by the ears: one is the microphone, the other what the game itself plays.
extends RefCounted

## By size: [cosines, sines, the order the samples go in]. All made when the game loads: threads only read them.
static var _tables := {256: _table(256), 1024: _table(1024), 2048: _table(2048), 4096: _table(4096)}


static func levels(a: PackedFloat32Array, b: PackedFloat32Array, size: int) -> Array:
	## [levels of a, levels of b], each size / 2 long, place k being k * rate / size Hz. `size` is one of _tables', and
	## the sounds (faded in and out already) may be shorter.
	var both := turn(a, b, size)
	var re: PackedFloat32Array = both[0]
	var im: PackedFloat32Array = both[1]
	var half := size / 2
	var first := PackedFloat32Array()
	var second := PackedFloat32Array()
	first.resize(half)
	second.resize(half)
	if b.is_empty():
		for k in half:
			first[k] = sqrt(re[k] * re[k] + im[k] * im[k])
		return [first, second]
	for k in half:
		var m := (size - k) % size
		var x := re[k] + re[m]
		var y := im[k] - im[m]
		first[k] = 0.5 * sqrt(x * x + y * y)
		x = im[k] + im[m]
		y = re[m] - re[k]
		second[k] = 0.5 * sqrt(x * x + y * y)
	return [first, second]


static func turn(a: PackedFloat32Array, b: PackedFloat32Array, size: int) -> Array:
	## The transform itself, of a + i b: [real parts, imaginary parts]. Twice, with the parts swapped before and after,
	## it gives back what went in, `size` times as large.
	var table: Array = _tables[size]
	var cosine: PackedFloat32Array = table[0]
	var sine: PackedFloat32Array = table[1]
	var order: PackedInt32Array = table[2]
	var re := PackedFloat32Array()
	var im := PackedFloat32Array()
	re.resize(size)
	im.resize(size)
	for i in a.size():
		re[order[i]] = a[i]
	for i in b.size():
		im[order[i]] = b[i]
	var half := size / 2
	var span := 1
	while span < size:
		var step := half / span
		for start in range(0, size, span * 2):
			for i in span:
				var c := cosine[i * step]
				var s := sine[i * step]
				var p := start + i
				var q := p + span
				var r1 := re[q] * c - im[q] * s
				var i1 := re[q] * s + im[q] * c
				re[q] = re[p] - r1
				im[q] = im[p] - i1
				re[p] += r1
				im[p] += i1
		span *= 2
	return [re, im]


static func _table(size: int) -> Array:
	var cosine := PackedFloat32Array()
	var sine := PackedFloat32Array()
	var order := PackedInt32Array()
	for i in size:
		cosine.append(cos(TAU * i / size))
		sine.append(-sin(TAU * i / size))
		var r := 0
		var b := 1
		while b < size:
			r = r * 2 + int(i & b != 0)
			b *= 2
		order.append(r)
	return [cosine, sine, order]
