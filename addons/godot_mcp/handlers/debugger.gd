@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"
## Script debugger for games started from the editor, through the editor's Debug Adapter (core/dap_client.gd).

const MAX_CHILDREN := 30
const MAX_STEP_OUT := 200
const THREAD_ID := 1 # Godot reports a single "Main" thread
const OWN_CODE := "res://addons/godot_mcp/"
const MAX_OWN_STEPS := 100


func get_commands() -> Dictionary:
	return {
		"debug_set_breakpoints": debug_set_breakpoints,
		"debug_get_state": debug_get_state,
		"debug_control": debug_control,
		"debug_evaluate": debug_evaluate,
	}


func _dap():
	var d = plugin.dap
	if d == null or not d.is_connected_to_editor():
		return err("Not connected to the editor's debug adapter (port %d)." % (d.port if d else 6006),
			"It is started by the editor; check Editor Settings > Network > Debug Adapter (remote port) and that no firewall blocks localhost. The plugin retries every 5 s.", null, "DEBUGGER_UNAVAILABLE")
	return d


func _need_paused(d):
	if not EditorInterface.is_playing_scene():
		return err("The game is not running.", "Start it with play_scene; set breakpoints first with debug_set_breakpoints.", null, "GAME_NOT_RUNNING")
	if not d.paused:
		return err("The game is running, not paused in the debugger.", "Wait for a breakpoint with debug_control {\"action\":\"wait\"}, or pause it with {\"action\":\"pause\"}.", null, "NOT_PAUSED")
	return null


func _dap_err(r: Dictionary, what: String):
	var msg = str(r.get("message", ""))
	var body = r.get("body", {})
	if typeof(body) == TYPE_DICTIONARY and typeof(body.get("error")) == TYPE_DICTIONARY:
		msg = str(body.error.get("format", msg))
	return err("Debugger %s failed: %s" % [what, msg], "Check the game is still running and paused (debug_get_state).", null, "DEBUGGER_ERROR")


func _res(abs_path: String) -> String:
	var l = ProjectSettings.localize_path(abs_path.replace("\\", "/"))
	return l if l.begins_with("res://") else abs_path


func _code_line(path: String, line: int) -> String:
	var txt = u.read_text(path)
	if txt == null or line < 1:
		return ""
	var lines = str(txt).split("\n")
	return lines[line - 1].strip_edges() if line <= lines.size() else ""


func _stack(d) -> Array:
	var r = await d.request("stackTrace", {"threadId": THREAD_ID})
	if not r.get("success", false):
		return []
	var out = []
	for f in r.get("body", {}).get("stackFrames", []):
		var path = _res(str(f.get("source", {}).get("path", "")))
		var line = int(f.get("line", 0))
		out.append({"frame": int(f.get("id", out.size())), "function": str(f.get("name", "")), "file": path, "line": line, "code": _code_line(path, line)})
	return out


func _vars(d, ref: int, depth: int) -> Array:
	var r = await d.request("variables", {"variablesReference": ref})
	if not r.get("success", false):
		return []
	var out = []
	for v in r.get("body", {}).get("variables", []):
		var item = {"name": str(v.get("name", "")), "value": str(v.get("value", ""))}
		if v.has("type"):
			item["type"] = str(v.type)
		var child = int(v.get("variablesReference", 0))
		# "self" would expand into the whole object (members are listed in their own scope anyway).
		if child > 0 and depth > 0 and item.name != "self":
			var kids = await _vars(d, child, depth - 1)
			if kids.size() > MAX_CHILDREN:
				item["children_truncated"] = kids.size()
				kids = kids.slice(0, MAX_CHILDREN)
			item["children"] = kids
		out.append(item)
	return out


func _scopes(d, frame: int) -> Dictionary:
	var r = await d.request("scopes", {"frameId": frame})
	var out = {}
	if r.get("success", false):
		for s in r.get("body", {}).get("scopes", []):
			out[str(s.get("name", "")).to_lower()] = int(s.get("variablesReference", 0))
	return out


# ---------------------------------------------------------------- tools

func debug_set_breakpoints(p: Dictionary):
	var e = need(p, ["path"])
	if e: return e
	var d = _dap()
	if u.is_error(d): return d
	var path = res_path(p)
	if not FileAccess.file_exists(path):
		return err("Script not found: %s" % path, "Use list_scripts or search_files to find it.", null, "NOT_FOUND")
	if path.get_extension() != "gd":
		return err("Breakpoints work on GDScript files (.gd); got %s." % path.get_file(), "", null, "INVALID_ARGUMENT")
	var raw = p.get("lines", [])
	if typeof(raw) in [TYPE_INT, TYPE_FLOAT]:
		raw = [raw]
	if typeof(raw) != TYPE_ARRAY:
		return err("lines must be an array of line numbers.", "Example: {\"path\":\"res://player.gd\",\"lines\":[12, 30]}; [] clears the file.", null, "INVALID_ARGUMENT")
	var count = str(u.read_text(path)).split("\n").size()
	var lines = []
	for l in raw:
		var n = int(l)
		if n < 1 or n > count:
			return err("Line %d is outside %s (1-%d)." % [n, path.get_file(), count], "Use read_script with line_numbers=true to pick lines.", null, "INVALID_ARGUMENT")
		if not n in lines:
			lines.append(n)
	lines.sort()
	var bps = lines.map(func(n): return {"line": n})
	# Godot's adapter reads source.name/checksums unconditionally (engine "Bug: Dictionary::operator[]" errors without them).
	var source = {"name": path.get_file(), "path": ProjectSettings.globalize_path(path), "checksums": []}
	var r = await d.request("setBreakpoints", {"source": source, "breakpoints": bps})
	if not r.get("success", false):
		return _dap_err(r, "setBreakpoints")
	var result = []
	for b in r.get("body", {}).get("breakpoints", []):
		var ln = int(b.get("line", 0))
		result.append({"line": ln, "verified": bool(b.get("verified", false)), "code": _code_line(path, ln)})
	if lines.is_empty():
		d.breakpoints.erase(path)
	else:
		d.breakpoints[path] = lines
	return {"path": path, "breakpoints": result, "all_breakpoints": d.breakpoints,
		"note": "Breakpoints apply to games started from the editor (play_scene), including one already running."}


func debug_get_state(p: Dictionary):
	var d = _dap()
	if u.is_error(d): return d
	var out = {"playing": EditorInterface.is_playing_scene(), "paused": d.paused and EditorInterface.is_playing_scene(), "breakpoints": d.breakpoints}
	if not out.paused:
		out["hint"] = "Not paused. Set breakpoints (debug_set_breakpoints), run the game (play_scene) and wait (debug_control action=wait)." if not out.playing else "The game is running. debug_control action=wait waits for a breakpoint; action=pause breaks now."
		return out
	out["reason"] = d.stop_reason
	if d.stop_description != "" and d.stop_description != "Breakpoint":
		out["description"] = d.stop_description
	var stack = await _stack(d)
	out["stack"] = stack
	if stack.is_empty():
		return out
	var frame = clampi(int(p.get("frame", 0)), 0, stack.size() - 1)
	var depth = clampi(int(p.get("depth", 1)), 0, 3)
	var scopes = await _scopes(d, stack[frame].frame)
	out["frame"] = frame
	out["location"] = stack[frame]
	out["locals"] = await _vars(d, scopes.get("locals", 0), depth) if scopes.get("locals", 0) > 0 else []
	out["members"] = await _vars(d, scopes.get("members", 0), depth) if scopes.get("members", 0) > 0 else []
	if p.get("include_globals", false) and scopes.get("globals", 0) > 0:
		out["globals"] = await _vars(d, scopes.globals, 0)
	return out


func _location(d) -> Dictionary:
	var stack = await _stack(d)
	if stack.is_empty():
		return {"paused": d.paused, "reason": d.stop_reason, "note": "Paused outside GDScript code (engine idle): no stack. Use continue, or set a breakpoint and wait."}
	var out = {"paused": true, "reason": d.stop_reason, "location": stack[0], "stack_depth": stack.size()}
	if d.stop_description != "" and d.stop_description != "Breakpoint":
		out["description"] = d.stop_description
	return out


## One step (`command` = "next"/"stepIn"), then keep stepping over while the top frame is the MCP addon's own
## code: e.g. print() in user code calls the runtime's Logger, and the debugger would stop inside it.
## Returns false if the game kept running instead of stopping again.
func _step(d, command: String, timeout: int) -> bool:
	var mark = d.stop_count
	var r = await d.request(command, {"threadId": THREAD_ID})
	if not r.get("success", false) or not await d.wait_stopped(mark, timeout):
		return false
	for i in MAX_OWN_STEPS:
		var st = await _stack(d)
		if st.is_empty() or not str(st[0].file).begins_with(OWN_CODE):
			return true
		mark = d.stop_count
		await d.request("next", {"threadId": THREAD_ID})
		if not await d.wait_stopped(mark, timeout):
			return false
	return true


func debug_control(p: Dictionary):
	var e = need(p, ["action"])
	if e: return e
	var d = _dap()
	if u.is_error(d): return d
	var action = str(p.action)
	var timeout = clampi(int(p.get("timeout_ms", 10000 if action == "wait" else 5000)), 100, 110000)
	var before = d.stop_count
	match action:
		"wait":
			if d.paused and EditorInterface.is_playing_scene():
				return await _location(d)
			if not EditorInterface.is_playing_scene():
				return err("The game is not running.", "Start it with play_scene, then wait.", null, "GAME_NOT_RUNNING")
			if not await d.wait_stopped(before, timeout):
				return {"paused": false, "playing": EditorInterface.is_playing_scene(), "waited_ms": timeout, "note": "No breakpoint was hit in time."}
			return await _location(d)
		"pause":
			if not EditorInterface.is_playing_scene():
				return err("The game is not running.", "Start it with play_scene.", null, "GAME_NOT_RUNNING")
			if d.paused:
				return await _location(d)
			var r = await d.request("pause", {"threadId": THREAD_ID})
			if not r.get("success", false): return _dap_err(r, "pause")
			await d.wait_stopped(before, timeout)
			return await _location(d)
		"continue":
			var pe = _need_paused(d)
			if pe: return pe
			var r = await d.request("continue", {"threadId": THREAD_ID})
			if not r.get("success", false): return _dap_err(r, "continue")
			d.paused = false
			return {"paused": false, "playing": true, "note": "Resumed. debug_control action=wait waits for the next breakpoint."}
		"next", "step_in":
			var pe = _need_paused(d)
			if pe: return pe
			if not await _step(d, "next" if action == "next" else "stepIn", timeout):
				return {"paused": false, "playing": EditorInterface.is_playing_scene(), "note": "The game kept running (the step left the paused code path)."}
			return await _location(d)
		"step_out":
			# The adapter has no stepOut: step over until the stack gets shorter.
			var pe = _need_paused(d)
			if pe: return pe
			var depth0 = (await _stack(d)).size()
			for i in MAX_STEP_OUT:
				if not await _step(d, "next", timeout):
					return {"paused": false, "playing": EditorInterface.is_playing_scene(), "note": "The game kept running after leaving the function."}
				var st = await _stack(d)
				if st.size() < depth0:
					var out = await _location(d)
					out["steps"] = i + 1
					return out
			var out2 = await _location(d)
			out2["note"] = "Still inside the function after %d steps." % MAX_STEP_OUT
			return out2
	return err("Unknown action '%s'." % action, "Use continue, next, step_in, step_out, pause or wait.", null, "INVALID_ARGUMENT")


func debug_evaluate(p: Dictionary):
	var e = need(p, ["expression"])
	if e: return e
	var d = _dap()
	if u.is_error(d): return d
	var pe = _need_paused(d)
	if pe: return pe
	var stack = await _stack(d)
	var frame = clampi(int(p.get("frame", 0)), 0, max(0, stack.size() - 1))
	var r = await d.request("evaluate", {"expression": str(p.expression), "frameId": stack[frame].frame if stack.size() > 0 else 0, "context": "hover"})
	if not r.get("success", false):
		return _dap_err(r, "evaluate")
	var out = {"expression": str(p.expression), "result": str(r.get("body", {}).get("result", "")), "frame": frame}
	var ref = int(r.get("body", {}).get("variablesReference", 0))
	if ref > 0:
		out["children"] = await _vars(d, ref, 0)
	return out
