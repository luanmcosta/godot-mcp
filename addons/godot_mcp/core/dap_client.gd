@tool
extends Node
## Client for the editor's own Debug Adapter Protocol server (Editor Settings > Network > Debug Adapter, port 6006).
## The editor is already the debugger of games started with play_scene; through DAP we can set breakpoints,
## read the stack/variables, evaluate and step. Connects at startup and keeps retrying, so pauses (breakpoints,
## script errors) are tracked even before a debug_* tool is used: runtime_* calls check `paused`.

signal stopped(reason: String, description: String)

const RETRY_MS := 5000
const THREAD_ID := 1

var port := 6006
var tcp: StreamPeerTCP = null
var ready_ok := false # initialize + configurationDone answered
var paused := false
var stop_reason := ""
var stop_description := ""
var stop_count := 0
var breakpoints: Dictionary = {} # res:// path -> Array of lines (as set through this client)

var _buf := PackedByteArray()
var _seq := 0
var _responses: Dictionary = {}
var _retry_at := 0
var _enabled := false
var _handshaking := false


func start(p_port: int) -> void:
	port = p_port
	_enabled = true
	_retry_at = 0


func stop() -> void:
	_enabled = false
	_drop()


func is_connected_to_editor() -> bool:
	return ready_ok and tcp != null and tcp.get_status() == StreamPeerTCP.STATUS_CONNECTED


func _drop() -> void:
	if tcp:
		tcp.disconnect_from_host()
	tcp = null
	ready_ok = false
	paused = false
	_buf.clear()
	for k in _responses.keys():
		if _responses[k] == null:
			_responses[k] = {"success": false, "message": "Debug adapter connection lost."}


func _process(_delta: float) -> void:
	if not _enabled:
		return
	if tcp == null:
		if Time.get_ticks_msec() < _retry_at:
			return
		_retry_at = Time.get_ticks_msec() + RETRY_MS
		tcp = StreamPeerTCP.new()
		if tcp.connect_to_host("127.0.0.1", port) != OK:
			tcp = null
		return
	tcp.poll()
	match tcp.get_status():
		StreamPeerTCP.STATUS_CONNECTING:
			return
		StreamPeerTCP.STATUS_CONNECTED:
			pass
		_:
			_drop()
			return
	if not ready_ok and not _handshaking:
		_handshake()
	var n := tcp.get_available_bytes()
	if n > 0:
		var r := tcp.get_partial_data(n)
		if r[0] == OK:
			_buf.append_array(r[1])
			_parse()


func _handshake() -> void:
	_handshaking = true
	var init = await request("initialize", {"clientID": "godot-mcp", "clientName": "Godot MCP", "adapterID": "godot",
		"linesStartAt1": true, "columnsStartAt1": true, "pathFormat": "path"}, 5000)
	if not init.get("success", false):
		_handshaking = false
		_drop()
		return
	await request("configurationDone", {}, 5000)
	ready_ok = true
	_handshaking = false
	# Already paused when we (re)connect? A stack trace only succeeds while the game is in a break.
	var st = await request("stackTrace", {"threadId": THREAD_ID}, 3000)
	if st.get("success", false) and st.get("body", {}).get("stackFrames", []).size() > 0:
		paused = true
		if stop_reason == "":
			stop_reason = "paused"


func _parse() -> void:
	while true:
		var h := -1
		for i in range(0, _buf.size() - 3):
			if _buf[i] == 13 and _buf[i + 1] == 10 and _buf[i + 2] == 13 and _buf[i + 3] == 10:
				h = i
				break
		if h < 0:
			return
		var header := _buf.slice(0, h).get_string_from_ascii()
		var length := -1
		for line in header.split("\r\n"):
			if line.to_lower().begins_with("content-length:"):
				length = line.get_slice(":", 1).strip_edges().to_int()
		if length < 0:
			_buf = _buf.slice(h + 4)
			continue
		if _buf.size() < h + 4 + length:
			return
		var body := _buf.slice(h + 4, h + 4 + length).get_string_from_utf8()
		_buf = _buf.slice(h + 4 + length)
		var msg = JSON.parse_string(body)
		if typeof(msg) == TYPE_DICTIONARY:
			_handle(msg)


func _handle(msg: Dictionary) -> void:
	match str(msg.get("type", "")):
		"response":
			var rs := int(msg.get("request_seq", -1))
			if _responses.has(rs):
				_responses[rs] = msg
		"event":
			var body: Dictionary = msg.get("body", {}) if typeof(msg.get("body")) == TYPE_DICTIONARY else {}
			match str(msg.get("event", "")):
				"stopped":
					paused = true
					stop_reason = str(body.get("reason", ""))
					stop_description = str(body.get("text", body.get("description", "")))
					stop_count += 1
					stopped.emit(stop_reason, stop_description)
				"continued":
					paused = false
				"terminated", "exited":
					paused = false
					stop_reason = ""
					stop_description = ""


## Send a request and wait (polling frames, never blocking) for its response.
## Returns the DAP response Dictionary; on timeout/disconnect {"success": false, "message": ...}.
func request(command: String, arguments: Dictionary = {}, timeout_ms: int = 5000) -> Dictionary:
	if tcp == null or tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return {"success": false, "message": "Not connected to the editor's debug adapter."}
	_seq += 1
	var seq := _seq
	_responses[seq] = null
	var body := JSON.stringify({"seq": seq, "type": "request", "command": command, "arguments": arguments}).to_utf8_buffer()
	var data := ("Content-Length: %d\r\n\r\n" % body.size()).to_ascii_buffer()
	data.append_array(body)
	tcp.put_data(data)
	var t0 := Time.get_ticks_msec()
	while _responses[seq] == null:
		if Time.get_ticks_msec() - t0 > timeout_ms:
			_responses.erase(seq)
			return {"success": false, "message": "The debug adapter did not answer '%s' in %d ms." % [command, timeout_ms]}
		await get_tree().process_frame
	var r: Dictionary = _responses[seq]
	_responses.erase(seq)
	return r


## Wait until a new "stopped" event arrives (stop_count grows past `after`). Returns true if it did.
func wait_stopped(after: int, timeout_ms: int) -> bool:
	var t0 := Time.get_ticks_msec()
	while stop_count <= after:
		if Time.get_ticks_msec() - t0 > timeout_ms or not is_connected_to_editor():
			return false
		await get_tree().process_frame
	return true
