@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"

const Capture = preload("res://addons/godot_mcp/core/capture.gd")

var current_screen = "2D"


func get_commands() -> Dictionary:
	if not plugin.main_screen_changed.is_connected(_on_screen):
		plugin.main_screen_changed.connect(_on_screen)
	return {
		"editor_screenshot": editor_screenshot,
		"screenshot_camera": screenshot_camera,
		"screenshot_node": screenshot_node,
		"get_editor_errors": get_editor_errors,
		"clear_editor_output": clear_editor_output,
		"execute_editor_script": execute_editor_script,
		"reload_scene": reload_scene,
		"reload_filesystem": reload_filesystem,
		"get_editor_state": get_editor_state,
		"select_nodes": select_nodes,
		"set_main_screen": set_main_screen,
	}


func _on_screen(name: String) -> void:
	current_screen = name


func _editor_viewport(which: String):
	match which:
		"2d":
			return EditorInterface.get_editor_viewport_2d()
		"3d":
			return EditorInterface.get_editor_viewport_3d(0)
	return EditorInterface.get_base_control().get_viewport()


func capture_editor_image(which: String):
	var vp = _editor_viewport(which)
	if vp == null:
		return null
	# A 2D/3D viewport is collapsed (2x2) while its main screen is hidden: show it for the capture, then switch back.
	var restore = ""
	if which in ["2d", "3d"] and vp is SubViewport and min(vp.size.x, vp.size.y) < 16:
		restore = current_screen
		EditorInterface.set_main_screen_editor(which.to_upper())
		for i in 3:
			await plugin.get_tree().process_frame
	# The editor only redraws on demand (low-processor mode): request a redraw and wait a couple of frames.
	EditorInterface.get_base_control().queue_redraw()
	await plugin.get_tree().process_frame
	await plugin.get_tree().process_frame
	var tex = vp.get_texture()
	var img = tex.get_image() if tex else null
	if restore != "" and restore != which.to_upper():
		EditorInterface.set_main_screen_editor(restore)
	return img


func editor_screenshot(p: Dictionary):
	if DisplayServer.get_name() == "headless":
		return err("The editor runs headless; nothing is rendered.", "Run the editor with a window to capture screenshots.", null, "NO_RENDERING")
	var which = str(p.get("viewport", "window"))
	var img = await capture_editor_image(which)
	if img == null or img.is_empty():
		return err("Could not capture the %s viewport." % which, "Switch to the matching main screen (set_main_screen) so the viewport is drawn.")
	var w = img.get_width()
	var h = img.get_height()
	return {"viewport": which, "width": w, "height": h, "image_base64": u.image_to_base64(img, int(p.get("max_width", 1280)))}


func _no_rendering():
	return err("The editor runs headless; nothing is rendered.", "Run the editor with a window to capture screenshots.", null, "NO_RENDERING")


func screenshot_camera(p: Dictionary):
	var e = need(p, ["node_path"])
	if e: return e
	var t = str(p.get("target", "auto"))
	if t == "runtime" or (t == "auto" and server.is_runtime_connected()):
		return await rt("camera_shot", p, 20000)
	if DisplayServer.get_name() == "headless":
		return _no_rendering()
	var cam = node(p.node_path, "Camera2D|Camera3D")
	if u.is_error(cam): return cam
	var def = Capture.project_viewport_size()
	var size = Capture.clamp_size(Vector2i(int(p.get("width", def.x)), int(p.get("height", def.y))))
	var img = await Capture.render_camera(plugin, cam, size, EditorInterface.get_base_control())
	if img == null or img.is_empty():
		return err("Could not render camera '%s'." % p.node_path, "Make sure the camera is inside the edited scene and the editor window is not minimized.")
	return {"target": "editor", "camera": u.rel(cam), "type": cam.get_class(), "width": size.x, "height": size.y,
		"image_base64": u.image_to_base64(img, int(p.get("max_width", 1280)))}


func screenshot_node(p: Dictionary):
	var e = need(p, ["node_path"])
	if e: return e
	if DisplayServer.get_name() == "headless":
		return _no_rendering()
	var n = node(p.node_path, "Node2D|Control|Node3D")
	if u.is_error(n): return n
	var size_param = p.get("size", 512)
	if typeof(size_param) != TYPE_INT and typeof(size_param) != TYPE_FLOAT:
		size_param = u.parse_value(size_param, TYPE_VECTOR2)
		if not size_param is Vector2:
			return err("Invalid size '%s'." % str(p.size), "Pass a number (longest side) or \"Vector2(w, h)\" / [w, h].", null, "INVALID_ARGUMENT")
	var bg = str(p.get("background", "transparent")).strip_edges()
	var color = null
	if bg != "" and bg.to_lower() != "transparent":
		color = u.parse_value(bg, TYPE_COLOR)
		if not color is Color:
			return err("Invalid background '%s'." % bg, "Use \"transparent\" or a color like \"#202020\", \"black\", \"Color(0,0,0,1)\".", null, "INVALID_ARGUMENT")
	var r = await Capture.render_node(plugin, n, size_param, max(0, int(p.get("padding", 16))), EditorInterface.get_base_control())
	if r == null or r.image == null or r.image.is_empty():
		return err("Could not render '%s'." % p.node_path, "Make sure the editor window is not minimized.")
	var img = r.image
	if color != null:
		img = Capture.over_color(img, color)
	return {"node": u.rel(n), "type": n.get_class(), "width": r.size.x, "height": r.size.y, "bounds": r.bounds,
		"background": bg if color == null else color, "image_base64": u.image_to_base64(img, 0)}


func get_editor_errors(p: Dictionary):
	var entries = logs.query(str(p.get("level", "all")), int(p.get("limit", 100)), float(p.get("since_seconds", 0)))
	var out = {"count": entries.size(), "entries": entries}
	if not logs.is_capturing_editor():
		out["note"] = "Godot < 4.5: only messages from the running game and MCP operations are captured. Editor-side script errors appear in the Output panel."
	return out


func clear_editor_output(_p: Dictionary):
	logs.clear()
	return {"cleared": true}


func _indent(code: String) -> String:
	var lines = code.replace("\r", "").split("\n")
	# Detect 4-space indentation and convert to tabs.
	var out = []
	for l in lines:
		var lead = 0
		while l.substr(lead * 4, 4) == "    ":
			lead += 1
		var line = "\t".repeat(lead) + l.substr(lead * 4)
		out.append("\t" + line)
	return "\n".join(out)


func execute_editor_script(p: Dictionary):
	var e = need(p, ["code"])
	if e: return e
	var code = str(p.code)
	var src = "@tool\nextends RefCounted\nvar plugin\nvar _output = []\nfunc out(v) -> void:\n\t_output.append(str(v))\n\nfunc run(editor, root):\n" + _indent(code) + "\n\treturn null\n"
	var gd = GDScript.new()
	gd.source_code = src
	var mark = logs.mark()
	var rc = gd.reload()
	if rc != OK:
		var msgs = logs.errors_since(mark)
		return err("Script failed to compile (%s)." % error_string(rc), "Code runs as the body of func run(editor, root). Use tabs or 4 spaces; 'return' a value; use out(x) to collect messages.", msgs if msgs.size() > 0 else null, "COMPILE_ERROR")
	var inst = gd.new()
	inst.plugin = plugin
	var result = await inst.run(EditorInterface, u.root())
	var out = {"result": u.to_json(result)}
	if inst._output.size() > 0:
		out["output"] = inst._output
	var errs = logs.errors_since(mark)
	if errs.size() > 0:
		out["errors"] = errs
	return out


func reload_scene(p: Dictionary):
	var path = res_path(p) if p.has("path") else ""
	if path == "":
		var r = u.root()
		if r == null:
			return u.no_scene()
		path = r.scene_file_path
	if not ResourceLoader.exists(path):
		return err("Scene not found: %s" % path, "", null, "NOT_FOUND")
	EditorInterface.reload_scene_from_path(path)
	return {"reloaded": path}


func reload_filesystem(_p: Dictionary):
	var fs = EditorInterface.get_resource_filesystem()
	fs.scan()
	var t0 = Time.get_ticks_msec()
	await plugin.get_tree().process_frame
	# New/changed assets are imported after the scan (queued a few frames later); until then ResourceLoader
	# can't load them. Done when the filesystem stayed idle for a while, not at the first idle frame.
	var idle = 0
	while idle < 15 and Time.get_ticks_msec() - t0 < 60000:
		await plugin.get_tree().process_frame
		idle = 0 if fs.is_scanning() or (fs.has_method("is_importing") and fs.is_importing()) else idle + 1
	return {"rescanned": true, "ms": Time.get_ticks_msec() - t0}


func get_editor_state(_p: Dictionary):
	var r = u.root()
	var sel = []
	for n in EditorInterface.get_selection().get_selected_nodes():
		sel.append(u.rel(n))
	var cur_script = EditorInterface.get_script_editor().get_current_script()
	return {
		"godot_version": Engine.get_version_info().string,
		"edited_scene": r.scene_file_path if r else null,
		"scene_root": {"name": str(r.name), "type": r.get_class()} if r else null,
		"selected_nodes": sel,
		"main_screen": current_screen,
		"open_scenes": Array(EditorInterface.get_open_scenes()),
		"current_script": cur_script.resource_path if cur_script else null,
		"playing": EditorInterface.is_playing_scene(),
		"playing_scene": EditorInterface.get_playing_scene(),
		"runtime_connected": server.is_runtime_connected(),
		"undo_history_available": true,
	}


func select_nodes(p: Dictionary):
	var sel = EditorInterface.get_selection()
	sel.clear()
	var done = []
	var missing = []
	for path in p.get("node_paths", []):
		var n = u.find(str(path))
		if n:
			sel.add_node(n)
			done.append(u.rel(n))
		else:
			missing.append(path)
	if done.size() > 0:
		EditorInterface.edit_node(u.find(done[0]))
	var out = {"selected": done}
	if missing.size() > 0:
		out["not_found"] = missing
	return out


func set_main_screen(p: Dictionary):
	var e = need(p, ["screen"])
	if e: return e
	EditorInterface.set_main_screen_editor(str(p.screen))
	current_screen = str(p.screen)
	return {"main_screen": current_screen}
