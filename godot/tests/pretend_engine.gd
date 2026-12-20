## Stands in for the song analyser in check_flows.gd: what's in a MIDI file or score, and giving a song
## its notes. A file with "wrong" in its name is for another song.
##   godot --headless --path godot --script res://tests/pretend_engine.gd -- notes FILE [FOLDER --use guitar=1]
extends SceneTree


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args[0] == "analyze":  # FILE -o FOLDER: every song is the demo
		DirAccess.make_dir_recursive_absolute(args[3])
		print("[ 50.0%] Listening")
		OS.delay_msec(700)
		DirAccess.copy_absolute("res://songs/demo/chart.json", args[3].path_join("chart.json"))
		quit()
		return
	if args.size() == 2:
		print(JSON.stringify({"title": "Mine", "kind": "score", "chords": 0, "suggest": {"bass": [1], "keys": [2, 3]}, "parts": [
			{"name": "Kit", "notes": 90, "drums": true, "role": "drums", "lyrics": 0, "tab": false},
			{"name": "Bass", "notes": 1, "drums": false, "role": "bass", "lyrics": 0, "tab": true},
			{"name": "Right hand", "notes": 40, "drums": false, "role": "keys", "lyrics": 0, "tab": false},
			{"name": "Left hand", "notes": 30, "drums": false, "role": "keys", "lyrics": 0, "tab": false}]}))
		quit()
		return
	print("[ 35.0%] Lining up the notes")
	if "wrong" in args[1]:
		printerr("error: These notes don't fit this recording.")
		quit(3)
		return
	var path := args[2].path_join("chart.json")
	DirAccess.copy_absolute(path, args[2].path_join("chart.original.json"))
	var chart: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var from := {}
	var notes := {}
	for i in range(3, args.size(), 2):
		var name := args[i + 1].get_slice("=", 0)
		from[name] = {"file": args[1].get_file(), "part": args[i + 1].get_slice("=", 1)}
		notes[name] = 1
		chart["tracks"][name]["notes"] = [{"t": 2.0, "d": 0.5, "midi": 33, "vel": 0.8, "string": 1, "fret": 0, "diff": 1}]
	chart["analysis"]["from"] = from
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(chart))
	f.close()
	print(JSON.stringify({"match": 0.9, "covered": 1.0, "shift": -2, "sure": true, "notes": notes}))
	quit()
