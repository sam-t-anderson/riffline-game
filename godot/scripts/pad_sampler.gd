## Plays the song's pad sounds (cut from its stems by the engine) when pads are pressed.
## Twelve voices, so fast rolls and combinations don't cut each other off.
extends Node

const VOICES := 12

var _streams := {}
var _players: Array = []
var _next := 0


func load_kit(folder: String, kit: Dictionary) -> int:
	## Returns how many sounds were found.
	for s in kit.get("sounds", []):
		var path := folder.path_join(s["file"])
		if FileAccess.file_exists(path):
			var stream := AudioStreamOggVorbis.load_from_buffer(FileAccess.get_file_as_bytes(path))
			if stream:
				_streams[s["id"]] = stream
	if _players.is_empty():
		for i in VOICES:
			var p := AudioStreamPlayer.new()
			p.bus = "Effects" if AudioServer.get_bus_index("Effects") >= 0 else "Master"
			add_child(p)
			_players.append(p)
	return _streams.size()


func play(id: String, velocity := 1.0) -> void:
	if not _streams.has(id):
		return
	var p: AudioStreamPlayer = _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _streams[id]
	p.volume_db = linear_to_db(0.35 + 0.65 * clampf(velocity, 0.0, 1.0))
	p.play()
