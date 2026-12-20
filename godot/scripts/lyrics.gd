## Lyrics as they're written: which words have a space between them, and which way the line runs.
extends RefCounted


static func spaced(before: String, after: String) -> bool:
	## Japanese and Chinese are written without spaces. (The analyser splits them the same way: engine/text.py.)
	return before == "" or after == "" or not (_wide(before.unicode_at(before.length() - 1)) and _wide(after.unicode_at(0)))


static func line(words: Array) -> String:
	var out := ""
	for w in words:
		out += (" " if out != "" and spaced(out, w) else "") + str(w)
	return out


static func right_to_left(text: String) -> bool:
	## Hebrew, Arabic and the like, going by the first letter that says.
	for i in text.length():
		var c := text.unicode_at(i)
		if (c >= 0x590 and c <= 0x8FF) or (c >= 0xFB1D and c <= 0xFDFF) or (c >= 0xFE70 and c <= 0xFEFE):
			return true
		if (c >= 0x41 and c <= 0x24F and String.chr(c).to_upper() != String.chr(c).to_lower()) or (c >= 0x370 and c <= 0x58F) or c >= 0x1100:
			return false
	return false


static func _wide(c: int) -> bool:
	return (c >= 0x3000 and c <= 0x30FF) or (c >= 0x31F0 and c <= 0x31FF) or (c >= 0x3400 and c <= 0x4DBF) or (c >= 0x4E00 and c <= 0x9FFF) \
		or (c >= 0xF900 and c <= 0xFAFF) or (c >= 0xFF00 and c <= 0xFF60) or (c >= 0x20000 and c <= 0x3FFFF)
