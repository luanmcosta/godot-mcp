@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"


func get_commands() -> Dictionary:
	return {
		"add_navigation_region": add_navigation_region,
		"add_navigation_agent": add_navigation_agent,
		"bake_navigation": bake_navigation,
		"get_navigation_info": get_navigation_info,
		"set_navigation_layers": set_navigation_layers,
		"set_navigation_layer_name": set_navigation_layer_name,
	}


func _bake(region) -> Dictionary:
	if region is NavigationRegion2D:
		if region.navigation_polygon == null:
			return {"region": u.rel(region), "error": "no NavigationPolygon"}
		region.bake_navigation_polygon(false)
		var np = region.navigation_polygon
		return {"region": u.rel(region), "polygons": np.get_polygon_count(), "vertices": np.get_vertices().size()}
	if region is NavigationRegion3D:
		if region.navigation_mesh == null:
			return {"region": u.rel(region), "error": "no NavigationMesh"}
		region.bake_navigation_mesh(false)
		var nm = region.navigation_mesh
		return {"region": u.rel(region), "polygons": nm.get_polygon_count(), "vertices": nm.get_vertices().size()}
	return {}


func add_navigation_region(p: Dictionary):
	var dim = str(p.get("dimension", "2d"))
	var parent = u.parent_or_error(p.get("parent", "."))
	if u.is_error(parent): return parent
	var r
	if dim == "3d":
		r = NavigationRegion3D.new()
		var nm = NavigationMesh.new()
		if p.has("agent_radius"): nm.agent_radius = float(p.agent_radius)
		if p.has("cell_size"): nm.cell_size = float(p.cell_size)
		r.navigation_mesh = nm
	else:
		r = NavigationRegion2D.new()
		var np = NavigationPolygon.new()
		if p.has("agent_radius"): np.agent_radius = float(p.agent_radius)
		if p.has("cell_size"): np.cell_size = float(p.cell_size)
		var outline = p.get("outline", [])
		if outline.size() >= 3:
			var pts = PackedVector2Array()
			for pt in outline:
				pts.append(u.parse_value(pt, TYPE_VECTOR2))
			np.add_outline(pts)
		r.navigation_polygon = np
	r.name = str(p.get("name", "NavigationRegion" + ("3D" if dim == "3d" else "2D")))
	u.add_node_undoable(parent, r, "Add navigation region")
	var out = {"created": u.rel(r), "type": r.get_class()}
	if p.get("bake", true):
		out["bake"] = _bake(r)
		if dim == "3d":
			out["hint"] = "3D baking uses child meshes/colliders of the region as source geometry. Re-bake after adding level geometry."
		elif p.get("outline", []).size() < 3:
			out["hint"] = "2D: pass an outline, or add StaticBody2D/TileMap obstacles under the region, then bake_navigation."
	return out


func add_navigation_agent(p: Dictionary):
	var e = need(p, ["parent"])
	if e: return e
	var parent = node(p.parent)
	if u.is_error(parent): return parent
	var dim = str(p.get("dimension", "3d" if parent is Node3D else "2d"))
	var a = NavigationAgent3D.new() if dim == "3d" else NavigationAgent2D.new()
	a.name = "NavigationAgent" + ("3D" if dim == "3d" else "2D")
	if p.has("radius"): a.radius = float(p.radius)
	if p.has("max_speed"): a.max_speed = float(p.max_speed)
	if p.has("avoidance"): a.avoidance_enabled = bool(p.avoidance)
	if p.has("path_desired_distance"): a.path_desired_distance = float(p.path_desired_distance)
	if p.has("target_desired_distance"): a.target_desired_distance = float(p.target_desired_distance)
	u.add_node_undoable(parent, a, "Add navigation agent")
	return {"created": u.rel(a), "type": a.get_class(),
		"usage": "In the parent's script: agent.target_position = target; then each physics frame: var next = agent.get_next_path_position(); velocity = global_position.direction_to(next) * speed; move_and_slide()"}


func bake_navigation(p: Dictionary):
	var regions = []
	if p.has("node_path") and str(p.node_path) != "":
		var n = node(p.node_path, "NavigationRegion2D|NavigationRegion3D")
		if u.is_error(n): return n
		regions = [n]
	else:
		var r = u.root()
		if r == null: return u.no_scene()
		for n in u.all_nodes(r):
			if n is NavigationRegion2D or n is NavigationRegion3D:
				regions.append(n)
	if regions.is_empty():
		return err("No navigation regions in the scene.", "Add one with add_navigation_region.", null, "NOT_FOUND")
	var results = []
	for reg in regions:
		results.append(_bake(reg))
	return {"baked": results}


func get_navigation_info(_p: Dictionary):
	var r = u.root()
	if r == null: return u.no_scene()
	var regions = []; var agents = []; var links = []; var obstacles = []
	for n in u.all_nodes(r):
		if n is NavigationRegion2D:
			var np = n.navigation_polygon
			regions.append({"path": u.rel(n), "dim": "2d", "polygons": np.get_polygon_count() if np else 0, "layers": n.navigation_layers, "enabled": n.enabled})
		elif n is NavigationRegion3D:
			var nm = n.navigation_mesh
			regions.append({"path": u.rel(n), "dim": "3d", "polygons": nm.get_polygon_count() if nm else 0, "layers": n.navigation_layers, "enabled": n.enabled})
		elif n is NavigationAgent2D or n is NavigationAgent3D:
			agents.append({"path": u.rel(n), "radius": n.radius, "max_speed": n.max_speed, "avoidance": n.avoidance_enabled, "layers": n.navigation_layers})
		elif n is NavigationLink2D or n is NavigationLink3D:
			links.append({"path": u.rel(n), "bidirectional": n.bidirectional})
		elif n is NavigationObstacle2D or n is NavigationObstacle3D:
			obstacles.append(u.rel(n))
	var names = {"2d": {}, "3d": {}}
	for dim in ["2d", "3d"]:
		for i in range(1, 33):
			var nm2 = str(ProjectSettings.get_setting("layer_names/%s_navigation/layer_%d" % [dim, i], ""))
			if nm2 != "":
				names[dim][str(i)] = nm2
	return {"regions": regions, "agents": agents, "links": links, "obstacles": obstacles, "layer_names": names}


func set_navigation_layers(p: Dictionary):
	var e = need(p, ["node_path", "layers"])
	if e: return e
	var n = node(p.node_path)
	if u.is_error(n): return n
	if not "navigation_layers" in n:
		return err("%s has no navigation_layers." % n.get_class(), "Use a NavigationRegion, NavigationAgent or NavigationLink.", null, "WRONG_NODE_TYPE")
	var pre = "layer_names/3d_navigation/layer_" if n is Node3D else "layer_names/2d_navigation/layer_"
	u.set_props_undoable(n, {"navigation_layers": u.layer_bits(p.layers, pre)}, "Set navigation layers")
	return {"node": u.rel(n), "layers": u.decode_bits(n.navigation_layers, pre)}


func set_navigation_layer_name(p: Dictionary):
	var e = need(p, ["dimension", "layer", "name"])
	if e: return e
	var layer = int(p.layer)
	if layer < 1 or layer > 32:
		return err("Layer must be 1-32.")
	var key = "layer_names/%s_navigation/layer_%d" % [str(p.dimension), layer]
	ProjectSettings.set_setting(key, str(p.name))
	u.save_project_settings()
	return {"layer": layer, "name": p.name, "setting": key}
