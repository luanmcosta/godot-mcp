@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"


func get_commands() -> Dictionary:
	return {
		"add_physics_body": add_physics_body,
		"add_collision_shape": add_collision_shape,
		"set_collision_layers": set_collision_layers,
		"get_physics_layers": get_physics_layers,
		"set_physics_layer_name": set_physics_layer_name,
		"physics_raycast": physics_raycast,
	}


func _prefix(n_or_dim) -> String:
	var is3d = n_or_dim is Node3D if n_or_dim is Node else str(n_or_dim) == "3d"
	return "layer_names/3d_physics/layer_" if is3d else "layer_names/2d_physics/layer_"


func add_physics_body(p: Dictionary):
	var e = need(p, ["type"])
	if e: return e
	var t = str(p.type)
	if not ClassDB.class_exists(t) or not (ClassDB.is_parent_class(t, "CollisionObject2D") or ClassDB.is_parent_class(t, "CollisionObject3D")):
		return err("'%s' is not a physics body/area class." % t, "Use StaticBody2D/3D, RigidBody2D/3D, CharacterBody2D/3D, Area2D/3D, AnimatableBody2D/3D.", null, "INVALID_TYPE")
	var parent = u.parent_or_error(p.get("parent", "."))
	if u.is_error(parent): return parent
	var body = ClassDB.instantiate(t)
	body.name = str(p.get("name", t))
	var is3d = body is Node3D
	if p.has("position"):
		body.position = u.parse_value(p.position, TYPE_VECTOR3 if is3d else TYPE_VECTOR2)
	var errors = u.apply_props_direct(body, p.get("properties", {}))
	var shape_info = null
	if p.has("shape") and str(p.shape) != "":
		var shape = shape_for(str(p.shape), p.get("shape_size"), is3d)
		if shape == null:
			body.free()
			return err("Unknown shape '%s'." % p.shape, "2D: rectangle, circle, capsule, segment. 3D: box, sphere, capsule, cylinder.", null, "INVALID_ARGUMENT")
		var cs = CollisionShape3D.new() if is3d else CollisionShape2D.new()
		cs.name = "CollisionShape" + ("3D" if is3d else "2D")
		cs.shape = shape
		body.add_child(cs)
		shape_info = shape.get_class()
	u.add_node_undoable(parent, body, "Add " + t)
	var out = {"created": u.rel(body), "type": t, "shape": shape_info}
	if errors.size() > 0: out["property_errors"] = errors
	if shape_info == null:
		out["hint"] = "Add a shape with add_collision_shape, or the body won't collide."
	return out


func add_collision_shape(p: Dictionary):
	var e = need(p, ["node_path", "shape"])
	if e: return e
	var body = node(p.node_path)
	if u.is_error(body): return body
	var is3d = body is Node3D
	var kind = str(p.shape)
	var shape = null
	if kind.ends_with("_from_mesh"):
		if not is3d:
			return err("*_from_mesh shapes are 3D only.")
		var mn = node(p.get("mesh_node"), "MeshInstance3D")
		if u.is_error(mn): return mn
		if mn.mesh == null:
			return err("MeshInstance3D has no mesh.")
		shape = mn.mesh.create_convex_shape() if kind.begins_with("convex") else mn.mesh.create_trimesh_shape()
	else:
		shape = shape_for(kind, p.get("size"), is3d, p.get("height"), p.get("radius"))
	if shape == null:
		return err("Unknown shape '%s'." % kind, "2D: rectangle, circle, capsule, segment, world_boundary. 3D: box, sphere, capsule, cylinder, world_boundary, convex_from_mesh, trimesh_from_mesh.", null, "INVALID_ARGUMENT")
	# Replace if body already has a CollisionShape with a node name match
	if p.has("name") and body.has_node(str(p.name)):
		var existing = body.get_node(str(p.name))
		if existing is CollisionShape2D or existing is CollisionShape3D:
			u.set_props_undoable(existing, {"shape": shape}, "Replace collision shape")
			return {"updated": u.rel(existing), "shape": shape.get_class()}
	var cs = CollisionShape3D.new() if is3d else CollisionShape2D.new()
	cs.name = str(p.get("name", "CollisionShape" + ("3D" if is3d else "2D")))
	cs.shape = shape
	if p.has("position"):
		cs.position = u.parse_value(p.position, TYPE_VECTOR3 if is3d else TYPE_VECTOR2)
	u.add_node_undoable(body, cs, "Add collision shape")
	var out = {"created": u.rel(cs), "shape": shape.get_class()}
	if not (body is CollisionObject2D or body is CollisionObject3D):
		out["warning"] = "Parent is a %s; collision shapes only work under a physics body or area." % body.get_class()
	return out


func set_collision_layers(p: Dictionary):
	var e = need(p, ["node_path"])
	if e: return e
	var n = node(p.node_path, "CollisionObject2D|CollisionObject3D")
	if u.is_error(n): return n
	var pre = _prefix(n)
	var props = {}
	if p.has("layers"): props["collision_layer"] = u.layer_bits(p.layers, pre)
	if p.has("mask"): props["collision_mask"] = u.layer_bits(p.mask, pre)
	if props.is_empty():
		return err("Pass layers and/or mask.", "", null, "MISSING_ARGUMENT")
	u.set_props_undoable(n, props, "Set collision layers")
	return {"node": u.rel(n), "layer": u.decode_bits(n.collision_layer, pre), "mask": u.decode_bits(n.collision_mask, pre)}


func get_physics_layers(p: Dictionary):
	var out = {"2d": {}, "3d": {}}
	for dim in ["2d", "3d"]:
		for i in range(1, 33):
			var nm = str(ProjectSettings.get_setting("layer_names/%s_physics/layer_%d" % [dim, i], ""))
			if nm != "":
				out[dim][str(i)] = nm
	if p.has("node_path") and str(p.node_path) != "":
		var n = node(p.node_path, "CollisionObject2D|CollisionObject3D")
		if u.is_error(n): return n
		out["node"] = {"path": u.rel(n), "layer": u.decode_bits(n.collision_layer, _prefix(n)), "mask": u.decode_bits(n.collision_mask, _prefix(n))}
	return out


func set_physics_layer_name(p: Dictionary):
	var e = need(p, ["dimension", "layer", "name"])
	if e: return e
	var layer = int(p.layer)
	if layer < 1 or layer > 32:
		return err("Layer must be 1-32.")
	var key = "layer_names/%s_physics/layer_%d" % [str(p.dimension), layer]
	ProjectSettings.set_setting(key, str(p.name))
	u.save_project_settings()
	return {"layer": layer, "name": p.name, "setting": key}


func physics_raycast(p: Dictionary):
	var e = need(p, ["from", "to"])
	if e: return e
	if use_runtime(p):
		return await rt("raycast", p)
	var r = u.root()
	if r == null: return u.no_scene()
	var dim = str(p.get("dimension", ""))
	if dim == "":
		dim = "3d" if vec_dim(p.from) == 3 else "2d"
	var mask = int(p.get("mask", 0xFFFFFFFF))
	var hit = {}
	if dim == "3d":
		var w = r.get_viewport().world_3d if r is Node3D else null
		if w == null:
			for n in u.all_nodes(r):
				if n is Node3D:
					w = n.get_world_3d()
					break
		if w == null:
			return err("No 3D world in the edited scene.")
		hit = w.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(u.parse_value(p.from, TYPE_VECTOR3), u.parse_value(p.to, TYPE_VECTOR3), mask))
	else:
		var w2 = null
		for n in u.all_nodes(r):
			if n is CanvasItem:
				w2 = n.get_world_2d()
				break
		if w2 == null:
			return err("No 2D world in the edited scene.")
		hit = w2.direct_space_state.intersect_ray(PhysicsRayQueryParameters2D.create(u.parse_value(p.from, TYPE_VECTOR2), u.parse_value(p.to, TYPE_VECTOR2), mask))
	if hit.is_empty():
		return {"hit": false, "target": "editor", "note": "Editor-world raycasts only see bodies registered with the physics server; run the game for authoritative results."}
	return {"hit": true, "target": "editor", "collider": u.rel(hit.collider) if hit.collider is Node else str(hit.collider), "position": u.to_json(hit.position), "normal": u.to_json(hit.normal)}
