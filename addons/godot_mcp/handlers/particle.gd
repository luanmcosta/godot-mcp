@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"

# Presets in 2D pixel units; 3D divides distances/speeds by 50.
const PRESETS = {
	"fire": {"amount": 60, "lifetime": 0.9, "dir": [0, -1, 0], "spread": 18, "gravity": [0, -60, 0], "vmin": 40, "vmax": 90, "smin": 0.6, "smax": 1.4, "emit": "sphere", "radius": 8, "colors": ["#fff3a0", "#ff9a1f", "#ff3d00c0", "#30000000"], "scale_curve": [[0, 1], [1, 0.1]]},
	"smoke": {"amount": 30, "lifetime": 2.5, "dir": [0, -1, 0], "spread": 25, "gravity": [0, -20, 0], "vmin": 15, "vmax": 35, "smin": 1.0, "smax": 2.5, "emit": "sphere", "radius": 10, "colors": ["#80808080", "#60606060", "#40404000"], "scale_curve": [[0, 0.4], [1, 1.5]]},
	"sparks": {"amount": 40, "lifetime": 0.6, "dir": [0, -1, 0], "spread": 70, "gravity": [0, 400, 0], "vmin": 150, "vmax": 300, "smin": 0.2, "smax": 0.5, "emit": "point", "colors": ["#ffffff", "#ffd75e", "#ff6a0000"], "explosiveness": 0.8},
	"explosion": {"amount": 120, "lifetime": 0.8, "dir": [0, 0, 0], "spread": 180, "gravity": [0, 50, 0], "vmin": 120, "vmax": 320, "smin": 0.6, "smax": 1.8, "emit": "sphere", "radius": 6, "colors": ["#ffffff", "#ffcc33", "#ff4400", "#20202000"], "explosiveness": 1.0, "one_shot": true, "damping": 120, "scale_curve": [[0, 1], [1, 0]]},
	"rain": {"amount": 300, "lifetime": 1.2, "dir": [0, 1, 0], "spread": 3, "gravity": [0, 600, 0], "vmin": 400, "vmax": 500, "smin": 0.15, "smax": 0.3, "emit": "box", "box": [600, 10, 1], "colors": ["#a8c8ffb0", "#a8c8ff60"]},
	"snow": {"amount": 150, "lifetime": 6.0, "dir": [0, 1, 0], "spread": 20, "gravity": [0, 15, 0], "vmin": 20, "vmax": 50, "smin": 0.2, "smax": 0.6, "emit": "box", "box": [600, 10, 1], "colors": ["#ffffff", "#ffffff00"], "turbulence": true},
	"magic": {"amount": 50, "lifetime": 1.5, "dir": [0, -1, 0], "spread": 180, "gravity": [0, -10, 0], "vmin": 10, "vmax": 40, "smin": 0.2, "smax": 0.7, "emit": "sphere_surface", "radius": 24, "colors": ["#ffffff", "#b07aff", "#4fc3ff00"], "scale_curve": [[0, 0], [0.3, 1], [1, 0]], "orbit": 1.5},
	"dust": {"amount": 20, "lifetime": 1.0, "dir": [0, -1, 0], "spread": 60, "gravity": [0, 30, 0], "vmin": 20, "vmax": 50, "smin": 0.4, "smax": 1.0, "emit": "box", "box": [20, 2, 1], "colors": ["#c8b89080", "#c8b89000"], "damping": 40},
	"confetti": {"amount": 100, "lifetime": 3.0, "dir": [0, -1, 0], "spread": 50, "gravity": [0, 200, 0], "vmin": 200, "vmax": 400, "smin": 0.3, "smax": 0.6, "emit": "point", "colors": ["#ff4d6d", "#ffd23f", "#3bceac", "#5b8cff"], "explosiveness": 0.9, "one_shot": true, "hue": 1.0, "damping": 60},
	"bubbles": {"amount": 25, "lifetime": 3.0, "dir": [0, -1, 0], "spread": 10, "gravity": [0, -30, 0], "vmin": 20, "vmax": 40, "smin": 0.3, "smax": 0.9, "emit": "box", "box": [60, 4, 1], "colors": ["#bfe9ffa0", "#bfe9ff00"], "turbulence": true},
}
const EMIT = {"point": 0, "sphere": 1, "sphere_surface": 2, "box": 3, "ring": 6}


func get_commands() -> Dictionary:
	return {
		"create_particles": create_particles,
		"set_particle_material": set_particle_material,
		"set_particle_gradient": set_particle_gradient,
		"apply_particle_preset": apply_particle_preset,
		"get_particle_info": get_particle_info,
	}


func soft_dot_texture() -> Texture2D:
	var g = Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var t = GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 32
	t.height = 32
	return t


func _draw_pass_3d() -> Mesh:
	var q = QuadMesh.new()
	q.size = Vector2(0.2, 0.2)
	var m = StandardMaterial3D.new()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = soft_dot_texture()
	q.material = m
	return q


func _new_particles(dim: String, p: Dictionary):
	var n = GPUParticles3D.new() if dim == "3d" else GPUParticles2D.new()
	n.name = str(p.get("name", "Particles"))
	n.process_material = ParticleProcessMaterial.new()
	if dim == "3d":
		n.draw_pass_1 = _draw_pass_3d()
	else:
		var tex = load(str(p.texture)) if p.has("texture") and ResourceLoader.exists(str(p.texture)) else soft_dot_texture()
		n.texture = tex
	if p.has("position"):
		n.position = u.parse_value(p.position, TYPE_VECTOR3 if dim == "3d" else TYPE_VECTOR2)
	return n


func create_particles(p: Dictionary):
	var dim = str(p.get("dimension", "2d"))
	var parent = u.parent_or_error(p.get("parent", "."))
	if u.is_error(parent): return parent
	var n = _new_particles(dim, p)
	n.amount = int(p.get("amount", 32))
	n.lifetime = float(p.get("lifetime", 1.0))
	n.one_shot = bool(p.get("one_shot", false))
	n.explosiveness = float(p.get("explosiveness", 0.0))
	var errors = u.apply_props_direct(n, p.get("properties", {}))
	u.add_node_undoable(parent, n, "Add particles")
	var out = {"created": u.rel(n), "type": n.get_class()}
	if errors.size() > 0: out["property_errors"] = errors
	return out


func _particles(p: Dictionary):
	var n = node(p.get("node_path"), "GPUParticles2D|GPUParticles3D|CPUParticles2D|CPUParticles3D")
	if u.is_error(n): return n
	return n


func _material_for_edit(n) -> ParticleProcessMaterial:
	if n is CPUParticles2D or n is CPUParticles3D:
		return null
	var m = n.process_material
	if m == null:
		m = ParticleProcessMaterial.new()
		u.set_props_undoable(n, {"process_material": m}, "Add process material")
	return m


func set_particle_material(p: Dictionary):
	var e = need(p, ["node_path", "properties"])
	if e: return e
	var n = _particles(p)
	if u.is_error(n): return n
	var target = _material_for_edit(n)
	if target == null:
		target = n # CPUParticles keep properties on the node
	var props = p.properties.duplicate()
	if props.has("emission_shape") and typeof(props.emission_shape) == TYPE_STRING and EMIT.has(str(props.emission_shape)):
		props.emission_shape = EMIT[str(props.emission_shape)]
	var res = u.apply_props(target, props, "Edit particle material")
	res["node"] = u.rel(n)
	return res


func _gradient(colors: Array) -> Gradient:
	var g = Gradient.new()
	var offsets = PackedFloat32Array()
	var cols = PackedColorArray()
	for i in colors.size():
		var c = colors[i]
		if typeof(c) == TYPE_DICTIONARY:
			offsets.append(float(c.get("offset", float(i) / max(1, colors.size() - 1))))
			cols.append(u.parse_value(c.get("color", "#ffffff"), TYPE_COLOR))
		else:
			offsets.append(float(i) / max(1, colors.size() - 1))
			cols.append(u.parse_value(c, TYPE_COLOR))
	g.offsets = offsets
	g.colors = cols
	return g


func _curve_tex(points: Array) -> CurveTexture:
	var c = Curve.new()
	for pt in points:
		c.add_point(Vector2(float(pt[0]), float(pt[1])))
	var t = CurveTexture.new()
	t.curve = c
	return t


func set_particle_gradient(p: Dictionary):
	var e = need(p, ["node_path", "colors"])
	if e: return e
	var n = _particles(p)
	if u.is_error(n): return n
	var g = _gradient(p.colors)
	var m = _material_for_edit(n)
	var props = {}
	if m == null:
		u.set_props_undoable(n, {"color_ramp": g}, "Set particle gradient")
	else:
		var gt = GradientTexture1D.new()
		gt.gradient = g
		props["color_ramp"] = gt
		if p.has("scale_curve"):
			props["scale_curve"] = _curve_tex(p.scale_curve)
		u.set_props_undoable(m, props, "Set particle gradient")
	return {"node": u.rel(n), "stops": g.get_point_count(), "scale_curve": p.has("scale_curve")}


func apply_particle_preset(p: Dictionary):
	var e = need(p, ["preset"])
	if e: return e
	var name = str(p.preset)
	if not PRESETS.has(name):
		return err("Unknown preset '%s'." % name, "Presets: %s" % ", ".join(PRESETS.keys()), null, "INVALID_ARGUMENT")
	var pr = PRESETS[name]
	var n = null
	var created = false
	if p.has("node_path") and str(p.node_path) != "":
		n = _particles(p)
		if u.is_error(n): return n
	else:
		var parent = u.parent_or_error(p.get("parent", "."))
		if u.is_error(parent): return parent
		var q = p.duplicate()
		q["name"] = str(p.get("name", name.to_pascal_case()))
		n = _new_particles(str(p.get("dimension", "2d")), q)
		created = true
	var is3d = n is GPUParticles3D
	var k = float(p.get("scale", 1.0)) * (1.0 / 50.0 if is3d else 1.0)
	var m = ParticleProcessMaterial.new()
	m.direction = Vector3(pr.dir[0], pr.dir[1], pr.dir[2]) if Vector3(pr.dir[0], pr.dir[1], pr.dir[2]) != Vector3.ZERO else Vector3(0, -1, 0)
	if is3d:
		m.direction = Vector3(m.direction.x, -m.direction.y, m.direction.z)
	m.spread = pr.spread
	var gv = Vector3(pr.gravity[0], pr.gravity[1], pr.gravity[2]) * k
	m.gravity = Vector3(gv.x, -gv.y, gv.z) if is3d else gv
	m.initial_velocity_min = pr.vmin * k
	m.initial_velocity_max = pr.vmax * k
	m.scale_min = pr.smin * (1.0 if not is3d else 1.0)
	m.scale_max = pr.smax
	m.emission_shape = EMIT.get(pr.get("emit", "point"), 0)
	if pr.has("radius"):
		m.emission_sphere_radius = pr.radius * k
	if pr.has("box"):
		m.emission_box_extents = Vector3(pr.box[0] / 2.0, pr.box[1] / 2.0, pr.box[2]) * k
	if pr.has("damping"):
		m.damping_min = pr.damping * k * 0.5
		m.damping_max = pr.damping * k
	if pr.has("orbit"):
		m.orbit_velocity_min = pr.orbit * 0.5
		m.orbit_velocity_max = pr.orbit
	if pr.has("hue"):
		m.hue_variation_min = -pr.hue
		m.hue_variation_max = pr.hue
	if pr.get("turbulence", false):
		m.turbulence_enabled = true
		m.turbulence_noise_strength = 2.0
	var gt = GradientTexture1D.new()
	gt.gradient = _gradient(pr.colors)
	m.color_ramp = gt
	if pr.has("scale_curve"):
		m.scale_curve = _curve_tex(pr.scale_curve)
	var props = {"process_material": m, "amount": pr.amount, "lifetime": pr.lifetime, "one_shot": pr.get("one_shot", false),
		"explosiveness": pr.get("explosiveness", 0.0), "emitting": true}
	if created:
		for key in props:
			n.set(key, props[key])
		var parent2 = u.parent_or_error(p.get("parent", "."))
		u.add_node_undoable(parent2, n, "Add %s particles" % name)
	else:
		u.set_props_undoable(n, props, "Apply %s preset" % name)
	return {"node": u.rel(n), "preset": name, "type": n.get_class(), "created": created, "one_shot": props.one_shot,
		"hint": "One-shot presets play once; restart with set_node_property emitting=true." if props.one_shot else ""}


func get_particle_info(p: Dictionary):
	var n = _particles(p)
	if u.is_error(n): return n
	var out = {"node": u.rel(n), "type": n.get_class(), "emitting": n.emitting, "amount": n.amount, "lifetime": n.lifetime,
		"one_shot": n.one_shot, "explosiveness": n.explosiveness, "preprocess": n.preprocess}
	if "process_material" in n and n.process_material:
		out["process_material"] = u.props_of(n.process_material)
	elif n is CPUParticles2D or n is CPUParticles3D:
		out["properties"] = u.props_of(n)
	return out
