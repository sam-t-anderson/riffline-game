## What Riffline is made of, and the licence texts that go with it: our own, the fonts', everything
## in the Godot engine (which knows its own list), and the song analyser's packages, read from the
## THIRD-PARTY.txt that scripts/collect_licences.py puts beside a shipped analyser.
extends RefCounted

const Words := preload("res://scripts/words.gd")

const RULE := "=============================================================================="

## For a copy without a shipped analyser (a phone, or run from the source code): what it's made with.
const ANALYSER := [["Python", "the language it's written in", "PSF licence"], ["NumPy and SciPy", "the maths", "BSD"],
	["librosa", "listening to music", "ISC"], ["Numba and llvmlite", "doing it quickly", "BSD"], ["scikit-learn", "finding patterns", "BSD"],
	["soundfile and libsndfile", "reading and writing sound", "BSD and LGPL"], ["soxr", "changing sample rates", "LGPL"],
	["ffmpeg", "reading every other audio format", "LGPL"], ["python-rtmidi", "MIDI, for pad lights", "MIT"]]
const MODELS := [["Demucs (Meta)", "separating the instruments", "MIT"], ["basic-pitch (Spotify)", "guitar notes", "Apache 2.0"],
	["Beat This!", "beats and bars", "MIT"], ["lv-chordia", "chords", "MIT"], ["Transkun", "piano notes", "MIT"],
	["Whisper (OpenAI), faster-whisper and CTranslate2", "hearing lyrics", "MIT"], ["PyTorch", "running them", "BSD"]]


static func pages(third_party := "") -> Array:
	## [{"title", "text", "part"}]; a "part" is one of many, listed under the page before it.
	var out := [_page("Riffline", _riffline()), _page(Words.t("Fonts"), _fonts()), _page("Godot Engine", _godot())]
	for c in Engine.get_copyright_info():
		if c["name"] != "Godot Engine":
			out.append(_page(c["name"], _component(c), true))
	out.append(_page(Words.t("The game's ear for guitars"), _ears()))
	out.append(_page(Words.t("Song analyser"), _analyser(third_party != "")))
	for p in packages(third_party):
		out.append(_page(p["title"], Words.t("Licence: %s\n\n%s") % [p["licence"], p["text"]], true))
	out.append(_page(Words.t("Drum detector"), _drums()))
	out.append(_page(Words.t("Phones and Mac"), _phones()))
	return out


static func _page(title: String, text: String, part := false) -> Dictionary:
	return {"title": title, "text": text, "part": part}


static func find_third_party(engine: Array) -> String:
	## The text beside the analyser the game is using, or "".
	if engine.is_empty():
		return ""
	var path := str(engine[0]).get_base_dir().path_join("THIRD-PARTY.txt")
	return FileAccess.get_file_as_string(path) if str(engine[0]).get_base_dir() != "" and FileAccess.file_exists(path) else ""


static func packages(third_party: String) -> Array:
	## [{"title", "licence", "text"}] from the file. A rule, a title, "Licence: ...", a rule, the text.
	var lines := third_party.split("\n")
	var starts := []
	for i in lines.size() - 3:
		if lines[i] == RULE and lines[i + 3] == RULE and lines[i + 2].begins_with("Licence: "):
			starts.append(i)
	var out := []
	for k in starts.size():
		var i: int = starts[k]
		var end: int = starts[k + 1] if k + 1 < starts.size() else lines.size()
		out.append({"title": lines[i + 1], "licence": lines[i + 2].trim_prefix("Licence: "),
			"text": "\n".join(lines.slice(i + 4, end)).strip_edges()})
	return out


static func _riffline() -> String:
	return (Words.t("Version %s. ") % ProjectSettings.get_setting("application/config/version", "?")
		+ Words.t("A rhythm game for real instruments, made by the Riffline contributors.\n\n"
		+ "The demo song, the sounds and the pictures in the game were made for it. Songs you import are your own files "
		+ "and stay on your devices.\n\n"
		+ "Roland, GO:KEYS, Alesis, Nitro Max, Novation, Launchpad, MuseScore, Guitar Pro, Sibelius, Dorico and Steam are "
		+ "trademarks of their owners, who have nothing to do with Riffline.\n\n")
		+ FileAccess.get_file_as_string("res://assets/LICENSE.txt"))


static func _fonts() -> String:
	return Words.t("Barlow and Barlow Condensed.\n\n") + FileAccess.get_file_as_string("res://assets/fonts/OFL.txt") + "\n\n" \
		+ Words.t("For other alphabets (Greek, Cyrillic, Arabic, Hebrew, Devanagari, Thai, Japanese, Korean and Chinese): Noto Sans.\n\n") \
		+ FileAccess.get_file_as_string("res://assets/fonts/noto/OFL.txt")


static func _godot() -> String:
	return Words.t("This game is made with the Godot Engine (godotengine.org).\n\n") + Engine.get_license_text() \
		+ Words.t("\n\nThe pages after this one are the parts Godot is built from.")


static func _component(c: Dictionary) -> String:
	var out := ""
	var licences := {}
	for part in c["parts"]:
		for who in part["copyright"]:
			out += "© %s\n" % who
		out += Words.t("Licence: %s\n\n") % part["license"]
		for word in str(part["license"]).replace(" and ", "|").replace(" or ", "|").split("|"):
			licences[word.strip_edges()] = true
	var texts := Engine.get_license_info()
	for l in licences:
		if texts.has(l):
			out += "%s\n\n%s\n\n" % [l, texts[l]]
	return out.strip_edges()


static func _analyser(shipped: bool) -> String:
	var text := Words.t("The part that listens to your songs and works out what each instrument plays.\n\n")
	if shipped:
		return text + Words.t("The pages after this one are the packages in it, with their licences.")
	text += Words.t("It isn't part of this copy of the game. It's made with:\n\n")
	for a in ANALYSER:
		text += "%s: %s (%s)\n" % a
	text += Words.t("\nThe full version also has:\n\n")
	for a in MODELS:
		text += "%s: %s (%s)\n" % a
	return text.strip_edges()


static func _ears() -> String:
	return (Words.t("What tells the game whether you played the right note on a guitar or bass learned from two collections of "
		+ "recordings, both shared under the Creative Commons Attribution 4.0 licence (creativecommons.org/licenses/by/4.0):\n\n"
		+ "GuitarSet, by Qingyang Xi, Rachel M. Bittner, Johan Pauwels, Xuzhou Ye and Juan P. Bello\n"
		+ "Guitar-TECHS, by Hegel Pedroza, Termeh Taheri, Wallace Abreu, Ryan Corey and Iran R. Roman\n\n"
		+ "The recordings themselves aren't in the game."))


static func _drums() -> String:
	return (Words.t("The analyser's own drum detector learned from three collections of recordings, all shared under the Creative "
		+ "Commons Attribution 4.0 licence (creativecommons.org/licenses/by/4.0):\n\n"
		+ "Groove MIDI Dataset, by Jon Gillick and others at Google Magenta\n"
		+ "StemGMD single hits, by Alessandro Ilario Mezza and others\n"
		+ "GuitarSet, by Qingyang Xi and others\n\n"
		+ "The recordings themselves aren't in the game."))


static func _phones() -> String:
	var texts := Engine.get_license_info()
	return (Words.t("The Android version adds the Kotlin standard library and the AndroidX libraries (Apache 2.0). The iPhone, iPad "
		+ "and Mac versions add godot-cpp (MIT).") + "\n\nApache-2.0\n\n%s\n\nMIT (Expat)\n\n%s" % [texts.get("Apache-2.0", ""), texts.get("Expat", "")])
