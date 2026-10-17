@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"


func get_commands() -> Dictionary:
	return {
		"read_resource": read_resource,
		"edit_resource": edit_resource,
		"create_resource": create_resource,
		"list_autoloads": list_autoloads,
		"add_autoload": add_autoload,
		"remove_autoload": remove_autoload,
		"delete_resource": delete_resource,
		"reimport_files": reimport_files,
	}


func read_resource(p: Dictionary):
	var path = res_path(p)
	if not ResourceLoader.exists(path):
		return err("Resource not found: %s" % path, "Use search_files to locate it.", null, "NOT_FOUND")
	var res = load(path)
	if res == null:
		return err("Could not load %s." % path)
	var out = {"path": path, "type": res.get_class()}
	if res.get_script():
		out["script"] = res.get_script().resource_path
	if res is PackedScene:
		var st = res.get_state()
		var nodes = []
		for i in min(st.get_node_count(), 300):
			nodes.append({"path": str(st.get_node_path(i)), "type": str(st.get_node_type(i)), "instance": st.get_node_instance(i).resource_path if st.get_node_instance(i) else null})
		out["nodes"] = nodes
		out["connections"] = st.get_connection_count()
		return out
	if res is Script or res is Shader:
		out["note"] = "Use read_script / read_shader for source code."
	out["properties"] = u.props_of(res, "", bool(p.get("include_defaults", false)))
	var deps = []
	for d in ResourceLoader.get_dependencies(path):
		deps.append(d.get_slice("::", 2) if d.contains("::") else d)
	out["dependencies"] = deps
	return out


func edit_resource(p: Dictionary):
	var e = need(p, ["path", "properties"])
	if e: return e
	var path = res_path(p)
	if not ResourceLoader.exists(path):
		return err("Resource not found: %s" % path, "Create it with create_resource.", null, "NOT_FOUND")
	var ext = path.get_extension().to_lower()
	if ext in ["png", "jpg", "jpeg", "webp", "svg", "ogg", "wav", "mp3", "glb", "gltf", "fbx", "obj", "ttf", "otf"]:
		return err("%s is an imported asset; its import settings live in the .import file." % path, "Edit a .tres/.res resource, or change import options in the Import dock.")
	var res = load(path)
	var result = u.apply_props(res, p.properties, "Edit " + path.get_file())
	var se = ResourceSaver.save(res, path)
	result["path"] = path
	result["saved"] = se == OK
	return result


func create_resource(p: Dictionary):
	var e = need(p, ["path", "type"])
	if e: return e
	var path = res_path(p)
	if path.get_extension() == "":
		path += ".tres"
	if FileAccess.file_exists(path) and not p.get("overwrite", false):
		return err("File exists: %s" % path, "Pass overwrite=true or use edit_resource.", null, "ALREADY_EXISTS")
	var t = str(p.type)
	var res = null
	if ClassDB.class_exists(t):
		if not ClassDB.is_parent_class(t, "Resource"):
			return err("'%s' is not a Resource class." % t, "For nodes use add_node.", null, "INVALID_TYPE")
		if not ClassDB.can_instantiate(t):
			return err("'%s' is abstract." % t, "Pick a concrete subclass.", null, "INVALID_TYPE")
		res = ClassDB.instantiate(t)
	else:
		var scr = u.script_for_class(t)
		if scr == null:
			return err("Unknown resource type '%s'." % t, "Use a built-in Resource class (StandardMaterial3D, Gradient, Curve, LabelSettings...) or a class_name extending Resource.", null, "INVALID_TYPE")
		res = scr.new()
		if not res is Resource:
			return err("'%s' does not extend Resource." % t, "", null, "INVALID_TYPE")
	var errors = u.apply_props_direct(res, p.get("properties", {}))
	u.ensure_dir_for(path)
	var se = ResourceSaver.save(res, path)
	if se != OK:
		return err("Save failed (error %d)." % se)
	u.update_file(path)
	var out = {"created": path, "type": t}
	if errors.size() > 0: out["property_errors"] = errors
	return out


func list_autoloads(_p: Dictionary):
	var out = []
	for prop in ProjectSettings.get_property_list():
		var n = str(prop.name)
		if n.begins_with("autoload/"):
			var v = str(ProjectSettings.get_setting(n))
			out.append({"name": n.substr(9), "path": v.trim_prefix("*"), "singleton": v.begins_with("*")})
	return {"autoloads": out}


func add_autoload(p: Dictionary):
	var e = need(p, ["name", "path"])
	if e: return e
	var path = res_path(p)
	if not ResourceLoader.exists(path):
		return err("File not found: %s" % path, "Autoloads must be a .gd script or .tscn scene.", null, "NOT_FOUND")
	var name = str(p.name)
	if not name.is_valid_identifier():
		return err("'%s' is not a valid identifier." % name)
	if ClassDB.class_exists(name):
		return err("'%s' clashes with a built-in class name." % name)
	if ProjectSettings.has_setting("autoload/" + name):
		return err("Autoload '%s' already exists." % name, "Remove it first with remove_autoload.", null, "ALREADY_EXISTS")
	plugin.add_autoload_singleton(name, path)
	return {"added": name, "path": path, "note": "Available globally as '%s' in scripts (after the game restarts)." % name}


func remove_autoload(p: Dictionary):
	var e = need(p, ["name"])
	if e: return e
	var name = str(p.name)
	if not ProjectSettings.has_setting("autoload/" + name):
		return err("Autoload '%s' not found." % name, "", null, "NOT_FOUND")
	if name == "MCPRuntime":
		return err("MCPRuntime is required by the MCP runtime tools.", "Disable the plugin instead if you want to remove it.")
	plugin.remove_autoload_singleton(name)
	return {"removed": name}


const PROTECTED_PREFIXES = ["res://addons/godot_mcp/", "res://.godot/"]


func delete_resource(p: Dictionary):
	var e = need(p, ["path"])
	if e: return e
	var path = res_path(p)
	if DirAccess.dir_exists_absolute(path):
		return err("%s is a folder." % path, "delete_resource deletes single files; pass a file path.", null, "INVALID_ARGUMENT")
	if not FileAccess.file_exists(path):
		return err("File not found: %s" % path, "Use search_files to locate it.", null, "NOT_FOUND")
	if path == "res://project.godot" or PROTECTED_PREFIXES.any(func(pre): return path.begins_with(pre)):
		return err("%s is protected." % path, "project.godot, .godot/ and the MCP addon can't be deleted with this tool.", null, "PROTECTED")
	var refs = u.find_references(path)
	var force = bool(p.get("force", false))
	if refs.count > 0 and not force:
		return err("%s is referenced by %d file(s)." % [path, refs.count],
			"Fix those references first (replace_resource_references, or move_file to rename), or pass force=true to delete anyway.",
			{"referenced_by": refs.referenced_by}, "HAS_REFERENCES")
	if path in Array(EditorInterface.get_open_scenes()):
		var r = u.root()
		if r == null or r.scene_file_path != path:
			return err("%s is open in another editor tab." % path, "Switch to it with open_scene and retry (it will be closed), or close the tab.", null, "IN_USE")
		EditorInterface.close_scene()
	var removed = []
	var trashed = true
	for f in [path, path + ".import", path + ".uid"]:
		if not FileAccess.file_exists(f):
			continue
		# Prefer the OS trash (recoverable); fall back to a hard delete where there is none (e.g. headless CI).
		if OS.move_to_trash(ProjectSettings.globalize_path(f)) != OK:
			trashed = false
			if DirAccess.remove_absolute(f) != OK:
				return err("Could not delete %s." % f, "Check file permissions.", {"deleted_so_far": removed})
		removed.append(f)
	u.update_file(path)
	u.rescan()
	var out = {"deleted": path, "files": removed, "moved_to_trash": trashed}
	if refs.count > 0:
		out["warning"] = "Deleted with force=true: these files still reference it and may now be broken."
		out["referenced_by"] = refs.referenced_by
	return out


func _fs_busy(fs) -> bool:
	return fs.is_scanning() or (fs.has_method("is_importing") and fs.is_importing())


func _wait_fs_idle(fs, limit_ms: int) -> bool:
	var t0 = Time.get_ticks_msec()
	while _fs_busy(fs):
		if Time.get_ticks_msec() - t0 > limit_ms:
			return false
		await plugin.get_tree().process_frame
	return true


func reimport_files(p: Dictionary):
	var e = need(p, ["paths"])
	if e: return e
	var list = p.paths
	if typeof(list) == TYPE_STRING:
		list = [list]
	if typeof(list) != TYPE_ARRAY:
		return err("paths must be an array of res:// paths.", "", null, "INVALID_ARGUMENT")
	var valid = []
	var skipped = []
	for raw in list:
		var path = res_path({"path": raw})
		if not FileAccess.file_exists(path):
			skipped.append({"path": path, "reason": "not found"})
		elif not FileAccess.file_exists(path + ".import"):
			skipped.append({"path": path, "reason": "not an imported asset (no .import file)"})
		elif not path in valid:
			valid.append(path)
	if valid.is_empty():
		return err("Nothing to reimport.", "Pass imported assets (textures, audio, 3D models, fonts...) that have a .import file next to them.", {"skipped": skipped}, "NOT_FOUND")
	var fs = EditorInterface.get_resource_filesystem()
	var t0 = Time.get_ticks_msec()
	var idle = await _wait_fs_idle(fs, 120000)
	if not idle:
		return err("The editor is still scanning/importing after 2 min.", "Retry when the import finishes.", null, "BUSY")
	var mark = logs.mark()
	# One file per frame: reimport_files() blocks while it imports, so small batches keep the
	# WebSocket (and the server's heartbeat) alive during long reimports.
	for path in valid:
		fs.reimport_files(PackedStringArray([path]))
		await plugin.get_tree().process_frame
	await _wait_fs_idle(fs, 120000)
	var failed = valid.filter(func(f): return not ResourceLoader.exists(f))
	var out = {"reimported": valid, "count": valid.size(), "ms": Time.get_ticks_msec() - t0}
	if skipped.size() > 0: out["skipped"] = skipped
	if failed.size() > 0: out["failed"] = failed
	var errs = logs.errors_since(mark)
	if errs.size() > 0: out["errors"] = errs
	return out
