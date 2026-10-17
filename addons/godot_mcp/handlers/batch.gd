@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"

const TEXT_EXTS = ["tscn", "tres", "gd", "gdshader", "cfg", "godot", "cs", "gdshaderinc"]


func get_commands() -> Dictionary:
	return {
		"find_nodes_by_type": find_nodes_by_type,
		"find_nodes_by_script": find_nodes_by_script,
		"batch_set_property": batch_set_property,
		"replace_resource_references": replace_resource_references,
		"get_dependencies": get_dependencies,
		"find_references": find_references,
		"move_file": move_file,
		"change_node_type": change_node_type,
	}


func _type_matches(node_type: String, script_res, wanted: String, exact: bool) -> bool:
	if node_type == wanted:
		return true
	if script_res is Script:
		var s = script_res
		while s:
			if s.get_global_name() == wanted:
				return true
			s = s.get_base_script()
	if exact or node_type == "":
		return false
	return ClassDB.class_exists(node_type) and ClassDB.class_exists(wanted) and ClassDB.is_parent_class(node_type, wanted)


func _scene_files(p: Dictionary) -> Array:
	var path = res_path(p) if p.has("path") and str(p.path) != "" else "res://"
	return u.list_files(path, ["tscn"], true, [], true)


func _state_node_script(st: SceneState, i: int):
	for k in st.get_node_property_count(i):
		if st.get_node_property_name(i, k) == "script":
			return st.get_node_property_value(i, k)
	return null


func find_nodes_by_type(p: Dictionary):
	var e = need(p, ["type"])
	if e: return e
	var wanted = str(p.type)
	var exact = bool(p.get("exact", false))
	if not p.get("all_scenes", false):
		var r = u.root()
		if r == null: return u.no_scene()
		var out = []
		for n in u.scene_nodes(r):
			if _type_matches(n.get_class(), n.get_script(), wanted, exact):
				out.append({"path": u.rel(n), "type": n.get_class(), "name": str(n.name)})
		return {"scene": r.scene_file_path, "count": out.size(), "nodes": out}
	var results = {}
	var total = 0
	for f in _scene_files(p):
		var ps = load(f)
		if not ps is PackedScene:
			continue
		var st = ps.get_state()
		var hits = []
		for i in st.get_node_count():
			var t = str(st.get_node_type(i))
			if _type_matches(t, _state_node_script(st, i), wanted, exact):
				hits.append({"path": str(st.get_node_path(i)).trim_prefix("./"), "type": t})
		if hits.size() > 0:
			results[f] = hits
			total += hits.size()
	return {"count": total, "scenes": results, "note": "Nodes inside instanced sub-scenes are reported in their own scene file."}


func find_nodes_by_script(p: Dictionary):
	var sp = res_path(p, "script_path") if p.has("script_path") else ""
	var pattern = str(p.get("name_pattern", ""))
	if sp == "" and pattern == "":
		return err("Pass script_path or name_pattern.", "", null, "MISSING_ARGUMENT")
	var results = {}
	var total = 0
	var files = _scene_files(p) if p.get("all_scenes", true) else ([u.root().scene_file_path] if u.root() else [])
	for f in files:
		var ps = load(f)
		if not ps is PackedScene:
			continue
		var st = ps.get_state()
		var hits = []
		for i in st.get_node_count():
			var scr = _state_node_script(st, i)
			var name_ok = pattern == "" or u.glob_match(str(st.get_node_name(i)), pattern)
			var script_ok = sp == "" or (scr is Script and scr.resource_path == sp)
			if name_ok and script_ok:
				hits.append({"path": str(st.get_node_path(i)).trim_prefix("./"), "type": str(st.get_node_type(i)), "script": scr.resource_path if scr is Script else null})
		if hits.size() > 0:
			results[f] = hits
			total += hits.size()
	return {"count": total, "scenes": results}


func _filter(n: Node, p: Dictionary) -> bool:
	if p.has("type") and str(p.type) != "" and not _type_matches(n.get_class(), n.get_script(), str(p.type), false):
		return false
	if p.has("group") and str(p.group) != "" and not n.is_in_group(str(p.group)):
		return false
	if p.has("name_pattern") and str(p.name_pattern) != "" and not u.glob_match(str(n.name), str(p.name_pattern)):
		return false
	return true


func batch_set_property(p: Dictionary):
	var e = need(p, ["property"])
	if e: return e
	if not p.has("value"):
		return err("Missing value.", "", null, "MISSING_ARGUMENT")
	if not (p.has("type") or p.has("group") or p.has("name_pattern") or p.has("node_paths")):
		return err("Pass at least one filter: type, group, name_pattern or node_paths.", "This prevents accidental changes to every node.", null, "MISSING_ARGUMENT")
	var prop = str(p.property)
	var dry = bool(p.get("dry_run", false))
	if not p.get("all_scenes", false):
		var r = u.root()
		if r == null: return u.no_scene()
		var targets = []
		if p.has("node_paths"):
			for np in p.node_paths:
				var n = u.find(str(np))
				if n: targets.append(n)
		else:
			for n in u.scene_nodes(r):
				if _filter(n, p):
					targets.append(n)
		var changed = []
		var errors = {}
		var parsed = {}
		for n in targets:
			if not prop.split(":")[0] in n:
				continue
			var v = u.parse_for_property(n, prop, p.value)
			if u.is_error(v):
				errors[u.rel(n)] = v["__error"].message
				continue
			parsed[n] = v
			changed.append(u.rel(n))
		if not dry and parsed.size() > 0:
			u.begin("Batch set %s on %d nodes" % [prop, parsed.size()])
			for n in parsed:
				u.ur().add_do_method(n, "set_indexed", NodePath(prop), parsed[n])
				u.ur().add_undo_method(n, "set_indexed", NodePath(prop), n.get_indexed(NodePath(prop)))
			u.commit()
		var out = {"scene": r.scene_file_path, "changed": changed, "count": changed.size(), "dry_run": dry}
		if errors.size() > 0: out["errors"] = errors
		return out
	# Across scene files
	var open_path = u.root().scene_file_path if u.root() else ""
	var report = {}
	var total = 0
	for f in _scene_files(p):
		if f == open_path:
			continue # handled below with undo
		var ps = load(f)
		if not ps is PackedScene:
			continue
		var inst = ps.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
		var hits = []
		for n in u.scene_nodes(inst):
			if _filter(n, p) and prop.split(":")[0] in n:
				var v = u.parse_for_property(n, prop, p.value)
				if not u.is_error(v):
					if not dry:
						n.set_indexed(NodePath(prop), v)
					hits.append(str(inst.get_path_to(n)))
		if hits.size() > 0:
			if not dry:
				var np2 = PackedScene.new()
				np2.pack(inst)
				ResourceSaver.save(np2, f)
			report[f] = hits
			total += hits.size()
		inst.free()
	if open_path != "":
		var q = p.duplicate()
		q["all_scenes"] = false
		var r2 = batch_set_property(q)
		if not u.is_error(r2) and r2.count > 0:
			report[open_path + " (open, undoable)"] = r2.changed
			total += r2.count
	if not dry:
		u.rescan()
	return {"count": total, "scenes": report, "dry_run": dry}


func _text_files(root_path: String) -> Array:
	var files = u.list_files(root_path, TEXT_EXTS)
	if root_path == "res://" and not "res://project.godot" in files:
		files.append("res://project.godot")
	return files


func _uid_of(path: String) -> String:
	var id = ResourceLoader.get_resource_uid(path)
	return ResourceUID.id_to_text(id) if id != ResourceUID.INVALID_ID else ""


func _rewrite_refs(old_path: String, new_path: String, root_path: String, dry: bool) -> Dictionary:
	var new_uid = _uid_of(new_path)
	var old_uid = _uid_of(old_path)
	var changed = {}
	var uid_re = RegEx.new()
	uid_re.compile("uid=\"uid://[a-z0-9]+\"")
	for f in _text_files(root_path):
		var txt = u.read_text(f)
		if txt == null:
			continue
		var s = str(txt)
		if not s.contains(old_path) and (old_uid == "" or not s.contains(old_uid)):
			continue
		var lines = s.split("\n")
		var count = 0
		for i in lines.size():
			var l = lines[i]
			var hit = l.contains("\"" + old_path + "\"") or (old_uid != "" and l.contains(old_uid))
			if not hit and l.contains(old_path):
				hit = true
			if not hit:
				continue
			var nl = l.replace(old_path, new_path)
			if l.begins_with("[ext_resource") and nl.contains(new_path):
				nl = uid_re.sub(nl, ("uid=\"%s\"" % new_uid) if new_uid != "" else "", true)
			elif old_uid != "" and new_uid != "":
				nl = nl.replace(old_uid, new_uid)
			if nl != l:
				lines[i] = nl
				count += 1
		if count > 0:
			changed[f] = count
			if not dry:
				u.write_text(f, "\n".join(lines))
	return changed


func _reload_open(changed: Dictionary) -> void:
	for f in changed:
		if f.ends_with(".tscn") and f in Array(EditorInterface.get_open_scenes()):
			EditorInterface.reload_scene_from_path(f)


func replace_resource_references(p: Dictionary):
	var e = need(p, ["old_path", "new_path"])
	if e: return e
	var old_path = res_path(p, "old_path")
	var new_path = res_path(p, "new_path")
	if not ResourceLoader.exists(new_path) and not FileAccess.file_exists(new_path):
		return err("New path doesn't exist: %s" % new_path, "Create/move the file first, or use move_file which does both.", null, "NOT_FOUND")
	var root_path = res_path(p) if p.has("path") and str(p.path) != "" else "res://"
	var dry = bool(p.get("dry_run", false))
	var changed = _rewrite_refs(old_path, new_path, root_path, dry)
	if not dry:
		u.rescan()
		_reload_open(changed)
	return {"old": old_path, "new": new_path, "files_changed": changed, "count": changed.size(), "dry_run": dry}


func _deps(path: String) -> Array:
	var out = []
	for d in ResourceLoader.get_dependencies(path):
		var s = str(d)
		var parts = s.split("::")
		var pth = parts[parts.size() - 1]
		if pth.begins_with("uid://"):
			var id = ResourceUID.text_to_id(pth)
			if ResourceUID.has_id(id):
				pth = ResourceUID.get_id_path(id)
		out.append(pth)
	return out


func get_dependencies(p: Dictionary):
	var path = res_path(p)
	if not FileAccess.file_exists(path):
		return err("File not found: %s" % path, "", null, "NOT_FOUND")
	if not p.get("recursive", false):
		var direct = _deps(path)
		var missing = direct.filter(func(d): return not FileAccess.file_exists(d) and not ResourceLoader.exists(d))
		return {"path": path, "dependencies": direct, "missing": missing}
	var seen = {}
	var queue = [path]
	var missing2 = []
	while queue.size() > 0 and seen.size() < 2000:
		var cur = queue.pop_front()
		for d in _deps(cur):
			if seen.has(d):
				continue
			seen[d] = cur
			if not FileAccess.file_exists(d) and not ResourceLoader.exists(d):
				missing2.append(d)
			else:
				queue.append(d)
	return {"path": path, "dependencies": seen.keys(), "count": seen.size(), "missing": missing2}


func find_references(p: Dictionary):
	var path = res_path(p)
	var uid = _uid_of(path)
	var root_path = res_path(p, "search_path") if p.has("search_path") else "res://"
	var cls = ""
	if path.ends_with(".gd"):
		var txt0 = u.read_text(path)
		if txt0 != null:
			for l in str(txt0).split("\n").slice(0, 20):
				if l.begins_with("class_name "):
					cls = l.substr(11).strip_edges().get_slice(" ", 0)
	var refs = []
	for f in _text_files(root_path):
		if f == path:
			continue
		var t = u.read_text(f)
		if t == null:
			continue
		var s = str(t)
		var how = []
		if s.contains(path): how.append("path")
		if uid != "" and s.contains(uid): how.append("uid")
		if cls != "" and f.get_extension() in ["gd", "cs"]:
			var re = RegEx.new()
			re.compile("\\b%s\\b" % cls)
			if re.search(s): how.append("class_name")
		if how.size() > 0:
			refs.append({"file": f, "via": how})
	return {"path": path, "uid": uid, "class_name": cls, "referenced_by": refs, "count": refs.size()}


func move_file(p: Dictionary):
	var e = need(p, ["from", "to"])
	if e: return e
	var src = res_path(p, "from")
	var dst = res_path(p, "to")
	if not FileAccess.file_exists(src):
		return err("File not found: %s" % src, "", null, "NOT_FOUND")
	if FileAccess.file_exists(dst):
		return err("Destination exists: %s" % dst, "", null, "ALREADY_EXISTS")
	if dst.get_extension() == "":
		dst = dst.path_join(src.get_file())
	var open_scene_was = u.root().scene_file_path if u.root() else ""
	u.ensure_dir_for(dst)
	var re = DirAccess.rename_absolute(src, dst)
	if re != OK:
		return err("Move failed (error %d)." % re)
	var moved = [dst]
	for side in [".import", ".uid"]:
		if FileAccess.file_exists(src + side):
			DirAccess.rename_absolute(src + side, dst + side)
			moved.append(dst + side)
	var changed = {}
	if p.get("update_references", true):
		changed = _rewrite_refs(src, dst, "res://", false)
	var fs = EditorInterface.get_resource_filesystem()
	fs.scan()
	var t0 = Time.get_ticks_msec()
	await plugin.get_tree().process_frame
	while fs.is_scanning() and Time.get_ticks_msec() - t0 < 20000:
		await plugin.get_tree().process_frame
	_reload_open(changed)
	if open_scene_was == src:
		EditorInterface.open_scene_from_path(dst)
	return {"moved": src, "to": dst, "files": moved, "references_updated": changed}


# ---------------------------------------------------------------- change type

func swap_nodes(a: Node, b: Node, scene_root: Node) -> void:
	var parent = a.get_parent()
	var idx = a.get_index()
	var nm = a.name
	# move outgoing persistent connections
	for s in a.get_signal_list():
		for c in a.get_signal_connection_list(s.name):
			if c.flags & CONNECT_PERSIST and b.has_signal(s.name):
				a.disconnect(s.name, c.callable)
				if not b.is_connected(s.name, c.callable):
					b.connect(s.name, c.callable, c.flags)
	# incoming connections targeting a
	for n in u.all_nodes(scene_root):
		if n == a:
			continue
		for s in n.get_signal_list():
			for c in n.get_signal_connection_list(s.name):
				if c.callable.get_object() == a and c.flags & CONNECT_PERSIST:
					var m = c.callable.get_method()
					n.disconnect(s.name, c.callable)
					n.connect(s.name, Callable(b, m), c.flags)
	var kids = a.get_children()
	var owners = []
	for k in kids:
		owners.append_array(u.collect_owners(k))
	for k in kids:
		a.remove_child(k)
	parent.remove_child(a)
	b.name = nm
	parent.add_child(b, true)
	parent.move_child(b, idx)
	b.owner = scene_root
	for k in kids:
		b.add_child(k, true)
	u.restore_owners(owners)


func change_node_type(p: Dictionary):
	var e = need(p, ["node_path", "new_type"])
	if e: return e
	var old = node(p.node_path)
	if u.is_error(old): return old
	var r = u.root()
	if old == r:
		return err("Changing the scene root's type isn't supported via MCP.", "Use the editor's Scene dock > right-click root > Change Type, or create_scene with the new root type and move children.")
	var nn = u.create_node(str(p.new_type))
	if u.is_error(nn): return nn
	var copied = []
	var skipped = []
	for prop in old.get_property_list():
		var pn = str(prop.name)
		if not (prop.usage & PROPERTY_USAGE_STORAGE) or pn in ["script", "owner", "name", "unique_name_in_owner"]:
			continue
		if pn in nn:
			var v = old.get(pn)
			if typeof(nn.get(pn)) == typeof(v) or nn.get(pn) == null:
				nn.set(pn, v)
				copied.append(pn)
			else:
				skipped.append(pn)
	var scr = old.get_script()
	if scr and nn.is_class(str(scr.get_instance_base_type())):
		nn.set_script(scr)
	elif scr:
		skipped.append("script (extends %s)" % scr.get_instance_base_type())
	for g in old.get_groups():
		if not str(g).begins_with("_"):
			nn.add_to_group(g, true)
	u.begin("Change type of %s to %s" % [old.name, p.new_type])
	u.ur().add_do_method(self, "swap_nodes", old, nn, r)
	u.ur().add_undo_method(self, "swap_nodes", nn, old, r)
	u.ur().add_do_reference(nn)
	u.ur().add_undo_reference(old)
	u.commit()
	return {"node": u.rel(nn), "old_type": old.get_class(), "new_type": nn.get_class(), "copied_properties": copied.size(), "skipped": skipped}
