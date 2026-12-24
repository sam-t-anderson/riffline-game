extends SceneTree
## How long a frame takes while playing, screen by screen, and what of it is the stage, the playfield, the scripts and the
## graphics driver. Needs a window (headless draws nothing), and APPDATA (or HOME) somewhere else:
##   godot --audio-driver Dummy --path godot --script res://tests/measure_drawing.gd -- [--only=fan,pads] [--frames=400]
## Prints one line for each: "DRAWING fan: 1.9 ms a frame, slowest twentieth 2.4 | ...". The bot of the screenshots plays:
## every note is hit, so there's always something flashing.

const Songs := preload("res://scripts/songs.gd")

## What to open: [instrument, difficulty, settings].
const SCREENS := {
	"fan": ["drums", 4, {"drum_style": "fan"}],
	"kit": ["drums", 4, {"drum_style": "kit"}],
	"lanes": ["drums", 4, {"drum_style": "lanes"}],
	"pads": ["pads", 4, {"pads_layout": "kit"}],
	"pads-melodic": ["pads", 4, {"pads_layout": "melodic"}],
	"keys": ["keys", 4, {}],
	"guitar": ["guitar", 4, {}],
	"vocals": ["vocals", 4, {}],
}

var main: Control
var opt := {"only": "", "frames": "400"}


func _initialize() -> void:
	_go.call_deferred()


func _measure(count: int) -> Dictionary:
	## The usual frame and the slowest twentieth (ms), and how many draw calls it had.
	var times := PackedFloat64Array()
	var calls := 0.0
	for i in count:
		var began := Time.get_ticks_usec()
		await process_frame
		times.append((Time.get_ticks_usec() - began) / 1000.0)
		calls += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	times.sort()
	var sum := 0.0
	for t in times:
		sum += t
	return {"mean": sum / count, "slow": times[int(count * 0.95)], "calls": calls / count}


func _go() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		opt[kv[0]] = kv[1] if kv.size() > 1 else ""
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	for kept in [main.settings, main.scores, main.achievements, main.setlists]:
		kept.persist = false
	main.settings.data.merge({"onboarded": true, "previews": false, "mode": "diagram", "fail_mode": "off", "pause_away": false,
		"seen_hint": {"drums": true, "pads": true, "keys": true, "guitar": true, "vocals": true}}, true)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	AudioServer.set_bus_mute(0, true)
	var demo := Songs.load_song("res://songs/demo", "builtin")
	var frames := int(opt["frames"])
	for name in SCREENS:
		if opt["only"] != "" and not name in opt["only"].split(","):
			continue
		var screen: Array = SCREENS[name]
		main.show_menu()
		await process_frame
		main.settings.data["difficulty"] = screen[1]
		main.settings.data.merge(screen[2], true)
		var play: Control = main.show_play(demo, screen[0])
		play.autoplay = true
		await create_timer(0.5).timeout
		main.transport.seek(9.0)
		await create_timer(0.8).timeout  # (the first pictures make fonts and shapes)
		var all: Dictionary = await _measure(frames)
		main.backdrop.visible = false
		var no_stage: Dictionary = await _measure(frames / 2)
		play.playfield.visible = false
		var neither: Dictionary = await _measure(frames / 2)
		main.backdrop.visible = true
		play.playfield.visible = true
		RenderingServer.render_loop_enabled = false
		var scripts: Dictionary = await _measure(frames / 2)
		RenderingServer.render_loop_enabled = true
		print("DRAWING %s: %.2f ms a frame, slowest twentieth %.2f, %d draw calls | stage %.2f, playfield %.2f, the rest %.2f | scripts %.2f, driver %.2f" % [name,
			all["mean"], all["slow"], all["calls"], all["mean"] - no_stage["mean"], no_stage["mean"] - neither["mean"], neither["mean"], scripts["mean"], all["mean"] - scripts["mean"]])
	main.show_menu()
	await process_frame
	print("DRAWING done")
	quit()
