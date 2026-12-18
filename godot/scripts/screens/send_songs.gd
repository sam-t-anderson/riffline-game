## "Send songs to a phone": while this window is open the computer shares its library on
## the Wi-Fi (SongShare.Server) to whoever has the code shown here.
extends AcceptDialog

const D := preload("res://scripts/draw.gd")
const UI := preload("res://scripts/ui.gd")
const Songs := preload("res://scripts/songs.gd")
const SongShare := preload("res://scripts/song_share.gd")

var main: Node
var server
var _events: Label


func _ready() -> void:
	title = "Send songs to a phone or tablet"
	ok_button_text = "Stop sending"
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(640, 0)
	v.add_theme_constant_override("separation", 10)
	add_child(v)
	var library: Array = Songs.list_songs().filter(func(s): return s["origin"] == "library")
	server = SongShare.Server.new()
	var host := OS.get_environment("COMPUTERNAME")
	if host.is_empty():
		host = OS.get_environment("HOSTNAME")
	server.name = host if not host.is_empty() else "this computer"
	var code := SongShare.new_code()
	var error: String = server.start(library, code)
	if error != "":
		v.add_child(UI.label(error, 16, D.judgement_color("miss"), false, true))
	elif library.is_empty():
		v.add_child(UI.label("Your library has no songs of your own to send yet: import some first.", 16, D.TEXT, false, true))
	else:
		v.add_child(UI.label("On your phone or tablet (on the same Wi-Fi), open Riffline, go to Songs and choose "
			+ "\"Get songs from a computer\". It finds this computer by itself; if it doesn't, type the address.",
			16, D.TEXT, false, true))
		var addresses := SongShare.local_addresses()
		v.add_child(UI.label("Address: %s" % ("  or  ".join(addresses) if not addresses.is_empty() else "(not on a network)"),
			20, D.TEXT, true))
		v.add_child(UI.label("Code:  %s %s" % [code.substr(0, 3), code.substr(3)], 34, D.GOOD, true))
		v.add_child(UI.label("%d song%s, with their audio, for your own devices. Only someone with the code can get "
			% [library.size(), "" if library.size() == 1 else "s"]
			+ "them, and only while this window is open.", 14, D.MUTED, false, true))
	_events = UI.label("", 14, D.MUTED, false, true)
	v.add_child(_events)
	confirmed.connect(queue_free)
	canceled.connect(queue_free)


func _process(_delta: float) -> void:
	if server == null:
		return
	server.step()
	var lines: Array = server.events.slice(maxi(0, server.events.size() - 5))
	if server.stopped_reason != "":
		lines.append(server.stopped_reason)
	_events.text = "\n".join(lines)


func _exit_tree() -> void:
	if server:
		server.stop()
