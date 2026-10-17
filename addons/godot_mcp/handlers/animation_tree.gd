@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"
## AnimationTree edits work on a deep copy of tree_root, swapped in with an undoable property change.


func get_commands() -> Dictionary:
	return {
		"create_animation_tree": create_animation_tree,
		"get_animation_tree": get_animation_tree,
		"add_state": add_state,
		"remove_state": remove_state,
		"add_transition": add_transition,
		"add_blend_node": add_blend_node,
		"connect_blend_nodes": connect_blend_nodes,
		"set_tree_parameter": set_tree_parameter,
	}


func _new_root(kind: String) -> AnimationRootNode:
	match kind:
		"blend_tree": return AnimationNodeBlendTree.new()
		"blend_space_1d": return AnimationNodeBlendSpace1D.new()
		"blend_space_2d": return AnimationNodeBlendSpace2D.new()
		"animation": return AnimationNodeAnimation.new()
	return AnimationNodeStateMachine.new()


func _tree(p: Dictionary):
	return node(p.get("node_path"), "AnimationTree")


## Navigate "A/B" inside a root node.
func _sub(root: AnimationNode, path: String):
	var cur = root
	for seg in path.split("/", false):
		if (cur is AnimationNodeStateMachine or cur is AnimationNodeBlendTree) and cur.has_node(seg):
			cur = cur.get_node(seg)
		else:
			return err("Sub-node '%s' not found in path '%s'." % [seg, path], "Use get_animation_tree to see the structure.", null, "NOT_FOUND")
	return cur


func _begin_edit(tree: AnimationTree):
	if tree.tree_root == null:
		return err("AnimationTree has no tree_root.", "Recreate it with create_animation_tree.")
	return tree.tree_root.duplicate(true)


func _commit(tree: AnimationTree, new_root: AnimationRootNode, action: String) -> void:
	u.begin(action)
	u.ur().add_do_property(tree, "tree_root", new_root)
	u.ur().add_undo_property(tree, "tree_root", tree.tree_root)
	u.commit()


func _names(res: Resource, prefix: String) -> Array:
	var out = []
	for prop in res.get_property_list():
		var n = str(prop.name)
		if n.begins_with(prefix) and n.ends_with("/node"):
			out.append(n.substr(prefix.length(), n.length() - prefix.length() - 5))
	return out


func describe(n: AnimationNode, depth: int = 0) -> Dictionary:
	var d = {"type": n.get_class().trim_prefix("AnimationNode")}
	if n is AnimationNodeAnimation:
		d["animation"] = str(n.animation)
	elif n is AnimationNodeStateMachine:
		var states = {}
		for s in _names(n, "states/"):
			states[s] = describe(n.get_node(s), depth + 1) if depth < 4 else "..."
		d["states"] = states
		var tr = []
		for i in n.get_transition_count():
			var t = n.get_transition(i)
			tr.append({"from": str(n.get_transition_from(i)), "to": str(n.get_transition_to(i)),
				"switch_mode": ["immediate", "sync", "at_end"][t.switch_mode], "advance_mode": ["disabled", "enabled", "auto"][t.advance_mode],
				"condition": str(t.advance_condition), "expression": t.advance_expression, "xfade": t.xfade_time})
		d["transitions"] = tr
	elif n is AnimationNodeBlendTree:
		var nodes = {}
		for s in _names(n, "nodes/"):
			if s != "output":
				nodes[s] = describe(n.get_node(s), depth + 1) if depth < 4 else "..."
		d["nodes"] = nodes
		var conns = []
		var raw = n.get("node_connections")
		if raw is Array:
			for i in range(0, raw.size() - 2, 3):
				conns.append({"to": str(raw[i]), "port": raw[i + 1], "from": str(raw[i + 2])})
		d["connections"] = conns
	elif n is AnimationNodeBlendSpace1D or n is AnimationNodeBlendSpace2D:
		var pts = []
		for i in n.get_blend_point_count():
			var bn = n.get_blend_point_node(i)
			pts.append({"position": u.to_json(n.get_blend_point_position(i)), "node": describe(bn, depth + 1)})
		d["points"] = pts
	return d


func create_animation_tree(p: Dictionary):
	var e = need(p, ["anim_player"])
	if e: return e
	var player = node(p.anim_player, "AnimationPlayer")
	if u.is_error(player): return player
	var parent = u.parent_or_error(p.get("parent", "."))
	if u.is_error(parent): return parent
	var t = AnimationTree.new()
	t.name = str(p.get("name", "AnimationTree"))
	t.tree_root = _new_root(str(p.get("root_type", "state_machine")))
	t.anim_player = NodePath("../" + str(parent.get_path_to(player)))
	u.add_node_undoable(parent, t, "Create AnimationTree")
	t.active = bool(p.get("active", true))
	return {"created": u.rel(t), "root_type": t.tree_root.get_class(), "anim_player": str(t.anim_player),
		"animations": Array(player.get_animation_list())}


func get_animation_tree(p: Dictionary):
	var t = _tree(p)
	if u.is_error(t): return t
	var params = {}
	for prop in t.get_property_list():
		var n = str(prop.name)
		if n.begins_with("parameters/") and not n.ends_with("/playback"):
			params[n] = u.to_json(t.get(n))
	return {"node": u.rel(t), "active": t.active, "anim_player": str(t.anim_player), "root": describe(t.tree_root) if t.tree_root else null, "parameters": params}


func add_state(p: Dictionary):
	var e = need(p, ["node_path", "state"])
	if e: return e
	var t = _tree(p)
	if u.is_error(t): return t
	var root = _begin_edit(t)
	if u.is_error(root): return root
	var sm = _sub(root, str(p.get("state_machine", "")))
	if u.is_error(sm): return sm
	if not sm is AnimationNodeStateMachine:
		return err("Target is a %s, not a state machine." % sm.get_class(), "Pass state_machine pointing at a StateMachine node.")
	var st = str(p.state)
	if sm.has_node(st):
		return err("State '%s' already exists." % st, "", null, "ALREADY_EXISTS")
	var kind = str(p.get("state_type", "animation"))
	var n = _new_root(kind)
	if n is AnimationNodeAnimation:
		n.animation = StringName(str(p.get("animation", st)))
	var pos = u.parse_value(p.get("position", [sm.get_transition_count() * 0 + 200 + _names(sm, "states/").size() * 160, 100]), TYPE_VECTOR2)
	sm.add_node(st, n, pos if pos is Vector2 else Vector2.ZERO)
	_commit(t, root, "Add state " + st)
	var warn = ""
	if n is AnimationNodeAnimation:
		var player = t.get_node_or_null(t.anim_player)
		if player and not player.has_animation(n.animation):
			warn = "AnimationPlayer has no animation '%s'." % n.animation
	return {"state": st, "type": kind, "warning": warn, "hint": "Add a transition from \"Start\" to make it the entry state."}


func remove_state(p: Dictionary):
	var e = need(p, ["node_path", "state"])
	if e: return e
	var t = _tree(p)
	if u.is_error(t): return t
	var root = _begin_edit(t)
	if u.is_error(root): return root
	var sm = _sub(root, str(p.get("state_machine", "")))
	if u.is_error(sm): return sm
	if not sm.has_node(str(p.state)):
		return err("State '%s' not found." % p.state, "", null, "NOT_FOUND")
	sm.remove_node(str(p.state))
	_commit(t, root, "Remove state " + str(p.state))
	return {"removed": p.state}


func add_transition(p: Dictionary):
	var e = need(p, ["node_path", "from", "to"])
	if e: return e
	var t = _tree(p)
	if u.is_error(t): return t
	var root = _begin_edit(t)
	if u.is_error(root): return root
	var sm = _sub(root, str(p.get("state_machine", "")))
	if u.is_error(sm): return sm
	var a = str(p.from)
	var b = str(p.to)
	for s in [a, b]:
		if not sm.has_node(s) and not s in ["Start", "End"]:
			return err("State '%s' not found." % s, "States: %s" % ", ".join(_names(sm, "states/")), null, "NOT_FOUND")
	if sm.has_transition(a, b):
		for i in sm.get_transition_count():
			if str(sm.get_transition_from(i)) == a and str(sm.get_transition_to(i)) == b:
				sm.remove_transition_by_index(i)
				break
	if p.get("remove", false):
		_commit(t, root, "Remove transition")
		return {"removed": "%s -> %s" % [a, b]}
	var tr = AnimationNodeStateMachineTransition.new()
	tr.switch_mode = {"immediate": 0, "sync": 1, "at_end": 2}.get(str(p.get("switch_mode", "immediate")), 0)
	tr.advance_mode = {"disabled": 0, "enabled": 1, "auto": 2}.get(str(p.get("advance_mode", "enabled")), 1)
	if p.has("advance_condition"):
		tr.advance_condition = StringName(str(p.advance_condition))
	if p.has("advance_expression"):
		tr.advance_expression = str(p.advance_expression)
	tr.xfade_time = float(p.get("xfade_time", 0.0))
	tr.priority = int(p.get("priority", 1))
	sm.add_transition(a, b, tr)
	_commit(t, root, "Add transition %s -> %s" % [a, b])
	var out = {"transition": "%s -> %s" % [a, b], "switch_mode": p.get("switch_mode", "immediate"), "advance_mode": p.get("advance_mode", "enabled")}
	if p.has("advance_condition"):
		out["set_condition_with"] = "parameters/conditions/%s" % p.advance_condition
	return out


func add_blend_node(p: Dictionary):
	var e = need(p, ["node_path"])
	if e: return e
	var t = _tree(p)
	if u.is_error(t): return t
	var root = _begin_edit(t)
	if u.is_error(root): return root
	var target = _sub(root, str(p.get("blend_tree", "")))
	if u.is_error(target): return target
	var type_name = str(p.get("node_type", "Animation"))
	var cls = type_name if type_name.begins_with("AnimationNode") else "AnimationNode" + type_name
	if target is AnimationNodeBlendSpace1D or target is AnimationNodeBlendSpace2D:
		var an = AnimationNodeAnimation.new()
		an.animation = StringName(str(p.get("animation", "")))
		var is2d = target is AnimationNodeBlendSpace2D
		var pos = u.parse_value(p.get("position", [0, 0] if is2d else 0.0), TYPE_VECTOR2 if is2d else TYPE_FLOAT)
		target.add_blend_point(an, pos)
		_commit(t, root, "Add blend point")
		return {"blend_point": u.to_json(pos), "animation": p.get("animation", "")}
	if not target is AnimationNodeBlendTree:
		return err("Target is %s; expected a BlendTree or BlendSpace." % target.get_class(), "Pass blend_tree with the path of a BlendTree node.")
	if not ClassDB.class_exists(cls) or not ClassDB.is_parent_class(cls, "AnimationNode") or not ClassDB.can_instantiate(cls):
		return err("Unknown blend node type '%s'." % type_name, "Use Animation, Blend2, Blend3, Add2, Add3, OneShot, TimeScale, TimeSeek, Transition, Sub2, BlendSpace1D, BlendSpace2D, StateMachine, BlendTree.", null, "INVALID_TYPE")
	var n = ClassDB.instantiate(cls)
	if n is AnimationNodeAnimation:
		n.animation = StringName(str(p.get("animation", "")))
	var name = str(p.get("node_name", type_name))
	var base = name
	var i = 2
	while target.has_node(name):
		name = "%s%d" % [base, i]
		i += 1
	var gpos = u.parse_value(p.get("position", [_names(target, "nodes/").size() * 180, 0]), TYPE_VECTOR2)
	target.add_node(name, n, gpos if gpos is Vector2 else Vector2.ZERO)
	_commit(t, root, "Add blend node " + name)
	return {"node_name": name, "type": cls}


func connect_blend_nodes(p: Dictionary):
	var e = need(p, ["node_path", "from", "to"])
	if e: return e
	var t = _tree(p)
	if u.is_error(t): return t
	var root = _begin_edit(t)
	if u.is_error(root): return root
	var bt = _sub(root, str(p.get("blend_tree", "")))
	if u.is_error(bt): return bt
	if not bt is AnimationNodeBlendTree:
		return err("Target is not a BlendTree.")
	var to = str(p.to)
	var from = str(p.from)
	var port = int(p.get("port", 0))
	for nm in [to, from]:
		if nm != "output" and not bt.has_node(nm):
			return err("Blend node '%s' not found." % nm, "Nodes: %s" % ", ".join(_names(bt, "nodes/")), null, "NOT_FOUND")
	if to == from:
		return err("Can't connect a node to itself.")
	var target_node = bt.get_node(to) if to != "output" else null
	if target_node and port >= target_node.get_input_count():
		return err("%s has %d input port(s); port %d is invalid." % [to, target_node.get_input_count(), port], "Ports are 0-based.")
	bt.connect_node(to, port, from)
	var raw = bt.get("node_connections")
	var ok = false
	for i in range(0, raw.size() - 2, 3):
		if str(raw[i]) == to and int(raw[i + 1]) == port and str(raw[i + 2]) == from:
			ok = true
	if not ok:
		return err("Godot rejected the connection %s -> %s:%d (it would create a loop?)." % [from, to, port])
	_commit(t, root, "Connect blend nodes")
	return {"connected": "%s -> %s:%d" % [from, to, port]}


func set_tree_parameter(p: Dictionary):
	var t = _tree(p)
	if u.is_error(t): return t
	if p.has("travel_to"):
		var pb = t.get("parameters/playback")
		if pb == null:
			return err("Root is not a state machine (no parameters/playback).")
		pb.travel(str(p.travel_to))
		return {"travel_to": p.travel_to, "note": "Travel takes effect while the tree is active and processing (in-game or with editor preview)."}
	if not p.has("parameter"):
		var params = {}
		for prop in t.get_property_list():
			if str(prop.name).begins_with("parameters/"):
				params[prop.name] = u.to_json(t.get(prop.name))
		return {"parameters": params}
	var key = str(p.parameter)
	if not key.begins_with("parameters/"):
		key = "parameters/" + key
	var info = u.prop_info(t, key)
	if info.is_empty():
		return err("Unknown parameter '%s'." % key, "Call set_tree_parameter without 'parameter' to list them.", null, "NOT_FOUND")
	if not p.has("value"):
		return {"parameter": key, "value": u.to_json(t.get(key))}
	var v = u.parse_value(p.value, info.type)
	u.set_props_undoable(t, {key: v}, "Set tree parameter")
	return {"parameter": key, "value": u.to_json(t.get(key))}
