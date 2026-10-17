@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"

const REC_DIR = "res://.godot_mcp/recordings"


func get_commands() -> Dictionary:
	return {
		"runtime_status": runtime_status,
		"runtime_get_scene_tree": func(p): return await rt("tree", p),
		"runtime_get_node": func(p): return await rt("get_node", p),
		"runtime_set_property": func(p): return await rt("set_property", p),
		"runtime_call_method": func(p): return await rt("call_method", p, 30000),
		"runtime_evaluate": func(p): return await rt("evaluate", p),
		"runtime_screenshot": func(p): return await rt("screenshot", p),
		"runtime_get_logs": func(p): return await rt("logs", p),
		"runtime_start_recording": func(p): return await rt("record_start", p),
		"runtime_stop_recording": runtime_stop_recording,
		"runtime_replay": runtime_replay,
		"runtime_list_recordings": runtime_list_recordings,
		"runtime_change_scene": func(p): return await rt("change_scene", p, 30000),
		"runtime_find_ui": func(p): return await rt("find_ui", p),
		"runtime_click_ui": func(p): return await rt("click_ui", p),
		"runtime_type_text": func(p): return await rt("type_text", p, 30000),
		"runtime_wait_for": func(p): return await rt("wait_for", p, int(p.get("timeout_ms", 5000)) + 5000),
		"runtime_set_pause": func(p): return await rt("set_pause", p),
		"runtime_set_time_scale": func(p): return await rt("set_time_scale", p),
	}


func runtime_status(_p: Dictionary):
	var playing = EditorInterface.is_playing_scene()
	if playing and plugin.dap and plugin.dap.paused:
		return {"running": true, "paused_in_debugger": true, "reason": plugin.dap.stop_reason, "playing_scene": EditorInterface.get_playing_scene(),
			"hint": "The game is stopped in the debugger: debug_get_state shows where; debug_control {\"action\":\"continue\"} resumes."}
	if not server.is_runtime_connected():
		return {"running": playing, "connected": false, "playing_scene": EditorInterface.get_playing_scene(),
			"hint": "Start the game with play_scene." if not playing else "Game is running but the MCPRuntime autoload hasn't connected (debug builds only; check autoload list)."}
	var r = await rt("status", {})
	if u.is_error(r):
		return r
	r["running"] = true
	return r


func runtime_stop_recording(_p: Dictionary):
	var r = await rt("record_stop", {})
	if u.is_error(r):
		return r
	var name = str(r.get("name", "recording")).validate_filename()
	var path = REC_DIR.path_join(name + ".json")
	u.write_text(path, JSON.stringify(r, "\t"))
	return {"saved": path, "name": name, "events": r.events.size(), "duration_ms": r.duration_ms, "scene": r.scene}


func runtime_replay(p: Dictionary):
	var e = need(p, ["name"])
	if e: return e
	var path = REC_DIR.path_join(str(p.name).validate_filename() + ".json")
	var txt = u.read_text(path)
	if txt == null:
		return err("Recording '%s' not found." % p.name, "runtime_list_recordings shows saved recordings.", null, "NOT_FOUND")
	var data = JSON.parse_string(str(txt))
	if typeof(data) != TYPE_DICTIONARY:
		return err("Recording file is corrupt: %s" % path)
	var speed = max(0.01, float(p.get("speed", 1.0)))
	var timeout = int(float(data.get("duration_ms", 0)) / speed) + 10000
	var r = await rt("replay", {"events": data.get("events", []), "speed": speed}, timeout)
	if u.is_error(r):
		return r
	r["recording"] = str(p.name)
	r["recorded_scene"] = data.get("scene", "")
	return r


func runtime_list_recordings(_p: Dictionary):
	var out = []
	for f in u.list_files(REC_DIR, ["json"], false):
		var data = JSON.parse_string(str(u.read_text(f)))
		if typeof(data) == TYPE_DICTIONARY:
			out.append({"name": f.get_file().get_basename(), "events": data.get("events", []).size(), "duration_ms": data.get("duration_ms", 0), "scene": data.get("scene", "")})
	return {"recordings": out, "folder": REC_DIR}
