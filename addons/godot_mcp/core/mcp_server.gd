@tool
extends Node
## WebSocket server inside the editor.
## Peers: the Node.js MCP server (role "mcp") and the running game (role "runtime").

signal status_changed(text: String, color: Color)

const Codec = preload("res://addons/godot_mcp/core/codec.gd")
const BUFFER_SIZE := 64 * 1024 * 1024
const HANDSHAKE_TIMEOUT_MS := 5000

var plugin
var tcp := TCPServer.new()
var port := 6505
var peers: Array = [] # [{ws, role, since}]
var runtime_peer = null
var runtime_info: Dictionary = {}
var _runtime_responses: Dictionary = {}
var _next_runtime_id := 1
var _last_status := ""


func start(p_port: int) -> void:
	port = p_port
	var bind := "*" if ProjectSettings.get_setting("godot_mcp/allow_remote_connections", false) else "127.0.0.1"
	var err := tcp.listen(port, bind)
	if err != OK:
		push_warning("[Godot MCP] Could not listen on port %d (error %d). Is another editor using it? Change godot_mcp/port." % [port, err])
		_set_status("MCP: port %d busy" % port, Color.ORANGE_RED)
		return
	print("[Godot MCP] Listening on ws://%s:%d" % [bind, port])
	_set_status("MCP: waiting", Color.GRAY)


func stop() -> void:
	for p in peers:
		p.ws.close()
	peers.clear()
	tcp.stop()


func _process(_delta: float) -> void:
	if not tcp.is_listening():
		return
	while tcp.is_connection_available():
		var conn := tcp.take_connection()
		var ws := WebSocketPeer.new()
		ws.inbound_buffer_size = BUFFER_SIZE
		ws.outbound_buffer_size = BUFFER_SIZE
		ws.max_queued_packets = 4096
		if ws.accept_stream(conn) == OK:
			peers.append({"ws": ws, "role": "unknown", "since": Time.get_ticks_msec()})

	var i := peers.size() - 1
	while i >= 0:
		var p: Dictionary = peers[i]
		var ws: WebSocketPeer = p.ws
		ws.poll()
		var state := ws.get_ready_state()
		if state == WebSocketPeer.STATE_OPEN:
			while ws.get_available_packet_count() > 0:
				_on_packet(p, ws.get_packet().get_string_from_utf8())
		elif state == WebSocketPeer.STATE_CLOSED or (state == WebSocketPeer.STATE_CONNECTING and Time.get_ticks_msec() - p.since > HANDSHAKE_TIMEOUT_MS):
			if p == runtime_peer:
				runtime_peer = null
				runtime_info = {}
			peers.remove_at(i)
			_update_status()
		i -= 1


func _update_status() -> void:
	var mcp := 0
	for p in peers:
		if p.role == "mcp":
			mcp += 1
	var txt := "MCP: connected" if mcp > 0 else "MCP: waiting"
	if runtime_peer != null:
		txt += " · game"
	_set_status(txt, Color.LIME_GREEN if mcp > 0 else Color.GRAY)


func _set_status(t: String, c: Color) -> void:
	if t != _last_status:
		_last_status = t
		status_changed.emit(t, c)


func _send(ws: WebSocketPeer, data: Dictionary) -> void:
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send_text(Codec.json_text(data))


func _on_packet(p: Dictionary, text: String) -> void:
	var msg = JSON.parse_string(text)
	if typeof(msg) != TYPE_DICTIONARY:
		return
	var t: String = str(msg.get("type", ""))
	match t:
		"ping":
			_send(p.ws, {"type": "pong", "t": msg.get("t", 0)})
			return
		"pong":
			return
		"hello":
			p.role = str(msg.get("role", "mcp"))
			if p.role == "runtime":
				runtime_peer = p
				runtime_info = msg.get("info", {})
			else:
				_send(p.ws, {"type": "welcome", "info": {
					"godot": Engine.get_version_info().string,
					"project": ProjectSettings.get_setting("application/config/name", ""),
					"commands": plugin.commands.size(),
				}})
			_update_status()
			return
		"log":
			if plugin.log_capture:
				plugin.log_capture.add(str(msg.get("level", "info")), str(msg.get("message", "")), "runtime")
			return
		"runtime_event":
			runtime_info.merge(msg.get("info", {}), true)
			return

	if p.role == "runtime":
		# Response to a forwarded request
		if msg.has("id"):
			_runtime_responses[int(msg.id)] = msg
		return

	if msg.has("method"):
		if p.role == "unknown":
			p.role = "mcp"
			_update_status()
		_handle_request(p.ws, msg)


func _handle_request(ws: WebSocketPeer, msg: Dictionary) -> void:
	var id = msg.get("id")
	var method := str(msg.get("method", ""))
	var params = msg.get("params", {})
	if typeof(params) != TYPE_DICTIONARY:
		params = {}
	if method == "__list_commands":
		_send(ws, {"id": id, "result": {"commands": plugin.commands.keys()}})
		return
	if not plugin.commands.has(method):
		_send(ws, {"id": id, "error": {"code": "UNKNOWN_COMMAND", "message": "Godot plugin has no command '%s'." % method,
			"suggestion": "Update addons/godot_mcp to the same version as the MCP server."}})
		return
	var mark: int = plugin.log_capture.mark() if plugin.log_capture else 0
	var result = await plugin.commands[method].call(params)
	if typeof(result) == TYPE_DICTIONARY and result.has("__error"):
		var e: Dictionary = result["__error"]
		_send(ws, {"id": id, "error": {
			"code": e.get("code", "COMMAND_FAILED"),
			"message": e.get("message", "Command failed"),
			"suggestion": e.get("suggestion", ""),
			"details": e.get("details"),
		}})
	elif result == null:
		var recent: Array = plugin.log_capture.errors_since(mark) if plugin.log_capture else []
		_send(ws, {"id": id, "error": {"code": "SCRIPT_ERROR", "message": "Command '%s' failed inside Godot." % method,
			"suggestion": "Check the Godot Output panel. Arguments may have the wrong type.", "details": recent}})
	else:
		_send(ws, {"id": id, "result": plugin.utils.to_json(result)})


# ---------------------------------------------------------------- runtime relay

func is_runtime_connected() -> bool:
	return runtime_peer != null and runtime_peer.ws.get_ready_state() == WebSocketPeer.STATE_OPEN


## Forward a command to the running game; returns its result or an __error dict.
func runtime_call(method: String, params: Dictionary = {}, timeout_ms: int = 15000):
	# A game stopped in the debugger can't answer: fail fast instead of waiting for the timeout.
	if plugin.dap and plugin.dap.paused and EditorInterface.is_playing_scene():
		return {"__error": {"code": "GAME_PAUSED", "message": "The game is paused in the debugger (%s)." % (plugin.dap.stop_reason if plugin.dap.stop_reason != "" else "break"),
			"suggestion": "Inspect it with debug_get_state, then resume with debug_control {\"action\":\"continue\"}.", "details": {"description": plugin.dap.stop_description} if plugin.dap.stop_description != "" else null}}
	if not is_runtime_connected():
		var playing := EditorInterface.is_playing_scene()
		var msg := "The game is running but its MCP runtime bridge is not connected." if playing else "The game is not running."
		var sug := "Wait a second after play_scene and retry; make sure the MCPRuntime autoload is enabled (disable/enable the plugin to re-add it)." if playing else "Start it with play_scene first."
		if playing:
			# Give the game a moment to connect after launch.
			var t0 := Time.get_ticks_msec()
			while not is_runtime_connected() and Time.get_ticks_msec() - t0 < 5000:
				await get_tree().process_frame
		if not is_runtime_connected():
			return {"__error": {"code": "GAME_NOT_RUNNING", "message": msg, "suggestion": sug}}
	var id := _next_runtime_id
	_next_runtime_id += 1
	_send(runtime_peer.ws, {"id": id, "method": method, "params": params})
	var t_start := Time.get_ticks_msec()
	while not _runtime_responses.has(id):
		if Time.get_ticks_msec() - t_start > timeout_ms:
			return {"__error": {"code": "RUNTIME_TIMEOUT", "message": "Running game did not answer '%s' in %d ms." % [method, timeout_ms],
				"suggestion": "The game may be paused at a breakpoint or frozen. Check the debugger."}}
		if not is_runtime_connected():
			return {"__error": {"code": "GAME_STOPPED", "message": "The game stopped while running '%s'." % method}}
		await get_tree().process_frame
	var resp: Dictionary = _runtime_responses[id]
	_runtime_responses.erase(id)
	if resp.has("error"):
		return {"__error": resp.error}
	return resp.get("result")
