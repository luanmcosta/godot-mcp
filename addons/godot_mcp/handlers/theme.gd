@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"
## Theme items go either into a Theme resource (theme_path) or into a Control's local overrides (node_path).


func get_commands() -> Dictionary:
	return {
		"create_theme": create_theme,
		"set_theme_color": set_theme_color,
		"set_theme_font": set_theme_font,
		"set_theme_constant": set_theme_constant,
		"set_theme_stylebox": set_theme_stylebox,
		"get_theme_info": get_theme_info,
	}


## Returns [kind, target] where kind = "theme" (Theme resource) or "node" (Control overrides).
func _target(p: Dictionary):
	if p.has("node_path") and str(p.node_path) != "":
		var n = node(p.node_path, "Control|Window")
		if u.is_error(n): return n
		return ["node", n]
	if p.has("theme_path") and str(p.theme_path) != "":
		var path = res_path(p, "theme_path")
		var th = null
		if ResourceLoader.exists(path):
			th = load(path)
			if not th is Theme:
				return err("%s is not a Theme." % path)
		else:
			th = Theme.new()
			u.ensure_dir_for(path)
			ResourceSaver.save(th, path)
			th = load(path)
		return ["theme", th]
	return err("Pass theme_path (Theme resource) or node_path (Control override).", "", null, "MISSING_ARGUMENT")


func _save(th: Theme) -> void:
	if th.resource_path != "":
		ResourceSaver.save(th, th.resource_path)


func _set_item(t: Array, data_type: int, name: String, type: String, value) -> void:
	if t[0] == "theme":
		var th: Theme = t[1]
		var had = th.has_theme_item(data_type, name, type)
		var old = th.get_theme_item(data_type, name, type) if had else null
		u.begin("Theme %s/%s" % [type, name], th)
		u.ur().add_do_method(th, "set_theme_item", data_type, name, type, value)
		if had: u.ur().add_undo_method(th, "set_theme_item", data_type, name, type, old)
		else: u.ur().add_undo_method(th, "clear_theme_item", data_type, name, type)
		u.commit()
		_save(th)
	else:
		var n: Control = t[1]
		var setter = ["add_theme_color_override", "add_theme_constant_override", "add_theme_font_override", "add_theme_font_size_override", "add_theme_icon_override", "add_theme_stylebox_override"][data_type]
		var has_fn = ["has_theme_color_override", "has_theme_constant_override", "has_theme_font_override", "has_theme_font_size_override", "has_theme_icon_override", "has_theme_stylebox_override"][data_type]
		var getter = ["get_theme_color", "get_theme_constant", "get_theme_font", "get_theme_font_size", "get_theme_icon", "get_theme_stylebox"][data_type]
		var remover = ["remove_theme_color_override", "remove_theme_constant_override", "remove_theme_font_override", "remove_theme_font_size_override", "remove_theme_icon_override", "remove_theme_stylebox_override"][data_type]
		var had = n.call(has_fn, name)
		var old = n.call(getter, name) if had else null
		u.begin("Override %s" % name)
		u.ur().add_do_method(n, setter, name, value)
		if had: u.ur().add_undo_method(n, setter, name, old)
		else: u.ur().add_undo_method(n, remover, name)
		u.commit()


func create_theme(p: Dictionary):
	var e = need(p, ["path"])
	if e: return e
	var path = res_path(p)
	if not path.ends_with(".tres") and not path.ends_with(".res"):
		path += ".tres"
	var th = Theme.new()
	if p.has("default_font"):
		var f = load(str(p.default_font)) if ResourceLoader.exists(str(p.default_font)) else null
		if f is Font: th.default_font = f
	if p.has("default_font_size"): th.default_font_size = int(p.default_font_size)
	u.ensure_dir_for(path)
	var se = ResourceSaver.save(th, path)
	if se != OK:
		return err("Could not save theme (error %d)." % se)
	u.update_file(path)
	th = load(path)
	var out = {"created": path}
	if p.has("assign_to"):
		var n = node(p.assign_to, "Control|Window")
		if u.is_error(n): return n
		u.set_props_undoable(n, {"theme": th}, "Assign theme")
		out["assigned_to"] = u.rel(n)
	if p.get("project_default", false):
		ProjectSettings.set_setting("gui/theme/custom", path)
		u.save_project_settings()
		out["project_default"] = true
	return out


func set_theme_color(p: Dictionary):
	var e = need(p, ["type", "colors"])
	if e: return e
	var t = _target(p)
	if u.is_error(t): return t
	var done = {}
	for k in p.colors:
		var c = u.parse_value(p.colors[k], TYPE_COLOR)
		if not c is Color:
			return err("Invalid color for %s: %s" % [k, p.colors[k]])
		_set_item(t, Theme.DATA_TYPE_COLOR, str(k), str(p.type), c)
		done[k] = c.to_html()
	return {"target": _desc(t), "type": p.type, "colors": done}


func _font(spec: String):
	if spec.begins_with("sys:"):
		var f = SystemFont.new()
		f.font_names = PackedStringArray([spec.substr(4)])
		return f
	if ResourceLoader.exists(spec):
		var f2 = load(spec)
		if f2 is Font:
			return f2
	return null


func set_theme_font(p: Dictionary):
	var e = need(p, ["type"])
	if e: return e
	var t = _target(p)
	if u.is_error(t): return t
	var out = {"target": _desc(t), "type": p.type}
	if p.has("font"):
		var f = _font(str(p.font))
		if f == null:
			return err("Font not found: %s" % p.font, "Use a res:// .ttf/.otf/.woff2 or \"sys:Arial\".", null, "NOT_FOUND")
		_set_item(t, Theme.DATA_TYPE_FONT, str(p.get("font_name", "font")), str(p.type), f)
		out["font"] = p.font
	if p.has("size"):
		_set_item(t, Theme.DATA_TYPE_FONT_SIZE, str(p.get("size_name", "font_size")), str(p.type), int(p.size))
		out["size"] = int(p.size)
	return out


func set_theme_constant(p: Dictionary):
	var e = need(p, ["type", "constants"])
	if e: return e
	var t = _target(p)
	if u.is_error(t): return t
	for k in p.constants:
		_set_item(t, Theme.DATA_TYPE_CONSTANT, str(k), str(p.type), int(p.constants[k]))
	return {"target": _desc(t), "type": p.type, "constants": p.constants}


func set_theme_stylebox(p: Dictionary):
	var e = need(p, ["type", "style_name"])
	if e: return e
	var t = _target(p)
	if u.is_error(t): return t
	var sb: StyleBox
	if p.has("stylebox_path"):
		sb = load(str(p.stylebox_path)) if ResourceLoader.exists(str(p.stylebox_path)) else null
		if not sb is StyleBox:
			return err("StyleBox not found: %s" % p.stylebox_path, "", null, "NOT_FOUND")
	else:
		var f = StyleBoxFlat.new()
		if p.has("bg_color"): f.bg_color = u.parse_value(p.bg_color, TYPE_COLOR)
		if p.has("border_color"): f.border_color = u.parse_value(p.border_color, TYPE_COLOR)
		if p.has("border_width"): f.set_border_width_all(int(p.border_width))
		if p.has("corner_radius"): f.set_corner_radius_all(int(p.corner_radius))
		if p.has("content_margin"): f.set_content_margin_all(float(p.content_margin))
		if p.has("shadow_color"): f.shadow_color = u.parse_value(p.shadow_color, TYPE_COLOR)
		if p.has("shadow_size"): f.shadow_size = int(p.shadow_size)
		var errors = u.apply_props_direct(f, p.get("properties", {}))
		if errors.size() > 0:
			return err("Invalid StyleBoxFlat properties.", "", errors)
		sb = f
	_set_item(t, Theme.DATA_TYPE_STYLEBOX, str(p.style_name), str(p.type), sb)
	return {"target": _desc(t), "type": p.type, "style": p.style_name, "stylebox": sb.get_class()}


func _desc(t: Array) -> String:
	return t[1].resource_path if t[0] == "theme" else "override on " + u.rel(t[1])


func get_theme_info(p: Dictionary):
	if p.has("node_path") and str(p.node_path) != "" and not p.has("theme_path"):
		var n = node(p.node_path, "Control")
		if u.is_error(n): return n
		var overrides = {}
		for prop in n.get_property_list():
			var nm = str(prop.name)
			if nm.begins_with("theme_override_") and n.get(nm) != null:
				overrides[nm] = u.to_json(n.get(nm))
		var eff = n.theme
		var cur = n
		while eff == null and cur.get_parent() is Control:
			cur = cur.get_parent()
			eff = cur.theme
		return {"node": u.rel(n), "overrides": overrides, "theme": eff.resource_path if eff else ProjectSettings.get_setting("gui/theme/custom", "") if str(ProjectSettings.get_setting("gui/theme/custom", "")) != "" else "default", "theme_type_variation": str(n.theme_type_variation)}
	var t = _target(p)
	if u.is_error(t): return t
	var th: Theme = t[1]
	var only = str(p.get("type", ""))
	var types = {}
	for dt in [Theme.DATA_TYPE_COLOR, Theme.DATA_TYPE_CONSTANT, Theme.DATA_TYPE_FONT, Theme.DATA_TYPE_FONT_SIZE, Theme.DATA_TYPE_ICON, Theme.DATA_TYPE_STYLEBOX]:
		var dname = ["colors", "constants", "fonts", "font_sizes", "icons", "styleboxes"][dt]
		for ty in th.get_theme_item_type_list(dt):
			if only != "" and ty != only:
				continue
			if not types.has(ty):
				types[ty] = {}
			var items = {}
			for it in th.get_theme_item_list(dt, ty):
				items[it] = u.to_json(th.get_theme_item(dt, it, ty))
			types[ty][dname] = items
	return {"theme": th.resource_path, "default_font_size": th.default_font_size, "types": types}
