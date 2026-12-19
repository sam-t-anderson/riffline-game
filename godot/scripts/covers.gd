## Song covers: the album's own (cover.jpg in the song's folder, from the audio file or chosen by
## the player), or a generated sleeve in colours picked from the song's id.
extends RefCounted

const D := preload("res://scripts/draw.gd")
const RatingDots := preload("res://scripts/rating_dots.gd")
const Words := preload("res://scripts/words.gd")

const FILES := ["cover.jpg", "cover.png", "cover.webp"]

static var _made := {}


static func path_of(song: Dictionary) -> String:
	## Where the song's real cover is, or "".
	for name in FILES if song.get("folder") else []:
		var path := str(song["folder"]).path_join(name)
		if FileAccess.file_exists(path):
			return path
	return ""


static func of(song: Dictionary, size := 44) -> Texture2D:
	## A square cover with rounded corners, `size` pixels across.
	var path := path_of(song)
	var key := "%s|%d|%d" % [path if path != "" else str(song["id"]), size, FileAccess.get_modified_time(path) if path != "" else 0]
	if _made.has(key):
		return _made[key]
	var img: Image = Image.load_from_file(path) if path != "" else null
	if img == null or img.is_empty():
		img = _sleeve(str(song["id"]), size)
	else:
		img.convert(Image.FORMAT_RGBA8)
		var side := mini(img.get_width(), img.get_height())
		img = img.get_region(Rect2i((img.get_width() - side) / 2, (img.get_height() - side) / 2, side, side))
		img.resize(size, size, Image.INTERPOLATE_LANCZOS)
	_round(img)
	if _made.size() > 400:
		_made.clear()
	_made[key] = ImageTexture.create_from_image(img)
	return _made[key]


static func with_rating(song: Dictionary, filled: int, size := 44) -> Texture2D:
	## The cover with the part's rating under it as five dots, for lists.
	if filled <= 0:
		return of(song, size)
	var cover := of(song, size)
	var key := "%d|%d" % [cover.get_instance_id(), filled]
	if not _made.has(key):
		var img := Image.create(size, size + 12, false, Image.FORMAT_RGBA8)
		img.blit_rect(cover.get_image(), Rect2i(0, 0, size, size), Vector2i.ZERO)
		var step := size / 5.0
		for i in 5:
			var centre := Vector2(step * (i + 0.5), size + 7.5)
			var tint := D.mix(RatingDots.color_of(filled), D.BG, 0.06) if i < filled else Color(D.LINE, 0.8)
			for y in range(size + 3, size + 12):
				for x in range(int(centre.x - 4), mini(size, int(centre.x + 5))):
					var away := Vector2(x + 0.5, y + 0.5).distance_to(centre)
					var a := clampf(3.3 - away + 0.5, 0.0, 1.0)
					if i >= filled:  # an empty ring
						a *= clampf(away - 1.9 + 0.5, 0.0, 1.0)
					if a > 0.0:
						img.set_pixel(x, y, Color(tint, a * tint.a))
		_made[key] = ImageTexture.create_from_image(img)
	return _made[key]


static func set_cover(song: Dictionary, source: String) -> String:
	## Use a picture as the song's cover; "" on success, else why not.
	var img := Image.load_from_file(source)
	if img == null or img.is_empty():
		return Words.t("Couldn't read that picture.")
	var most := maxi(img.get_width(), img.get_height())
	if most > 512:
		img.resize(maxi(1, img.get_width() * 512 / most), maxi(1, img.get_height() * 512 / most), Image.INTERPOLATE_LANCZOS)
	remove(song)
	if img.detect_alpha() != Image.ALPHA_NONE:
		img.convert(Image.FORMAT_RGB8)
	return "" if img.save_jpg(str(song["folder"]).path_join("cover.jpg"), 0.9) == OK else Words.t("Couldn't save the cover.")


static func remove(song: Dictionary) -> void:
	for name in FILES:
		var path := str(song["folder"]).path_join(name)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


static func _sleeve(id: String, size: int) -> Image:
	## A diagonal blend of two hues picked from the song's id, with a record's grooves and label.
	var h := posmod(id.hash() * 2654435761, 4294967296) >> 8  # (names that differ by a letter get different colours)
	var a := Color.from_hsv(float(h & 1023) / 1024.0, 0.75, 0.95)
	var b := Color.from_hsv(fposmod(float(h & 1023) / 1024.0 + 0.18 + float((h >> 10) & 255) / 1024.0, 1.0), 0.8, 0.55)
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var centre := Vector2(size * 0.68, size * 0.62)
	var groove := maxf(3.0, size / 15.0)
	for y in size:
		for x in size:
			var p := Vector2(x + 0.5, y + 0.5)
			var c := a.lerp(b, clampf((p.x + p.y) / (2.0 * size), 0.0, 1.0))
			var d := p.distance_to(centre)
			if d < size * 0.42:  # the record
				c = c.lerp(Color8(12, 10, 20), 0.75)
				if fmod(d, groove) < groove * 0.27:
					c = c.lerp(Color.WHITE, 0.08)
				if d < size * 0.13:
					c = a
			img.set_pixel(x, y, c)
	return img


static func _round(img: Image) -> void:
	## Rounded corners, anti-aliased.
	var size := img.get_width()
	var r := maxf(3.0, size * 0.1)
	for y in size:
		for x in size:
			var corner := Vector2(minf(x + 0.5, size - x - 0.5), minf(y + 0.5, size - y - 0.5))
			if corner.x < r and corner.y < r:
				var over := corner.distance_to(Vector2(r, r)) - r
				if over > -0.5:
					var c := img.get_pixel(x, y)
					c.a *= clampf(0.5 - over, 0.0, 1.0)
					img.set_pixel(x, y, c)
