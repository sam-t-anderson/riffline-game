## One web request at a time, on a thread of its own, that can be stopped at any moment.
##
## Godot's HTTPRequest waits for its thread when it's stopped or runs out of time, and that thread waits for the
## server: with a connection gone quiet (Wi-Fi out of reach) the whole game stood still. Here nothing waits for the
## server without looking whether it should stop.
extends Node

signal request_completed(result: int, code: int, headers: PackedStringArray, body: PackedByteArray)  ## (as HTTPRequest's)

const REDIRECTS := 8

var timeout := 60.0  ## seconds with nothing coming in before it gives up

var _thread: Thread
var _round := 0  ## which request it is: an answer to an earlier one is dropped
var _quit := false


func request(url: String, headers := PackedStringArray()) -> Error:
	if _thread:
		return ERR_BUSY
	_round += 1
	_quit = false
	_thread = Thread.new()
	var failed := _thread.start(_run.bind(_round, url, headers))
	if failed != OK:
		_thread = null
	return failed


func cancel_request() -> void:
	_round += 1
	if _thread:
		_quit = true
		_thread.wait_to_finish()  # (some milliseconds)
		_thread = null


func _exit_tree() -> void:
	cancel_request()


func _run(of: int, url: String, headers: PackedStringArray) -> void:
	_done.call_deferred(of, _fetch(url, headers))


func _done(of: int, answer: Array) -> void:
	if of != _round or _thread == null:
		return
	_thread.wait_to_finish()
	_thread = null
	request_completed.emit(answer[0], answer[1], answer[2], answer[3])


static func parts(url: String) -> Array:
	## [scheme, host, port (-1: the usual one), path], or [] if it isn't a web address.
	var m := RegEx.create_from_string("^(https?)://([^/:?#]+)(?::(\\d+))?([^#]*)").search(url)
	if m == null:
		return []
	var path := m.get_string(4)
	return [m.get_string(1), m.get_string(2), int(m.get_string(3)) if m.get_string(3) != "" else -1,
		path if path.begins_with("/") else "/" + path]


static func next_place(url: String, location: String) -> String:
	## Where a redirect goes; "" if nowhere, or from a safe connection to one that isn't.
	var from := parts(url)
	if location.begins_with("//"):
		location = from[0] + ":" + location
	elif location.begins_with("/"):
		location = "%s://%s%s%s" % [from[0], from[1], "" if from[2] < 0 else ":%d" % from[2], location]
	var to := parts(location)
	return "" if to.is_empty() or (from[0] == "https" and to[0] != "https") else location


func _fetch(url: String, headers: PackedStringArray) -> Array:
	## On the thread: [result, code, headers, body].
	var client := HTTPClient.new()
	for hop in REDIRECTS + 1:
		var to := parts(url)
		if to.is_empty() or client.connect_to_host(to[1], to[2], TLSOptions.client() if to[0] == "https" else null) != OK:
			return _failed(HTTPRequest.RESULT_CANT_CONNECT)
		if not _past(client, [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING]):
			return _failed(HTTPRequest.RESULT_TIMEOUT)
		if client.get_status() != HTTPClient.STATUS_CONNECTED:
			return _failed(HTTPRequest.RESULT_CANT_CONNECT)
		if client.request(HTTPClient.METHOD_GET, to[3], headers) != OK:
			return _failed(HTTPRequest.RESULT_REQUEST_FAILED)
		if not _past(client, [HTTPClient.STATUS_REQUESTING]):
			return _failed(HTTPRequest.RESULT_TIMEOUT)
		if not client.has_response():
			return _failed(HTTPRequest.RESULT_NO_RESPONSE)
		var code := client.get_response_code()
		var said := client.get_response_headers()
		if code in [301, 302, 303, 307, 308]:
			var location := ""
			for line in said:
				if line.to_lower().begins_with("location:"):
					location = line.substr(9).strip_edges()
			client.close()
			url = next_place(url, location)
			continue
		return _body(client, code, said)
	return _failed(HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED)


func _body(client: HTTPClient, code: int, said: PackedStringArray) -> Array:
	var length := client.get_response_body_length()  # (-1: the server doesn't say)
	var body := PackedByteArray()
	var since := Time.get_ticks_msec()
	while client.get_status() == HTTPClient.STATUS_BODY:
		client.poll()
		var chunk := client.read_response_body_chunk() if client.get_status() == HTTPClient.STATUS_BODY else PackedByteArray()
		if _quit or Time.get_ticks_msec() - since > timeout * 1000.0:
			return _failed(HTTPRequest.RESULT_TIMEOUT)
		if chunk.is_empty():
			OS.delay_msec(1)
		else:
			body.append_array(chunk)
			since = Time.get_ticks_msec()
	if client.get_status() == HTTPClient.STATUS_CONNECTION_ERROR or (length >= 0 and body.size() != length):
		return _failed(HTTPRequest.RESULT_CONNECTION_ERROR)
	return [HTTPRequest.RESULT_SUCCESS, code, said, body]


func _past(client: HTTPClient, states: Array) -> bool:
	## Waits until it's done with `states`; false if it was stopped or nothing came for too long.
	var since := Time.get_ticks_msec()
	while client.get_status() in states:
		if _quit or Time.get_ticks_msec() - since > timeout * 1000.0:
			return false
		client.poll()
		OS.delay_msec(1)
	return true


static func _failed(result: int) -> Array:
	return [result, 0, PackedStringArray(), PackedByteArray()]
