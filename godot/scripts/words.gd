## The game in other languages. Every text a player sees goes through tr("...") where it's written, or
## Words.t("...") in a static function, which can't use tr(). Texts kept in tables (the names of the
## instruments, the lessons) are written in English there and go through the same when they're shown.
##
## A language is a file of translations, godot/i18n/<code>.po, made and kept up to date by
## scripts/translations.py. Godot's own importing is left out of it, so that a translator can try a file
## without building anything: the ones in the player's folder (user://i18n) come first.
extends RefCounted

const FOLDER := "res://i18n"
const OWN_FOLDER := "user://i18n"
const ENGLISH := "en"
const TRYOUT := "xx"  ## not a language: English dressed up and stretched, to find what was missed
## What each language calls itself. (A file for one that isn't here goes by its code.)
const NAMES := {"en": "English", "es": "Español", "fr": "Français", "de": "Deutsch", "it": "Italiano", "pt": "Português",
	"nl": "Nederlands", "pl": "Polski", "sv": "Svenska", "da": "Dansk", "nb": "Norsk", "fi": "Suomi", "cs": "Čeština",
	"tr": "Türkçe", "hu": "Magyar", "ro": "Română", "ru": "Русский", "uk": "Українська", "ja": "日本語", "ko": "한국어",
	"zh": "中文", "xx": "Tryout"}

const CAPITAL_NOUNS := ["de"]  ## languages where a name keeps its capital inside a sentence
static var current := ENGLISH
static var _loaded: Translation


static func t(text: String) -> String:
	return TranslationServer.translate(text)


static func in_sentence(name: String) -> String:
	## A name (Guitar, The tune) inside a sentence: small, except in a language that writes nouns with a capital.
	return name if current in CAPITAL_NOUNS else name.to_lower()


static func available() -> Array:
	## [[code, name, finished], ...]: English first, then every file there is. One that nobody who
	## speaks the language has gone through says so in its header, and isn't chosen by itself.
	var out := [[ENGLISH, NAMES[ENGLISH], true]]
	for code in _codes():
		var header := read_header(_path(code))
		out.append([code, NAMES.get(code, code), header.get("X-Status", "") != "draft"])
	return out


static func _codes() -> Array:
	var found := {}
	for folder in [FOLDER, OWN_FOLDER]:
		if not DirAccess.dir_exists_absolute(folder):  # most players have none of their own
			continue
		for name in DirAccess.get_files_at(folder):
			name = name.trim_suffix(".import")  # (all an export's listing has)
			if name.ends_with(".po"):
				found[name.trim_suffix(".po")] = true
	var codes := found.keys()
	codes.sort()
	return codes


static func _path(code: String) -> String:
	var own := OWN_FOLDER.path_join(code + ".po")
	return own if FileAccess.file_exists(own) else FOLDER.path_join(code + ".po")


static func choose(setting: String) -> String:
	## The language for a setting: a code, or "" for the computer's, if it's here and finished.
	if setting == TRYOUT:
		return TRYOUT
	var wanted := setting if setting != "" else OS.get_locale_language()
	for language in available():
		if language[0] == wanted and (language[2] or setting != ""):
			return wanted
	return ENGLISH


static func use(code: String) -> void:
	if _loaded:
		TranslationServer.remove_translation(_loaded)
		_loaded = null
	current = code
	if code == TRYOUT:
		_loaded = _tryout()
	elif code != ENGLISH:
		_loaded = read(FileAccess.get_file_as_string(_path(code)), code)
	if _loaded:
		TranslationServer.add_translation(_loaded)
	TranslationServer.set_locale(_loaded.locale if _loaded else ENGLISH)


# ---- translation files -------------------------------------------------------------------------------

static func read_header(path: String) -> Dictionary:
	var out := {}
	for e in entries(FileAccess.get_file_as_string(path).left(2000)):
		if e["id"] == "":
			for line in str(e["texts"][0]).split("\n"):
				if ": " in line:
					out[line.get_slice(": ", 0)] = line.substr(line.find(": ") + 2)
			break
	return out


static func entries(text: String) -> Array:
	## A .po file: [{"id", "plural", "texts"}, ...], the header being the one with an empty id.
	var out := []
	var entry := {}
	var field := ""
	for line in (text + "\n\n").split("\n"):
		line = line.strip_edges()
		if line == "":
			if entry.has("id"):
				out.append(entry)
			entry = {}
			field = ""
		elif line.begins_with("#"):
			if line.begins_with("#,") and "fuzzy" in line:
				entry["fuzzy"] = true
		else:
			var value := line.substr(line.find("\"") + 1).trim_suffix("\"").c_unescape() if "\"" in line else ""
			if line.begins_with("msgid_plural"):
				field = "plural"
				entry["plural"] = value
			elif line.begins_with("msgid"):
				field = "id"
				entry["id"] = value
				entry["texts"] = []
			elif line.begins_with("msgstr"):
				field = "texts"
				entry["texts"].append(value)
			elif field == "texts":
				entry["texts"][-1] += value
			elif field != "":
				entry[field] += value
	return out


static func read(text: String, code: String) -> Translation:
	var out := Translation.new()
	out.locale = code
	for e in entries(text):
		if e["id"] == "" or e.get("fuzzy", false) or e["texts"].is_empty() or e["texts"][0] == "":
			continue  # not translated yet: it shows in English
		if e.has("plural"):
			if not "" in e["texts"]:
				out.add_plural_message(e["id"], PackedStringArray(e["texts"]))
		else:
			out.add_message(e["id"], e["texts"][0])
	return out


# ---- the tryout --------------------------------------------------------------------------------------

static func _tryout() -> Translation:
	## Every text in the list of texts, a third longer and full of accents. Whatever still shows in
	## plain English isn't in the list, and whatever no longer fits wouldn't fit in German either.
	var out := Translation.new()
	out.locale = "de"  # (a real one: it decides which plural is used)
	for e in entries(FileAccess.get_file_as_string(FOLDER.path_join("riffline.pot"))):
		if e["id"] == "":
			continue
		if e.has("plural"):
			out.add_plural_message(e["id"], PackedStringArray([dress(e["id"]), dress(e["plural"])]))
		else:
			out.add_message(e["id"], dress(e["id"]))
	return out


static func dress(text: String) -> String:
	const PLAIN := "aeiounycAEIOUNYC"
	const ACCENTED := "áéíóúñýçÁÉÍÓÚÑÝÇ"
	var out := ""
	var letters := 0
	var i := 0
	while i < text.length():
		if text[i] == "%":  # a place for a number or a name stays as it is
			var end := i + 1
			while end < text.length() and text[end] in "+-0123456789.":
				end += 1
			out += text.substr(i, end - i + 1)
			i = end + 1
			continue
		var at := PLAIN.find(text[i])
		out += ACCENTED[at] if at >= 0 else text[i]
		letters += 1
		i += 1
	var edge := text.length() - text.strip_edges(false, true).length()  # spaces at the end stay at the end
	return out.left(out.length() - edge) + "~".repeat(ceili(letters / 3.0)) + out.right(edge) if edge > 0 else out + "~".repeat(ceili(letters / 3.0))


# ---- names made by the analyser ------------------------------------------------------------------------

## The parts of a song, which charts name in English.
const SECTIONS := ["Intro", "Verse", "Pre-chorus", "Chorus", "Bridge", "Solo", "Instrumental", "Breakdown", "Outro", "Whole song", "Section", "Count-in"]


static func section(name: String) -> String:
	## "Pre-chorus 2 (part 1)", "Bars 5–8", "bar 12" in the player's language; a name somebody typed
	## stays as it is.
	var m := RegEx.create_from_string("^(.*?)( \\d+)?( \\(part (\\d+)\\))?$").search(name)
	if m and m.get_string(1) in SECTIONS:
		return t(m.get_string(1)) + m.get_string(2) + (" " + t("(part %d)") % int(m.get_string(4)) if m.get_string(4) != "" else "")
	m = RegEx.create_from_string("^([Bb]ars?) (\\d+)(?:–(\\d+))?$").search(name)
	if m == null:
		return t(name)  # (a lesson's title)
	if m.get_string(3) == "":
		return (t("Bar %d") if m.get_string(1) == "Bar" else t("bar %d")) % int(m.get_string(2))
	return (t("Bars %d–%d") if m.get_string(1) == "Bars" else t("bars %d–%d")) % [int(m.get_string(2)), int(m.get_string(3))]


static func key(name: String) -> String:
	## "F# minor" in the player's language.
	var tonic := name.get_slice(" ", 0)
	match name.get_slice(" ", 1):
		"major":
			return t("%s major") % tonic
		"minor":
			return t("%s minor") % tonic
	return name
