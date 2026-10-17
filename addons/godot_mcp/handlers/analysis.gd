@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"


func get_commands() -> Dictionary:
	return {
		"analyze_scene_complexity": analyze_scene_complexity,
		"analyze_signal_flow": analyze_signal_flow,
		"find_unused_resources": find_unused_resources,
		"analyze_project": analyze_project,
	}


## Returns [root, should_free] or error.
func _scene_root(p: Dictionary):
	if p.has("path") and str(p.path) != "":
		var path = res_path(p)
		var r = u.root()
		if r and r.scene_file_path == path:
			return [r, false]
		if not ResourceLoader.exists(path):
			return err("Scene not found: %s" % path, "", null, "NOT_FOUND")
		var ps = load(path)
		if not ps is PackedScene:
			return err("%s is not a scene." % path)
		return [ps.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE), true]
	var r2 = u.root()
	if r2 == null: return u.no_scene()
	return [r2, false]


func _depth(n: Node, d: int = 0) -> int:
	var m = d
	for c in n.get_children():
		m = max(m, _depth(c, d + 1))
	return m


func analyze_scene_complexity(p: Dictionary):
	var sr = _scene_root(p)
	if u.is_error(sr): return sr
	var root: Node = sr[0]
	var all = u.all_nodes(root)
	var by_type = {}
	var scripts = {}
	var instances = {}
	var shadow_lights = 0
	var lights = 0
	var bodies = 0
	var particles = 0
	var controls = 0
	var materials = 0
	var meshes = 0
	for n in all:
		by_type[n.get_class()] = by_type.get(n.get_class(), 0) + 1
		if n.get_script(): scripts[n.get_script().resource_path] = true
		if n != root and n.scene_file_path != "": instances[n.scene_file_path] = instances.get(n.scene_file_path, 0) + 1
		if n is Light3D or n is Light2D:
			lights += 1
			if (n is Light3D and n.shadow_enabled and not n is DirectionalLight3D) or (n is Light2D and n.shadow_enabled): shadow_lights += 1
		if n is PhysicsBody2D or n is PhysicsBody3D or n is Area2D or n is Area3D: bodies += 1
		if n is GPUParticles2D or n is GPUParticles3D or n is CPUParticles2D or n is CPUParticles3D: particles += n.amount
		if n is Control: controls += 1
		if n is CanvasItem and n.material: materials += 1
		if n is MeshInstance3D: meshes += 1
	var top = by_type.keys()
	top.sort_custom(func(a, b): return by_type[a] > by_type[b])
	var types = {}
	for t in top.slice(0, 15):
		types[t] = by_type[t]
	var depth = _depth(root)
	var flags = []
	if all.size() > 2000: flags.append("Very large scene (%d nodes): consider splitting into sub-scenes or using MultiMesh." % all.size())
	elif all.size() > 800: flags.append("Large scene (%d nodes)." % all.size())
	if depth > 15: flags.append("Deep hierarchy (depth %d): transforms propagate through every level." % depth)
	if shadow_lights > 8: flags.append("%d shadow-casting omni/spot lights: shadows are expensive; disable on minor lights." % shadow_lights)
	if particles > 10000: flags.append("%d total particles: high GPU cost on low-end devices." % particles)
	if bodies > 500: flags.append("%d physics objects: consider pooling or simplifying collisions." % bodies)
	if meshes > 300 and not by_type.has("MultiMeshInstance3D"): flags.append("%d MeshInstance3D nodes: repeated meshes could use MultiMeshInstance3D." % meshes)
	if controls > 400: flags.append("%d Control nodes: big UIs benefit from virtualization (ItemList/Tree) or splitting." % controls)
	var score = int(all.size() * 0.05 + depth * 2 + shadow_lights * 5 + particles * 0.002 + bodies * 0.05)
	var out = {"scene": root.scene_file_path, "total_nodes": all.size(), "max_depth": depth, "nodes_by_type": types, "unique_scripts": scripts.size(),
		"instanced_scenes": instances, "lights": lights, "shadow_lights": shadow_lights, "physics_objects": bodies, "total_particles": particles,
		"controls": controls, "canvas_items_with_material": materials, "mesh_instances": meshes, "complexity_score": score,
		"rating": "low" if score < 50 else ("medium" if score < 150 else "high"), "flags": flags}
	if sr[1]: root.free()
	return out


func _script_methods(scr: Script) -> Array:
	var out = []
	if scr == null:
		return out
	for m in scr.get_script_method_list():
		out.append(str(m.name))
	return out


func analyze_signal_flow(p: Dictionary):
	var sr = _scene_root(p)
	if u.is_error(sr): return sr
	var root: Node = sr[0]
	var include_inherited = bool(p.get("include_inherited", false))
	var conns = []
	var missing = []
	var used_handlers = {}
	var nodes = u.all_nodes(root) if include_inherited else u.scene_nodes(root)
	for n in nodes:
		for s in n.get_signal_list():
			for c in n.get_signal_connection_list(s.name):
				if not (c.flags & CONNECT_PERSIST):
					continue
				var target = c.callable.get_object()
				if not target is Node:
					continue
				var m = str(c.callable.get_method())
				var entry = {"from": u.rel(n, root), "signal": str(s.name), "to": u.rel(target, root), "method": m}
				conns.append(entry)
				var scr = target.get_script()
				if not target.has_method(m) and not (scr and m in _script_methods(scr)):
					missing.append(entry)
				used_handlers[u.rel(target, root) + "::" + m] = true
	# Handlers named _on_* that are never connected from this scene (and not connected in code)
	var orphans = []
	for n in nodes:
		var scr = n.get_script()
		if scr == null or scr.resource_path == "":
			continue
		var src = str(u.read_text(scr.resource_path))
		for m in _script_methods(scr):
			if m.begins_with("_on_") and not used_handlers.has(u.rel(n, root) + "::" + m):
				if not src.contains("." + m) and not src.contains("(" + m) and not src.contains(" " + m + ")"):
					orphans.append({"node": u.rel(n, root), "method": m, "script": scr.resource_path})
	var out = {"scene": root.scene_file_path, "connection_count": conns.size(), "connections": conns, "missing_target_methods": missing,
		"possibly_unconnected_handlers": orphans}
	if sr[1]: root.free()
	return out


const DEFAULT_ASSET_EXTS = ["png", "jpg", "jpeg", "webp", "svg", "bmp", "tga", "exr", "hdr", "ogg", "wav", "mp3", "ttf", "otf", "woff", "woff2", "tres", "res", "tscn", "gd", "gdshader", "glb", "gltf", "fbx", "obj", "material", "mesh"]


func find_unused_resources(p: Dictionary):
	var exts = p.get("extensions", DEFAULT_ASSET_EXTS)
	var path = res_path(p) if p.has("path") else "res://"
	var candidates = u.list_files(path, exts, true, [], true)
	var referenced = {}
	var path_re = RegEx.new()
	path_re.compile("(res://[^\"'\\s\\)\\]]+)")
	var uid_re = RegEx.new()
	uid_re.compile("(uid://[a-z0-9]+)")
	var class_names = {}
	for g in ProjectSettings.get_global_class_list():
		class_names[str(g["class"])] = str(g.path)
	var text_files = u.list_files("res://", ["tscn", "tres", "gd", "gdshader", "gdshaderinc", "cs", "cfg"], true, [], false)
	text_files.append("res://project.godot")
	var corpus = ""
	for f in text_files:
		var t = u.read_text(f)
		if t == null:
			continue
		var s = str(t)
		for m in path_re.search_all(s):
			var ref = m.get_string(1)
			if ref != f:
				referenced[ref] = true
		for m in uid_re.search_all(s):
			var id = ResourceUID.text_to_id(m.get_string(1))
			if ResourceUID.has_id(id):
				var rp = ResourceUID.get_id_path(id)
				if rp != f:
					referenced[rp] = true
		if f.ends_with(".gd") or f.ends_with(".cs"):
			corpus += s
	for cname in class_names:
		var re = RegEx.new()
		re.compile("\\b%s\\b" % cname)
		var hits = re.search_all(corpus)
		if hits.size() > 1:
			referenced[class_names[cname]] = true
	var keep = [str(ProjectSettings.get_setting("application/run/main_scene", "")), str(ProjectSettings.get_setting("application/config/icon", "")),
		str(ProjectSettings.get_setting("audio/buses/default_bus_layout", "res://default_bus_layout.tres"))]
	var unused = []
	var total_size = 0
	for f in candidates:
		if referenced.has(f) or f in keep or f.begins_with("res://addons/") or f.begins_with("res://tests/"):
			continue
		var size = FileAccess.get_file_as_bytes(f).size() if FileAccess.file_exists(f) else 0
		total_size += size
		unused.append({"file": f, "kb": snappedf(size / 1024.0, 0.1)})
	unused.sort_custom(func(a, b): return a.kb > b.kb)
	return {"unused": unused, "count": unused.size(), "total_kb": snappedf(total_size / 1024.0, 0.1), "scanned": candidates.size(),
		"note": "Heuristic: files loaded via dynamically built paths (e.g. load(\"res://levels/%s.tscn\" % n)) can't be detected. Review before deleting."}


func analyze_project(_p: Dictionary):
	var files = u.list_files("res://", [], true, [], false)
	var by_ext = {}
	var sizes = {}
	var total = 0
	var script_lines = 0
	var scripts = 0
	var scene_nodes = []
	var missing = []
	var path_re = RegEx.new()
	path_re.compile("path=\"(res://[^\"]+)\"")
	for f in files:
		if f.ends_with(".import") or f.ends_with(".uid"):
			continue
		var ext = f.get_extension().to_lower()
		var fa = FileAccess.open(f, FileAccess.READ)
		var sz = fa.get_length() if fa else 0
		by_ext[ext] = by_ext.get(ext, 0) + 1
		sizes[ext] = sizes.get(ext, 0) + sz
		total += sz
		if ext in ["gd", "cs"] and not f.begins_with("res://addons/"):
			scripts += 1
			script_lines += str(u.read_text(f)).count("\n") + 1
		if ext == "tscn" or ext == "tres":
			var t = str(u.read_text(f))
			if ext == "tscn":
				scene_nodes.append({"scene": f, "nodes": t.count("\n[node ")})
			for m in path_re.search_all(t):
				var ref = m.get_string(1)
				if not FileAccess.file_exists(ref) and not ResourceLoader.exists(ref):
					missing.append({"file": f, "missing": ref})
	scene_nodes.sort_custom(func(a, b): return a.nodes > b.nodes)
	var size_mb = {}
	for k in sizes:
		size_mb[k] = snappedf(sizes[k] / 1048576.0, 0.01)
	var autoloads = []
	for prop in ProjectSettings.get_property_list():
		if str(prop.name).begins_with("autoload/"):
			autoloads.append(str(prop.name).substr(9))
	return {"files_by_type": by_ext, "size_mb_by_type": size_mb, "total_mb": snappedf(total / 1048576.0, 0.01), "scripts": scripts,
		"script_lines": script_lines, "scenes": scene_nodes.size(), "largest_scenes": scene_nodes.slice(0, 10), "autoloads": autoloads,
		"missing_dependencies": missing.slice(0, 50), "missing_count": missing.size(), "main_scene": ProjectSettings.get_setting("application/run/main_scene", ""),
		"godot_version": Engine.get_version_info().string}
