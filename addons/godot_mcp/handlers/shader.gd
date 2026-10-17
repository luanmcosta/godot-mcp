@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"

const TEMPLATES = {
	"canvas_item": {
		"blank": "shader_type canvas_item;\n\nvoid fragment() {\n\tCOLOR = texture(TEXTURE, UV);\n}\n",
		"dissolve": "shader_type canvas_item;\n\nuniform float dissolve_amount : hint_range(0.0, 1.0) = 0.0;\nuniform float edge_width : hint_range(0.0, 0.2) = 0.05;\nuniform vec4 edge_color : source_color = vec4(1.0, 0.5, 0.0, 1.0);\nuniform sampler2D noise_texture;\n\nvoid fragment() {\n\tvec4 tex = texture(TEXTURE, UV);\n\tfloat n = texture(noise_texture, UV).r;\n\tfloat edge = smoothstep(dissolve_amount, dissolve_amount + edge_width, n);\n\tCOLOR = mix(edge_color, tex, edge);\n\tCOLOR.a *= step(dissolve_amount, n) * tex.a;\n}\n",
		"outline": "shader_type canvas_item;\n\nuniform vec4 outline_color : source_color = vec4(1.0);\nuniform float outline_width : hint_range(0.0, 10.0) = 1.0;\n\nvoid fragment() {\n\tvec4 col = texture(TEXTURE, UV);\n\tvec2 ps = TEXTURE_PIXEL_SIZE * outline_width;\n\tfloat a = texture(TEXTURE, UV + vec2(ps.x, 0.0)).a + texture(TEXTURE, UV - vec2(ps.x, 0.0)).a\n\t\t+ texture(TEXTURE, UV + vec2(0.0, ps.y)).a + texture(TEXTURE, UV - vec2(0.0, ps.y)).a;\n\tCOLOR = mix(vec4(outline_color.rgb, min(a, 1.0) * outline_color.a), col, col.a);\n}\n",
		"flash": "shader_type canvas_item;\n\nuniform vec4 flash_color : source_color = vec4(1.0);\nuniform float flash_amount : hint_range(0.0, 1.0) = 0.0;\n\nvoid fragment() {\n\tvec4 col = texture(TEXTURE, UV);\n\tCOLOR = vec4(mix(col.rgb, flash_color.rgb, flash_amount), col.a);\n}\n",
		"wave": "shader_type canvas_item;\n\nuniform float amplitude = 0.02;\nuniform float frequency = 10.0;\nuniform float speed = 2.0;\n\nvoid fragment() {\n\tvec2 uv = UV;\n\tuv.x += sin(uv.y * frequency + TIME * speed) * amplitude;\n\tCOLOR = texture(TEXTURE, uv);\n}\n",
		"hologram": "shader_type canvas_item;\n\nuniform vec4 tint : source_color = vec4(0.3, 0.9, 1.0, 1.0);\nuniform float line_density = 120.0;\nuniform float speed = 3.0;\n\nvoid fragment() {\n\tvec4 col = texture(TEXTURE, UV);\n\tfloat lines = 0.6 + 0.4 * sin(UV.y * line_density + TIME * speed);\n\tCOLOR = vec4(tint.rgb * lines, col.a * tint.a * (0.7 + 0.3 * sin(TIME * 20.0)));\n}\n",
	},
	"spatial": {
		"blank": "shader_type spatial;\n\nuniform vec4 albedo : source_color = vec4(1.0);\n\nvoid fragment() {\n\tALBEDO = albedo.rgb;\n}\n",
		"toon": "shader_type spatial;\nrender_mode diffuse_toon, specular_toon;\n\nuniform vec4 albedo : source_color = vec4(1.0);\nuniform float bands : hint_range(1.0, 8.0) = 3.0;\n\nvoid fragment() {\n\tALBEDO = albedo.rgb;\n}\n\nvoid light() {\n\tfloat ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);\n\tfloat q = floor(ndl * bands) / bands;\n\tDIFFUSE_LIGHT += q * ATTENUATION * LIGHT_COLOR * ALBEDO;\n}\n",
		"hologram": "shader_type spatial;\nrender_mode unshaded, cull_disabled, blend_add;\n\nuniform vec4 tint : source_color = vec4(0.2, 0.8, 1.0, 1.0);\nuniform float fresnel_power = 2.0;\n\nvoid fragment() {\n\tfloat f = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), fresnel_power);\n\tALBEDO = tint.rgb;\n\tALPHA = f * tint.a * (0.8 + 0.2 * sin(TIME * 10.0 + VERTEX.y * 20.0));\n}\n",
		"water": "shader_type spatial;\n\nuniform vec4 shallow : source_color = vec4(0.2, 0.6, 0.8, 0.8);\nuniform vec4 deep : source_color = vec4(0.0, 0.2, 0.4, 1.0);\nuniform float wave_height = 0.1;\nuniform float wave_speed = 1.0;\n\nvoid vertex() {\n\tVERTEX.y += sin(VERTEX.x * 2.0 + TIME * wave_speed) * cos(VERTEX.z * 2.0 + TIME * wave_speed) * wave_height;\n}\n\nvoid fragment() {\n\tfloat f = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);\n\tALBEDO = mix(deep.rgb, shallow.rgb, f);\n\tROUGHNESS = 0.05;\n\tMETALLIC = 0.1;\n\tALPHA = mix(deep.a, shallow.a, f);\n}\n",
		"dissolve": "shader_type spatial;\n\nuniform vec4 albedo : source_color = vec4(1.0);\nuniform float dissolve_amount : hint_range(0.0, 1.0) = 0.0;\nuniform vec4 edge_color : source_color = vec4(1.0, 0.4, 0.0, 1.0);\nuniform sampler2D noise_texture;\n\nvoid fragment() {\n\tfloat n = texture(noise_texture, UV).r;\n\tif (n < dissolve_amount) { discard; }\n\tALBEDO = albedo.rgb;\n\tEMISSION = edge_color.rgb * step(n, dissolve_amount + 0.05) * 4.0;\n}\n",
	},
	"particles": {"blank": "shader_type particles;\n\nvoid start() {\n\tVELOCITY = vec3(0.0, 1.0, 0.0);\n}\n\nvoid process() {\n\tVELOCITY.y -= 9.8 * DELTA;\n}\n"},
	"sky": {"blank": "shader_type sky;\n\nuniform vec3 top_color : source_color = vec3(0.2, 0.4, 0.9);\nuniform vec3 bottom_color : source_color = vec3(0.8, 0.9, 1.0);\n\nvoid sky() {\n\tCOLOR = mix(bottom_color, top_color, clamp(EYEDIR.y, 0.0, 1.0));\n}\n"},
	"fog": {"blank": "shader_type fog;\n\nuniform vec3 albedo : source_color = vec3(1.0);\nuniform float density = 0.5;\n\nvoid fog() {\n\tDENSITY = density;\n\tALBEDO = albedo;\n}\n"},
}


func get_commands() -> Dictionary:
	return {
		"create_shader": create_shader,
		"read_shader": read_shader,
		"edit_shader": edit_shader,
		"assign_shader_material": assign_shader_material,
		"set_shader_parameter": set_shader_parameter,
		"get_shader_parameters": get_shader_parameters,
	}


func _uniforms(sh: Shader) -> Array:
	var out = []
	for u_ in sh.get_shader_uniform_list(true):
		var d = {"name": str(u_.name), "type": type_string(u_.type)}
		if str(u_.hint_string) != "":
			d["hint"] = u_.hint_string
		var dv = RenderingServer.shader_get_parameter_default(sh.get_rid(), u_.name)
		if dv != null:
			d["default"] = u.to_json(dv)
		out.append(d)
	return out


func _compile_check(sh: Shader) -> Dictionary:
	# Godot compiles lazily; uniform reflection fails silently on errors, so do a light check.
	var code = sh.code
	var issues = []
	if not code.strip_edges().begins_with("shader_type"):
		issues.append("First statement must be 'shader_type <type>;'.")
	if code.count("{") != code.count("}"):
		issues.append("Unbalanced braces.")
	var declared = 0
	for line in code.split("\n"):
		var l = line.strip_edges()
		if l.begins_with("uniform ") or l.begins_with("global uniform ") or l.begins_with("instance uniform "):
			declared += 1
	if declared > 0 and sh.get_shader_uniform_list(true).is_empty():
		issues.append("Shader failed to compile: %d uniform(s) declared but none reflected. Check for undeclared identifiers or syntax errors (see the Shader editor / Output)." % declared)
	return {"ok": issues.is_empty(), "issues": issues}


func create_shader(p: Dictionary):
	var e = need(p, ["path"])
	if e: return e
	var path = res_path(p)
	if path.get_extension() == "":
		path += ".gdshader"
	if FileAccess.file_exists(path) and not p.get("overwrite", false):
		return err("Shader exists: %s" % path, "Use edit_shader, or pass overwrite=true.", null, "ALREADY_EXISTS")
	var code = ""
	if p.has("code") and p.code != null:
		code = str(p.code)
	else:
		var st = str(p.get("shader_type", "canvas_item"))
		var tpl = str(p.get("template", "blank"))
		var group = TEMPLATES.get(st, TEMPLATES.canvas_item)
		if not group.has(tpl):
			return err("Template '%s' not available for %s." % [tpl, st], "Available: %s" % ", ".join(group.keys()), null, "INVALID_ARGUMENT")
		code = group[tpl]
	var we = u.write_text(path, code)
	if we != OK:
		return err("Write failed (error %d)." % we)
	u.update_file(path)
	var sh = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)
	await plugin.get_tree().process_frame
	var out = {"created": path, "uniforms": _uniforms(sh), "check": _compile_check(sh)}
	if p.has("assign_to") and str(p.assign_to) != "":
		out["assigned"] = assign_shader_material({"node_path": p.assign_to, "shader_path": path})
	return out


func read_shader(p: Dictionary):
	var path = res_path(p)
	if not ResourceLoader.exists(path):
		return err("Shader not found: %s" % path, "", null, "NOT_FOUND")
	var sh = load(path)
	if not sh is Shader:
		return err("%s is not a Shader." % path)
	return {"path": path, "mode": ["spatial", "canvas_item", "particles", "sky", "fog"][sh.get_mode()], "code": sh.code, "uniforms": _uniforms(sh)}


func edit_shader(p: Dictionary):
	var path = res_path(p)
	if not ResourceLoader.exists(path):
		return err("Shader not found: %s" % path, "", null, "NOT_FOUND")
	var sh = load(path)
	var code = sh.code
	if p.has("code") and p.code != null:
		code = str(p.code)
	elif p.has("search"):
		var s = str(p.search)
		var c = code.count(s)
		if c == 0:
			return err("Search text not found.", "Use read_shader to copy exact text.", null, "NOT_FOUND")
		if c > 1 and not p.get("replace_all", false):
			return err("Search text found %d times." % c, "Add context or pass replace_all=true.", null, "AMBIGUOUS")
		if p.get("replace_all", false):
			code = code.replace(s, str(p.get("replace", "")))
		else:
			var i = code.find(s)
			code = code.substr(0, i) + str(p.get("replace", "")) + code.substr(i + s.length())
	else:
		return err("Pass code, or search+replace.", "", null, "MISSING_ARGUMENT")
	sh.code = code
	u.write_text(path, code)
	u.update_file(path)
	await plugin.get_tree().process_frame
	await plugin.get_tree().process_frame
	return {"edited": path, "uniforms": _uniforms(sh), "check": _compile_check(sh)}


func _material_slot(n: Node, slot: String, surface: int):
	if slot == "auto":
		slot = "material" if n is CanvasItem else "material_override"
	match slot:
		"material":
			if not "material" in n:
				return err("%s has no 'material' property." % n.get_class())
			return ["material", -1]
		"material_override":
			if not n is GeometryInstance3D:
				return err("material_override needs a GeometryInstance3D (MeshInstance3D, etc.).")
			return ["material_override", -1]
		"surface":
			if not n is MeshInstance3D:
				return err("surface slot needs a MeshInstance3D.")
			return ["surface", surface]
	return err("Unknown slot '%s'." % slot)


func _get_mat(n: Node):
	if "material" in n and n.material is ShaderMaterial:
		return n.material
	if n is GeometryInstance3D and n.material_override is ShaderMaterial:
		return n.material_override
	if n is MeshInstance3D:
		for i in n.get_surface_override_material_count():
			if n.get_surface_override_material(i) is ShaderMaterial:
				return n.get_surface_override_material(i)
	return null


func assign_shader_material(p: Dictionary):
	var e = need(p, ["node_path", "shader_path"])
	if e: return e
	var n = node(p.node_path)
	if u.is_error(n): return n
	var sp = res_path(p, "shader_path")
	if not ResourceLoader.exists(sp):
		return err("Shader not found: %s" % sp, "Create it with create_shader.", null, "NOT_FOUND")
	var sh = load(sp)
	if not sh is Shader:
		return err("%s is not a Shader." % sp)
	var slot = _material_slot(n, str(p.get("slot", "auto")), int(p.get("surface", 0)))
	if u.is_error(slot): return slot
	var mat = ShaderMaterial.new()
	mat.shader = sh
	var param_errors = _apply_params(mat, p.get("parameters", {}))
	if p.has("save_material_path") and str(p.save_material_path) != "":
		var mp = res_path(p, "save_material_path")
		u.ensure_dir_for(mp)
		ResourceSaver.save(mat, mp)
		mat = load(mp)
	if slot[0] == "surface":
		u.begin("Assign shader material")
		u.ur().add_do_method(n, "set_surface_override_material", slot[1], mat)
		u.ur().add_undo_method(n, "set_surface_override_material", slot[1], n.get_surface_override_material(slot[1]))
		u.commit()
	else:
		u.set_props_undoable(n, {slot[0]: mat}, "Assign shader material")
	var out = {"node": u.rel(n), "slot": slot[0], "shader": sp, "uniforms": _uniforms(sh)}
	if param_errors.size() > 0: out["parameter_errors"] = param_errors
	return out


func _apply_params(mat: ShaderMaterial, params: Dictionary) -> Dictionary:
	var types = {}
	if mat.shader:
		for un in mat.shader.get_shader_uniform_list(true):
			types[str(un.name)] = un.type
	var errors = {}
	for k in params:
		if not types.has(str(k)) and types.size() > 0:
			errors[k] = "Unknown uniform. Known: %s" % ", ".join(types.keys())
			continue
		var v = u.parse_value(params[k], types.get(str(k), TYPE_NIL))
		if u.is_error(v):
			errors[k] = v["__error"].message
			continue
		mat.set_shader_parameter(str(k), v)
	return errors


func set_shader_parameter(p: Dictionary):
	var e = need(p, ["node_path", "parameters"])
	if e: return e
	var n = node(p.node_path)
	if u.is_error(n): return n
	var mat = _get_mat(n)
	if mat == null:
		return err("Node has no ShaderMaterial.", "Use assign_shader_material first.", null, "NO_MATERIAL")
	var types = {}
	for un in mat.shader.get_shader_uniform_list(true):
		types[str(un.name)] = un.type
	var applied = {}
	var errors = {}
	u.begin("Set shader parameters", mat)
	for k in p.parameters:
		if not types.has(str(k)):
			errors[k] = "Unknown uniform. Known: %s" % ", ".join(types.keys())
			continue
		var v = u.parse_value(p.parameters[k], types[str(k)])
		if u.is_error(v):
			errors[k] = v["__error"].message
			continue
		u.ur().add_do_method(mat, "set_shader_parameter", str(k), v)
		u.ur().add_undo_method(mat, "set_shader_parameter", str(k), mat.get_shader_parameter(str(k)))
		applied[k] = u.to_json(v)
	u.commit()
	var out = {"node": u.rel(n), "applied": applied}
	if errors.size() > 0: out["errors"] = errors
	return out


func get_shader_parameters(p: Dictionary):
	if p.has("shader_path") and str(p.shader_path) != "" and not p.has("node_path"):
		return read_shader({"path": p.shader_path})
	var n = node(p.get("node_path"))
	if u.is_error(n): return n
	var mat = _get_mat(n)
	if mat == null:
		return err("Node has no ShaderMaterial.", "Use assign_shader_material first.", null, "NO_MATERIAL")
	var unis = _uniforms(mat.shader)
	for un in unis:
		un["value"] = u.to_json(mat.get_shader_parameter(un.name))
	return {"node": u.rel(n), "shader": mat.shader.resource_path, "uniforms": unis}
