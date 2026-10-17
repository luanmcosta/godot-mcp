@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"


func get_commands() -> Dictionary:
	return {
		"add_mesh_instance": add_mesh_instance,
		"setup_camera_3d": setup_camera_3d,
		"add_light_3d": add_light_3d,
		"setup_environment": setup_environment,
		"gridmap_set_cells": gridmap_set_cells,
		"get_3d_scene_info": get_3d_scene_info,
	}


func _primitive(kind: String, size):
	var m = null
	match kind.to_lower():
		"box", "cube":
			m = BoxMesh.new()
			if size != null: m.size = u.parse_value(size, TYPE_VECTOR3) if typeof(size) != TYPE_FLOAT and typeof(size) != TYPE_INT else Vector3.ONE * size
		"sphere":
			m = SphereMesh.new()
			if size != null:
				var r = float(size) if typeof(size) in [TYPE_FLOAT, TYPE_INT] else u.parse_value(size, TYPE_VECTOR3).x
				m.radius = r; m.height = r * 2
		"capsule":
			m = CapsuleMesh.new()
			if size != null:
				var v = u.parse_value(size, TYPE_VECTOR2)
				if v is Vector2: m.radius = v.x; m.height = v.y
		"cylinder":
			m = CylinderMesh.new()
			if size != null:
				var v = u.parse_value(size, TYPE_VECTOR2)
				if v is Vector2: m.top_radius = v.x; m.bottom_radius = v.x; m.height = v.y
		"plane", "ground":
			m = PlaneMesh.new()
			if size != null: m.size = u.parse_value(size, TYPE_VECTOR2) if typeof(size) != TYPE_FLOAT and typeof(size) != TYPE_INT else Vector2.ONE * size
		"prism":
			m = PrismMesh.new()
			if size != null: m.size = u.parse_value(size, TYPE_VECTOR3)
		"torus":
			m = TorusMesh.new()
		"quad":
			m = QuadMesh.new()
			if size != null: m.size = u.parse_value(size, TYPE_VECTOR2)
		"text":
			m = TextMesh.new()
			m.text = str(size) if size != null else "Text"
	return m


func _xf(n: Node3D, p: Dictionary) -> void:
	if p.has("position"): n.position = u.parse_value(p.position, TYPE_VECTOR3)
	if p.has("rotation_degrees"): n.rotation_degrees = u.parse_value(p.rotation_degrees, TYPE_VECTOR3)
	if p.has("scale"):
		var s = p.scale
		n.scale = Vector3.ONE * float(s) if typeof(s) in [TYPE_FLOAT, TYPE_INT] else u.parse_value(s, TYPE_VECTOR3)


func add_mesh_instance(p: Dictionary):
	var parent = u.parent_or_error(p.get("parent", "."))
	if u.is_error(parent): return parent
	var mesh_spec = str(p.get("mesh", "box"))
	var n: Node3D
	if mesh_spec.begins_with("res://") or mesh_spec.begins_with("uid://"):
		if not ResourceLoader.exists(mesh_spec):
			return err("Mesh not found: %s" % mesh_spec, "", null, "NOT_FOUND")
		var res = load(mesh_spec)
		if res is PackedScene:
			n = res.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
		elif res is Mesh:
			n = MeshInstance3D.new()
			n.mesh = res
		else:
			return err("%s is a %s, not a Mesh or scene." % [mesh_spec, res.get_class()])
	else:
		var m = _primitive(mesh_spec, p.get("size"))
		if m == null:
			return err("Unknown primitive '%s'." % mesh_spec, "box, sphere, capsule, cylinder, plane, prism, torus, quad, text or a res:// mesh.", null, "INVALID_ARGUMENT")
		n = MeshInstance3D.new()
		n.mesh = m
	n.name = str(p.get("name", mesh_spec.get_file().get_basename().to_pascal_case() if mesh_spec.contains("/") else mesh_spec.to_pascal_case()))
	_xf(n, p)
	if n is MeshInstance3D:
		if p.has("material"):
			var mat = load(str(p.material)) if ResourceLoader.exists(str(p.material)) else null
			if mat is Material: n.material_override = mat
		elif p.has("color"):
			var sm = StandardMaterial3D.new()
			sm.albedo_color = u.parse_value(p.color, TYPE_COLOR)
			n.material_override = sm
		match str(p.get("collision", "none")):
			"static", "convex": n.create_convex_collision(true, true)
			"trimesh": n.create_trimesh_collision()
	u.add_node_undoable(parent, n, "Add mesh " + str(n.name))
	return {"created": u.rel(n), "type": n.get_class(), "mesh": mesh_spec, "collision": p.get("collision", "none")}


func setup_camera_3d(p: Dictionary):
	var cam = null
	if p.has("node_path") and str(p.node_path) != "":
		cam = u.find(str(p.node_path))
		if cam != null and not cam is Camera3D:
			return err("'%s' is not a Camera3D." % p.node_path, "", null, "WRONG_NODE_TYPE")
	var created = false
	if cam == null:
		var parent = u.parent_or_error(p.get("parent", "."))
		if u.is_error(parent): return parent
		cam = Camera3D.new()
		cam.name = str(p.get("name", "Camera3D"))
		u.add_node_undoable(parent, cam, "Add Camera3D")
		created = true
	var props = {}
	if p.has("position"): props["position"] = u.parse_value(p.position, TYPE_VECTOR3)
	if p.has("fov"): props["fov"] = float(p.fov)
	if p.has("projection"): props["projection"] = Camera3D.PROJECTION_ORTHOGONAL if str(p.projection) == "orthogonal" else Camera3D.PROJECTION_PERSPECTIVE
	if p.has("size"): props["size"] = float(p.size)
	props["current"] = bool(p.get("current", true))
	if p.has("look_at"):
		var pos = props.get("position", cam.position)
		var target = u.parse_value(p.look_at, TYPE_VECTOR3)
		if (target - pos).length() > 0.001:
			var up = Vector3.UP if absf((target - pos).normalized().dot(Vector3.UP)) < 0.99 else Vector3.FORWARD
			var basis = Transform3D(Basis(), pos).looking_at(target, up).basis
			props["basis"] = basis
	u.set_props_undoable(cam, props, "Configure camera")
	return {"camera": u.rel(cam), "created": created, "position": u.to_json(cam.position), "rotation_degrees": u.to_json(cam.rotation_degrees), "fov": cam.fov, "current": cam.current}


func add_light_3d(p: Dictionary):
	var t = str(p.get("type", "directional"))
	var cls = {"directional": "DirectionalLight3D", "omni": "OmniLight3D", "spot": "SpotLight3D"}.get(t, "DirectionalLight3D")
	var parent = u.parent_or_error(p.get("parent", "."))
	if u.is_error(parent): return parent
	var l = ClassDB.instantiate(cls)
	l.name = str(p.get("name", cls))
	_xf(l, p)
	if t == "directional" and not p.has("rotation_degrees"):
		l.rotation_degrees = Vector3(-50, -30, 0)
	if p.has("color"): l.light_color = u.parse_value(p.color, TYPE_COLOR)
	l.light_energy = float(p.get("energy", 1.0))
	l.shadow_enabled = bool(p.get("shadows", true))
	if p.has("range"):
		if l is OmniLight3D: l.omni_range = float(p.range)
		elif l is SpotLight3D: l.spot_range = float(p.range)
	if p.has("spot_angle") and l is SpotLight3D: l.spot_angle = float(p.spot_angle)
	u.add_node_undoable(parent, l, "Add " + cls)
	return {"created": u.rel(l), "type": cls}


func setup_environment(p: Dictionary):
	var r = u.root()
	if r == null: return u.no_scene()
	var we = null
	for n in u.all_nodes(r):
		if n is WorldEnvironment:
			we = n
			break
	var created = false
	if we == null:
		we = WorldEnvironment.new()
		we.name = "WorldEnvironment"
		u.add_node_undoable(r, we, "Add WorldEnvironment")
		created = true
	var env: Environment = we.environment.duplicate(true) if we.environment else Environment.new()
	var bg = str(p.get("background", "sky"))
	match bg:
		"color":
			env.background_mode = Environment.BG_COLOR
			env.background_color = u.parse_value(p.get("background_color", "#4d6680"), TYPE_COLOR)
		"clear":
			env.background_mode = Environment.BG_CLEAR_COLOR
		_:
			env.background_mode = Environment.BG_SKY
			if env.sky == null or p.has("sky_type") or p.has("sky_top_color"):
				var sky = Sky.new()
				if str(p.get("sky_type", "procedural")) == "physical":
					sky.sky_material = PhysicalSkyMaterial.new()
				else:
					var sm = ProceduralSkyMaterial.new()
					if p.has("sky_top_color"): sm.sky_top_color = u.parse_value(p.sky_top_color, TYPE_COLOR)
					if p.has("sky_horizon_color"):
						sm.sky_horizon_color = u.parse_value(p.sky_horizon_color, TYPE_COLOR)
						sm.ground_horizon_color = sm.sky_horizon_color
					sky.sky_material = sm
				env.sky = sky
			env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	if p.has("ambient_energy"): env.ambient_light_energy = float(p.ambient_energy)
	if p.has("tonemap"):
		var tm = {"linear": 0, "reinhard": 1, "filmic": 2, "aces": 3, "agx": 4}.get(str(p.tonemap), 0)
		env.tonemap_mode = tm
	if p.has("glow"): env.glow_enabled = bool(p.glow)
	if p.has("fog"): env.fog_enabled = bool(p.fog)
	if p.has("fog_density"): env.fog_density = float(p.fog_density)
	if p.has("ssao"): env.ssao_enabled = bool(p.ssao)
	if p.has("ssr"): env.ssr_enabled = bool(p.ssr)
	if p.has("sdfgi"): env.sdfgi_enabled = bool(p.sdfgi)
	var errors = u.apply_props_direct(env, p.get("properties", {}))
	u.set_props_undoable(we, {"environment": env}, "Configure environment")
	var out = {"world_environment": u.rel(we), "created": created, "background": bg, "glow": env.glow_enabled, "fog": env.fog_enabled,
		"tonemap": env.tonemap_mode, "ssao": env.ssao_enabled, "sdfgi": env.sdfgi_enabled}
	if errors.size() > 0: out["property_errors"] = errors
	return out


func _item_id(lib: MeshLibrary, v) -> int:
	if typeof(v) in [TYPE_INT, TYPE_FLOAT]:
		return int(v)
	if lib:
		var id = lib.find_item_by_name(str(v))
		if id >= 0:
			return id
	return -2


func gridmap_set_cells(p: Dictionary):
	var e = need(p, ["node_path"])
	if e: return e
	var gm = u.find(str(p.node_path))
	var created = false
	if gm == null:
		var parent_path = str(p.node_path).get_base_dir() if str(p.node_path).contains("/") else "."
		gm = make_node("GridMap", parent_path, str(p.node_path).get_file())
		if u.is_error(gm): return gm
		created = true
	elif not gm is GridMap:
		return err("'%s' is a %s, not a GridMap." % [p.node_path, gm.get_class()], "", null, "WRONG_NODE_TYPE")
	if p.has("mesh_library"):
		var lib = load(str(p.mesh_library)) if ResourceLoader.exists(str(p.mesh_library)) else null
		if not lib is MeshLibrary:
			return err("MeshLibrary not found: %s" % p.mesh_library, "Create one in the editor via Scene > Export As > MeshLibrary.", null, "NOT_FOUND")
		u.set_props_undoable(gm, {"mesh_library": lib}, "Set MeshLibrary")
	if p.has("cell_size"):
		u.set_props_undoable(gm, {"cell_size": u.parse_value(p.cell_size, TYPE_VECTOR3)}, "Set cell size")
	var cells = []
	for c in p.get("cells", []):
		cells.append([u.parse_value(c.get("pos", [0, 0, 0]), TYPE_VECTOR3I), c.get("item", 0), int(c.get("orientation", 0))])
	if p.has("fill_from") and p.has("fill_to"):
		var a = u.parse_value(p.fill_from, TYPE_VECTOR3I)
		var b = u.parse_value(p.fill_to, TYPE_VECTOR3I)
		for x in range(min(a.x, b.x), max(a.x, b.x) + 1):
			for y in range(min(a.y, b.y), max(a.y, b.y) + 1):
				for z in range(min(a.z, b.z), max(a.z, b.z) + 1):
					cells.append([Vector3i(x, y, z), p.get("fill_item", 0), 0])
	if cells.size() > 50000:
		return err("Too many cells (%d). Max 50000 per call." % cells.size())
	var bad = []
	u.begin("Set GridMap cells")
	for c in cells:
		var id = _item_id(gm.mesh_library, c[1])
		if id == -2:
			bad.append(c[1])
			continue
		var pos: Vector3i = c[0]
		u.ur().add_do_method(gm, "set_cell_item", pos, id, c[2])
		u.ur().add_undo_method(gm, "set_cell_item", pos, gm.get_cell_item(pos), gm.get_cell_item_orientation(pos))
	u.commit()
	var out = {"gridmap": u.rel(gm), "cells_set": cells.size() - bad.size(), "created": created, "used_cells": gm.get_used_cells().size()}
	if bad.size() > 0:
		out["unknown_items"] = bad
	if gm.mesh_library == null:
		out["warning"] = "GridMap has no MeshLibrary; cells are stored but won't render. Pass mesh_library."
	return out


func get_3d_scene_info(p: Dictionary):
	var start = u.root()
	if start == null: return u.no_scene()
	if p.has("node_path") and str(p.node_path) != "":
		start = node(p.node_path)
		if u.is_error(start): return start
	if start is GridMap:
		var items = {}
		if start.mesh_library:
			for id in start.mesh_library.get_item_list():
				items[str(id)] = start.mesh_library.get_item_name(id)
		var used = start.get_used_cells()
		var sample = []
		for i in min(used.size(), 200):
			sample.append({"pos": u.to_json(used[i]), "item": start.get_cell_item(used[i])})
		return {"gridmap": u.rel(start), "cell_size": u.to_json(start.cell_size), "items": items, "used_cell_count": used.size(), "cells": sample}
	var cams = []; var lights = []; var meshes = []; var envs = []; var grids = []; var bodies = 0
	for n in u.all_nodes(start):
		if n is Camera3D:
			cams.append({"path": u.rel(n), "position": u.to_json(n.global_position), "fov": n.fov, "current": n.current})
		elif n is Light3D:
			lights.append({"path": u.rel(n), "type": n.get_class(), "energy": n.light_energy, "shadows": n.shadow_enabled})
		elif n is MeshInstance3D:
			var aabb = n.get_aabb()
			meshes.append({"path": u.rel(n), "mesh": n.mesh.get_class() if n.mesh else null, "aabb_size": u.to_json(aabb.size), "position": u.to_json(n.global_position)})
		elif n is WorldEnvironment:
			envs.append({"path": u.rel(n), "background": n.environment.background_mode if n.environment else null})
		elif n is GridMap:
			grids.append({"path": u.rel(n), "used_cells": n.get_used_cells().size()})
		if n is PhysicsBody3D:
			bodies += 1
	return {"cameras": cams, "lights": lights, "meshes": meshes.slice(0, 200), "mesh_count": meshes.size(), "world_environments": envs, "gridmaps": grids, "physics_bodies_3d": bodies}
