## Lyrics as they're written: which words have a space between them, and which way the line runs.
extends RefCounted

const Words := preload("res://scripts/words.gd")


static func spaced(before: String, after: String) -> bool:
	## Japanese and Chinese are written without spaces. (The analyser splits them the same way: engine/text.py.)
	return before == "" or after == "" or not (_wide(before.unicode_at(before.length() - 1)) and _wide(after.unicode_at(0)))


static func line(words: Array) -> String:
	var out := ""
	for w in words:
		out += (" " if out != "" and spaced(out, w) else "") + str(w)
	return out


static func saved(times: String) -> String:
	## What to tell the player once the analyser has lined new lyrics up (`times`: engine/lyrics.py attach).
	return Words.t("Lyrics saved. The words weren't recognised in the singing, so they're spread evenly over it.") if times == "spread" \
		else Words.t("Lyrics saved.")


static func right_to_left(text: String) -> bool:
	## Hebrew, Arabic and the like, going by the first letter that says (quotes, ♪, emoji and figures don't).
	return _direction(text) > 0


static func _direction(text: String) -> int:
	## 1: right to left, -1: left to right, 0: nothing in it says (punctuation, figures, symbols).
	for i in text.length():
		var c := text.unicode_at(i)
		if (c >= 0x590 and c <= 0x8FF) or (c >= 0xFB1D and c <= 0xFDFF) or (c >= 0xFE70 and c <= 0xFEFE):
			return 1
		var neutral := c < 0x41 or (c >= 0x5B and c <= 0x60) or (c >= 0x7B and c <= 0xBF) or c == 0xD7 or c == 0xF7 \
			or (c >= 0x2B0 and c <= 0x36F) or (c >= 0x2000 and c <= 0x2BFF) or (c >= 0x3000 and c <= 0x303F) \
			or (c >= 0xFE00 and c <= 0xFE0F) or (c >= 0xFF00 and c <= 0xFF20) or c >= 0x1F000
		if not neutral:
			return -1
	return 0


static func visual_order(words: Array, leftward: bool) -> Array:
	## The words' places from left to right. A right-to-left line runs right to left, but an English phrase in it
	## still reads left to right (and an Arabic or Hebrew phrase in an English line right to left).
	var line_way := 1 if leftward else -1
	var runs := []  # [direction, [indexes]]
	for i in words.size():
		var way := _direction(str(words[i]))
		if way == 0:
			way = line_way
		if runs.is_empty() or runs[-1][0] != way:
			runs.append([way, []])
		runs[-1][1].append(i)
	if leftward:
		runs.reverse()
	var out := []
	for run in runs:
		var each: Array = run[1].duplicate()
		if run[0] == 1:
			each.reverse()
		out.append_array(each)
	return out


static func _wide(c: int) -> bool:
	return (c >= 0x3000 and c <= 0x30FF) or (c >= 0x31F0 and c <= 0x31FF) or (c >= 0x3400 and c <= 0x4DBF) or (c >= 0x4E00 and c <= 0x9FFF) \
		or (c >= 0xF900 and c <= 0xFAFF) or (c >= 0xFF00 and c <= 0xFF60) or (c >= 0x20000 and c <= 0x3FFFF)
