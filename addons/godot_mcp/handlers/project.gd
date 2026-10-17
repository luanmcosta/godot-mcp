@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"


func get_commands() -> Dictionary:
	return {
		"get_project_info": get_project_info,
		"get_filesystem_tree": get_filesystem_tree,
		"search_files": search_files,
		"get_project_settings": get_project_settings,
		"set_project_setting": set_project_setting,
		"uid_to_path": uid_to_path,
		"path_to_uid": path_to_uid,
	}


func get_project_info(_p: Dictionary):
	var autoloads = {}
	for prop in ProjectSettings.get_property_list():
		var n = str(prop.name)
		if n.begins_with("autoload/"):
			autoloads[n.substr(9)] = str(ProjectSettings.get_setting(n)).trim_prefix("*")
	var r = u.root()
	var plugins = []
	for p in ProjectSettings.get_setting("editor_plugins/enabled", PackedStringArray()):
		plugins.append(p)
	return {
		"name": ProjectSettings.get_setting("application/config/name", ""),
		"description": ProjectSettings.get_setting("application/config/description", ""),
		"godot_version": Engine.get_version_info().string,
		"project_path": ProjectSettings.globalize_path("res://"),
		"main_scene": ProjectSettings.get_setting("application/run/main_scene", ""),
		"renderer": ProjectSettings.get_setting("rendering/renderer/rendering_method", ""),
		"viewport_size": Vector2i(ProjectSettings.get_setting("display/window/size/viewport_width", 0), ProjectSettings.get_setting("display/window/size/viewport_height", 0)),
		"stretch_mode": ProjectSettings.get_setting("display/window/stretch/mode", ""),
		"physics_ticks": ProjectSettings.get_setting("physics/common/physics_ticks_per_second", 60),
		"autoloads": autoloads,
		"enabled_plugins": plugins,
		"edited_scene": r.scene_file_path if r else null,
		"game_running": EditorInterface.is_playing_scene(),
		"runtime_connected": server.is_runtime_connected(),
		"log_capture": "full" if logs.is_capturing_editor() else "runtime-only (Godot < 4.5)",
		"mcp_commands": plugin.commands.size(),
	}


func get_filesystem_tree(p: Dictionary):
	var path = res_path(p) if p.has("path") else "res://"
	var max_depth = int(p.get("max_depth", 4))
	var exts = []
	for e in p.get("extensions", []):
		exts.append(str(e).to_lower().trim_prefix("."))
	if not DirAccess.dir_exists_absolute(path):
		return err("Folder not found: %s" % path, "Use get_filesystem_tree without path to see the root.")
	var counter = [0]
	return {"root": path, "tree": _tree(path, 0, max_depth, exts, counter), "file_count": counter[0]}


func _tree(dir: String, depth: int, max_depth: int, exts: Array, counter: Array) -> Dictionary:
	var out = {"dirs": {}, "files": []}
	var da = DirAccess.open(dir)
	if da == null:
		return out
	for d in da.get_directories():
		if d.begins_with("."):
			continue
		if depth + 1 >= max_depth:
			out.dirs[d + "/"] = "..."
		else:
			out.dirs[d + "/"] = _tree(dir.path_join(d), depth + 1, max_depth, exts, counter)
	for f in da.get_files():
		if f.ends_with(".import") or f.ends_with(".uid"):
			continue
		if exts.is_empty() or f.get_extension().to_lower() in exts:
			out.files.append(f)
			counter[0] += 1
	if out.dirs.is_empty():
		out.erase("dirs")
	return out


func search_files(p: Dictionary):
	var path = res_path(p) if p.has("path") else "res://"
	var pattern = str(p.get("pattern", "*"))
	var content = str(p.get("content", ""))
	var max_results = int(p.get("max_results", 100))
	var out = []
	for f in u.list_files(path):
		if f.ends_with(".import") or f.ends_with(".uid"):
			continue
		if not u.glob_match(f.get_file(), pattern):
			continue
		if content != "":
			var ext = f.get_extension().to_lower()
			if ext in ["png", "jpg", "jpeg", "webp", "ogg", "wav", "mp3", "ttf", "otf", "glb", "fbx", "res", "scn", "exr", "hdr"]:
				continue
			var txt = u.read_text(f)
			if txt == null or not str(txt).contains(content):
				continue
		out.append(f)
		if out.size() >= max_results:
			break
	return {"count": out.size(), "files": out, "truncated": out.size() >= max_results}


func get_project_settings(p: Dictionary):
	var out = {}
	if p.has("keys"):
		for k in p.keys:
			out[str(k)] = ProjectSettings.get_setting(str(k)) if ProjectSettings.has_setting(str(k)) else "<not set>"
		return {"settings": out}
	var prefix = str(p.get("prefix", ""))
	if prefix == "":
		return err("Give a prefix (e.g. \"application\", \"display/window\", \"input\", \"rendering\", \"physics\") or keys.", "", null, "MISSING_ARGUMENT")
	for prop in ProjectSettings.get_property_list():
		var n = str(prop.name)
		if n.begins_with(prefix):
			out[n] = ProjectSettings.get_setting(n)
		if out.size() > 400:
			break
	return {"settings": out, "count": out.size()}


func set_project_setting(p: Dictionary):
	var e = need(p, ["key"])
	if e: return e
	var key = str(p.key)
	var t = TYPE_NIL
	if ProjectSettings.has_setting(key):
		t = typeof(ProjectSettings.get_setting(key))
	else:
		for prop in ProjectSettings.get_property_list():
			if prop.name == key:
				t = prop.type
	var v = u.parse_value(p.get("value"), t)
	if u.is_error(v):
		return v
	var old = ProjectSettings.get_setting(key) if ProjectSettings.has_setting(key) else null
	ProjectSettings.set_setting(key, v)
	var se = u.save_project_settings()
	if se != OK:
		return err("Setting changed but project.godot could not be saved (error %d)." % se)
	return {"key": key, "old": old, "new": ProjectSettings.get_setting(key), "note": "Some settings (window size, renderer) apply after restarting the game/editor."}


func uid_to_path(p: Dictionary):
	var e = need(p, ["uid"])
	if e: return e
	var id = ResourceUID.text_to_id(str(p.uid))
	if id == ResourceUID.INVALID_ID or not ResourceUID.has_id(id):
		return err("Unknown UID: %s" % p.uid, "UIDs look like uid://b3kd8x... Rescan with reload_filesystem if the file is new.", null, "NOT_FOUND")
	return {"uid": p.uid, "path": ResourceUID.get_id_path(id)}


func path_to_uid(p: Dictionary):
	var path = res_path(p)
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return err("File not found: %s" % path, "", null, "NOT_FOUND")
	var id = ResourceLoader.get_resource_uid(path)
	if id == ResourceUID.INVALID_ID:
		return err("No UID for %s." % path, "Only resources/scenes/scripts imported by Godot have UIDs. Try reload_filesystem.", null, "NOT_FOUND")
	return {"path": path, "uid": ResourceUID.id_to_text(id)}
