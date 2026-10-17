@tool
extends RefCounted
## Base class for command handlers. Subclasses return {command_name: Callable} from get_commands().

var plugin: EditorPlugin
var u # utils
var server # mcp_server
var logs # log_capture


func setup(p_plugin, p_utils, p_server, p_logs) -> void:
	plugin = p_plugin
	u = p_utils
	server = p_server
	logs = p_logs


func get_commands() -> Dictionary:
	return {}


func err(message: String, suggestion: String = "", details = null, code: String = "COMMAND_FAILED") -> Dictionary:
	return u.error(message, suggestion, details, code)


## Returns an error dict when any key is missing, else empty dict (falsy).
func need(p: Dictionary, keys: Array) -> Dictionary:
	var missing = []
	for k in keys:
		if not p.has(k) or p[k] == null or (typeof(p[k]) == TYPE_STRING and p[k] == ""):
			missing.append(k)
	if missing.is_empty():
		return {}
	return err("Missing argument(s): %s" % ", ".join(missing), "", null, "MISSING_ARGUMENT")


func node(path, cls: String = ""):
	return u.node_or_error(path, cls)


func res_path(p: Dictionary, key: String = "path") -> String:
	var path = str(p.get(key, "")).strip_edges()
	if path != "" and not path.contains("://"):
		path = "res://" + path.trim_prefix("/")
	return path


## Resolve "auto" target: runtime when the game is running and connected.
func use_runtime(p: Dictionary) -> bool:
	var t = str(p.get("target", "auto"))
	if t == "runtime":
		return true
	if t == "editor":
		return false
	return server.is_runtime_connected()


func rt(method: String, p: Dictionary, timeout_ms: int = 15000):
	return await server.runtime_call(method, p, timeout_ms)


func vec_dim(v) -> int:
	match typeof(v):
		TYPE_VECTOR3, TYPE_VECTOR3I:
			return 3
		TYPE_ARRAY:
			return 3 if v.size() >= 3 else 2
		TYPE_STRING:
			return 3 if str(v).begins_with("Vector3") or str(v).count(",") >= 2 else 2
	return 2


## Find or create a node of a type under parent (used by "add X" helpers).
func make_node(type_name: String, parent_path, name: String, props: Dictionary = {}, action: String = ""):
	var parent = u.parent_or_error(parent_path)
	if u.is_error(parent):
		return parent
	var n = u.create_node(type_name)
	if u.is_error(n):
		return n
	if name != "":
		n.name = name
	var errors: Dictionary = u.apply_props_direct(n, props)
	u.add_node_undoable(parent, n, action if action != "" else "Add " + type_name)
	if errors.size() > 0:
		n.set_meta("_mcp_errors", errors)
	return n


func created(n: Node, extra: Dictionary = {}) -> Dictionary:
	var d = {"created": u.rel(n), "type": n.get_class()}
	if n.has_meta("_mcp_errors"):
		d["property_errors"] = n.get_meta("_mcp_errors")
		n.remove_meta("_mcp_errors")
	d.merge(extra)
	return d


func shape_for(kind: String, size, dim3: bool, height = null, radius = null):
	kind = kind.to_lower()
	var sz = size
	if typeof(sz) == TYPE_STRING or typeof(sz) == TYPE_ARRAY or typeof(sz) == TYPE_DICTIONARY:
		sz = u.parse_value(sz, TYPE_VECTOR3 if dim3 else TYPE_VECTOR2)
		if typeof(sz) == TYPE_ARRAY and sz.size() == 1:
			sz = sz[0]
	var s: Resource
	if dim3:
		match kind:
			"box", "rectangle", "cube":
				s = BoxShape3D.new()
				if sz is Vector3: s.size = sz
				elif typeof(sz) in [TYPE_FLOAT, TYPE_INT]: s.size = Vector3.ONE * sz
			"sphere", "circle":
				s = SphereShape3D.new()
				if radius != null: s.radius = radius
				elif typeof(sz) in [TYPE_FLOAT, TYPE_INT]: s.radius = sz
				elif sz is Vector3: s.radius = sz.x
			"capsule":
				s = CapsuleShape3D.new()
				if radius != null: s.radius = radius
				if height != null: s.height = height
				if sz is Vector3: s.radius = sz.x; s.height = sz.y
			"cylinder":
				s = CylinderShape3D.new()
				if radius != null: s.radius = radius
				if height != null: s.height = height
				if sz is Vector3: s.radius = sz.x; s.height = sz.y
			"world_boundary", "plane":
				s = WorldBoundaryShape3D.new()
			"ray", "separation_ray":
				s = SeparationRayShape3D.new()
	else:
		match kind:
			"rectangle", "rect", "box":
				s = RectangleShape2D.new()
				if sz is Vector2: s.size = sz
				elif sz is Vector3: s.size = Vector2(sz.x, sz.y)
				elif typeof(sz) in [TYPE_FLOAT, TYPE_INT]: s.size = Vector2.ONE * sz
			"circle", "sphere":
				s = CircleShape2D.new()
				if radius != null: s.radius = radius
				elif typeof(sz) in [TYPE_FLOAT, TYPE_INT]: s.radius = sz
				elif sz is Vector2: s.radius = sz.x
			"capsule":
				s = CapsuleShape2D.new()
				if radius != null: s.radius = radius
				if height != null: s.height = height
				if sz is Vector2: s.radius = sz.x; s.height = sz.y
			"segment":
				s = SegmentShape2D.new()
				if sz is Vector2: s.b = sz
			"world_boundary", "plane":
				s = WorldBoundaryShape2D.new()
			"ray", "separation_ray":
				s = SeparationRayShape2D.new()
	return s
