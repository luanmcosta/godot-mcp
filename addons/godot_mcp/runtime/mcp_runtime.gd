extends Node
## Godot MCP runtime bridge (autoload "MCPRuntime").
## Runs inside the game (debug builds only), connects back to the editor plugin and executes
## runtime commands: live inspection, input simulation, recording/replay, UI automation, profiling.
## It does nothing in release exports or when the editor isn't reachable.

const Codec = preload("res://addons/godot_mcp/core/codec.gd")
const Capture = preload("res://addons/godot_mcp/core/capture.gd")
const BUFFER_SIZE := 64 * 1024 * 1024
const MAX_LOGS := 1000

var codec
var ws: WebSocketPeer = null
var url := ""
var _connected := false
var _retry_at := 0
var _commands: Dictionary = {}
var _logs: Array = []
var _logger = null
var _log_file_pos := 0
var _log_file_path := ""
var _log_poll_at := 0

# recording
var _recording := false
var _rec_name := ""
var _rec_start := 0
var _rec_events: Array = []

# frame stats
var _frame_times: Array = []


func _ready() -> void:
	if Engine.is_editor_hint() or not OS.is_debug_build():
		set_process(false)
		set_process_input(false)
		return
	if not ProjectSettings.get_setting("godot_mcp/runtime_bridge_enabled", true):
		set_process(false)
		set_process_input(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	codec = Codec.new()
	url = "ws://127.0.0.1:%d" % int(ProjectSettings.get_setting("godot_mcp/port", 6505))
	_register()
	_install_logging()
	_connect()


func _connect() -> void:
	ws = WebSocketPeer.new()
	ws.inbound_buffer_size = BUFFER_SIZE
	ws.outbound_buffer_size = BUFFER_SIZE
	ws.max_queued_packets = 4096
	if ws.connect_to_url(url) != OK:
		ws = null
		_retry_at = Time.get_ticks_msec() + 3000


func _process(delta: float) -> void:
	_frame_times.append(delta)
	if _frame_times.size() > 600:
		_frame_times.pop_front()
	_poll_log_file()
	if ws == null:
		if Time.get_ticks_msec() >= _retry_at:
			_connect()
		return
	ws.poll()
	var st := ws.get_ready_state()
	if st == WebSocketPeer.STATE_OPEN:
		if not _connected:
			_connected = true
			_send({"type": "hello", "role": "runtime", "info": {
				"scene": _scene_path(), "pid": OS.get_process_id(), "godot": Engine.get_version_info().string}})
		while ws.get_available_packet_count() > 0:
			var msg = JSON.parse_string(ws.get_packet().get_string_from_utf8())
			if typeof(msg) == TYPE_DICTIONARY:
				_on_message(msg)
	elif st == WebSocketPeer.STATE_CLOSED:
		_connected = false
		ws = null
		_retry_at = Time.get_ticks_msec() + 3000


func _send(d: Dictionary) -> void:
	if ws and ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send_text(Codec.json_text(d))


func _on_message(msg: Dictionary) -> void:
	if msg.get("type", "") == "ping":
		_send({"type": "pong"})
		return
	if not msg.has("method"):
		return
	var id = msg.get("id")
	var method := str(msg.method)
	if not _commands.has(method):
		_send({"id": id, "error": {"code": "UNKNOWN_RUNTIME_COMMAND", "message": "Runtime has no command '%s'." % method}})
		return
	var params = msg.get("params", {})
	var result = await _commands[method].call(params if typeof(params) == TYPE_DICTIONARY else {})
	if typeof(result) == TYPE_DICTIONARY and result.has("__error"):
		_send({"id": id, "error": result["__error"]})
	elif typeof(result) == TYPE_NIL:
		_send({"id": id, "error": {"code": "RUNTIME_SCRIPT_ERROR", "message": "Runtime command '%s' failed." % method, "details": _recent_errors(5)}})
	else:
		_send({"id": id, "result": codec.to_json(result)})


func _err(message: String, suggestion: String = "", code: String = "RUNTIME_ERROR") -> Dictionary:
	return Codec.error(message, suggestion, null, code)


# ================================================================ logging

const LOGGER_SRC := """extends Logger
var sink
func _log_message(message, error):
	if sink != null:
		sink.call_deferred("_add_log", "error" if error else "info", message)
func _log_error(function, file, line, code, rationale, editor_notify, error_type, script_backtraces):
	if sink != null:
		var msg = rationale if str(rationale) != "" else code
		sink.call_deferred("_add_log", "warning" if error_type == 1 else "error", "%s (%s:%d)" % [msg, file, line])
"""


func _install_logging() -> void:
	if ClassDB.class_exists("Logger") and OS.has_method("add_logger"):
		var scr := GDScript.new()
		scr.source_code = LOGGER_SRC
		if scr.reload() == OK:
			_logger = scr.new()
			_logger.sink = self
			OS.call("add_logger", _logger)
			return
	# Fallback (Godot < 4.5): tail the log file.
	if ProjectSettings.get_setting("debug/file_logging/enable_file_logging.pc", true) or ProjectSettings.get_setting("debug/file_logging/enable_file_logging", false):
		_log_file_path = str(ProjectSettings.get_setting("debug/file_logging/log_path", "user://logs/godot.log"))
		_log_file_pos = 0


func _poll_log_file() -> void:
	if _log_file_path == "" or Time.get_ticks_msec() < _log_poll_at:
		return
	_log_poll_at = Time.get_ticks_msec() + 300
	var f := FileAccess.open(_log_file_path, FileAccess.READ)
	if f == null:
		return
	var length := f.get_length()
	if length < _log_file_pos:
		_log_file_pos = 0
	if length == _log_file_pos:
		return
	f.seek(_log_file_pos)
	var chunk := f.get_buffer(length - _log_file_pos).get_string_from_utf8()
	_log_file_pos = length
	for line in chunk.split("\n"):
		var l := line.strip_edges()
		if l == "" or l.begins_with("at:") or l.begins_with("Godot Engine v") or l.begins_with("OpenGL") or l.begins_with("Vulkan"):
			continue
		var lvl := "info"
		if l.begins_with("ERROR") or l.begins_with("SCRIPT ERROR") or l.begins_with("USER ERROR"):
			lvl = "error"
		elif l.begins_with("WARNING") or l.begins_with("USER WARNING") or l.begins_with("SCRIPT WARNING"):
			lvl = "warning"
		_add_log(lvl, l)


func _add_log(level: String, message: String) -> void:
	message = Codec.strip_ansi(message).strip_edges()
	if message == "" or message.begins_with("[Godot MCP]"):
		return
	_logs.append({"time": Time.get_unix_time_from_system(), "level": level, "message": message})
	if _logs.size() > MAX_LOGS:
		_logs.pop_front()
	_send({"type": "log", "level": level, "message": message})


func _recent_errors(n: int) -> Array:
	var out := []
	for i in range(_logs.size() - 1, -1, -1):
		if _logs[i].level != "info":
			out.append(_logs[i].message)
			if out.size() >= n:
				break
	return out


# ================================================================ helpers

func _scene_path() -> String:
	var cs := get_tree().current_scene
	return cs.scene_file_path if cs else ""


func find(path) -> Node:
	var p := str(path if path != null else "").strip_edges()
	var cs := get_tree().current_scene
	if p == "" or p == ".":
		return cs
	if p.begins_with("/root"):
		return get_tree().root.get_node_or_null(NodePath(p))
	var n: Node = cs.get_node_or_null(NodePath(p)) if cs else null
	if n == null and cs and p.begins_with(str(cs.name) + "/"):
		n = cs.get_node_or_null(NodePath(p.substr(str(cs.name).length() + 1)))
	if n == null:
		n = get_tree().root.get_node_or_null(NodePath(p))
	return n


const EXPR_SINGLETONS := ["Input", "Engine", "OS", "Time", "ProjectSettings", "DisplayServer", "InputMap", "Performance",
	"AudioServer", "PhysicsServer2D", "PhysicsServer3D", "NavigationServer2D", "NavigationServer3D", "RenderingServer", "ResourceLoader", "IP"]


## Names/values available inside expressions: engine singletons + project autoloads.
func _expr_env() -> Array:
	var names := []
	var values := []
	for s in EXPR_SINGLETONS:
		if Engine.has_singleton(s):
			names.append(s)
			values.append(Engine.get_singleton(s))
	for prop in ProjectSettings.get_property_list():
		var n := str(prop.name)
		if n.begins_with("autoload/"):
			var al := get_tree().root.get_node_or_null(n.substr(9))
			if al:
				names.append(n.substr(9))
				values.append(al)
	return [names, values]


func _node_or_err(path):
	var n := find(path)
	if n == null:
		return _err("Runtime node not found: '%s'." % path, "Paths are relative to the current scene '%s' or absolute (/root/...). Use runtime_get_scene_tree." % _scene_path(), "NODE_NOT_FOUND")
	return n


func rel(n: Node) -> String:
	var cs := get_tree().current_scene
	if cs and (n == cs or cs.is_ancestor_of(n)):
		return "." if n == cs else str(cs.get_path_to(n))
	return str(n.get_path())


func _wait_ms(ms: float) -> void:
	if ms <= 0:
		await get_tree().process_frame
		return
	await get_tree().create_timer(ms / 1000.0, true, false, true).timeout


func _to_window(pos: Vector2) -> Vector2:
	return get_viewport().get_screen_transform() * pos


func _vec2(v, fallback := Vector2.ZERO) -> Vector2:
	var r = codec.parse_value(v, TYPE_VECTOR2)
	return r if r is Vector2 else fallback


# ================================================================ commands

func _register() -> void:
	_commands = {
		"status": cmd_status, "tree": cmd_tree, "get_node": cmd_get_node, "set_property": cmd_set_property,
		"call_method": cmd_call_method, "evaluate": cmd_evaluate, "screenshot": cmd_screenshot, "logs": cmd_logs,
		"camera_shot": cmd_camera_shot,
		"record_start": cmd_record_start, "record_stop": cmd_record_stop, "replay": cmd_replay,
		"change_scene": cmd_change_scene, "find_ui": cmd_find_ui, "click_ui": cmd_click_ui, "type_text": cmd_type_text,
		"wait_for": cmd_wait_for, "set_pause": cmd_set_pause, "set_time_scale": cmd_set_time_scale,
		"key": cmd_key, "mouse_click": cmd_mouse_click, "mouse_move": cmd_mouse_move, "action": cmd_action, "sequence": cmd_sequence,
		"perf": cmd_perf, "profile": cmd_profile, "raycast": cmd_raycast, "get_value": cmd_get_value,
	}


func cmd_status(_p: Dictionary):
	return {"connected": true, "scene": _scene_path(), "fps": Engine.get_frames_per_second(), "paused": get_tree().paused,
		"time_scale": Engine.time_scale, "recording": _recording, "window_size": DisplayServer.window_get_size(),
		"viewport_size": get_viewport().get_visible_rect().size, "uptime_s": Time.get_ticks_msec() / 1000.0}


func _tree_dict(n: Node, depth: int, max_depth: int) -> Dictionary:
	var d := {"name": str(n.name), "type": n.get_class(), "path": rel(n)}
	var s = n.get_script()
	if s and s.resource_path != "":
		d["script"] = s.resource_path
	if n is CanvasItem:
		d["visible"] = n.is_visible_in_tree()
	if n is Node2D:
		d["position"] = codec.to_json(n.global_position)
	elif n is Node3D:
		d["position"] = codec.to_json(n.global_position)
	elif n is Control:
		d["rect"] = codec.to_json(n.get_global_rect())
	if depth >= max_depth:
		if n.get_child_count() > 0:
			d["children"] = "%d more..." % n.get_child_count()
		return d
	var kids := []
	for c in n.get_children():
		if c == self:
			continue
		kids.append(_tree_dict(c, depth + 1, max_depth))
	if kids.size() > 0:
		d["children"] = kids
	return d


func cmd_tree(p: Dictionary):
	var start: Node = get_tree().root if p.get("include_internal", false) else find(p.get("root", "."))
	if start == null:
		return _err("Root node not found.", "", "NODE_NOT_FOUND")
	return {"scene": _scene_path(), "tree": _tree_dict(start, 0, int(p.get("max_depth", 8)))}


func cmd_get_node(p: Dictionary):
	var n = _node_or_err(p.get("node_path"))
	if Codec.is_error(n): return n
	var props := {}
	var only: Array = p.get("properties", [])
	if only.size() > 0:
		for k in only:
			props[str(k)] = codec.to_json(n.get_indexed(NodePath(str(k))))
	else:
		props = codec.props_of(n, "", false)
	var groups := []
	for g in n.get_groups():
		if not str(g).begins_with("_"):
			groups.append(str(g))
	var d := {"path": rel(n), "type": n.get_class(), "properties": props, "groups": groups, "children": n.get_child_count()}
	if n.get_script():
		d["script"] = n.get_script().resource_path
	return d


func cmd_get_value(p: Dictionary):
	var n := find(p.get("node_path"))
	if n == null:
		return {"exists": false}
	var out := {"exists": true, "path": rel(n), "type": n.get_class()}
	if p.has("property"):
		out["value"] = n.get_indexed(NodePath(str(p.property)))
	return out


func cmd_set_property(p: Dictionary):
	var n = _node_or_err(p.get("node_path"))
	if Codec.is_error(n): return n
	var v = codec.parse_for_property(n, str(p.get("property", "")), p.get("value"))
	if Codec.is_error(v): return v
	n.set_indexed(NodePath(str(p.property)), v)
	return {"node": rel(n), "property": p.property, "value": n.get_indexed(NodePath(str(p.property)))}


func cmd_call_method(p: Dictionary):
	var n = _node_or_err(p.get("node_path"))
	if Codec.is_error(n): return n
	var m := str(p.get("method", ""))
	if not n.has_method(m):
		return _err("%s has no method '%s'." % [n.get_class(), m], "Check the script / class docs.", "UNKNOWN_METHOD")
	var args := []
	for a in p.get("args", []):
		args.append(codec.parse_value(a))
	var r = await n.callv(m, args)
	return {"node": rel(n), "method": m, "result": r}


func cmd_evaluate(p: Dictionary):
	var base := find(p.get("node_path", "."))
	if base == null:
		base = get_tree().root
	var ex := Expression.new()
	var env := _expr_env()
	if ex.parse(str(p.get("expression", "")), PackedStringArray(env[0])) != OK:
		return _err("Parse error: " + ex.get_error_text(), "Expressions are single GDScript expressions (no statements). Use runtime_call_method for multi-step logic.", "EXPRESSION_ERROR")
	var r = ex.execute(env[1], base, false)
	if ex.has_execute_failed():
		return _err("Execution failed: " + ex.get_error_text(), "", "EXPRESSION_ERROR")
	return {"result": r}


func cmd_screenshot(p: Dictionary):
	if DisplayServer.get_name() == "headless":
		return _err("The game runs headless; nothing is rendered.", "Run the game with a window to capture screenshots.", "NO_RENDERING")
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		return _err("Could not capture the game viewport.", "The game may be running headless or minimized.", "NO_RENDERING")
	var mw := int(p.get("max_width", 1280))
	var size := img.get_size()
	if mw > 0 and img.get_width() > mw:
		img.resize(mw, int(img.get_height() * float(mw) / img.get_width()), Image.INTERPOLATE_BILINEAR)
	return {"width": size.x, "height": size.y, "image_base64": Marshalls.raw_to_base64(img.save_png_to_buffer())}


func cmd_camera_shot(p: Dictionary):
	if DisplayServer.get_name() == "headless":
		return _err("The game runs headless; nothing is rendered.", "Run the game with a window to capture screenshots.", "NO_RENDERING")
	var cam = _node_or_err(p.get("node_path", ""))
	if Codec.is_error(cam):
		return cam
	if not (cam is Camera2D or cam is Camera3D):
		return _err("Node '%s' is a %s, expected Camera2D or Camera3D." % [p.get("node_path"), cam.get_class()], "Use runtime_get_scene_tree to find the camera.", "WRONG_NODE_TYPE")
	var vs := get_viewport().get_visible_rect().size
	var size := Capture.clamp_size(Vector2i(int(p.get("width", vs.x)), int(p.get("height", vs.y))))
	var img: Image = await Capture.render_camera(self, cam, size)
	if img == null or img.is_empty():
		return _err("Could not render the camera.", "The game window may be minimized.", "NO_RENDERING")
	var mw := int(p.get("max_width", 1280))
	if mw > 0 and img.get_width() > mw:
		img.resize(mw, int(img.get_height() * float(mw) / img.get_width()), Image.INTERPOLATE_BILINEAR)
	return {"target": "runtime", "camera": rel(cam), "type": cam.get_class(), "current": cam.is_current(),
		"width": size.x, "height": size.y, "image_base64": Marshalls.raw_to_base64(img.save_png_to_buffer())}


func cmd_logs(p: Dictionary):
	var lvl := str(p.get("level", "all"))
	var limit := int(p.get("limit", 100))
	var out := []
	for i in range(_logs.size() - 1, -1, -1):
		if lvl == "all" or _logs[i].level == lvl:
			out.append(_logs[i])
			if out.size() >= limit:
				break
	out.reverse()
	if p.get("clear", false):
		_logs.clear()
	return {"count": out.size(), "entries": out}


# ---------------------------------------------------------------- recording

func _input(event: InputEvent) -> void:
	if _recording:
		var e := _ser_event(event)
		if not e.is_empty():
			e["t"] = Time.get_ticks_msec() - _rec_start
			_rec_events.append(e)


func _ser_event(ev: InputEvent) -> Dictionary:
	if ev is InputEventKey:
		return {"k": "key", "keycode": ev.keycode, "physical": ev.physical_keycode, "unicode": ev.unicode, "pressed": ev.pressed, "echo": ev.echo, "mods": _mods_of(ev)}
	if ev is InputEventMouseButton:
		return {"k": "mb", "button": ev.button_index, "pressed": ev.pressed, "double": ev.double_click, "pos": [ev.position.x, ev.position.y], "mods": _mods_of(ev)}
	if ev is InputEventMouseMotion:
		return {"k": "mm", "pos": [ev.position.x, ev.position.y], "rel": [ev.relative.x, ev.relative.y], "mask": ev.button_mask}
	if ev is InputEventJoypadButton:
		return {"k": "jb", "button": ev.button_index, "pressed": ev.pressed, "device": ev.device}
	if ev is InputEventJoypadMotion:
		return {"k": "jm", "axis": ev.axis, "value": ev.axis_value, "device": ev.device}
	if ev is InputEventScreenTouch:
		return {"k": "touch", "index": ev.index, "pressed": ev.pressed, "pos": [ev.position.x, ev.position.y]}
	return {}


func _mods_of(ev: InputEventWithModifiers) -> int:
	return int(ev.shift_pressed) | int(ev.ctrl_pressed) << 1 | int(ev.alt_pressed) << 2 | int(ev.meta_pressed) << 3


func _deser_event(d: Dictionary) -> InputEvent:
	match str(d.get("k", "")):
		"key":
			var e := InputEventKey.new()
			e.keycode = int(d.keycode); e.physical_keycode = int(d.get("physical", 0)); e.unicode = int(d.get("unicode", 0))
			e.pressed = bool(d.pressed); e.echo = bool(d.get("echo", false)); _apply_mods(e, int(d.get("mods", 0)))
			return e
		"mb":
			var e := InputEventMouseButton.new()
			e.button_index = int(d.button); e.pressed = bool(d.pressed); e.double_click = bool(d.get("double", false))
			e.position = Vector2(d.pos[0], d.pos[1]); e.global_position = e.position; _apply_mods(e, int(d.get("mods", 0)))
			return e
		"mm":
			var e := InputEventMouseMotion.new()
			e.position = Vector2(d.pos[0], d.pos[1]); e.global_position = e.position
			e.relative = Vector2(d.rel[0], d.rel[1]); e.button_mask = int(d.get("mask", 0))
			return e
		"jb":
			var e := InputEventJoypadButton.new()
			e.button_index = int(d.button); e.pressed = bool(d.pressed); e.device = int(d.get("device", 0))
			return e
		"jm":
			var e := InputEventJoypadMotion.new()
			e.axis = int(d.axis); e.axis_value = float(d.value); e.device = int(d.get("device", 0))
			return e
		"touch":
			var e := InputEventScreenTouch.new()
			e.index = int(d.get("index", 0)); e.pressed = bool(d.pressed); e.position = Vector2(d.pos[0], d.pos[1])
			return e
	return null


func _apply_mods(e: InputEventWithModifiers, m: int) -> void:
	e.shift_pressed = bool(m & 1); e.ctrl_pressed = bool(m & 2); e.alt_pressed = bool(m & 4); e.meta_pressed = bool(m & 8)


func cmd_record_start(p: Dictionary):
	_recording = true
	_rec_name = str(p.get("name", "recording"))
	_rec_start = Time.get_ticks_msec()
	_rec_events = []
	return {"recording": true, "name": _rec_name, "scene": _scene_path()}


func cmd_record_stop(_p: Dictionary):
	if not _recording:
		return _err("Not recording.", "Start with runtime_start_recording.", "NOT_RECORDING")
	_recording = false
	return {"name": _rec_name, "scene": _scene_path(), "duration_ms": Time.get_ticks_msec() - _rec_start, "events": _rec_events}


func cmd_replay(p: Dictionary):
	var events: Array = p.get("events", [])
	var speed: float = max(0.01, float(p.get("speed", 1.0)))
	var start := Time.get_ticks_msec()
	var count := 0
	for d in events:
		var target_ms: float = float(d.get("t", 0)) / speed
		while Time.get_ticks_msec() - start < target_ms:
			await get_tree().process_frame
		var ev := _deser_event(d)
		if ev:
			if ev is InputEventMouse:
				ev.position = _to_window(ev.position)
				ev.global_position = ev.position
			Input.parse_input_event(ev)
			count += 1
	return {"replayed_events": count, "duration_ms": Time.get_ticks_msec() - start}


# ---------------------------------------------------------------- scene / ui

func cmd_change_scene(p: Dictionary):
	var path := str(p.get("path", ""))
	var e: int
	if path == "":
		e = get_tree().reload_current_scene()
	else:
		if not ResourceLoader.exists(path):
			return _err("Scene not found: %s" % path, "", "NOT_FOUND")
		e = get_tree().change_scene_to_file(path)
	if e != OK:
		return _err("Scene change failed (%s)." % error_string(e))
	await get_tree().process_frame
	await get_tree().process_frame
	return {"scene": _scene_path()}


func _control_text(c: Control) -> String:
	for prop in ["text", "placeholder_text", "tooltip_text"]:
		if prop in c:
			var t := str(c.get(prop))
			if t != "":
				return t
	return ""


func _ui_info(c: Control) -> Dictionary:
	var xf := c.get_global_transform_with_canvas()
	var rect := Rect2(xf.origin, c.size * xf.get_scale())
	var d := {"path": rel(c), "type": c.get_class(), "text": _control_text(c), "rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
		"center": [rect.get_center().x, rect.get_center().y], "visible": c.is_visible_in_tree()}
	if c is BaseButton:
		d["disabled"] = c.disabled
		if c.toggle_mode:
			d["pressed"] = c.button_pressed
	if c.has_focus():
		d["focused"] = true
	return d


func _all_controls(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c == self:
			continue
		if c is Control:
			out.append(c)
		_all_controls(c, out)


func cmd_find_ui(p: Dictionary):
	var text := str(p.get("text", "")).to_lower()
	var type := str(p.get("type", ""))
	var nm := str(p.get("name", "")).to_lower()
	var hidden := bool(p.get("include_hidden", false))
	var all := []
	_all_controls(get_tree().root, all)
	var out := []
	for c in all:
		if not hidden and not c.is_visible_in_tree():
			continue
		if type != "" and not c.is_class(type):
			continue
		if nm != "" and not str(c.name).to_lower().contains(nm):
			continue
		if text != "" and not _control_text(c).to_lower().contains(text):
			continue
		out.append(_ui_info(c))
		if out.size() >= 200:
			break
	return {"count": out.size(), "controls": out}


func _find_control(p: Dictionary):
	if p.has("node_path") and str(p.node_path) != "":
		var n = _node_or_err(p.node_path)
		if Codec.is_error(n): return n
		if not n is Control:
			return _err("'%s' is a %s, not a Control." % [p.node_path, n.get_class()])
		return n
	if p.has("text"):
		var all := []
		_all_controls(get_tree().root, all)
		var t := str(p.text).to_lower()
		var partial = null
		for c in all:
			if not c.is_visible_in_tree():
				continue
			var ct := _control_text(c).to_lower()
			if ct == t:
				return c
			if partial == null and ct.contains(t):
				partial = c
		if partial:
			return partial
		return _err("No visible control with text '%s'." % p.text, "Use runtime_find_ui to list controls.", "NOT_FOUND")
	return _err("Pass node_path or text.", "", "MISSING_ARGUMENT")


func _click_at(pos: Vector2, button: int = MOUSE_BUTTON_LEFT, double := false) -> void:
	var wpos := _to_window(pos)
	var mm := InputEventMouseMotion.new()
	mm.position = wpos; mm.global_position = wpos
	Input.parse_input_event(mm)
	await get_tree().process_frame
	for pressed in [true, false]:
		var mb := InputEventMouseButton.new()
		mb.button_index = button; mb.pressed = pressed; mb.position = wpos; mb.global_position = wpos
		mb.double_click = double and pressed
		mb.button_mask = MOUSE_BUTTON_MASK_LEFT if (pressed and button == MOUSE_BUTTON_LEFT) else 0
		Input.parse_input_event(mb)
		await get_tree().process_frame


func cmd_click_ui(p: Dictionary):
	var c = _find_control(p)
	if Codec.is_error(c): return c
	if c is BaseButton and c.disabled:
		return _err("Control '%s' is disabled." % rel(c), "Wait for it to be enabled (runtime_wait_for) first.", "DISABLED")
	var info := _ui_info(c)
	var fired := [false]
	var cb := func(): fired[0] = true
	if c is BaseButton:
		c.pressed.connect(cb, CONNECT_ONE_SHOT)
	var btn := MOUSE_BUTTON_RIGHT if str(p.get("button", "left")) == "right" else MOUSE_BUTTON_LEFT
	await _click_at(Vector2(info.center[0], info.center[1]), btn)
	await get_tree().process_frame
	var method := "mouse_events"
	if c is BaseButton:
		if c.pressed.is_connected(cb):
			c.pressed.disconnect(cb)
		if not fired[0] and btn == MOUSE_BUTTON_LEFT:
			# Something blocked the click (overlay, mouse_filter). Emit as a fallback.
			if c.toggle_mode:
				c.button_pressed = not c.button_pressed
			c.pressed.emit()
			method = "signal_fallback (mouse events did not reach the button - check overlapping controls / mouse_filter)"
	return {"clicked": info.path, "text": info.text, "at": info.center, "method": method}


func _key_event(keycode: int, pressed: bool, unicode: int = 0, mods: int = 0) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = keycode; e.physical_keycode = keycode; e.unicode = unicode; e.pressed = pressed
	_apply_mods(e, mods)
	return e


func cmd_type_text(p: Dictionary):
	var c = null
	if p.has("node_path") and str(p.node_path) != "":
		c = _find_control(p)
		if Codec.is_error(c): return c
		c.grab_focus()
		await get_tree().process_frame
	else:
		c = get_viewport().gui_get_focus_owner()
	if c == null:
		return _err("No focused control.", "Pass node_path of a LineEdit/TextEdit.", "NO_FOCUS")
	if p.get("clear", false) and "text" in c:
		c.text = ""
	var before := str(c.get("text")) if "text" in c else ""
	var text := str(p.get("text", ""))
	for ch in text:
		var code := ch.unicode_at(0)
		Input.parse_input_event(_key_event(code if code < 128 else KEY_NONE, true, code))
		Input.parse_input_event(_key_event(code if code < 128 else KEY_NONE, false, code))
		await get_tree().process_frame
	var method := "key_events"
	if "text" in c and str(c.text) == before and text != "":
		if c.has_method("insert_text_at_caret"):
			c.insert_text_at_caret(text)
			if c is LineEdit:
				c.text_changed.emit(c.text)
			elif c is TextEdit:
				c.text_changed.emit()
			method = "insert_fallback"
	if p.get("submit", false):
		Input.parse_input_event(_key_event(KEY_ENTER, true))
		Input.parse_input_event(_key_event(KEY_ENTER, false))
		await get_tree().process_frame
	return {"control": rel(c), "text": c.get("text") if "text" in c else null, "method": method}


func cmd_wait_for(p: Dictionary):
	var timeout := int(p.get("timeout_ms", 5000))
	var start := Time.get_ticks_msec()
	var np := str(p.get("node_path", ""))
	var expr_src := str(p.get("expression", ""))
	var sig := str(p.get("signal", ""))
	if sig != "":
		var n = _node_or_err(np)
		if Codec.is_error(n): return n
		if not n.has_signal(sig):
			return _err("No signal '%s' on %s." % [sig, n.get_class()], "", "UNKNOWN_SIGNAL")
		var got := [false]
		var cb := func(_a = null, _b = null, _c = null, _d = null): got[0] = true
		n.connect(sig, cb, CONNECT_ONE_SHOT)
		while not got[0] and Time.get_ticks_msec() - start < timeout:
			await get_tree().process_frame
		if not got[0]:
			if is_instance_valid(n) and n.is_connected(sig, cb):
				n.disconnect(sig, cb)
			return _err("Timeout: signal '%s' not emitted in %d ms." % [sig, timeout], "", "TIMEOUT")
		return {"signal": sig, "elapsed_ms": Time.get_ticks_msec() - start}
	var ex: Expression = null
	var env := _expr_env()
	if expr_src != "":
		ex = Expression.new()
		if ex.parse(expr_src, PackedStringArray(env[0])) != OK:
			return _err("Expression parse error: " + ex.get_error_text(), "", "EXPRESSION_ERROR")
	while Time.get_ticks_msec() - start < timeout:
		var n := find(np) if np != "" else get_tree().current_scene
		if n != null:
			if ex == null:
				return {"found": rel(n), "elapsed_ms": Time.get_ticks_msec() - start}
			var r = ex.execute(env[1], n, false)
			if not ex.has_execute_failed() and r:
				return {"condition_met": expr_src, "value": r, "elapsed_ms": Time.get_ticks_msec() - start}
		await get_tree().process_frame
	return _err("Timeout after %d ms waiting for %s." % [timeout, expr_src if expr_src != "" else "node '%s'" % np], "Increase timeout_ms or check the condition with runtime_evaluate.", "TIMEOUT")


func cmd_set_pause(p: Dictionary):
	get_tree().paused = bool(p.get("paused", true))
	return {"paused": get_tree().paused}


func cmd_set_time_scale(p: Dictionary):
	Engine.time_scale = clampf(float(p.get("scale", 1.0)), 0.0, 100.0)
	return {"time_scale": Engine.time_scale}


# ---------------------------------------------------------------- input simulation

func _keycode(k) -> int:
	if typeof(k) in [TYPE_INT, TYPE_FLOAT]:
		return int(k)
	var s := str(k).strip_edges()
	var aliases := {"esc": "Escape", "return": "Enter", "ctrl": "Ctrl", "control": "Ctrl", "del": "Delete", "spacebar": "Space",
		"up_arrow": "Up", "down_arrow": "Down", "left_arrow": "Left", "right_arrow": "Right", "pgup": "PageUp", "pgdown": "PageDown"}
	if aliases.has(s.to_lower()):
		s = aliases[s.to_lower()]
	var code := OS.find_keycode_from_string(s)
	if code == KEY_NONE and s.length() == 1:
		code = OS.find_keycode_from_string(s.to_upper())
	return code


func _mods(list) -> int:
	var m := 0
	for x in (list if typeof(list) == TYPE_ARRAY else []):
		match str(x).to_lower():
			"shift": m |= 1
			"ctrl", "control": m |= 2
			"alt": m |= 4
			"meta", "cmd", "super": m |= 8
	return m


func cmd_key(p: Dictionary):
	var code := _keycode(p.get("key", ""))
	if code == KEY_NONE:
		return _err("Unknown key '%s'." % p.get("key"), "Use names like A, Space, Enter, Escape, Left, Shift, F1.", "INVALID_KEY")
	var mods := _mods(p.get("modifiers", []))
	var action := str(p.get("action", "tap"))
	var uni := code if code >= 32 and code < 127 else 0
	if uni >= 65 and uni <= 90 and not (mods & 1):
		uni += 32
	if action in ["tap", "press"]:
		Input.parse_input_event(_key_event(code, true, uni, mods))
	if action == "tap":
		await _wait_ms(float(p.get("duration_ms", 50)))
	if action in ["tap", "release"]:
		Input.parse_input_event(_key_event(code, false, uni, mods))
	await get_tree().process_frame
	return {"key": OS.get_keycode_string(code), "action": action}


func _button(name) -> int:
	match str(name).to_lower():
		"right": return MOUSE_BUTTON_RIGHT
		"middle": return MOUSE_BUTTON_MIDDLE
		"wheel_up": return MOUSE_BUTTON_WHEEL_UP
		"wheel_down": return MOUSE_BUTTON_WHEEL_DOWN
	return MOUSE_BUTTON_LEFT


func cmd_mouse_click(p: Dictionary):
	var pos := _vec2(p.get("position"))
	var btn := _button(p.get("button", "left"))
	var action := str(p.get("action", "click"))
	if action == "click":
		await _click_at(pos, btn, bool(p.get("double_click", false)))
		if p.get("double_click", false):
			await _click_at(pos, btn, true)
	else:
		var wpos := _to_window(pos)
		var mb := InputEventMouseButton.new()
		mb.button_index = btn; mb.pressed = action == "press"; mb.position = wpos; mb.global_position = wpos
		Input.parse_input_event(mb)
		await get_tree().process_frame
	var hovered = get_viewport().gui_get_hovered_control() if get_viewport().has_method("gui_get_hovered_control") else null
	return {"clicked": [pos.x, pos.y], "button": str(p.get("button", "left")), "action": action, "control_under_mouse": rel(hovered) if hovered else null}


func cmd_mouse_move(p: Dictionary):
	var to := _vec2(p.get("to"))
	var from := _vec2(p.get("from"), get_viewport().get_mouse_position()) if p.has("from") else get_viewport().get_mouse_position()
	var steps: int = max(1, int(p.get("steps", 10)))
	var dur := float(p.get("duration_ms", 200))
	var drag := str(p.get("drag_button", "none"))
	var mask := 0
	var btn := _button(drag)
	if drag != "none":
		mask = 1 << (btn - 1)
		var down := InputEventMouseButton.new()
		down.button_index = btn; down.pressed = true; down.position = _to_window(from); down.global_position = down.position; down.button_mask = mask
		Input.parse_input_event(down)
	var prev := from
	for i in range(1, steps + 1):
		var pt := from.lerp(to, float(i) / steps)
		var mm := InputEventMouseMotion.new()
		mm.position = _to_window(pt); mm.global_position = mm.position
		mm.relative = pt - prev; mm.button_mask = mask
		Input.parse_input_event(mm)
		prev = pt
		await _wait_ms(dur / steps)
	if drag != "none":
		var up := InputEventMouseButton.new()
		up.button_index = btn; up.pressed = false; up.position = _to_window(to); up.global_position = up.position
		Input.parse_input_event(up)
		await get_tree().process_frame
	return {"from": [from.x, from.y], "to": [to.x, to.y], "dragged": drag != "none"}


func cmd_action(p: Dictionary):
	var a := str(p.get("action_name", ""))
	if not InputMap.has_action(a):
		var names := []
		for x in InputMap.get_actions():
			if not str(x).begins_with("ui_"):
				names.append(str(x))
		var hint := ("Defined actions: %s. " % ", ".join(names)) if names.size() > 0 else "The project defines no custom actions (only ui_*). "
		return _err("Unknown input action '%s'." % a, hint + "Create one with set_input_action, then restart the game.", "UNKNOWN_ACTION")
	var mode := str(p.get("mode", "tap"))
	var strength := float(p.get("strength", 1.0))
	if mode in ["tap", "press"]:
		var e := InputEventAction.new()
		e.action = a; e.pressed = true; e.strength = strength
		Input.parse_input_event(e)
		Input.action_press(a, strength)
	if mode == "tap":
		await _wait_ms(float(p.get("duration_ms", 100)))
	if mode in ["tap", "release"]:
		var e2 := InputEventAction.new()
		e2.action = a; e2.pressed = false
		Input.parse_input_event(e2)
		Input.action_release(a)
	await get_tree().process_frame
	return {"action": a, "mode": mode}


func cmd_sequence(p: Dictionary):
	var steps: Array = p.get("steps", [])
	var log := []
	for i in steps.size():
		var s: Dictionary = steps[i]
		var r = await run_step(s)
		if Codec.is_error(r):
			return Codec.error("Step %d (%s) failed: %s" % [i, s.get("type", "?"), r["__error"].message], r["__error"].get("suggestion", ""), {"completed": log}, "SEQUENCE_FAILED")
		log.append({"step": i, "type": s.get("type"), "ok": true})
		if s.has("wait_ms"):
			await _wait_ms(float(s.wait_ms))
	return {"steps_run": log.size(), "log": log}


func run_step(s: Dictionary):
	match str(s.get("type", "")):
		"key": return await cmd_key(s)
		"action": return await cmd_action(s)
		"click", "mouse_click": return await cmd_mouse_click(s)
		"move", "mouse_move": return await cmd_mouse_move(s)
		"click_ui": return await cmd_click_ui(s)
		"text", "type_text": return await cmd_type_text(s)
		"wait":
			await _wait_ms(float(s.get("ms", s.get("duration_ms", 100))))
			return {"waited": s.get("ms", 100)}
		"wait_for": return await cmd_wait_for(s)
		"call": return await cmd_call_method(s)
		"set": return cmd_set_property(s)
	return _err("Unknown step type '%s'." % s.get("type", ""), "Types: key, action, click, move, click_ui, text, wait, wait_for, call, set.", "INVALID_STEP")


# ---------------------------------------------------------------- profiling / physics

static func monitors() -> Dictionary:
	return {
		"fps": Performance.get_monitor(Performance.TIME_FPS),
		"frame_time_ms": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		"physics_time_ms": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		"navigation_time_ms": Performance.get_monitor(Performance.TIME_NAVIGATION_PROCESS) * 1000.0,
		"memory_static_mb": Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		"memory_static_max_mb": Performance.get_monitor(Performance.MEMORY_STATIC_MAX) / 1048576.0,
		"objects": Performance.get_monitor(Performance.OBJECT_COUNT),
		"resources": Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),
		"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"orphan_nodes": Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
		"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"objects_drawn": Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		"primitives": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		"video_memory_mb": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
		"physics_2d_active": Performance.get_monitor(Performance.PHYSICS_2D_ACTIVE_OBJECTS),
		"physics_3d_active": Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS),
		"audio_latency_ms": Performance.get_monitor(Performance.AUDIO_OUTPUT_LATENCY) * 1000.0,
	}


func cmd_perf(_p: Dictionary):
	var m := monitors()
	m["source"] = "runtime"
	return m


func cmd_profile(p: Dictionary):
	var dur := clampi(int(p.get("duration_ms", 3000)), 100, 60000)
	var samples: Array = []
	var draw: Array = []
	var mem_start := Performance.get_monitor(Performance.MEMORY_STATIC)
	var start := Time.get_ticks_usec()
	var last := start
	while (Time.get_ticks_usec() - start) / 1000.0 < dur:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		samples.append((now - last) / 1000.0)
		last = now
		draw.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	return summarize(samples, draw, mem_start, "runtime")


static func summarize(samples: Array, draw: Array, mem_start: float, source: String) -> Dictionary:
	if samples.is_empty():
		return {"frames": 0}
	var sorted := samples.duplicate()
	sorted.sort()
	var total := 0.0
	for s in samples:
		total += s
	var avg := total / samples.size()
	var p95: float = sorted[int(sorted.size() * 0.95) - 1] if sorted.size() > 1 else sorted[0]
	var spikes := []
	for i in samples.size():
		if samples[i] > avg * 2.5 and samples[i] > 20.0:
			spikes.append({"frame": i, "ms": snappedf(samples[i], 0.01)})
	var dsum := 0.0
	var dmax := 0.0
	for d in draw:
		dsum += d
		dmax = max(dmax, d)
	return {
		"source": source, "frames": samples.size(), "avg_fps": snappedf(1000.0 / avg, 0.1),
		"min_fps": snappedf(1000.0 / sorted[-1], 0.1), "max_fps": snappedf(1000.0 / max(sorted[0], 0.001), 0.1),
		"avg_frame_ms": snappedf(avg, 0.01), "p95_frame_ms": snappedf(p95, 0.01), "max_frame_ms": snappedf(sorted[-1], 0.01),
		"avg_draw_calls": snappedf(dsum / max(1, draw.size()), 0.1), "max_draw_calls": dmax,
		"memory_delta_mb": snappedf((Performance.get_monitor(Performance.MEMORY_STATIC) - mem_start) / 1048576.0, 0.01),
		"spikes": spikes.slice(0, 20), "spike_count": spikes.size(),
	}


func cmd_raycast(p: Dictionary):
	var dim := str(p.get("dimension", ""))
	var from = codec.parse_value(p.get("from"))
	var to = codec.parse_value(p.get("to"))
	if dim == "":
		dim = "3d" if (from is Vector3 or (from is Array and from.size() == 3)) else "2d"
	var mask := int(p.get("mask", 0xFFFFFFFF))
	var hit := {}
	if dim == "3d":
		var f3 = codec.parse_value(p.get("from"), TYPE_VECTOR3)
		var t3 = codec.parse_value(p.get("to"), TYPE_VECTOR3)
		var w := get_viewport().world_3d
		if w == null:
			return _err("No 3D world in the current viewport.")
		hit = w.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(f3, t3, mask))
	else:
		var f2 = codec.parse_value(p.get("from"), TYPE_VECTOR2)
		var t2 = codec.parse_value(p.get("to"), TYPE_VECTOR2)
		hit = get_viewport().world_2d.direct_space_state.intersect_ray(PhysicsRayQueryParameters2D.create(f2, t2, mask))
	if hit.is_empty():
		return {"hit": false}
	return {"hit": true, "collider": rel(hit.collider) if hit.collider is Node else str(hit.collider), "collider_type": hit.collider.get_class() if hit.collider else null,
		"position": hit.position, "normal": hit.normal, "shape": hit.get("shape", 0)}
