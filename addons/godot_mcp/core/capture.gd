@tool
extends RefCounted
## Off-screen rendering shared by the editor plugin and the game runtime (no editor-only APIs here).
## Renders a camera's view, or one node in isolation, into a temporary SubViewport and returns an Image.
## Everything created is freed before returning.

const MIN_SIZE := 16
const MAX_SIZE := 4096
const DUPLICATE_FLAGS := Node.DUPLICATE_USE_INSTANTIATION # no scripts/signals/groups: the copy must not run game logic


static func project_viewport_size() -> Vector2i:
	return Vector2i(int(ProjectSettings.get_setting("display/window/size/viewport_width", 1152)),
		int(ProjectSettings.get_setting("display/window/size/viewport_height", 648)))


static func clamp_size(s: Vector2i) -> Vector2i:
	return Vector2i(clampi(s.x, MIN_SIZE, MAX_SIZE), clampi(s.y, MIN_SIZE, MAX_SIZE))


## Wait until the RenderingServer has drawn `draws` frames (or `max_frames` process frames passed).
## The editor only redraws on demand, so `redraw` (any visible CanvasItem) is poked every frame.
## Never awaits frame_post_draw directly: in the editor it may not fire.
static func wait_drawn(host: Node, redraw: CanvasItem = null, draws: int = 2, max_frames: int = 30) -> void:
	var state := {"n": 0}
	var cb := func(): state.n += 1
	RenderingServer.frame_post_draw.connect(cb)
	var f := 0
	while state.n < draws and f < max_frames:
		if redraw:
			redraw.queue_redraw()
		await host.get_tree().process_frame
		f += 1
	RenderingServer.frame_post_draw.disconnect(cb)


static func _new_viewport(size: Vector2i, transparent: bool) -> SubViewport:
	var vp := SubViewport.new()
	vp.name = "MCPCapture"
	vp.size = size
	vp.transparent_bg = transparent
	vp.gui_disable_input = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	# Inside the editor tree, copied Controls would otherwise be translated with the editor's own language.
	vp.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	return vp


static func _grab(host: Node, vp: SubViewport, redraw: CanvasItem) -> Image:
	await wait_drawn(host, redraw)
	var tex := vp.get_texture()
	var img: Image = tex.get_image() if tex else null
	vp.get_parent().remove_child(vp)
	vp.free()
	return img


# ================================================================ cameras

## Canvas transform a Camera2D would apply to a viewport of `size`. In the editor Camera2D never
## updates its viewport, so this is computed from its properties (limits included, smoothing ignored).
static func camera_2d_transform(cam: Camera2D, size: Vector2) -> Transform2D:
	var zoom := cam.zoom
	var half := size / zoom / 2.0
	var center: Vector2
	if not Engine.is_editor_hint() and cam.is_inside_tree():
		center = cam.get_screen_center_position()
	else:
		center = cam.global_position + cam.offset
		if cam.anchor_mode == Camera2D.ANCHOR_MODE_FIXED_TOP_LEFT:
			center += half
		if not ("limit_enabled" in cam) or cam.get("limit_enabled"):
			if cam.limit_right - cam.limit_left > half.x * 2.0:
				center.x = clampf(center.x, cam.limit_left + half.x, cam.limit_right - half.x)
			if cam.limit_bottom - cam.limit_top > half.y * 2.0:
				center.y = clampf(center.y, cam.limit_top + half.y, cam.limit_bottom - half.y)
	var rot := 0.0 if cam.ignore_rotation else cam.global_rotation
	return Transform2D(0.0, size / 2.0) * Transform2D(-rot, zoom, 0.0, Vector2.ZERO) * Transform2D(0.0, -center)


const CAMERA_3D_PROPS := ["projection", "fov", "size", "frustum_offset", "near", "far", "keep_aspect",
	"h_offset", "v_offset", "cull_mask", "environment", "attributes", "compositor"]


## Render what `cam` (Camera2D or Camera3D) sees. The viewport shares the camera's world, so the
## original scene is drawn as is (CanvasLayer-based UI is not part of the world and is not included).
static func render_camera(host: Node, cam: Node, size: Vector2i, redraw: CanvasItem = null) -> Image:
	var vp := _new_viewport(clamp_size(size), false)
	if cam is Camera3D:
		vp.world_3d = cam.get_world_3d()
		host.add_child(vp)
		var c := Camera3D.new()
		for prop in CAMERA_3D_PROPS:
			if prop in cam:
				c.set(prop, cam.get(prop))
		vp.add_child(c)
		c.global_transform = cam.global_transform
		c.make_current()
	elif cam is Camera2D:
		vp.world_2d = cam.get_world_2d()
		host.add_child(vp) # canvas_transform needs the viewport's canvas, which exists only inside the tree
		vp.canvas_transform = camera_2d_transform(cam, Vector2(vp.size))
	else:
		vp.free()
		return null
	return await _grab(host, vp, redraw)


# ================================================================ bounds

## Global-space bounds of a 2D node and its visible children.
static func bounds_2d(root: CanvasItem) -> Rect2:
	var acc := {"rect": Rect2(), "has": false}
	_collect_2d(root, root, acc)
	if not acc.has:
		var p: Vector2 = root.get_global_transform().origin
		return Rect2(p - Vector2(32, 32), Vector2(64, 64))
	return acc.rect


static func _local_rect_2d(n: Node):
	if n is Sprite2D:
		return n.get_rect()
	if n is AnimatedSprite2D and n.sprite_frames and n.sprite_frames.has_animation(n.animation):
		var tex: Texture2D = n.sprite_frames.get_frame_texture(n.animation, n.frame)
		if tex:
			var sz := tex.get_size()
			return Rect2((-sz / 2.0 if n.centered else Vector2.ZERO) + n.offset, sz)
	if n is TileMapLayer and n.tile_set:
		var used: Rect2i = n.get_used_rect()
		if used.size != Vector2i.ZERO:
			var ts := Vector2(n.tile_set.tile_size)
			return Rect2(n.map_to_local(used.position) - ts / 2.0, Vector2(used.size) * ts)
	if n is Polygon2D and n.polygon.size() > 0:
		return _points_rect(n.polygon, n.offset)
	if n is CollisionPolygon2D and n.polygon.size() > 0:
		return _points_rect(n.polygon, Vector2.ZERO)
	if n is Line2D and n.points.size() > 0:
		return _points_rect(n.points, Vector2.ZERO).grow(n.width / 2.0)
	if n is CollisionShape2D and n.shape:
		return n.shape.get_rect()
	if (n is MeshInstance2D or n is MultiMeshInstance2D):
		var m = n.mesh if n is MeshInstance2D else (n.multimesh.mesh if n.multimesh else null)
		if m:
			var a: AABB = m.get_aabb()
			return Rect2(a.position.x, a.position.y, a.size.x, a.size.y)
	if n is GPUParticles2D:
		return n.visibility_rect
	if n is CPUParticles2D:
		return Rect2(-32, -32, 64, 64)
	return null


static func _points_rect(points: PackedVector2Array, offset: Vector2) -> Rect2:
	var r := Rect2(points[0] + offset, Vector2.ZERO)
	for pt in points:
		r = r.expand(pt + offset)
	return r


static func _collect_2d(n: Node, root: Node, acc: Dictionary) -> void:
	if n is CanvasItem and n != root and not n.visible:
		return
	var r = null
	if n is Control:
		r = n.get_global_rect()
	elif n is Node2D:
		var local = _local_rect_2d(n)
		if local != null:
			r = n.get_global_transform() * local
	if r != null:
		acc.rect = r if not acc.has else acc.rect.merge(r)
		acc.has = true
	for c in n.get_children():
		_collect_2d(c, root, acc)


## Global-space bounds of a 3D node and its visible children (GeometryInstance3D AABBs).
static func bounds_3d(root: Node3D) -> AABB:
	var acc := {"aabb": AABB(), "has": false}
	_collect_3d(root, root, acc)
	if not acc.has:
		return AABB(root.global_position - Vector3(0.5, 0.5, 0.5), Vector3.ONE)
	return acc.aabb


static func _collect_3d(n: Node, root: Node, acc: Dictionary) -> void:
	if n is Node3D and n != root and not n.visible:
		return
	if n is GeometryInstance3D: # meshes, CSG, sprites, labels, particles; not lights/probes (huge AABBs)
		var a: AABB = n.global_transform * n.get_aabb()
		if a.size != Vector3.ZERO:
			acc.aabb = a if not acc.has else acc.aabb.merge(a)
			acc.has = true
	for c in n.get_children():
		_collect_3d(c, root, acc)


# ================================================================ isolated node

## Output size for a node render: `size` is a number (longest side, aspect follows the bounds) or a Vector2.
static func fit_size(size_param, bounds_size: Vector2) -> Vector2i:
	if size_param is Vector2 or size_param is Vector2i:
		return clamp_size(Vector2i(size_param))
	var longest := float(size_param)
	var b := bounds_size.max(Vector2(0.001, 0.001))
	var s := Vector2(longest, longest * b.y / b.x) if b.x >= b.y else Vector2(longest * b.x / b.y, longest)
	return clamp_size(Vector2i(s.round()))


## Outside the edited scene, cameras in the copy would become current and override the framing, and
## CanvasLayers would ignore it; make the copy follow the capture viewport instead.
static func _neutralize(n: Node) -> void:
	if n is Camera2D:
		n.enabled = false
	elif n is Camera3D:
		n.current = false
	elif n is CanvasLayer:
		n.follow_viewport_enabled = true
	for c in n.get_children():
		_neutralize(c)


## Camera distance so every corner of `box` fits the frustum (camera looking along -dir at the box center).
static func _fit_distance(box: AABB, basis: Basis, tan_h: float, tan_v: float) -> float:
	var center := box.get_center()
	var d := 0.0
	for i in 8:
		var c := box.get_endpoint(i) - center
		var x := absf(c.dot(basis.x))
		var y := absf(c.dot(basis.y))
		var z := c.dot(basis.z) # towards the camera
		d = maxf(d, maxf(z + x / tan_h, z + y / tan_v))
	return maxf(d, 0.01)


## Render a copy of `n` (2D or 3D) alone on a transparent background, framed on its bounds.
## Returns {"image": Image, "bounds": Rect2/AABB, "size": Vector2i} or null for unsupported nodes.
static func render_node(host: Node, n: Node, size_param, padding: int, redraw: CanvasItem = null):
	if n is CanvasItem:
		var rect := bounds_2d(n)
		var size := fit_size(size_param, rect.size)
		var vp := _new_viewport(size, true)
		var copy: CanvasItem = n.duplicate(DUPLICATE_FLAGS)
		copy.visible = true
		_neutralize(copy)
		vp.add_child(copy)
		host.add_child(vp)
		if copy is Control:
			copy.global_position = n.global_position
			copy.size = n.size
		else:
			copy.global_transform = n.get_global_transform()
		var avail := (Vector2(size) - Vector2(padding, padding) * 2.0).max(Vector2.ONE)
		var scale := minf(avail.x / maxf(rect.size.x, 0.001), avail.y / maxf(rect.size.y, 0.001))
		vp.canvas_transform = Transform2D(0.0, Vector2(size) / 2.0) * Transform2D(0.0, Vector2(scale, scale), 0.0, Vector2.ZERO) * Transform2D(0.0, -rect.get_center())
		return {"image": await _grab(host, vp, redraw), "bounds": rect, "size": size}
	if n is Node3D:
		var box := bounds_3d(n)
		var size := fit_size(size_param, Vector2(box.size.x + box.size.z * 0.5, box.size.y + box.size.z * 0.5))
		var vp := _new_viewport(size, true)
		vp.own_world_3d = true
		var copy: Node3D = n.duplicate(DUPLICATE_FLAGS)
		copy.visible = true
		_neutralize(copy)
		vp.add_child(copy)
		host.add_child(vp)
		copy.global_transform = n.global_transform
		# Temporary camera: 3/4 front view (models face +Z), as close as possible with every AABB corner in view.
		var center := box.get_center()
		var radius := maxf(box.size.length() / 2.0, 0.01)
		var cam := Camera3D.new()
		cam.fov = 35.0
		var dir := Vector3(0.6, 0.45, 1.0).normalized()
		var basis := Basis.looking_at(-dir, Vector3.UP)
		var tan_v := tan(deg_to_rad(cam.fov) / 2.0)
		var tan_h := tan_v * float(size.x) / float(size.y)
		var margin := 1.0 / maxf(0.1, 1.0 - 2.0 * float(padding) / float(mini(size.x, size.y)))
		var dist := _fit_distance(box, basis, tan_h / margin, tan_v / margin)
		var env := Environment.new()
		env.background_mode = Environment.BG_CLEAR_COLOR
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(1, 1, 1)
		env.ambient_light_energy = 0.6
		cam.environment = env
		cam.near = maxf(0.01, dist * 0.01)
		cam.far = dist + radius * 4.0
		vp.add_child(cam)
		cam.global_transform = Transform3D(basis, center + dir * dist)
		cam.make_current()
		# Temporary key light from the upper left, behind the camera.
		var light := DirectionalLight3D.new()
		vp.add_child(light)
		light.look_at_from_position(center + Vector3(-0.5, 1.0, 0.8), center, Vector3.UP)
		return {"image": await _grab(host, vp, redraw), "bounds": box, "size": size}
	return null


## Put `img` over a solid color (for non-transparent backgrounds).
static func over_color(img: Image, color: Color) -> Image:
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var base := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8)
	base.fill(color)
	base.blend_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i.ZERO)
	return base
