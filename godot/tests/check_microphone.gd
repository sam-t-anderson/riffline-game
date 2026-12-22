## Does sound come in through this system's own sound driver? For machines without a real microphone: something else
## plays a steady tone into the input (.github/workflows/linux.yml does), and the game has to hear that tone.
##
##     godot --headless --path godot --audio-driver PulseAudio --script res://tests/check_microphone.gd -- --tone=196
extends SceneTree


func _init() -> void:
	_check.call_deferred()


func _check() -> void:
	var tone := 0.0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--tone="):
			tone = float(arg.trim_prefix("--tone="))
	var ear: Node = load("res://scripts/live_audio.gd").new()
	root.add_child(ear)
	print("driver %s at %d Hz; inputs: %s" % [AudioServer.get_driver_name(), AudioServer.get_mix_rate(), ", ".join(AudioServer.get_input_device_list())])
	ear.start()
	var heard := {}
	var good := 0
	var until := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < until and good < 20:
		await create_timer(0.05).timeout
		heard = ear.analyse(440.0)
		good = good + 1 if absf(float(heard["hz"]) / tone - 1.0) < 0.01 else 0
	print("microphone: %s (level %.3f, last heard %s)" % ["heard the tone" if good >= 20 else "NOT heard", ear.level, heard])
	ear.stop()
	quit(0 if good >= 20 else 1)
