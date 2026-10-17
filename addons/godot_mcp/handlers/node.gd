@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"


func get_commands() -> Dictionary:
	return {
		"add_node": add_node,
		"delete_node": delete_node,
		"duplicate_node": duplicate_node,
		"move_node": move_node,
		"rename_node": rename_node,
		"get_node_properties": get_node_properties,
		"set_node_property": set_node_property,
		"set_node_properties": set_node_properties,
		"list_node_signals": list_node_signals,
		"connect_signal": connect_signal,
		"disconnect_signal": disconnect_signal,
		"add_to_group": add_to_group,
		"remove_from_group": remove_from_group,
		"get_nodes_in_group": get_nodes_in_group,
	}


func add_node(p: Dictionary):
	var e = need(p, ["type"])
	if e: return e
	var parent = u.parent_or_error(p.get("parent", "."))
	if u.is_error(parent):
		return parent
	var n = u.create_node(str(p.type))
	if u.is_error(n):
		return n
	if p.has("name") and str(p.name) != "":
		n.name = str(p.name)
	var errors = u.apply_props_direct(n, p.get("properties", {}))
	u.add_node_undoable(parent, n, "Add " + str(p.type), int(p.get("index", -1)))
	var out = {"created": u.rel(n), "type": n.get_class(), "name": str(n.name)}
	if errors.size() > 0:
		out["property_errors"] = errors
	var warnings = n.get_configuration_warnings() if n.has_method("get_configuration_warnings") else []
	if warnings.size() > 0:
		out["configuration_warnings"] = warnings
	return out


func delete_node(p: Dictionary):
	var n = node(p.get("node_path"))
	if u.is_error(n): return n
	if n == u.root():
		return err("Can't delete the scene root.", "Use delete_scene to remove the whole scene, or change_node_type to change the root's type.")
	var path = u.rel(n)
	var count = u.all_nodes(n).size()
	u.remove_node_undoable(n, "Delete " + str(n.name))
	return {"deleted": path, "nodes_removed": count}


func duplicate_node(p: Dictionary):
	var n = node(p.get("node_path"))
	if u.is_error(n): return n
	if n == u.root():
		return err("Can't duplicate the scene root.")
	var parent = n.get_parent()
	if p.has("parent") and str(p.parent) != "":
		parent = u.parent_or_error(p.parent)
		if u.is_error(parent): return parent
	var dup = n.duplicate()
	if p.has("new_name") and str(p.new_name) != "":
		dup.name = str(p.new_name)
	var idx = n.get_index() + 1 if parent == n.get_parent() else -1
	u.add_node_undoable(parent, dup, "Duplicate " + str(n.name), idx)
	return {"duplicated": u.rel(n), "new_node": u.rel(dup)}


func move_node(p: Dictionary):
	var n = node(p.get("node_path"))
	if u.is_error(n): return n
	if n == u.root():
		return err("Can't move the scene root.")
	var new_parent = n.get_parent()
	if p.has("new_parent") and str(p.new_parent) != "":
		new_parent = u.parent_or_error(p.new_parent)
		if u.is_error(new_parent): return new_parent
	if new_parent == n or n.is_ancestor_of(new_parent):
		return err("Can't move a node inside itself or its children.")
	u.reparent_undoable(n, new_parent, int(p.get("index", -1)), bool(p.get("keep_global_transform", true)), "Move " + str(n.name))
	return {"moved": str(n.name), "new_path": u.rel(n), "index": n.get_index()}


func rename_node(p: Dictionary):
	var n = node(p.get("node_path"))
	if u.is_error(n): return n
	var new_name = str(p.get("new_name", "")).validate_node_name()
	if new_name == "":
		return err("Invalid name.", "Names can't contain . : @ / \" %")
	var old = str(n.name)
	u.begin("Rename " + old)
	u.ur().add_do_method(n, "set_name", new_name)
	u.ur().add_undo_method(n, "set_name", old)
	u.commit()
	var note = "" if str(n.name) == new_name else "Name was adjusted to stay unique among siblings."
	return {"old_name": old, "new_name": str(n.name), "path": u.rel(n), "note": note}


func get_node_properties(p: Dictionary):
	var n = node(p.get("node_path"))
	if u.is_error(n): return n
	var props = u.props_of(n, str(p.get("filter", "")), bool(p.get("include_defaults", false)))
	var out = u.node_summary(n, false)
	out["properties"] = props
	var groups = []
	for g in n.get_groups():
		if not str(g).begins_with("_"):
			groups.append(str(g))
	out["groups"] = groups
	return out


func set_node_property(p: Dictionary):
	var e = need(p, ["node_path", "property"])
	if e: return e
	if not p.has("value"):
		return err("Missing argument: value", "", null, "MISSING_ARGUMENT")
	var n = node(p.node_path)
	if u.is_error(n): return n
	var res = u.apply_props(n, {str(p.property): p.value}, "Set %s.%s" % [n.name, p.property])
	if res.has("errors"):
		var first = res.errors.values()[0]
		return {"__error": first}
	return {"node": u.rel(n), "property": p.property, "value": res.applied.values()[0]}


func set_node_properties(p: Dictionary):
	var e = need(p, ["node_path", "properties"])
	if e: return e
	var n = node(p.node_path)
	if u.is_error(n): return n
	if typeof(p.properties) != TYPE_DICTIONARY:
		return err("properties must be an object {name: value}.")
	var res = u.apply_props(n, p.properties, "Set properties on " + str(n.name))
	res["node"] = u.rel(n)
	return res


func list_node_signals(p: Dictionary):
	var n = node(p.get("node_path"))
	if u.is_error(n): return n
	var only = bool(p.get("connected_only", false))
	var out = []
	for s in n.get_signal_list():
		var conns = []
		for c in n.get_signal_connection_list(s.name):
			var target = c.callable.get_object()
			if target is Node and u.root() and (target == u.root() or u.root().is_ancestor_of(target)):
				conns.append({"target": u.rel(target), "method": str(c.callable.get_method()), "persistent": bool(c.flags & CONNECT_PERSIST)})
			elif not only:
				pass
		if only and conns.is_empty():
			continue
		var args = []
		for a in s.args:
			args.append("%s: %s" % [a.name, type_string(a.type) if a.type != TYPE_OBJECT else (a.class_name if a.class_name != "" else "Object")])
		var d = {"signal": str(s.name), "args": args}
		if conns.size() > 0:
			d["connections"] = conns
		out.append(d)
	return {"node": u.rel(n), "signals": out}


func _ensure_method(target: Node, method: String, signal_args: Array) -> String:
	var scr = target.get_script()
	if scr == null:
		return "Target has no script; method '%s' must exist for the connection to work at runtime." % method
	if target.has_method(method):
		return ""
	var path = scr.resource_path
	if path == "" or not path.ends_with(".gd"):
		return ""
	var params = []
	for a in signal_args:
		params.append(str(a.name))
	var code = str(u.read_text(path))
	if not code.ends_with("\n"):
		code += "\n"
	code += "\n\nfunc %s(%s) -> void:\n\tpass # TODO: handle signal\n" % [method, ", ".join(params)]
	u.write_text(path, code)
	scr.source_code = code
	scr.reload(true)
	return "Created stub method '%s' in %s" % [method, path]


func connect_signal(p: Dictionary):
	var e = need(p, ["source", "signal", "target", "method"])
	if e: return e
	var src = node(p.source)
	if u.is_error(src): return src
	var tgt = node(p.target)
	if u.is_error(tgt): return tgt
	var sig = str(p.signal)
	if not src.has_signal(sig):
		var names = []
		for s in src.get_signal_list():
			names.append(str(s.name))
		return err("%s has no signal '%s'." % [src.get_class(), sig], "Available: %s" % ", ".join(names), null, "UNKNOWN_SIGNAL")
	var method = str(p.method)
	var sig_args = []
	for s in src.get_signal_list():
		if s.name == sig:
			sig_args = s.args
	var note = ""
	if p.get("create_method", true):
		note = _ensure_method(tgt, method, sig_args)
	var cb = Callable(tgt, method)
	if p.has("binds") and typeof(p.binds) == TYPE_ARRAY and p.binds.size() > 0:
		cb = cb.bindv(u.parse_value(p.binds))
	if src.is_connected(sig, cb):
		return {"already_connected": true}
	u.begin("Connect %s.%s" % [src.name, sig])
	u.ur().add_do_method(src, "connect", sig, cb, CONNECT_PERSIST)
	u.ur().add_undo_method(src, "disconnect", sig, cb)
	u.commit()
	return {"connected": "%s.%s -> %s.%s" % [u.rel(src), sig, u.rel(tgt), method], "note": note, "reminder": "save_scene to persist."}


func disconnect_signal(p: Dictionary):
	var e = need(p, ["source", "signal", "target", "method"])
	if e: return e
	var src = node(p.source)
	if u.is_error(src): return src
	var tgt = node(p.target)
	if u.is_error(tgt): return tgt
	var sig = str(p.signal)
	for c in src.get_signal_connection_list(sig):
		if c.callable.get_object() == tgt and str(c.callable.get_method()) == str(p.method):
			var cb = c.callable
			u.begin("Disconnect %s.%s" % [src.name, sig])
			u.ur().add_do_method(src, "disconnect", sig, cb)
			u.ur().add_undo_method(src, "connect", sig, cb, c.flags)
			u.commit()
			return {"disconnected": "%s.%s -> %s.%s" % [u.rel(src), sig, u.rel(tgt), p.method]}
	return err("No such connection.", "Use list_node_signals on the source to see connections.", null, "NOT_FOUND")


func add_to_group(p: Dictionary):
	var e = need(p, ["node_path", "group"])
	if e: return e
	var n = node(p.node_path)
	if u.is_error(n): return n
	var g = str(p.group)
	if n.is_in_group(g):
		return {"node": u.rel(n), "group": g, "already_member": true}
	u.begin("Add %s to group %s" % [n.name, g])
	u.ur().add_do_method(n, "add_to_group", g, true)
	u.ur().add_undo_method(n, "remove_from_group", g)
	u.commit()
	return {"node": u.rel(n), "group": g, "added": true}


func remove_from_group(p: Dictionary):
	var e = need(p, ["node_path", "group"])
	if e: return e
	var n = node(p.node_path)
	if u.is_error(n): return n
	var g = str(p.group)
	if not n.is_in_group(g):
		return err("Node is not in group '%s'." % g, "", null, "NOT_FOUND")
	u.begin("Remove %s from group %s" % [n.name, g])
	u.ur().add_do_method(n, "remove_from_group", g)
	u.ur().add_undo_method(n, "add_to_group", g, true)
	u.commit()
	return {"node": u.rel(n), "group": g, "removed": true}


func get_nodes_in_group(p: Dictionary):
	var r = u.root()
	if r == null:
		return u.no_scene()
	var groups = {}
	for n in u.scene_nodes(r):
		for g in n.get_groups():
			var gs = str(g)
			if gs.begins_with("_"):
				continue
			if p.has("group") and str(p.group) != "" and gs != str(p.group):
				continue
			if not groups.has(gs):
				groups[gs] = []
			groups[gs].append(u.rel(n))
	if p.has("group") and str(p.group) != "":
		return {"group": p.group, "nodes": groups.get(str(p.group), [])}
	return {"groups": groups}
