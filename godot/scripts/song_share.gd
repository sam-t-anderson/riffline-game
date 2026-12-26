## Songs from a computer to a phone or tablet on the same Wi-Fi.
##
## The computer runs a Server only while its "Send songs to a phone" window is open. It
## answers a phone's broadcast ("is a Riffline computer here?") and serves its library as
## song packs over plain HTTP, but only to requests carrying the six-digit code shown on
## its screen; after MAX_WRONG wrong codes it stops. The phone uses a Finder to discover
## computers and a Fetch to list and download songs, then imports each pack.
##
## Everything here is stepped by its owner (step() every frame), so the game drives it from
## _process and the tests drive both ends in one loop.
extends RefCounted

const Songs := preload("res://scripts/songs.gd")
const SongMedia := preload("res://scripts/song_media.gd")

const PORT := 47812  ## HTTP
const DISCOVERY_PORT := 47813  ## UDP
const ASK := "RIFFLINE?"
const MAX_WRONG := 8
const MAX_REQUEST := 8192
const CHUNK := 65536


static func new_code() -> String:
	var bytes := Crypto.new().generate_random_bytes(4)
	return "%06d" % (bytes.decode_u32(0) % 1000000)


static func local_addresses() -> Array:
	## This device's addresses on a home network (IPv4, private ranges).
	var out := []
	for ip in IP.get_local_addresses():
		if ip.count(".") != 3 or ip.begins_with("127.") or ip.begins_with("169.254."):
			continue
		var parts := ip.split(".")
		var b := int(parts[1])
		if ip.begins_with("192.168.") or ip.begins_with("10.") or (parts[0] == "172" and b >= 16 and b <= 31):
			out.append(ip)
	return out


# ---- the computer ------------------------------------------------------------------------------

class Server:
	var code := ""
	var name := "Riffline"
	var songs: Array = []  ## the library's songs (Songs.load_song dictionaries)
	var port := PORT
	var events: Array = []  ## what happened, for the window ("Sent Song", "A wrong code"...)
	var wrong := 0
	var stopped_reason := ""
	var _tcp := TCPServer.new()
	var _udp := PacketPeerUDP.new()
	var _clients: Array = []  ## {peer, in: PackedByteArray, out: PackedByteArray, sent: int}
	var _packs := {}  ## song id -> pack path, made once per window

	func start(library: Array, the_code: String, the_port := PORT, discovery := true) -> String:
		## Returns "" or what went wrong.
		songs = library
		code = the_code
		port = the_port
		if _tcp.listen(port, "*") != OK:
			return tr("Couldn't open port %d (is another Riffline sending already?)") % port
		if discovery and _udp.bind(DISCOVERY_PORT, "*") != OK:
			events.append(tr("Phones can't find this computer by themselves: type its address instead."))
		return ""

	func listening() -> bool:
		return _tcp.is_listening()

	func stop(reason := "") -> void:
		_tcp.stop()
		_udp.close()
		for c in _clients:
			c["peer"].disconnect_from_host()
		_clients.clear()
		if reason != "":
			stopped_reason = reason
		for path in _packs.values():
			DirAccess.remove_absolute(path)
		_packs.clear()

	func step() -> void:
		if not _tcp.is_listening():
			return
		while _udp.is_bound() and _udp.get_available_packet_count() > 0:
			var ask := _udp.get_packet().get_string_from_utf8()
			if ask == ASK:
				_udp.set_dest_address(_udp.get_packet_ip(), _udp.get_packet_port())
				_udp.put_packet(("RIFFLINE %d %s" % [port, name]).to_utf8_buffer())
		while _tcp.is_connection_available():
			_clients.append({"peer": _tcp.take_connection(), "in": PackedByteArray(), "out": PackedByteArray(), "sent": 0,
				"done": false})
		for c in _clients.duplicate():
			_serve(c)
		if wrong >= MAX_WRONG and _clients.is_empty():  # someone is guessing: stop serving
			stop(tr("Stopped after %d wrong codes.") % MAX_WRONG)

	func _serve(c: Dictionary) -> void:
		var peer: StreamPeerTCP = c["peer"]
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_clients.erase(c)
			return
		if not c["done"]:
			var n := peer.get_available_bytes()
			if n > 0:
				var got: Array = peer.get_partial_data(n)
				c["in"].append_array(got[1])
			var text: String = c["in"].get_string_from_ascii()
			if text.contains("\r\n\r\n"):
				c["out"] = _answer(text)
				c["done"] = true
			elif c["in"].size() > MAX_REQUEST:
				peer.disconnect_from_host()
				_clients.erase(c)
				return
		if c["done"]:
			var out: PackedByteArray = c["out"]
			if c["sent"] < out.size():
				var res: Array = peer.put_partial_data(out.slice(c["sent"], mini(out.size(), c["sent"] + CHUNK)))
				if res[0] == OK:
					c["sent"] += int(res[1])
			if c["sent"] >= out.size():
				peer.disconnect_from_host()
				_clients.erase(c)

	func _answer(request: String) -> PackedByteArray:
		var lines := request.split("\r\n")
		var first := lines[0].split(" ")
		if first.size() < 2 or first[0] != "GET":
			return _reply(405, "text/plain", "GET only".to_utf8_buffer())
		var path: String = first[1]
		if path == "/riffline/hello":
			return _reply(200, "application/json", JSON.stringify({"app": "riffline", "name": name}).to_utf8_buffer())
		var given := ""
		for line in lines.slice(1):
			if line.to_lower().begins_with("x-riffline-code:"):
				given = line.substr(line.find(":") + 1).strip_edges()
		if given != code:
			wrong += 1
			events.append(tr("A wrong code was tried."))
			return _reply(403, "text/plain", "wrong code".to_utf8_buffer())
		if path == "/riffline/songs":
			var list := []
			for s in songs:
				list.append({"id": s["id"], "title": Songs.title(s), "artist": str(s["chart"]["song"].get("artist", "")),
					"seconds": roundi(Songs.duration(s))})
			return _reply(200, "application/json", JSON.stringify(list).to_utf8_buffer())
		if path.begins_with("/riffline/pack/"):
			var id := path.substr("/riffline/pack/".length()).uri_decode()
			for s in songs:
				if s["id"] == id:  # only songs in the library: no paths from the request are used
					var pack := _pack(s)
					if pack.is_empty():
						return _reply(500, "text/plain", "couldn't pack the song".to_utf8_buffer())
					events.append(tr("Sent %s") % Songs.title(s))
					return _reply(200, "application/zip", pack)
			return _reply(404, "text/plain", "no such song".to_utf8_buffer())
		return _reply(404, "text/plain", "not found".to_utf8_buffer())

	func _pack(song: Dictionary) -> PackedByteArray:
		## The song as a pack with its audio: it's going to the player's own phone.
		if not _packs.has(song["id"]):
			DirAccess.make_dir_recursive_absolute("user://share")
			var path := "user://share/%s.riffline" % str(song["id"]).md5_text()
			if SongMedia.export_pack(song, path, true) != "":
				return PackedByteArray()
			_packs[song["id"]] = path
		return FileAccess.get_file_as_bytes(_packs[song["id"]])

	func _reply(status: int, kind: String, body: PackedByteArray) -> PackedByteArray:
		var reason: String = {200: "OK", 403: "Forbidden", 404: "Not Found", 405: "Method Not Allowed",
			500: "Internal Server Error"}.get(status, "Error")
		var head := "HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [
			status, reason, kind, body.size()]
		var out := head.to_utf8_buffer()
		out.append_array(body)
		return out


# ---- the phone ----------------------------------------------------------------------------------

class Finder:
	## Broadcasts "is a Riffline computer here?" and collects the answers. An iPhone or iPad may not broadcast (Apple gives
	## that out on request), but it may ask each address of the home network by itself.
	const EVERYONE := "255.255.255.255"
	const AT_ONCE := 16  ## addresses asked each frame: more would be dropped on the way
	const ROUNDS := 2  ## the first question to an address can get lost while the device behind it is looked up
	var found := {}  ## "ip:port" -> {ip, port, name}
	var _udp := PacketPeerUDP.new()
	var _until := 0
	var _to_ask: Array = []

	static func neighbours(own: Array) -> Array:
		## Every address that may be a computer beside these of ours: their last numbers, as home networks have them.
		var out := []
		for ip in own:
			var net: String = ip.left(ip.rfind(".") + 1)
			for last in range(1, 255):
				var other := net + str(last)
				if not other in own and not other in out:
					out.append(other)
		return out

	static func at_home(own: Array, interfaces: Array) -> Array:
		## Those of `own` that are on Wi-Fi, a cable or its own hotspot. An iPhone also has one on its mobile network, where the
		## neighbours are strangers.
		return own.filter(func(ip): return interfaces.any(func(i): return (i["name"].begins_with("en") or i["name"].begins_with("bridge")) and ip in i["addresses"]))

	func start(seconds := 2.0, target := EVERYONE) -> void:
		found.clear()
		_to_ask.clear()
		_udp.close()
		_udp.set_broadcast_enabled(true)
		_udp.bind(0)
		if target == EVERYONE and OS.get_name() == "iOS":
			var others := neighbours(at_home(load("res://scripts/song_share.gd").local_addresses(), IP.get_local_interfaces()))
			for i in ROUNDS:
				_to_ask.append_array(others)
			seconds = maxf(seconds, 4.0)
		else:
			_ask(target)
		_until = Time.get_ticks_msec() + int(seconds * 1000)

	func _ask(ip: String) -> void:
		_udp.set_dest_address(ip, DISCOVERY_PORT)
		_udp.put_packet(ASK.to_utf8_buffer())

	func searching() -> bool:
		return _until > 0 and Time.get_ticks_msec() < _until

	func step() -> void:
		if _until == 0:
			return
		for i in mini(AT_ONCE, _to_ask.size()):
			_ask(_to_ask.pop_front())
		while _udp.get_available_packet_count() > 0:
			var reply := _udp.get_packet().get_string_from_utf8()
			var parts := reply.split(" ", true, 2)
			if parts.size() >= 2 and parts[0] == "RIFFLINE":
				var ip := _udp.get_packet_ip()
				found["%s:%s" % [ip, parts[1]]] = {"ip": ip, "port": int(parts[1]),
					"name": parts[2] if parts.size() > 2 else ip}
		if Time.get_ticks_msec() >= _until:
			_udp.close()
			_until = 0


class Fetch:
	## One GET at a time to a computer's Server. state: idle | busy | done | failed.
	var host := ""
	var port := PORT
	var code := ""
	var state := "idle"
	var status := 0
	var error := ""
	var body := PackedByteArray()
	var expected := -1  ## bytes, once the headers arrive
	var _http := HTTPClient.new()
	var _path := ""
	var _sent := false

	func get_path(path: String) -> void:
		_http.close()
		_path = path
		_sent = false
		body = PackedByteArray()
		expected = -1
		status = 0
		error = ""
		state = "busy"
		if _http.connect_to_host(host, port) != OK:
			state = "failed"
			error = tr("Couldn't reach %s.") % host

	func progress() -> float:
		return clampf(float(body.size()) / expected, 0.0, 1.0) if expected > 0 else 0.0

	func step() -> void:
		if state != "busy":
			return
		_http.poll()
		var st := _http.get_status()
		if st == HTTPClient.STATUS_BODY:
			status = _http.get_response_code()
			expected = _http.get_response_body_length()
			var chunk := _http.read_response_body_chunk()
			if chunk.size() > 0:
				body.append_array(chunk)
			if expected >= 0 and body.size() >= expected:
				_finish()  # all of it: don't wait for the computer to hang up
		elif st == HTTPClient.STATUS_CONNECTED:
			if not _sent:
				_sent = true
				_http.request(HTTPClient.METHOD_GET, _path, ["X-Riffline-Code: %s" % code])
			elif _http.has_response():
				_finish()
		elif st in [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_REQUESTING]:
			pass
		elif _sent and status != 0 and (expected < 0 or body.size() >= expected):
			_finish()  # the computer hung up after a complete answer
		else:
			state = "failed"
			error = tr("The computer closed the connection.") if _sent else \
				tr("Couldn't reach %s:%d. Is \"Send songs to a phone\" open there, on the same Wi-Fi?") % [host, port]

	func _finish() -> void:
		status = _http.get_response_code() if status == 0 else status
		_http.close()
		if status == 200:
			state = "done"
		else:
			state = "failed"
			error = tr("Wrong code.") if status == 403 else tr("The computer answered %d.") % status
