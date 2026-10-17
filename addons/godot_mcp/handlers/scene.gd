@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"


func get_commands() -> Dictionary:
	return {
		"get_scene_tree": get_scene_tree,
		"create_scene": create_scene,
		"open_scene": open_scene,
		"save_scene": save_scene,
		"delete_scene": delete_scene,
		"play_scene": play_scene,
		"stop_scene": stop_scene,
		"instance_scene": instance_scene,
		"get_open_scenes": get_open_scenes,
	}


func _tree(n: Node, scene_root: Node, depth: int, max_depth: int, props: bool) -> Dictionary:
	var d = u.node_summary(n, props)
	d["path"] = u.rel(n, scene_root)
	if depth >= max_depth:
		if n.get_child_count() > 0:
			d["children"] = "%d more..." % n.get_child_count()
		return d
	var kids = []
	for c in n.get_children():
		if c.owner == scene_root or (c.owner == null and n == scene_root):
			kids.append(_tree(c, scene_root, depth + 1, max_depth, props))
	if kids.size() > 0:
		d["children"] = kids
	return d


func get_scene_tree(p: Dictionary):
	var max_depth = int(p.get("max_depth", 20))
	var props = bool(p.get("include_properties", false))
	if p.has("scene_path") and str(p.scene_path) != "":
		var path = res_path(p, "scene_path")
		if not ResourceLoader.exists(path):
			return err("Scene not found: %s" % path, "Use search_files with pattern \"*.tscn\".", null, "NOT_FOUND")
		var ps = load(path)
		if not ps is PackedScene:
			return err("%s is not a scene." % path)
		var inst = ps.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
		var t = _tree(inst, inst, 0, max_depth, props)
		inst.free()
		return {"scene": path, "tree": t}
	var r = u.root()
	if r == null:
		return u.no_scene()
	return {"scene": r.scene_file_path, "node_count": u.scene_nodes(r).size(), "tree": _tree(r, r, 0, max_depth, props)}


func create_scene(p: Dictionary):
	var e = need(p, ["path"])
	if e: return e
	var path = res_path(p)
	if not path.ends_with(".tscn") and not path.ends_with(".scn"):
		path += ".tscn"
	if FileAccess.file_exists(path) and not p.get("overwrite", false):
		return err("Scene already exists: %s" % path, "Open it with open_scene, or choose another path.", null, "ALREADY_EXISTS")
	var root_type = str(p.get("root_type", "Node2D"))
	var n = u.create_node(root_type)
	if u.is_error(n):
		return n
	var default_name = path.get_file().get_basename().to_pascal_case()
	n.name = str(p.get("root_name", default_name))
	var ps = PackedScene.new()
	ps.pack(n)
	u.ensure_dir_for(path)
	var se = ResourceSaver.save(ps, path)
	n.free()
	if se != OK:
		return err("Could not save scene (error %d)." % se)
	u.update_file(path)
	if p.get("open", true):
		EditorInterface.open_scene_from_path(path)
	return {"created": path, "root_type": root_type, "opened": p.get("open", true)}


func open_scene(p: Dictionary):
	var path = res_path(p)
	if not ResourceLoader.exists(path):
		return err("Scene not found: %s" % path, "Use search_files with pattern \"*.tscn\".", null, "NOT_FOUND")
	EditorInterface.open_scene_from_path(path)
	await plugin.get_tree().process_frame
	var r = u.root()
	if r == null or r.scene_file_path != path:
		# The editor refuses to open scenes with broken dependencies (it shows a "Fix Dependencies" dialog instead).
		var missing = []
		for d in ResourceLoader.get_dependencies(path):
			var dp = d.get_slice("::", 2) if d.contains("::") else d
			if dp != "" and not ResourceLoader.exists(dp) and not FileAccess.file_exists(dp):
				missing.append(dp)
		if missing.size() > 0:
			return err("Scene %s did not open: %d missing dependenc%s." % [path, missing.size(), "y" if missing.size() == 1 else "ies"],
				"Restore the files, or point the scene to other files with replace_resource_references, then retry.", {"missing_dependencies": missing}, "OPEN_FAILED")
		return err("Scene %s did not open." % path, "Check get_editor_errors for load errors.", null, "OPEN_FAILED")
	return {"opened": path, "root": str(r.name), "root_type": r.get_class()}


func save_scene(p: Dictionary):
	var r = u.root()
	if r == null:
		return u.no_scene()
	if p.has("path") and str(p.path) != "":
		var path = res_path(p)
		u.ensure_dir_for(path)
		EditorInterface.save_scene_as(path)
		return {"saved": path}
	if r.scene_file_path == "":
		return err("Scene has never been saved.", "Pass path to save it, e.g. res://scenes/level.tscn.")
	var se = EditorInterface.save_scene()
	if se != OK:
		return err("Save failed (error %d)." % se)
	return {"saved": r.scene_file_path}


func delete_scene(p: Dictionary):
	var path = res_path(p)
	if not FileAccess.file_exists(path):
		return err("File not found: %s" % path, "", null, "NOT_FOUND")
	if not (path.ends_with(".tscn") or path.ends_with(".scn")):
		return err("Not a scene file: %s" % path, "Use move_file or the filesystem for other files.")
	var refs = []
	for f in u.list_files("res://", ["tscn", "tres", "gd", "godot"]):
		if f == path:
			continue
		var txt = u.read_text(f)
		if txt != null and str(txt).contains(path):
			refs.append(f)
	var r = u.root()
	if r and r.scene_file_path == path and EditorInterface.has_method("close_scene"):
		EditorInterface.call("close_scene")
	var de = DirAccess.remove_absolute(path)
	if de != OK:
		return err("Delete failed (error %d)." % de)
	for side in [path + ".uid", path + ".import"]:
		if FileAccess.file_exists(side):
			DirAccess.remove_absolute(side)
	u.rescan()
	var out = {"deleted": path}
	if refs.size() > 0:
		out["warning"] = "These files referenced the deleted scene and may now be broken"
		out["referenced_by"] = refs
	return out


func play_scene(p: Dictionary):
	var mode = str(p.get("mode", "current"))
	# A game that is still running (or still closing) keeps its bridge open for a moment: wait for a new one.
	var old_peer = server.runtime_peer
	var fresh = func(): return server.is_runtime_connected() and server.runtime_peer != old_peer
	match mode:
		"main":
			if str(ProjectSettings.get_setting("application/run/main_scene", "")) == "":
				return err("No main scene set.", "Set one with set_project_setting key application/run/main_scene, or use mode=current.")
			EditorInterface.play_main_scene()
		"custom":
			var path = res_path(p)
			if not ResourceLoader.exists(path):
				return err("Scene not found: %s" % path, "", null, "NOT_FOUND")
			EditorInterface.play_custom_scene(path)
		_:
			var r = u.root()
			if r == null:
				return u.no_scene()
			if r.scene_file_path == "":
				return err("Current scene is unsaved.", "save_scene with a path first.")
			EditorInterface.play_current_scene()
	# wait for the runtime bridge (best effort)
	var t0 = Time.get_ticks_msec()
	while not fresh.call() and Time.get_ticks_msec() - t0 < 8000:
		await plugin.get_tree().process_frame
		if plugin.dap and plugin.dap.paused:
			return {"playing": true, "mode": mode, "runtime_connected": false, "paused_in_debugger": true,
				"reason": plugin.dap.stop_reason, "note": "The game stopped in the debugger before the runtime bridge connected. Use debug_get_state / debug_control."}
		if Time.get_ticks_msec() - t0 > 3000 and not EditorInterface.is_playing_scene():
			return err("The game failed to launch.", "Check the Output/Debugger panel for errors (missing main scene, script errors, or no display available).", null, "LAUNCH_FAILED")
	var connected = fresh.call()
	return {"playing": EditorInterface.is_playing_scene(), "mode": mode, "runtime_connected": connected,
		"note": "" if connected else "Game launched but runtime bridge not connected yet; runtime_* tools will wait for it."}


func stop_scene(_p: Dictionary):
	var was = EditorInterface.is_playing_scene()
	EditorInterface.stop_playing_scene()
	# Wait for the game's bridge to drop, so a following play_scene/runtime_* call doesn't talk to the dying game.
	var t0 = Time.get_ticks_msec()
	while server.is_runtime_connected() and Time.get_ticks_msec() - t0 < 3000:
		await plugin.get_tree().process_frame
	return {"stopped": was}


func instance_scene(p: Dictionary):
	var e = need(p, ["path"])
	if e: return e
	var path = res_path(p)
	if not ResourceLoader.exists(path):
		return err("Scene not found: %s" % path, "Use search_files with pattern \"*.tscn\".", null, "NOT_FOUND")
	var r = u.root()
	if r == null:
		return u.no_scene()
	if r.scene_file_path == path:
		return err("Can't instance a scene inside itself.")
	var ps = load(path)
	if not ps is PackedScene:
		return err("%s is not a PackedScene." % path)
	var parent = u.parent_or_error(p.get("parent", "."))
	if u.is_error(parent):
		return parent
	var inst = ps.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	if p.has("name") and str(p.name) != "":
		inst.name = str(p.name)
	var errors = u.apply_props_direct(inst, p.get("properties", {}))
	u.add_node_undoable(parent, inst, "Instance " + path.get_file())
	var out = {"instanced": path, "node": u.rel(inst)}
	if errors.size() > 0:
		out["property_errors"] = errors
	return out


func get_open_scenes(_p: Dictionary):
	var r = u.root()
	var open = []
	for s in EditorInterface.get_open_scenes():
		open.append(s)
	return {"open_scenes": open, "current": r.scene_file_path if r else null, "playing": EditorInterface.is_playing_scene()}
