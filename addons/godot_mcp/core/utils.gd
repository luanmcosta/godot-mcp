@tool
extends "res://addons/godot_mcp/core/codec.gd"
## Shared helpers: node lookup, smart type parsing, JSON serialization, UndoRedo wrappers, errors.

var plugin: EditorPlugin
func _init(p_plugin = null) -> void:
	super()
	plugin = p_plugin


func node_ref(n: Node) -> String:
	var r := root()
	if r and (n == r or r.is_ancestor_of(n)):
		return rel(n)
	return super(n)


func no_scene() -> Dictionary:
	return error("No scene is open in the editor.", "Open one with open_scene or create one with create_scene.", null, "NO_SCENE")


# ================================================================ scene / nodes

func root() -> Node:
	return EditorInterface.get_edited_scene_root()


func normalize_path(path: String) -> String:
	var r := root()
	path = path.strip_edges()
	if r == null:
		return path
	if path.begins_with("/root/"):
		var parts := path.substr(6).split("/", false)
		if parts.size() > 0 and parts[0] == r.name:
			parts.remove_at(0)
		path = "/".join(parts)
	if path == r.name:
		return "."
	if path.begins_with(str(r.name) + "/") and r.get_node_or_null(NodePath(path)) == null:
		path = path.substr(str(r.name).length() + 1)
	if path == "" or path == "/":
		return "."
	return path


func find(path: String) -> Node:
	var r := root()
	if r == null:
		return null
	path = normalize_path(path)
	if path == ".":
		return r
	return r.get_node_or_null(NodePath(path))


## Returns a Node or an error Dictionary.
func node_or_error(path, expected_class: String = ""):
	var r := root()
	if r == null:
		return no_scene()
	var n := find(str(path if path != null else "."))
	if n == null:
		return error("Node not found: '%s'." % path, "Paths are relative to the scene root '%s' ('.' = root). Similar nodes: %s" % [r.name, ", ".join(similar_nodes(str(path)))], null, "NODE_NOT_FOUND")
	if expected_class != "" and not n.is_class(expected_class):
		var ok := false
		for c in expected_class.split("|"):
			if n.is_class(c):
				ok = true
		if not ok:
			return error("Node '%s' is a %s, expected %s." % [path, n.get_class(), expected_class], "Pick a node of type %s (find_nodes_by_type can list them)." % expected_class, null, "WRONG_NODE_TYPE")
	return n


func similar_nodes(path: String, limit: int = 8) -> Array:
	var r := root()
	if r == null:
		return []
	var needle := path.get_file().to_lower()
	var scored := []
	for n in all_nodes(r):
		var nm := str(n.name).to_lower()
		var score := nm.similarity(needle)
		if nm.contains(needle) or needle.contains(nm):
			score += 0.5
		scored.append([score, rel(n)])
	scored.sort_custom(func(a, b): return a[0] > b[0])
	var out := []
	for i in min(limit, scored.size()):
		out.append(scored[i][1])
	return out


func all_nodes(from: Node, include_self: bool = true) -> Array:
	var out := []
	if include_self:
		out.append(from)
	for c in from.get_children():
		out.append_array(all_nodes(c, true))
	return out


## Scene-owned nodes only (skips internals of instanced sub-scenes).
func scene_nodes(from: Node, scene_root: Node = null) -> Array:
	if scene_root == null:
		scene_root = from
	var out := [from]
	for c in from.get_children():
		if c.owner == scene_root or c.owner == null and from == scene_root:
			out.append_array(scene_nodes(c, scene_root))
	return out


func rel(n: Node, base: Node = null) -> String:
	if base == null:
		base = root()
	if n == null:
		return ""
	if base == null or n == base:
		return "."
	if not base.is_ancestor_of(n):
		return str(n.get_path())
	return str(base.get_path_to(n))


func parent_or_error(path):
	return node_or_error(path if path != null and str(path) != "" else ".")


func create_node(type_name: String):
	if ClassDB.class_exists(type_name):
		if not ClassDB.is_parent_class(type_name, "Node"):
			return error("'%s' is not a Node class." % type_name, "Use create_resource for Resource classes.", null, "INVALID_TYPE")
		if not ClassDB.can_instantiate(type_name):
			return error("'%s' is abstract and can't be instantiated." % type_name, "Use a concrete subclass.", null, "INVALID_TYPE")
		return ClassDB.instantiate(type_name)
	var scr = script_for_class(type_name)
	if scr != null:
		var base := str(scr.get_instance_base_type())
		var n = ClassDB.instantiate(base)
		n.set_script(scr)
		return n
	var suggestions := []
	for c in ClassDB.get_inheriters_from_class("Node"):
		if str(c).to_lower().similarity(type_name.to_lower()) > 0.5:
			suggestions.append(c)
	return error("Unknown node type '%s'." % type_name, "Did you mean: %s?" % ", ".join(suggestions.slice(0, 6)) if suggestions.size() > 0 else "Use a built-in class name like Node2D, Sprite2D, CharacterBody3D, or a class_name.", null, "INVALID_TYPE")


func node_summary(n: Node, with_props: bool = false) -> Dictionary:
	var d := {"name": str(n.name), "type": n.get_class(), "path": rel(n)}
	var s = n.get_script()
	if s:
		d["script"] = s.resource_path
	if n.scene_file_path != "" and n != root():
		d["instance"] = n.scene_file_path
	if with_props:
		for p in ["position", "rotation_degrees", "scale", "size", "visible", "text"]:
			if p in n:
				d[p] = to_json(n.get(p))
		var groups := []
		for g in n.get_groups():
			if not str(g).begins_with("_"):
				groups.append(str(g))
		if groups.size() > 0:
			d["groups"] = groups
	return d


# ================================================================ undo / redo

func ur() -> EditorUndoRedoManager:
	return plugin.get_undo_redo()


func begin(action: String, context: Object = null) -> void:
	var ctx = context if context != null else root()
	ur().create_action("MCP: " + action, UndoRedo.MERGE_DISABLE, ctx)


func commit() -> void:
	ur().commit_action()


func set_owner_recursive(n: Node, scene_owner: Node) -> void:
	if n != scene_owner:
		n.owner = scene_owner
	if n != scene_owner and n.scene_file_path != "":
		return
	for c in n.get_children():
		set_owner_recursive(c, scene_owner)


func collect_owners(n: Node) -> Array:
	var out := [[n, n.owner]]
	for c in n.get_children():
		out.append_array(collect_owners(c))
	return out


func restore_owners(list: Array) -> void:
	for pair in list:
		if is_instance_valid(pair[0]) and pair[1] != null and is_instance_valid(pair[1]):
			pair[0].owner = pair[1]


func add_node_undoable(parent: Node, n: Node, action: String, index: int = -1) -> void:
	var r := root()
	begin(action)
	ur().add_do_method(parent, "add_child", n, true)
	if index >= 0:
		ur().add_do_method(parent, "move_child", n, index)
	ur().add_do_method(self, "set_owner_recursive", n, r)
	ur().add_do_reference(n)
	ur().add_undo_method(parent, "remove_child", n)
	commit()


func remove_node_undoable(n: Node, action: String) -> void:
	var parent := n.get_parent()
	var idx := n.get_index()
	var owners := collect_owners(n)
	begin(action)
	ur().add_do_method(parent, "remove_child", n)
	ur().add_undo_method(parent, "add_child", n, true)
	ur().add_undo_method(parent, "move_child", n, idx)
	ur().add_undo_method(self, "restore_owners", owners)
	ur().add_undo_reference(n)
	commit()


func reparent_undoable(n: Node, new_parent: Node, index: int, keep_global: bool, action: String) -> void:
	var old_parent := n.get_parent()
	var old_idx := n.get_index()
	var owners := collect_owners(n)
	var xf_prop := ""
	if n is Node2D or n is Node3D:
		xf_prop = "transform"
	elif n is Control:
		xf_prop = "position"
	var old_local = n.get(xf_prop) if xf_prop != "" else null
	var global = null
	if keep_global and xf_prop != "":
		global = n.get("global_transform") if xf_prop == "transform" else n.get("global_position")
	begin(action)
	if new_parent != old_parent:
		ur().add_do_method(old_parent, "remove_child", n)
		ur().add_do_method(new_parent, "add_child", n, true)
	if index >= 0:
		ur().add_do_method(new_parent, "move_child", n, index)
	ur().add_do_method(self, "restore_owners", owners)
	if global != null:
		ur().add_do_method(n, "set", "global_transform" if xf_prop == "transform" else "global_position", global)
	if new_parent != old_parent:
		ur().add_undo_method(new_parent, "remove_child", n)
		ur().add_undo_method(old_parent, "add_child", n, true)
	ur().add_undo_method(old_parent, "move_child", n, old_idx)
	ur().add_undo_method(self, "restore_owners", owners)
	if xf_prop != "":
		ur().add_undo_method(n, "set", xf_prop, old_local)
	commit()


## Set several (already-parsed) properties in one undo action.
func set_props_undoable(obj: Object, values: Dictionary, action: String) -> void:
	begin(action)
	for k in values:
		var path := NodePath(str(k))
		ur().add_do_method(obj, "set_indexed", path, values[k])
		ur().add_undo_method(obj, "set_indexed", path, obj.get_indexed(path))
	commit()


## Parse raw values for obj, then set them undoably. Returns {applied, errors}.
func apply_props(obj: Object, raw: Dictionary, action: String) -> Dictionary:
	var parsed := {}
	var errors := {}
	for k in raw:
		var v = parse_for_property(obj, str(k), raw[k])
		if is_error(v):
			errors[str(k)] = v["__error"]
		else:
			parsed[str(k)] = v
	if parsed.size() > 0:
		set_props_undoable(obj, parsed, action)
	var applied := {}
	for k in parsed:
		applied[k] = to_json(obj.get_indexed(NodePath(k)))
	var out := {"applied": applied}
	if errors.size() > 0:
		out["errors"] = errors
	return out


## Set properties directly (no undo) - for freshly created nodes before adding.
func apply_props_direct(obj: Object, raw: Dictionary) -> Dictionary:
	var errors := {}
	for k in raw:
		var v = parse_for_property(obj, str(k), raw[k])
		if is_error(v):
			errors[str(k)] = v["__error"].message
		else:
			obj.set_indexed(NodePath(str(k)), v)
	return errors


# ================================================================ files

func ensure_dir_for(path: String) -> void:
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)


func read_text(path: String):
	if not FileAccess.file_exists(path):
		return null
	return FileAccess.get_file_as_string(path)


func write_text(path: String, content: String) -> int:
	ensure_dir_for(path)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(content)
	f.close()
	return OK


func list_files(dir: String, exts: Array = [], recursive: bool = true, out: Array = [], skip_addons: bool = false) -> Array:
	var da := DirAccess.open(dir)
	if da == null:
		return out
	da.include_hidden = false
	da.list_dir_begin()
	var f := da.get_next()
	while f != "":
		if f.begins_with("."):
			f = da.get_next()
			continue
		var full := dir.path_join(f)
		if da.current_is_dir():
			if recursive and not (skip_addons and full == "res://addons"):
				list_files(full, exts, recursive, out, skip_addons)
		elif exts.is_empty() or f.get_extension().to_lower() in exts:
			out.append(full)
		f = da.get_next()
	return out


const TEXT_EXTS = ["tscn", "tres", "gd", "gdshader", "cfg", "godot", "cs", "gdshaderinc"]


## Text files that can hold resource references (scenes, resources, scripts, shaders, project.godot).
func text_files(root_path: String = "res://") -> Array:
	var files = list_files(root_path, TEXT_EXTS)
	if root_path == "res://" and not "res://project.godot" in files:
		files.append("res://project.godot")
	return files


func uid_of(path: String) -> String:
	var id = ResourceLoader.get_resource_uid(path)
	return ResourceUID.id_to_text(id) if id != ResourceUID.INVALID_ID else ""


## Reverse dependencies of `path`: files mentioning its path, its uid:// or (for scripts) its class_name.
func find_references(path: String, root_path: String = "res://") -> Dictionary:
	var uid = uid_of(path)
	var cls = ""
	if path.ends_with(".gd"):
		var txt0 = read_text(path)
		if txt0 != null:
			for l in str(txt0).split("\n").slice(0, 20):
				if l.begins_with("class_name "):
					cls = l.substr(11).strip_edges().get_slice(" ", 0)
	var cls_re = null
	if cls != "":
		cls_re = RegEx.create_from_string("\\b%s\\b" % cls)
	var refs = []
	for f in text_files(root_path):
		if f == path:
			continue
		var t = read_text(f)
		if t == null:
			continue
		var s = str(t)
		var how = []
		if s.contains(path): how.append("path")
		if uid != "" and s.contains(uid): how.append("uid")
		if cls_re and f.get_extension() in ["gd", "cs"] and cls_re.search(s): how.append("class_name")
		if how.size() > 0:
			refs.append({"file": f, "via": how})
	return {"path": path, "uid": uid, "class_name": cls, "referenced_by": refs, "count": refs.size()}


func rescan() -> void:
	var fs := EditorInterface.get_resource_filesystem()
	if fs and not fs.is_scanning():
		fs.scan()


func update_file(path: String) -> void:
	var fs := EditorInterface.get_resource_filesystem()
	if fs:
		fs.update_file(path)


func image_to_base64(img: Image, max_width: int = 1280) -> String:
	if img == null or img.is_empty():
		return ""
	if max_width > 0 and img.get_width() > max_width:
		img.resize(max_width, int(img.get_height() * float(max_width) / img.get_width()), Image.INTERPOLATE_BILINEAR)
	return Marshalls.raw_to_base64(img.save_png_to_buffer())


func save_project_settings() -> int:
	return ProjectSettings.save()


func glob_match(name: String, pattern: String) -> bool:
	if pattern == "" or pattern == "*":
		return true
	return name.to_lower().match(pattern.to_lower())


func layer_bits(values: Array, setting_prefix: String) -> int:
	var bits := 0
	for v in values:
		var n := -1
		if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
			n = int(v)
		elif str(v).is_valid_int():
			n = str(v).to_int()
		else:
			for i in range(1, 33):
				if str(ProjectSettings.get_setting("%s%d" % [setting_prefix, i], "")) == str(v):
					n = i
		if n >= 1 and n <= 32:
			bits |= 1 << (n - 1)
	return bits


func decode_bits(bits: int, setting_prefix: String) -> Array:
	var out := []
	for i in range(1, 33):
		if bits & (1 << (i - 1)):
			var nm := str(ProjectSettings.get_setting("%s%d" % [setting_prefix, i], ""))
			out.append({"layer": i, "name": nm} if nm != "" else {"layer": i})
	return out
