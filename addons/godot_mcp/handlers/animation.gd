@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"

const TRACK_TYPES = {
	"value": Animation.TYPE_VALUE, "position_3d": Animation.TYPE_POSITION_3D, "rotation_3d": Animation.TYPE_ROTATION_3D,
	"scale_3d": Animation.TYPE_SCALE_3D, "blend_shape": Animation.TYPE_BLEND_SHAPE, "method": Animation.TYPE_METHOD,
	"bezier": Animation.TYPE_BEZIER, "audio": Animation.TYPE_AUDIO, "animation": Animation.TYPE_ANIMATION,
}
const INTERP = {"nearest": Animation.INTERPOLATION_NEAREST, "linear": Animation.INTERPOLATION_LINEAR, "cubic": Animation.INTERPOLATION_CUBIC,
	"linear_angle": Animation.INTERPOLATION_LINEAR_ANGLE, "cubic_angle": Animation.INTERPOLATION_CUBIC_ANGLE}
const EASING = {"linear": 1.0, "ease_in": 2.0, "in": 2.0, "ease_out": 0.5, "out": 0.5, "ease_in_out": -2.0, "in_out": -2.0, "out_in": -0.5, "constant": 0.0}


func get_commands() -> Dictionary:
	return {
		"list_animations": list_animations,
		"create_animation": create_animation,
		"get_animation": get_animation,
		"add_animation_track": add_animation_track,
		"insert_keyframe": insert_keyframe,
		"remove_animation": remove_animation,
		"add_sprite_animation": add_sprite_animation,
	}


# ---------------------------------------------------------------- helpers

func _split(name: String) -> Array:
	if name.contains("/"):
		return [name.get_slice("/", 0), name.substr(name.find("/") + 1)]
	return ["", name]


func _anim_or_error(p: Dictionary):
	var player = node(p.get("node_path"), "AnimationPlayer|AnimationMixer")
	if u.is_error(player): return player
	var name = str(p.get("name", ""))
	if not player.has_animation(name):
		return err("Animation '%s' not found on %s." % [name, player.name], "Existing: %s" % ", ".join(Array(player.get_animation_list())), null, "NOT_FOUND")
	return [player, player.get_animation(name)]


func copy_anim(dst: Animation, src: Animation) -> void:
	dst.clear()
	for prop in src.get_property_list():
		if prop.usage & PROPERTY_USAGE_STORAGE and (str(prop.name).begins_with("tracks/") or prop.name in ["length", "loop_mode", "step", "capture_included"]):
			dst.set(prop.name, src.get(prop.name))


## Record an undo step for an in-place Animation edit (snapshot before/after).
func commit_anim(anim: Animation, before: Animation, action: String) -> void:
	var after = anim.duplicate(true)
	u.begin(action)
	u.ur().add_do_method(self, "copy_anim", anim, after)
	u.ur().add_undo_method(self, "copy_anim", anim, before)
	u.commit()


func _target_type(player, track_path: String) -> int:
	var root_node = player.get_node_or_null(player.root_node)
	if root_node == null:
		return TYPE_NIL
	var np = NodePath(track_path)
	var target = root_node.get_node_or_null(NodePath(str(np.get_concatenated_names())))
	var sub = str(np.get_concatenated_subnames())
	if target == null or sub == "":
		return TYPE_NIL
	var v = target.get_indexed(NodePath(sub))
	return typeof(v)


func _transition(e) -> float:
	if e == null:
		return 1.0
	if typeof(e) in [TYPE_FLOAT, TYPE_INT]:
		return float(e)
	var s = str(e).to_lower()
	if s.is_valid_float():
		return s.to_float()
	return EASING.get(s, 1.0)


# ---------------------------------------------------------------- commands

func list_animations(p: Dictionary):
	var players = []
	if p.has("node_path") and str(p.node_path) != "":
		var pl = node(p.node_path, "AnimationPlayer|AnimationMixer")
		if u.is_error(pl): return pl
		players = [pl]
	else:
		var r = u.root()
		if r == null: return u.no_scene()
		for n in u.all_nodes(r):
			if n is AnimationPlayer:
				players.append(n)
	var out = []
	for pl in players:
		var anims = []
		for name in pl.get_animation_list():
			var a = pl.get_animation(name)
			anims.append({"name": str(name), "length": a.length, "loop_mode": ["none", "linear", "pingpong"][a.loop_mode], "tracks": a.get_track_count()})
		out.append({"player": u.rel(pl), "autoplay": pl.autoplay if pl is AnimationPlayer else "", "root_node": str(pl.root_node), "animations": anims})
	return {"players": out}


func create_animation(p: Dictionary):
	var e = need(p, ["node_path", "name"])
	if e: return e
	var player = u.find(str(p.node_path))
	var created_player = false
	if player == null:
		var pname = str(p.node_path).get_file()
		player = make_node("AnimationPlayer", p.get("parent", str(p.node_path).get_base_dir() if str(p.node_path).contains("/") else "."), pname)
		if u.is_error(player): return player
		created_player = true
	elif not player is AnimationPlayer:
		return err("'%s' is a %s, not an AnimationPlayer." % [p.node_path, player.get_class()], "Pass a new name to create an AnimationPlayer.", null, "WRONG_NODE_TYPE")
	var parts = _split(str(p.name))
	var lib_name = parts[0]
	var anim_name = parts[1]
	if not player.has_animation_library(lib_name):
		var nlib = AnimationLibrary.new()
		u.begin("Add animation library")
		u.ur().add_do_method(player, "add_animation_library", lib_name, nlib)
		u.ur().add_undo_method(player, "remove_animation_library", lib_name)
		u.commit()
	var lib = player.get_animation_library(lib_name)
	if lib.has_animation(anim_name):
		return err("Animation '%s' already exists." % p.name, "Use insert_keyframe to edit it or remove_animation first.", null, "ALREADY_EXISTS")
	var a = Animation.new()
	a.length = float(p.get("length", 1.0))
	a.step = float(p.get("step", 0.1))
	a.loop_mode = {"none": Animation.LOOP_NONE, "linear": Animation.LOOP_LINEAR, "pingpong": Animation.LOOP_PINGPONG}.get(str(p.get("loop_mode", "none")), Animation.LOOP_NONE)
	u.begin("Create animation " + str(p.name))
	u.ur().add_do_method(lib, "add_animation", anim_name, a)
	u.ur().add_undo_method(lib, "remove_animation", anim_name)
	if p.get("autoplay", false):
		u.ur().add_do_property(player, "autoplay", str(p.name))
		u.ur().add_undo_property(player, "autoplay", player.autoplay)
	u.commit()
	return {"player": u.rel(player), "animation": str(p.name), "length": a.length, "created_player": created_player,
		"tracks_relative_to": str(player.root_node) + " (from the player)"}


func get_animation(p: Dictionary):
	var r = _anim_or_error(p)
	if u.is_error(r): return r
	var a: Animation = r[1]
	var tracks = []
	for i in a.get_track_count():
		var keys = []
		for k in min(a.track_get_key_count(i), 200):
			keys.append({"time": a.track_get_key_time(i, k), "value": u.to_json(a.track_get_key_value(i, k)), "transition": a.track_get_key_transition(i, k)})
		var t = {"index": i, "path": str(a.track_get_path(i)), "type": TRACK_TYPES.find_key(a.track_get_type(i)), "keys": keys,
			"interpolation": INTERP.find_key(a.track_get_interpolation_type(i)), "enabled": a.track_is_enabled(i)}
		if a.track_get_type(i) == Animation.TYPE_VALUE:
			t["update_mode"] = ["continuous", "discrete", "capture"][a.value_track_get_update_mode(i)]
		tracks.append(t)
	return {"animation": p.name, "length": a.length, "loop_mode": ["none", "linear", "pingpong"][a.loop_mode], "step": a.step, "tracks": tracks}


func _add_track(a: Animation, path: String, type_name: String, interp: String, update_mode: String) -> int:
	var t = TRACK_TYPES.get(type_name, Animation.TYPE_VALUE)
	var idx = a.add_track(t)
	a.track_set_path(idx, NodePath(path))
	if t in [Animation.TYPE_VALUE, Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D, Animation.TYPE_BLEND_SHAPE]:
		a.track_set_interpolation_type(idx, INTERP.get(interp, Animation.INTERPOLATION_LINEAR))
	if t == Animation.TYPE_VALUE:
		a.value_track_set_update_mode(idx, {"continuous": Animation.UPDATE_CONTINUOUS, "discrete": Animation.UPDATE_DISCRETE, "capture": Animation.UPDATE_CAPTURE}.get(update_mode, Animation.UPDATE_CONTINUOUS))
	return idx


func add_animation_track(p: Dictionary):
	var e = need(p, ["node_path", "name", "track_path"])
	if e: return e
	var r = _anim_or_error(p)
	if u.is_error(r): return r
	var a: Animation = r[1]
	var tp = str(p.track_path)
	var type_name = str(p.get("track_type", "value"))
	if type_name in ["value", "bezier"] and not tp.contains(":"):
		return err("Value tracks need a property path like \"Sprite2D:position\".", "Format: <node path relative to the player's root>:<property>", null, "INVALID_ARGUMENT")
	var existing = a.find_track(NodePath(tp), TRACK_TYPES.get(type_name, Animation.TYPE_VALUE))
	if existing >= 0:
		return {"track_index": existing, "already_existed": true}
	var before = a.duplicate(true)
	var idx = _add_track(a, tp, type_name, str(p.get("interpolation", "linear")), str(p.get("update_mode", "continuous")))
	commit_anim(a, before, "Add track " + tp)
	var warn = ""
	var player = r[0]
	var root_node = player.get_node_or_null(player.root_node)
	if root_node and root_node.get_node_or_null(NodePath(str(NodePath(tp).get_concatenated_names()))) == null:
		warn = "Target node not found relative to the player's root (%s). Track paths are relative to that node." % u.rel(root_node)
	return {"track_index": idx, "path": tp, "type": type_name, "warning": warn}


func insert_keyframe(p: Dictionary):
	var e = need(p, ["node_path", "name"])
	if e: return e
	var r = _anim_or_error(p)
	if u.is_error(r): return r
	var player = r[0]
	var a: Animation = r[1]
	var before = a.duplicate(true)
	var idx = -1
	if p.has("track_index"):
		idx = int(p.track_index)
		if idx < 0 or idx >= a.get_track_count():
			return err("track_index %d out of range (%d tracks)." % [idx, a.get_track_count()])
	elif p.has("track_path"):
		var tp = str(p.track_path)
		for i in a.get_track_count():
			if str(a.track_get_path(i)) == tp:
				idx = i
				break
		if idx < 0:
			idx = _add_track(a, tp, "method" if p.has("method") else "value", "linear", "continuous")
	else:
		return err("Pass track_path or track_index.", "", null, "MISSING_ARGUMENT")
	var keys = p.get("keys", [])
	if keys.is_empty():
		if not p.has("time"):
			return err("Pass time+value or keys:[{time,value,easing}].", "", null, "MISSING_ARGUMENT")
		keys = [{"time": p.time, "value": p.get("value"), "easing": p.get("easing"), "method": p.get("method")}]
	var ttype = a.track_get_type(idx)
	var vtype = _target_type(player, str(a.track_get_path(idx))) if ttype == Animation.TYPE_VALUE else TYPE_NIL
	var inserted = []
	for k in keys:
		var t = float(k.get("time", 0))
		var trans = _transition(k.get("easing"))
		var raw = k.get("value")
		var ki = -1
		match ttype:
			Animation.TYPE_POSITION_3D:
				ki = a.position_track_insert_key(idx, t, u.parse_value(raw, TYPE_VECTOR3))
			Animation.TYPE_SCALE_3D:
				ki = a.scale_track_insert_key(idx, t, u.parse_value(raw, TYPE_VECTOR3))
			Animation.TYPE_ROTATION_3D:
				var q = u.parse_value(raw)
				if q is Vector3 or (q is Array and q.size() == 3):
					var v3 = u.parse_value(raw, TYPE_VECTOR3)
					q = Quaternion.from_euler(Vector3(deg_to_rad(v3.x), deg_to_rad(v3.y), deg_to_rad(v3.z)))
				ki = a.rotation_track_insert_key(idx, t, q)
			Animation.TYPE_BLEND_SHAPE:
				ki = a.blend_shape_track_insert_key(idx, t, float(raw))
			Animation.TYPE_METHOD:
				var m = str(k.get("method", p.get("method", "")))
				var args = u.parse_value(raw) if raw != null else []
				ki = a.track_insert_key(idx, t, {"method": m, "args": args if args is Array else [args]})
			Animation.TYPE_BEZIER:
				ki = a.bezier_track_insert_key(idx, t, float(raw))
			_:
				var v = u.parse_value(raw, vtype)
				if u.is_error(v): return v
				ki = a.track_insert_key(idx, t, v, trans)
		if ki >= 0 and ttype != Animation.TYPE_METHOD:
			a.track_set_key_transition(idx, ki, trans)
		if t > a.length:
			a.length = t
		inserted.append({"time": t, "easing": trans})
	commit_anim(a, before, "Insert keyframes")
	return {"track_index": idx, "track_path": str(a.track_get_path(idx)), "inserted": inserted, "length": a.length}


func remove_animation(p: Dictionary):
	var e = need(p, ["node_path", "name"])
	if e: return e
	var r = _anim_or_error(p)
	if u.is_error(r): return r
	var player = r[0]
	var a: Animation = r[1]
	if p.has("track_index"):
		var ti = int(p.track_index)
		if ti < 0 or ti >= a.get_track_count():
			return err("track_index out of range.")
		var before = a.duplicate(true)
		if p.has("key_index"):
			var ki = int(p.key_index)
			if ki < 0 or ki >= a.track_get_key_count(ti):
				return err("key_index out of range.")
			a.track_remove_key(ti, ki)
			commit_anim(a, before, "Remove key")
			return {"removed_key": ki, "track": ti}
		a.remove_track(ti)
		commit_anim(a, before, "Remove track")
		return {"removed_track": ti}
	var parts = _split(str(p.name))
	var lib = player.get_animation_library(parts[0])
	u.begin("Remove animation " + str(p.name))
	u.ur().add_do_method(lib, "remove_animation", parts[1])
	u.ur().add_undo_method(lib, "add_animation", parts[1], a)
	u.commit()
	return {"removed_animation": p.name}


# ---------------------------------------------------------------- SpriteFrames (AnimatedSprite2D/3D)

## Frame cells to use: null = all; [0, 2, 4]; "0-5"; "0,2,4"; "row:1" (needs cols).
func _frame_indices(spec, total: int, cols: int):
	var out = []
	if spec == null:
		return range(total)
	if typeof(spec) == TYPE_ARRAY:
		for v in spec:
			out.append(int(v))
	else:
		var s = str(spec).strip_edges()
		if s.begins_with("row:"):
			var row = s.substr(4).to_int()
			for c in cols:
				out.append(row * cols + c)
		else:
			for part in s.split(",", false):
				part = part.strip_edges()
				if part.contains("-"):
					var a = part.get_slice("-", 0).to_int()
					var b = part.get_slice("-", 1).to_int()
					var step = 1 if b >= a else -1
					for i in range(a, b + step, step):
						out.append(i)
				elif part.is_valid_int():
					out.append(part.to_int())
				else:
					return err("Invalid frames '%s'." % s, "Use [0,1,2], \"0-5\", \"0,2,4\" or \"row:1\".", null, "INVALID_ARGUMENT")
	for i in out:
		if i < 0 or i >= total:
			return err("Frame %d is outside the sheet (0-%d)." % [i, total - 1], "Cells are numbered left to right, top to bottom, starting at 0.", null, "INVALID_ARGUMENT")
	if out.is_empty():
		return err("No frames selected.", "", null, "INVALID_ARGUMENT")
	return out


func _load_texture(path_raw):
	var path = res_path({"path": path_raw})
	if not ResourceLoader.exists(path):
		return err("Texture not found: %s" % path, "Use search_files with pattern \"*.png\".", null, "NOT_FOUND")
	var t = load(path)
	if not t is Texture2D:
		return err("%s is not a texture." % path, "", null, "INVALID_TYPE")
	return t


func _sprite_textures(p: Dictionary):
	if p.has("textures"):
		var list = []
		for raw in p.textures:
			var t = _load_texture(raw)
			if u.is_error(t): return t
			list.append(t)
		if list.is_empty():
			return err("textures is empty.", "", null, "INVALID_ARGUMENT")
		return {"textures": list, "frame_size": list[0].get_size()}
	if not p.has("texture"):
		return err("Pass texture (a spritesheet) or textures (one image per frame).", "", null, "MISSING_ARGUMENT")
	var sheet = _load_texture(p.texture)
	if u.is_error(sheet): return sheet
	var size = sheet.get_size()
	var cell = Vector2.ZERO
	var cols = 1
	var rows = 1
	if p.has("frame_size"):
		var fs = u.parse_value(p.frame_size, TYPE_VECTOR2)
		if not fs is Vector2 or fs.x < 1 or fs.y < 1:
			return err("Invalid frame_size '%s'." % str(p.frame_size), "Pass \"Vector2(32, 32)\" or [32, 32].", null, "INVALID_ARGUMENT")
		cell = fs
		cols = int(size.x / fs.x)
		rows = int(size.y / fs.y)
		if cols < 1 or rows < 1:
			return err("frame_size %s is larger than the texture %s." % [str(fs), str(size)], "", null, "INVALID_ARGUMENT")
	else:
		cols = int(p.get("hframes", 1))
		rows = int(p.get("vframes", 1))
		if cols < 1 or rows < 1:
			return err("hframes and vframes must be >= 1.", "", null, "INVALID_ARGUMENT")
		cell = size / Vector2(cols, rows)
	var idx = _frame_indices(p.get("frames"), cols * rows, cols)
	if u.is_error(idx): return idx
	var list2 = []
	for i in idx:
		var at = AtlasTexture.new()
		at.atlas = sheet
		at.region = Rect2(Vector2(i % cols, i / cols) * cell, cell)
		list2.append(at)
	return {"textures": list2, "frame_size": cell, "grid": Vector2i(cols, rows), "cells": idx}


## fps/loop = null keeps the animation's current values when appending (defaults 10 / true otherwise).
func _fill_frames(sf: SpriteFrames, anim: String, textures: Array, fps, loop, replace: bool) -> void:
	var appending = sf.has_animation(anim) and not replace
	if not sf.has_animation(anim):
		sf.add_animation(anim)
	elif replace:
		sf.clear(anim)
	if fps != null or not appending:
		sf.set_animation_speed(anim, float(fps) if fps != null else 10.0)
	if loop != null or not appending:
		sf.set_animation_loop(anim, bool(loop) if loop != null else true)
	for t in textures:
		sf.add_frame(anim, t)


func _anim_summary(sf: SpriteFrames, anim: String) -> Dictionary:
	return {"frames": sf.get_frame_count(anim), "fps": sf.get_animation_speed(anim), "loop": sf.get_animation_loop(anim),
		"animations": Array(sf.get_animation_names())}


func _is_file_resource(r: Resource) -> bool:
	return r != null and r.resource_path.begins_with("res://") and not r.resource_path.contains("::")


## Undo/redo helper: make `target` hold exactly the animations of `src` (and save it if it is a file).
func copy_frames(target: SpriteFrames, src: SpriteFrames) -> void:
	for a in target.get_animation_names():
		if not src.has_animation(a):
			target.remove_animation(a)
	for a in src.get_animation_names():
		if target.has_animation(a):
			target.clear(a)
		else:
			target.add_animation(a)
		target.set_animation_speed(a, src.get_animation_speed(a))
		target.set_animation_loop(a, src.get_animation_loop(a))
		for i in src.get_frame_count(a):
			target.add_frame(a, src.get_frame_texture(a, i), src.get_frame_duration(a, i))
	if _is_file_resource(target):
		ResourceSaver.save(target)


func add_sprite_animation(p: Dictionary):
	var has_node = p.has("node_path") and str(p.node_path) != ""
	var has_file = p.has("resource_path") and str(p.resource_path) != ""
	if not has_node and not has_file:
		return err("Pass node_path (an AnimatedSprite2D/3D) or resource_path (a SpriteFrames .tres).", "", null, "MISSING_ARGUMENT")
	var anim = str(p.get("animation", "default")).strip_edges()
	if anim == "":
		return err("animation can't be empty.", "", null, "INVALID_ARGUMENT")
	var target = null
	if has_node:
		target = node(p.node_path, "AnimatedSprite2D|AnimatedSprite3D")
		if u.is_error(target): return target
	var src = _sprite_textures(p)
	if u.is_error(src): return src
	var fps = p.get("fps")
	var loop = p.get("loop")
	var replace = bool(p.get("replace", true))
	var out = {"animation": anim, "frames_added": src.textures.size(), "frame_size": src.frame_size}
	if src.has("grid"):
		out["grid"] = src.grid
		out["cells"] = src.cells

	if not has_node:
		var path = res_path(p, "resource_path")
		if path.get_extension() == "":
			path += ".tres"
		var sf = null
		if FileAccess.file_exists(path):
			sf = load(path)
			if not sf is SpriteFrames:
				return err("%s is a %s, not SpriteFrames." % [path, sf.get_class() if sf else "?"], "Pick another path.", null, "INVALID_TYPE")
		else:
			sf = SpriteFrames.new()
			sf.remove_animation("default")
		_fill_frames(sf, anim, src.textures, fps, loop, replace)
		u.ensure_dir_for(path)
		var se = ResourceSaver.save(sf, path)
		if se != OK:
			return err("Save failed (error %d)." % se)
		u.update_file(path)
		out.merge(_anim_summary(sf, anim))
		out["resource"] = path
		out["note"] = "Assign it with set_node_property {\"property\":\"sprite_frames\",\"value\":\"%s\"}." % path
		return out

	var old = target.sprite_frames
	var external = _is_file_resource(old)
	var sf2 = null
	var before = null
	if external:
		before = old.duplicate(true)
		sf2 = old
	elif old:
		sf2 = old.duplicate(true)
	else:
		sf2 = SpriteFrames.new()
		sf2.remove_animation("default") # an empty "default" would just be clutter
	_fill_frames(sf2, anim, src.textures, fps, loop, replace)
	var autoplay = bool(p.get("autoplay", false))
	u.begin("Add sprite animation '%s' to %s" % [anim, target.name])
	if external:
		# Edited in place: snapshot pattern (like commit_anim), the helper also saves the .tres.
		u.ur().add_do_method(self, "copy_frames", sf2, sf2.duplicate(true))
		u.ur().add_undo_method(self, "copy_frames", sf2, before)
	else:
		u.ur().add_do_property(target, "sprite_frames", sf2)
		u.ur().add_undo_property(target, "sprite_frames", old)
		u.ur().add_do_reference(sf2)
	# Keep the node pointing at an existing animation; optionally autoplay the new one.
	if autoplay or not sf2.has_animation(target.animation):
		u.ur().add_do_property(target, "animation", anim)
		u.ur().add_undo_property(target, "animation", target.animation)
	if autoplay:
		u.ur().add_do_property(target, "autoplay", anim)
		u.ur().add_undo_property(target, "autoplay", target.autoplay)
	u.commit()
	out["node"] = u.rel(target)
	out["sprite_frames"] = old.resource_path if external else "embedded in the scene"
	out.merge(_anim_summary(sf2, anim))
	if autoplay:
		out["autoplay"] = anim
	return out
