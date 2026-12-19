## Saved setlists (user://setlists.json), and a run through one: which song is next and how
## each went.
extends RefCounted

const PATH := "user://setlists.json"

var lists: Array = []  ## [{"name", "songs": [song ids]}]
var persist := true  ## off for screenshots, tests and the test-play bot


func load_file() -> void:
	if FileAccess.file_exists(PATH):
		read(FileAccess.get_file_as_string(PATH))


func read(text: String) -> void:
	var saved = JSON.parse_string(text)
	lists.clear()
	if typeof(saved) != TYPE_ARRAY:
		return
	for entry in saved:
		if typeof(entry) == TYPE_DICTIONARY and typeof(entry.get("songs")) == TYPE_ARRAY:
			lists.append({"name": str(entry.get("name", "Setlist")), "songs": entry["songs"].map(func(id): return str(id))})


func save() -> void:
	if not persist:
		return
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(lists, "  "))


func free_name(wanted := tr("My setlist"), skip := -1) -> String:
	## `wanted`, or "wanted 2", "wanted 3"... if another list has it.
	var base := wanted.strip_edges() if wanted.strip_edges() != "" else tr("My setlist")
	var taken := []
	for i in lists.size():
		if i != skip:
			taken.append(lists[i]["name"])
	var name := base
	var n := 2
	while name in taken:
		name = "%s %d" % [base, n]
		n += 1
	return name


func create(name := tr("My setlist")) -> int:
	lists.append({"name": free_name(name), "songs": []})
	save()
	return lists.size() - 1


func rename(i: int, name: String) -> void:
	lists[i]["name"] = free_name(name, i)
	save()


func remove(i: int) -> void:
	lists.remove_at(i)
	save()


func add_song(i: int, id: String) -> void:
	lists[i]["songs"].append(id)
	save()


func remove_song(i: int, at: int) -> void:
	lists[i]["songs"].remove_at(at)
	save()


func move_song(i: int, at: int, by: int) -> void:
	var songs: Array = lists[i]["songs"]
	var to := at + by
	if to < 0 or to >= songs.size():
		return
	var id: String = songs[at]
	songs.remove_at(at)
	songs.insert(to, id)
	save()


class Run:
	## Playing through a setlist: the songs that have the chosen part, in order.
	extends RefCounted
	var name := ""
	var play_as := ""
	var songs: Array = []
	var index := 0
	var results := {}  ## song number -> {title, accuracy, notes, score, miss, failed}

	func _init(list_name: String, list: Array, instrument: String) -> void:
		name = list_name
		songs = list
		play_as = instrument

	func current() -> Dictionary:
		return songs[index] if index < songs.size() else {}

	func upcoming() -> Dictionary:
		return songs[index + 1] if index + 1 < songs.size() else {}

	func again() -> Run:
		return Run.new(name, songs, play_as)

	func record(result: Dictionary) -> void:
		results[index] = result  # playing it again replaces it

	func total() -> Dictionary:
		## Over the whole set, every note counting the same: {accuracy, score, songs, full_combo}.
		var notes := 0
		var earned := 0.0
		var score := 0
		var clean := not results.is_empty()
		for r in results.values():
			notes += int(r["notes"])
			earned += float(r["accuracy"]) * int(r["notes"])
			score += int(r["score"])
			clean = clean and int(r["miss"]) == 0 and not r.get("failed", false)
		return {"accuracy": earned / notes if notes > 0 else 0.0, "score": score, "songs": results.size(), "full_combo": clean}
