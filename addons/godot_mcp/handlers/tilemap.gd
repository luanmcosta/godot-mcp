@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"
## Supports TileMapLayer (Godot 4.3+) and the legacy multi-layer TileMap.


func get_commands() -> Dictionary:
	return {
		"set_tile_cell": set_tile_cell,
		"fill_tile_rect": fill_tile_rect,
		"get_tile_cell": get_tile_cell,
		"get_used_cells": get_used_cells,
		"clear_tiles": clear_tiles,
		"get_tileset_info": get_tileset_info,
	}


class Cells:
	var n: Node
	var layer: int
	var legacy: bool

	func _init(node: Node, l: int) -> void:
		n = node
		layer = l
		legacy = not node.is_class("TileMapLayer")

	func set_cell(c: Vector2i, src: int, atlas: Vector2i, alt: int) -> void:
		if legacy: n.set_cell(layer, c, src, atlas, alt)
		else: n.set_cell(c, src, atlas, alt)

	func source(c: Vector2i) -> int:
		return n.get_cell_source_id(layer, c) if legacy else n.get_cell_source_id(c)

	func atlas(c: Vector2i) -> Vector2i:
		return n.get_cell_atlas_coords(layer, c) if legacy else n.get_cell_atlas_coords(c)

	func alt(c: Vector2i) -> int:
		return n.get_cell_alternative_tile(layer, c) if legacy else n.get_cell_alternative_tile(c)

	func used(src: int = -1, atlas_c: Vector2i = Vector2i(-1, -1)) -> Array:
		if legacy:
			return n.get_used_cells_by_id(layer, src, atlas_c) if src >= 0 else n.get_used_cells(layer)
		return n.get_used_cells_by_id(src, atlas_c) if src >= 0 else n.get_used_cells()

	func data(c: Vector2i):
		return n.get_cell_tile_data(layer, c) if legacy else n.get_cell_tile_data(c)


func _cells(p: Dictionary):
	var n = node(p.get("node_path"), "TileMapLayer|TileMap")
	if u.is_error(n): return n
	if n.tile_set == null:
		return err("%s has no TileSet." % n.name, "Assign one: set_node_property tile_set=\"res://tiles.tres\".", null, "NO_TILESET")
	return Cells.new(n, int(p.get("layer", 0)))


func _apply(cm: Cells, changes: Array, action: String) -> void:
	# changes: [coords, src, atlas, alt]
	u.begin(action)
	for ch in changes:
		var c: Vector2i = ch[0]
		if cm.legacy:
			u.ur().add_do_method(cm.n, "set_cell", cm.layer, c, ch[1], ch[2], ch[3])
			u.ur().add_undo_method(cm.n, "set_cell", cm.layer, c, cm.source(c), cm.atlas(c), cm.alt(c))
		else:
			u.ur().add_do_method(cm.n, "set_cell", c, ch[1], ch[2], ch[3])
			u.ur().add_undo_method(cm.n, "set_cell", c, cm.source(c), cm.atlas(c), cm.alt(c))
	u.commit()


func set_tile_cell(p: Dictionary):
	var cm = _cells(p)
	if u.is_error(cm): return cm
	var changes = []
	var list = p.get("cells", [])
	if list.is_empty():
		if not p.has("coords"):
			return err("Pass coords (single) or cells (batch).", "", null, "MISSING_ARGUMENT")
		list = [p]
	for c in list:
		var coords = u.parse_value(c.get("coords"), TYPE_VECTOR2I)
		if not coords is Vector2i:
			return err("Invalid coords: %s" % c.get("coords"))
		var src = int(c.get("source_id", p.get("source_id", 0)))
		var atlas = u.parse_value(c.get("atlas_coords", p.get("atlas_coords", [0, 0])), TYPE_VECTOR2I)
		var alt = int(c.get("alternative", p.get("alternative", 0)))
		if src >= 0 and not cm.n.tile_set.has_source(src):
			return err("TileSet has no source id %d." % src, "Use get_tileset_info to see sources and tiles.", null, "INVALID_ARGUMENT")
		if src < 0:
			atlas = Vector2i(-1, -1)
			alt = -1
		changes.append([coords, src, atlas, alt])
	_apply(cm, changes, "Set %d tile(s)" % changes.size())
	return {"node": u.rel(cm.n), "cells_set": changes.size()}


func fill_tile_rect(p: Dictionary):
	var e = need(p, ["node_path", "from", "to"])
	if e: return e
	var cm = _cells(p)
	if u.is_error(cm): return cm
	var a = u.parse_value(p.from, TYPE_VECTOR2I)
	var b = u.parse_value(p.to, TYPE_VECTOR2I)
	var x0 = min(a.x, b.x); var x1 = max(a.x, b.x); var y0 = min(a.y, b.y); var y1 = max(a.y, b.y)
	if (x1 - x0 + 1) * (y1 - y0 + 1) > 100000:
		return err("Rectangle too large (max 100000 cells).")
	var border = bool(p.get("border_only", false))
	var coords = []
	for x in range(x0, x1 + 1):
		for y in range(y0, y1 + 1):
			if border and x != x0 and x != x1 and y != y0 and y != y1:
				continue
			coords.append(Vector2i(x, y))
	if p.has("terrain_set"):
		if cm.legacy:
			return err("Terrain painting via MCP supports TileMapLayer only.", "Convert the TileMap to TileMapLayers (Godot 4.3+).")
		var before = []
		for c in coords:
			before.append([c, cm.source(c), cm.atlas(c), cm.alt(c)])
		cm.n.set_cells_terrain_connect(coords, int(p.terrain_set), int(p.get("terrain", 0)))
		u.begin("Paint terrain")
		for b2 in before:
			u.ur().add_undo_method(cm.n, "set_cell", b2[0], b2[1], b2[2], b2[3])
		u.ur().add_do_method(cm.n, "set_cells_terrain_connect", coords, int(p.terrain_set), int(p.get("terrain", 0)))
		u.commit()
		return {"node": u.rel(cm.n), "terrain_cells": coords.size()}
	var src = int(p.get("source_id", 0))
	var atlas = u.parse_value(p.get("atlas_coords", [0, 0]), TYPE_VECTOR2I)
	var alt = int(p.get("alternative", 0))
	if src < 0:
		atlas = Vector2i(-1, -1)
		alt = -1
	var changes = []
	for c in coords:
		changes.append([c, src, atlas, alt])
	_apply(cm, changes, "Fill tiles")
	return {"node": u.rel(cm.n), "cells": changes.size(), "erased": src < 0}


func _cell_info(cm: Cells, c: Vector2i) -> Dictionary:
	var d = {"coords": [c.x, c.y], "source_id": cm.source(c)}
	if d.source_id >= 0:
		var at = cm.atlas(c)
		d["atlas_coords"] = [at.x, at.y]
		d["alternative"] = cm.alt(c)
		var td = cm.data(c)
		if td:
			var custom = {}
			for i in cm.n.tile_set.get_custom_data_layers_count():
				var nm = cm.n.tile_set.get_custom_data_layer_name(i)
				custom[nm] = u.to_json(td.get_custom_data(nm))
			if custom.size() > 0:
				d["custom_data"] = custom
			if td.terrain_set >= 0:
				d["terrain"] = {"set": td.terrain_set, "terrain": td.terrain}
	return d


func get_tile_cell(p: Dictionary):
	var cm = _cells(p)
	if u.is_error(cm): return cm
	var list = p.get("cells", [])
	if list.is_empty() and p.has("coords"):
		list = [p.coords]
	var out = []
	for c in list:
		var v = u.parse_value(c, TYPE_VECTOR2I)
		if v is Vector2i:
			out.append(_cell_info(cm, v))
	return {"node": u.rel(cm.n), "cells": out}


func get_used_cells(p: Dictionary):
	var cm = _cells(p)
	if u.is_error(cm): return cm
	var src = int(p.get("source_id", -1))
	var atlas = u.parse_value(p.get("atlas_coords", [-1, -1]), TYPE_VECTOR2I)
	var cells = cm.used(src, atlas)
	var limit = int(p.get("limit", 2000))
	var out = []
	for i in min(limit, cells.size()):
		out.append(_cell_info(cm, cells[i]))
	var rect = cm.n.get_used_rect(cm.layer) if cm.legacy else cm.n.get_used_rect()
	return {"node": u.rel(cm.n), "count": cells.size(), "used_rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y], "cells": out, "truncated": cells.size() > limit}


func clear_tiles(p: Dictionary):
	var cm = _cells(p)
	if u.is_error(cm): return cm
	var cells = cm.used()
	if p.has("from") and p.has("to"):
		var a = u.parse_value(p.from, TYPE_VECTOR2I)
		var b = u.parse_value(p.to, TYPE_VECTOR2I)
		var r = Rect2i(Vector2i(min(a.x, b.x), min(a.y, b.y)), Vector2i(abs(b.x - a.x) + 1, abs(b.y - a.y) + 1))
		cells = cells.filter(func(c): return r.has_point(c))
	var changes = []
	for c in cells:
		changes.append([c, -1, Vector2i(-1, -1), -1])
	_apply(cm, changes, "Clear tiles")
	return {"node": u.rel(cm.n), "cleared": changes.size()}


func get_tileset_info(p: Dictionary):
	var ts: TileSet = null
	if p.has("tileset_path") and str(p.tileset_path) != "":
		ts = load(str(p.tileset_path)) if ResourceLoader.exists(str(p.tileset_path)) else null
	elif p.has("node_path"):
		var n = node(p.node_path, "TileMapLayer|TileMap")
		if u.is_error(n): return n
		ts = n.tile_set
	if ts == null:
		return err("No TileSet found.", "Pass node_path of a TileMapLayer with a tile_set, or tileset_path.", null, "NOT_FOUND")
	var sources = []
	for i in ts.get_source_count():
		var sid = ts.get_source_id(i)
		var src = ts.get_source(sid)
		var d = {"id": sid, "type": src.get_class()}
		if src is TileSetAtlasSource:
			d["texture"] = src.texture.resource_path if src.texture else null
			d["texture_region_size"] = u.to_json(src.texture_region_size)
			var tiles = []
			for t in src.get_tiles_count():
				var ac = src.get_tile_id(t)
				tiles.append([ac.x, ac.y])
			d["tiles"] = tiles.slice(0, 300)
			d["tile_count"] = tiles.size()
		elif src is TileSetScenesCollectionSource:
			var scenes = []
			for s in src.get_scene_tiles_count():
				var id = src.get_scene_tile_id(s)
				var sc = src.get_scene_tile_scene(id)
				scenes.append({"id": id, "scene": sc.resource_path if sc else null})
			d["scenes"] = scenes
		sources.append(d)
	var terrains = []
	for s in ts.get_terrain_sets_count():
		var tlist = []
		for t in ts.get_terrains_count(s):
			tlist.append({"index": t, "name": ts.get_terrain_name(s, t), "color": u.to_json(ts.get_terrain_color(s, t))})
		terrains.append({"set": s, "mode": ts.get_terrain_set_mode(s), "terrains": tlist})
	var custom = []
	for i in ts.get_custom_data_layers_count():
		custom.append({"name": ts.get_custom_data_layer_name(i), "type": type_string(ts.get_custom_data_layer_type(i))})
	return {"tile_size": u.to_json(ts.tile_size), "tile_shape": ts.tile_shape, "sources": sources, "terrain_sets": terrains,
		"physics_layers": ts.get_physics_layers_count(), "navigation_layers": ts.get_navigation_layers_count(), "custom_data_layers": custom,
		"path": ts.resource_path}
