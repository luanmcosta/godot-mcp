@tool
extends RefCounted
## Value codec shared by the editor plugin and the game runtime (no editor-only APIs here).
## Smart type parsing (JSON -> Variant) and serialization (Variant -> JSON).

var _ctor_re := RegEx.new()
var _num_list_re := RegEx.new()

const CTOR_TYPES := "Vector2i?|Vector3i?|Vector4i?|Color|Rect2i?|Transform2D|Transform3D|Basis|Quaternion|Plane|AABB|Projection|NodePath|StringName|Packed(?:Vector2|Vector3|Vector4|Color|Float32|Float64|Int32|Int64|String|Byte)Array|Array|Dictionary"
const VECTOR_TYPES := [TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_VECTOR3, TYPE_VECTOR3I, TYPE_VECTOR4, TYPE_VECTOR4I, TYPE_COLOR, TYPE_RECT2, TYPE_RECT2I, TYPE_QUATERNION]


func _init() -> void:
	_ctor_re.compile("^\\s*(" + CTOR_TYPES + ")\\s*\\(")
	_num_list_re.compile("^\\s*\\(?\\s*-?[\\d.]+(\\s*,\\s*-?[\\d.]+){1,3}\\s*\\)?\\s*$")


## How nodes are referenced in JSON output. Overridden by the editor utils.
func node_ref(n: Node) -> String:
	return str(n.get_path()) if n.is_inside_tree() else str(n.name)


# ================================================================ errors

static func error(message: String, suggestion: String = "", details = null, code: String = "COMMAND_FAILED") -> Dictionary:
	var e := {"code": code, "message": message}
	if suggestion != "":
		e["suggestion"] = suggestion
	if details != null:
		e["details"] = details
	return {"__error": e}


static func is_error(v) -> bool:
	return typeof(v) == TYPE_DICTIONARY and v.has("__error")


# ================================================================ transport

static var _ctrl_re: RegEx
static var _ansi_re: RegEx


## JSON.stringify leaves control characters other than \b \f \n \r \t unescaped (e.g. ESC from ANSI
## colored log lines), which is invalid JSON for strict parsers like Node's JSON.parse.
static func json_text(data) -> String:
	var s := JSON.stringify(data)
	if _ctrl_re == null:
		_ctrl_re = RegEx.create_from_string("[\\x00-\\x1f]")
	var matches := _ctrl_re.search_all(s)
	if matches.is_empty():
		return s
	var out := PackedStringArray()
	var last := 0
	for m in matches:
		out.append(s.substr(last, m.get_start() - last))
		out.append("\\u%04x" % s.unicode_at(m.get_start()))
		last = m.get_end()
	out.append(s.substr(last))
	return "".join(out)


## Remove ANSI color/style escape sequences (Godot 4.5+ colors its progress output).
static func strip_ansi(text: String) -> String:
	if _ansi_re == null:
		_ansi_re = RegEx.create_from_string("\\x1b\\[[0-9;?]*[ -/]*[@-~]")
	return _ansi_re.sub(text, "", true)


func script_for_class(class_name_or_path: String) -> Script:
	if class_name_or_path.begins_with("res://") and ResourceLoader.exists(class_name_or_path):
		return load(class_name_or_path) as Script
	for g in ProjectSettings.get_global_class_list():
		if str(g["class"]) == class_name_or_path:
			return load(g["path"]) as Script
	return null


# ================================================================ properties

func prop_info(obj: Object, prop: String) -> Dictionary:
	var base_prop := prop.split(":")[0]
	for p in obj.get_property_list():
		if p.name == base_prop:
			if prop.contains(":"):
				var v = obj.get_indexed(NodePath(prop))
				return {"name": prop, "type": typeof(v), "class_name": "", "hint": 0, "hint_string": ""}
			return p
	return {}


func similar_props(obj: Object, prop: String) -> Array:
	var out := []
	for p in obj.get_property_list():
		if p.usage & PROPERTY_USAGE_EDITOR and (str(p.name).similarity(prop) > 0.55 or str(p.name).contains(prop)):
			out.append(p.name)
	return out.slice(0, 8)


## Parse a raw JSON value against a property, returning value or error dict.
func parse_for_property(obj: Object, prop: String, raw):
	var info := prop_info(obj, prop)
	if info.is_empty():
		if obj.has_method("get") and obj.get(prop) == null and not (prop in obj):
			return error("'%s' has no property '%s'." % [obj.get_class(), prop], "Similar: %s. Use get_node_properties to list properties." % ", ".join(similar_props(obj, prop)), null, "UNKNOWN_PROPERTY")
	var t: int = info.get("type", TYPE_NIL)
	var v = parse_value(raw, t, str(info.get("class_name", "")), int(info.get("hint", 0)), str(info.get("hint_string", "")))
	return v


## Smart type parsing.
##   "Vector2(100, 200)" / "Color(1,0,0)" / "Rect2(0,0,10,10)" -> str_to_var
##   "#ff0000" / "red" -> Color      [1,2] / {"x":1,"y":2} / "1, 2" -> vectors
##   "res://x.png" -> loaded resource   "BoxShape3D" -> new resource
##   {"type":"BoxShape3D","size":"Vector3(1,1,1)"} -> resource with props
##   enum names ("CENTER") resolved via property hint
func parse_value(v, target_type: int = TYPE_NIL, class_hint: String = "", hint: int = 0, hint_string: String = ""):
	match typeof(v):
		TYPE_STRING:
			return _parse_string(str(v), target_type, class_hint, hint, hint_string)
		TYPE_ARRAY:
			return _parse_array(v, target_type)
		TYPE_DICTIONARY:
			return _parse_dict(v, target_type, class_hint)
		TYPE_INT, TYPE_FLOAT:
			match target_type:
				TYPE_INT: return int(v)
				TYPE_FLOAT: return float(v)
				TYPE_BOOL: return v != 0
				TYPE_STRING: return str(v)
				TYPE_VECTOR2: return Vector2(v, v)
				TYPE_VECTOR3: return Vector3(v, v, v)
				TYPE_VECTOR2I: return Vector2i(int(v), int(v))
				TYPE_VECTOR3I: return Vector3i(int(v), int(v), int(v))
			return v
	return v


func _parse_string(s: String, t: int, class_hint: String, hint: int, hint_string: String):
	var st := s.strip_edges()
	if t == TYPE_STRING:
		return s
	if t == TYPE_STRING_NAME:
		return StringName(s)
	if t == TYPE_NODE_PATH:
		return NodePath(s)
	if _ctor_re.search(st) != null:
		var r = str_to_var(st)
		if r == null and st.begins_with("Color"):
			r = _color_ctor(st)
		if r != null:
			return _coerce(r, t)
	if t == TYPE_COLOR or (t == TYPE_NIL and st.begins_with("#")):
		if st.begins_with("#") and Color.html_is_valid(st.substr(1)):
			return Color.html(st)
		if Color.html_is_valid(st):
			return Color.html(st)
		var named := Color.from_string(st, Color(0, 0, 0, -1))
		if named.a >= 0:
			return named
	if (st.begins_with("res://") or st.begins_with("uid://") or st.begins_with("user://")) and (t == TYPE_OBJECT or t == TYPE_NIL):
		if ResourceLoader.exists(st):
			return load(st)
		if t == TYPE_OBJECT:
			return error("Resource not found: %s" % st, "Check the path with search_files.", null, "RESOURCE_NOT_FOUND")
	if t == TYPE_OBJECT:
		if st == "" or st == "null" or st == "none":
			return null
		var base := class_hint if class_hint != "" else "Resource"
		if ClassDB.class_exists(st) and ClassDB.can_instantiate(st) and ClassDB.is_parent_class(st, "Resource"):
			return ClassDB.instantiate(st)
		var scr = script_for_class(st)
		if scr != null:
			return scr.new()
		return error("Can't convert '%s' to %s." % [st, base], "Pass a res:// path, a resource class name (e.g. '%s') or {\"type\":..., props}." % base, null, "TYPE_MISMATCH")
	if t in VECTOR_TYPES and _num_list_re.search(st) != null:
		var nums := []
		for part in st.replace("(", "").replace(")", "").split(","):
			nums.append(part.strip_edges().to_float())
		var vec = _vec_from(nums, t)
		if vec != null:
			return vec
	match t:
		TYPE_BOOL:
			return st.to_lower() in ["true", "1", "yes", "on"]
		TYPE_INT:
			if st.is_valid_int():
				return st.to_int()
			if hint == PROPERTY_HINT_ENUM or hint == PROPERTY_HINT_FLAGS:
				var idx = _enum_value(st, hint_string)
				if idx != null:
					return idx
			return error("Expected an integer, got '%s'." % s, "Valid values: %s" % hint_string if hint_string != "" else "", null, "TYPE_MISMATCH")
		TYPE_FLOAT:
			if st.is_valid_float():
				return st.to_float()
			return error("Expected a number, got '%s'." % s, "", null, "TYPE_MISMATCH")
	if t == TYPE_NIL:
		if st == "true":
			return true
		if st == "false":
			return false
		if st == "null":
			return null
	return s


## "Color(r, g, b)": str_to_var only accepts the 4-component form (it returns null for 3).
func _color_ctor(st: String):
	var parts := st.substr(st.find("(") + 1).trim_suffix(")").split(",")
	if parts.size() != 3 and parts.size() != 4:
		return null
	var c := []
	for part in parts:
		if not part.strip_edges().is_valid_float():
			return null
		c.append(part.strip_edges().to_float())
	return Color(c[0], c[1], c[2], c[3] if c.size() == 4 else 1.0)


func _enum_value(name: String, hint_string: String):
	var i := 0
	var key := name.to_lower().replace("_", " ").strip_edges()
	for entry in hint_string.split(","):
		var parts := entry.split(":")
		var label := parts[0].strip_edges()
		var val := i if parts.size() < 2 else parts[1].to_int()
		if label.to_lower().replace("_", " ") == key:
			return val
		i += 1
	return null


func _parse_array(a: Array, t: int):
	var all_num := a.size() > 0
	for x in a:
		if typeof(x) != TYPE_INT and typeof(x) != TYPE_FLOAT:
			all_num = false
	if all_num and t in VECTOR_TYPES:
		var v = _vec_from(a, t)
		if v != null:
			return v
	if all_num and t == TYPE_NIL and a.size() in [2, 3]:
		return a # keep plain arrays when type unknown
	match t:
		TYPE_PACKED_VECTOR2_ARRAY:
			var out := PackedVector2Array()
			for x in a:
				out.append(parse_value(x, TYPE_VECTOR2))
			return out
		TYPE_PACKED_VECTOR3_ARRAY:
			var out3 := PackedVector3Array()
			for x in a:
				out3.append(parse_value(x, TYPE_VECTOR3))
			return out3
		TYPE_PACKED_COLOR_ARRAY:
			var oc := PackedColorArray()
			for x in a:
				oc.append(parse_value(x, TYPE_COLOR))
			return oc
		TYPE_PACKED_FLOAT32_ARRAY:
			return PackedFloat32Array(a)
		TYPE_PACKED_INT32_ARRAY:
			return PackedInt32Array(a)
		TYPE_PACKED_STRING_ARRAY:
			return PackedStringArray(a)
	var res := []
	for x in a:
		res.append(parse_value(x))
	return res


func _parse_dict(d: Dictionary, t: int, class_hint: String):
	if t in VECTOR_TYPES or t == TYPE_NIL:
		if d.has("x") and d.has("y"):
			var nums := [d.x, d.y]
			if d.has("z"):
				nums.append(d.z)
			if d.has("w"):
				nums.append(d.w)
			var tt := t
			if tt == TYPE_NIL:
				tt = [TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4][nums.size() - 2]
			var v = _vec_from(nums, tt)
			if v != null:
				return v
		if d.has("r") and d.has("g") and d.has("b"):
			return Color(d.r, d.g, d.b, d.get("a", 1.0))
	if d.has("type") and (t == TYPE_OBJECT or t == TYPE_NIL):
		var type_name := str(d.type)
		var res = null
		if ClassDB.class_exists(type_name) and ClassDB.can_instantiate(type_name):
			res = ClassDB.instantiate(type_name)
		else:
			var scr = script_for_class(type_name)
			if scr != null:
				res = scr.new()
		if res is Resource:
			for k in d:
				if k == "type":
					continue
				var pv = parse_for_property(res, str(k), d[k])
				if not is_error(pv):
					res.set(str(k), pv)
			return res
	var out := {}
	for k in d:
		out[k] = parse_value(d[k])
	return out


func _vec_from(n: Array, t: int):
	var c := n.size()
	match t:
		TYPE_VECTOR2: if c >= 2: return Vector2(n[0], n[1])
		TYPE_VECTOR2I: if c >= 2: return Vector2i(int(n[0]), int(n[1]))
		TYPE_VECTOR3: if c >= 3: return Vector3(n[0], n[1], n[2])
		TYPE_VECTOR3I: if c >= 3: return Vector3i(int(n[0]), int(n[1]), int(n[2]))
		TYPE_VECTOR4: if c >= 4: return Vector4(n[0], n[1], n[2], n[3])
		TYPE_VECTOR4I: if c >= 4: return Vector4i(int(n[0]), int(n[1]), int(n[2]), int(n[3]))
		TYPE_COLOR: if c >= 3: return Color(n[0], n[1], n[2], n[3] if c > 3 else 1.0)
		TYPE_RECT2: if c >= 4: return Rect2(n[0], n[1], n[2], n[3])
		TYPE_RECT2I: if c >= 4: return Rect2i(int(n[0]), int(n[1]), int(n[2]), int(n[3]))
		TYPE_QUATERNION: if c >= 4: return Quaternion(n[0], n[1], n[2], n[3])
	return null


func _coerce(v, t: int):
	if t == TYPE_NIL or typeof(v) == t:
		return v
	return type_convert(v, t)


# ================================================================ serialization

func to_json(v, depth: int = 0):
	if depth > 12:
		return "..."
	match typeof(v):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_STRING:
			return v
		TYPE_FLOAT:
			if is_nan(v) or is_inf(v):
				return str(v)
			return v
		TYPE_STRING_NAME, TYPE_NODE_PATH:
			return str(v)
		TYPE_DICTIONARY:
			var d := {}
			for k in v:
				d[str(k)] = to_json(v[k], depth + 1)
			return d
		TYPE_ARRAY:
			var a := []
			var arr: Array = v
			for i in min(arr.size(), 500):
				a.append(to_json(arr[i], depth + 1))
			if arr.size() > 500:
				a.append("... %d more" % (arr.size() - 500))
			return a
		TYPE_PACKED_BYTE_ARRAY:
			return "PackedByteArray(%d bytes)" % v.size()
		TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY:
			var pa := []
			for i in min(v.size(), 500):
				pa.append(v[i])
			return pa
		TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_COLOR_ARRAY:
			if v.size() > 200:
				return "%s(%d items)" % [type_string(typeof(v)), v.size()]
			return var_to_str(v)
		TYPE_OBJECT:
			if v == null or not is_instance_valid(v):
				return null
			if v is Node:
				return {"node": node_ref(v), "type": v.get_class()}
			if v is Resource:
				if v.resource_path != "" and not v.resource_path.contains("::"):
					return {"resource": v.resource_path, "type": v.get_class()}
				var info := {"type": v.get_class(), "embedded": true}
				if v.resource_name != "":
					info["name"] = v.resource_name
				return info
			return {"object": v.get_class()}
		TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID:
			return str(v)
	return var_to_str(v)


func props_of(obj: Object, filter: String = "", include_defaults: bool = false) -> Dictionary:
	var out := {}
	var defaults = null
	if not include_defaults and ClassDB.can_instantiate(obj.get_class()):
		defaults = ClassDB.instantiate(obj.get_class())
	for p in obj.get_property_list():
		if not (p.usage & PROPERTY_USAGE_EDITOR) and not (p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		if p.usage & PROPERTY_USAGE_GROUP or p.usage & PROPERTY_USAGE_CATEGORY or p.usage & PROPERTY_USAGE_SUBGROUP:
			continue
		var pname := str(p.name)
		if filter != "" and not pname.to_lower().contains(filter.to_lower()):
			continue
		var val = obj.get(pname)
		if defaults != null and not (p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE) and pname in defaults:
			var dv = defaults.get(pname)
			if typeof(dv) == typeof(val) and dv == val:
				continue
		out[pname] = to_json(val)
	if defaults is Node:
		defaults.free()
	return out


