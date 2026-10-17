@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"

const SHOT_DIR = "res://tests/screenshots"


func get_commands() -> Dictionary:
	return {
		"run_tests": run_tests,
		"assert_node_exists": assert_node_exists,
		"assert_property": assert_property,
		"run_qa_scenario": run_qa_scenario,
		"capture_baseline_screenshot": capture_baseline_screenshot,
		"compare_screenshot": compare_screenshot,
	}


# ---------------------------------------------------------------- unit tests

func run_tests(p: Dictionary):
	var path = res_path(p) if p.has("path") else "res://tests"
	var files = []
	if path.ends_with(".gd"):
		files = [path]
	elif DirAccess.dir_exists_absolute(path):
		for f in u.list_files(path, ["gd"]):
			if f.get_file().begins_with("test_"):
				files.append(f)
	else:
		return err("Test path not found: %s" % path, "Create test files named test_*.gd in res://tests extending res://addons/godot_mcp/testing/mcp_test_case.gd.", null, "NOT_FOUND")
	var filter = str(p.get("filter", ""))
	var results = []
	var passed = 0
	var failed = 0
	var t0 = Time.get_ticks_msec()
	for f in files:
		var scr = ResourceLoader.load(f, "", ResourceLoader.CACHE_MODE_REPLACE)
		if scr == null or not scr.can_instantiate():
			results.append({"file": f, "test": "<load>", "passed": false, "failures": ["Script failed to compile."] + logs.errors_since(0).slice(-3)})
			failed += 1
			continue
		if not scr.is_tool():
			results.append({"file": f, "test": "<load>", "passed": false, "failures": ["Test scripts must start with @tool to run inside the editor."]})
			failed += 1
			continue
		var inst = scr.new()
		var is_node = inst is Node
		if is_node:
			plugin.add_child(inst)
		if "editor_root" in inst:
			inst.editor_root = u.root()
		if inst.has_method("before_all"):
			await inst.before_all()
		for m in scr.get_script_method_list():
			var mname = str(m.name)
			if not mname.begins_with("test_") or (filter != "" and not mname.contains(filter)):
				continue
			if "_failures" in inst:
				inst._failures = []
			if inst.has_method("before_each"):
				await inst.before_each()
			var mark = logs.mark()
			var ts = Time.get_ticks_usec()
			await inst.call(mname)
			var ms = (Time.get_ticks_usec() - ts) / 1000.0
			if inst.has_method("after_each"):
				await inst.after_each()
			var fails = inst._failures.duplicate() if "_failures" in inst else []
			fails.append_array(logs.errors_since(mark))
			var ok = fails.is_empty()
			if ok: passed += 1
			else: failed += 1
			results.append({"file": f, "test": mname, "passed": ok, "ms": snappedf(ms, 0.01), "failures": fails})
		if inst.has_method("after_all"):
			await inst.after_all()
		if is_node:
			inst.queue_free()
	return {"passed": passed, "failed": failed, "total": passed + failed, "ms": Time.get_ticks_msec() - t0, "files": files.size(), "results": results}


# ---------------------------------------------------------------- assertions

func _get_value(p: Dictionary, with_prop: bool):
	if use_runtime(p):
		var q = {"node_path": p.get("node_path")}
		if with_prop:
			q["property"] = p.get("property")
		var r = await rt("get_value", q)
		if u.is_error(r):
			return r
		r["target"] = "runtime"
		# values come back JSON-encoded; re-decode strings like "Vector2(1, 2)"
		if r.has("value") and typeof(r.value) == TYPE_STRING:
			var dv = str_to_var(r.value)
			if dv != null:
				r["value"] = dv
		return r
	var n = u.find(str(p.get("node_path", "")))
	if u.root() == null:
		return u.no_scene()
	if n == null:
		return {"exists": false, "target": "editor"}
	var out = {"exists": true, "target": "editor", "path": u.rel(n)}
	if with_prop:
		out["value"] = n.get_indexed(NodePath(str(p.property)))
	return out


func assert_node_exists(p: Dictionary):
	var r = await _get_value(p, false)
	if u.is_error(r):
		return r
	var want = bool(p.get("should_exist", true))
	var ok = r.exists == want
	return {"passed": ok, "node_path": p.get("node_path"), "exists": r.exists, "target": r.target,
		"message": "OK" if ok else ("Node '%s' %s" % [p.get("node_path"), "does not exist" if want else "exists but should not"])}


func compare(actual, expected_raw, op: String, tol: float) -> bool:
	var expected = u.parse_value(expected_raw, typeof(actual))
	match op:
		"==":
			if typeof(actual) == TYPE_FLOAT or typeof(expected) == TYPE_FLOAT:
				return absf(float(actual) - float(expected)) < 0.000001
			return typeof(actual) == typeof(expected) and actual == expected
		"!=":
			return not (typeof(actual) == typeof(expected) and actual == expected)
		"<": return actual < expected
		">": return actual > expected
		"<=": return actual <= expected
		">=": return actual >= expected
		"contains":
			if typeof(actual) in [TYPE_STRING, TYPE_STRING_NAME]:
				return str(actual).contains(str(expected_raw))
			if typeof(actual) == TYPE_ARRAY or typeof(actual) == TYPE_DICTIONARY:
				return actual.has(expected)
			return false
		"approx":
			if actual is Vector2 or actual is Vector3:
				return actual.distance_to(expected) <= tol
			if actual is Color:
				return absf(actual.r - expected.r) <= tol and absf(actual.g - expected.g) <= tol and absf(actual.b - expected.b) <= tol and absf(actual.a - expected.a) <= tol
			return absf(float(actual) - float(expected)) <= tol
	return false


func assert_property(p: Dictionary):
	var e = need(p, ["node_path", "property"])
	if e: return e
	var r = await _get_value(p, true)
	if u.is_error(r):
		return r
	if not r.exists:
		return {"passed": false, "message": "Node '%s' not found (%s)." % [p.node_path, r.target]}
	var op = str(p.get("op", "=="))
	var ok = compare(r.value, p.get("expected"), op, float(p.get("tolerance", 0.01)))
	return {"passed": ok, "target": r.target, "node_path": p.node_path, "property": p.property, "actual": u.to_json(r.value),
		"expected": p.get("expected"), "op": op, "message": "OK" if ok else "Assertion failed: %s %s %s" % [u.to_json(r.value), op, p.get("expected")]}


func run_qa_scenario(p: Dictionary):
	var steps = p.get("steps", [])
	var report = []
	var t0 = Time.get_ticks_msec()
	for i in steps.size():
		var s = steps[i]
		var kind = str(s.get("type", ""))
		var r = null
		var ok = true
		match kind:
			"assert":
				var q = s.duplicate()
				q["target"] = "runtime"
				r = await assert_property(q)
				ok = not u.is_error(r) and r.passed
			"assert_exists":
				var q2 = s.duplicate()
				q2["target"] = "runtime"
				r = await assert_node_exists(q2)
				ok = not u.is_error(r) and r.passed
			"screenshot":
				r = await rt("screenshot", {"max_width": 640})
				if not u.is_error(r):
					r = {"captured": true, "width": r.width}
			_:
				r = await rt("sequence", {"steps": [s]}, 120000)
				ok = not u.is_error(r)
		var entry = {"step": i, "type": kind, "passed": ok}
		if u.is_error(r):
			entry["error"] = r["__error"].message
		elif r is Dictionary and r.has("message") and kind.begins_with("assert"):
			entry["message"] = r.message
		report.append(entry)
		if not ok:
			var out = {"passed": false, "failed_step": i, "steps": report, "ms": Time.get_ticks_msec() - t0}
			if p.get("screenshot_on_fail", true):
				var shot = await rt("screenshot", {"max_width": 960})
				if not u.is_error(shot):
					out["image_base64"] = shot.image_base64
			return out
	return {"passed": true, "steps": report, "ms": Time.get_ticks_msec() - t0}


# ---------------------------------------------------------------- visual regression

func _capture(source: String):
	if source == "runtime":
		var r = await rt("screenshot", {"max_width": 0})
		if u.is_error(r):
			return r
		var img = Image.new()
		img.load_png_from_buffer(Marshalls.base64_to_raw(r.image_base64))
		return img
	if DisplayServer.get_name() == "headless":
		return err("Editor is headless; nothing to capture.", "Use source=runtime with a windowed game.", null, "NO_RENDERING")
	var which = {"editor_2d": "2d", "editor_3d": "3d"}.get(source, "window")
	var editor_handler = null
	for h in plugin.handlers:
		if h.has_method("capture_editor_image"):
			editor_handler = h
	var im = await editor_handler.capture_editor_image(which)
	if im == null or im.is_empty():
		return err("Could not capture %s." % source)
	return im


func capture_baseline_screenshot(p: Dictionary):
	var e = need(p, ["name"])
	if e: return e
	var img = await _capture(str(p.get("source", "runtime")))
	if u.is_error(img):
		return img
	var path = SHOT_DIR.path_join(str(p.name).validate_filename() + ".png")
	u.ensure_dir_for(path)
	var se = img.save_png(path)
	if se != OK:
		return err("Could not save baseline (error %d)." % se)
	return {"saved": path, "width": img.get_width(), "height": img.get_height()}


func compare_screenshot(p: Dictionary):
	var e = need(p, ["name"])
	if e: return e
	var path = SHOT_DIR.path_join(str(p.name).validate_filename() + ".png")
	if not FileAccess.file_exists(path):
		return err("No baseline '%s'." % p.name, "Create it with capture_baseline_screenshot.", null, "NOT_FOUND")
	var base = Image.load_from_file(ProjectSettings.globalize_path(path))
	var cur = await _capture(str(p.get("source", "runtime")))
	if u.is_error(cur):
		return cur
	base.convert(Image.FORMAT_RGBA8)
	cur.convert(Image.FORMAT_RGBA8)
	var resized = false
	if cur.get_size() != base.get_size():
		cur.resize(base.get_width(), base.get_height(), Image.INTERPOLATE_BILINEAR)
		resized = true
	var tol = float(p.get("pixel_tolerance", 0.05))
	var threshold = float(p.get("threshold", 0.01))
	var diff = Image.create(base.get_width(), base.get_height(), false, Image.FORMAT_RGBA8)
	var bad = 0
	var w = base.get_width()
	var h = base.get_height()
	var step = 1 if w * h <= 1500000 else 2
	var total = 0
	for y in range(0, h, step):
		for x in range(0, w, step):
			total += 1
			var a = base.get_pixel(x, y)
			var b = cur.get_pixel(x, y)
			if absf(a.r - b.r) > tol or absf(a.g - b.g) > tol or absf(a.b - b.b) > tol or absf(a.a - b.a) > tol:
				bad += 1
				diff.set_pixel(x, y, Color(1, 0, 0, 1))
			else:
				diff.set_pixel(x, y, Color(a.r * 0.3, a.g * 0.3, a.b * 0.3, 1))
	var ratio = float(bad) / max(1, total)
	return {"passed": ratio <= threshold, "diff_ratio": snappedf(ratio, 0.00001), "differing_pixels": bad * step * step,
		"threshold": threshold, "baseline": path, "resized_current": resized, "diff_image_base64": u.image_to_base64(diff, 960)}
