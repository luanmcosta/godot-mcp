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
