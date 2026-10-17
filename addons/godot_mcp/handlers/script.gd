@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"


func get_commands() -> Dictionary:
	return {
		"read_script": read_script,
		"create_script": create_script,
		"edit_script": edit_script,
		"attach_script": attach_script,
		"detach_script": detach_script,
		"validate_script": validate_script,
		"search_scripts": search_scripts,
		"list_scripts": list_scripts,
	}


func read_script(p: Dictionary):
	var path = res_path(p)
	var txt = u.read_text(path)
	if txt == null:
		return err("File not found: %s" % path, "Use list_scripts or search_files to find scripts.", null, "NOT_FOUND")
	var lines = str(txt).split("\n")
	var a = max(1, int(p.get("start_line", 1)))
	var b = min(lines.size(), int(p.get("end_line", lines.size())))
	var out = []
	for i in range(a - 1, b):
		out.append(("%4d| " % (i + 1) + lines[i]) if p.get("line_numbers", false) else lines[i])
	return {"path": path, "total_lines": lines.size(), "from": a, "to": b, "content": "\n".join(out)}


func _template(base: String, cls: String) -> String:
	var t = "extends %s\n" % base
	if cls != "":
		t = "class_name %s\n%s" % [cls, t]
	t += "\n\n"
	if ClassDB.is_parent_class(base, "Node") or base == "Node":
		t += "func _ready() -> void:\n\tpass\n\n\nfunc _process(delta: float) -> void:\n\tpass\n"
	return t


func create_script(p: Dictionary):
	var e = need(p, ["path"])
	if e: return e
	var path = res_path(p)
	if path.get_extension() == "":
		path += ".gd"
	if FileAccess.file_exists(path) and not p.get("overwrite", false):
		return err("File exists: %s" % path, "Use edit_script, or pass overwrite=true.", null, "ALREADY_EXISTS")
	var base = str(p.get("extends", "Node"))
	var content = str(p.content) if p.has("content") and p.content != null else _template(base, str(p.get("class_name", "")))
	var we = u.write_text(path, content)
	if we != OK:
		return err("Could not write %s (error %d)." % [path, we])
	u.update_file(path)
	var out = {"created": path, "lines": content.split("\n").size()}
	var v = _validate_source(content, path)
	if not v.valid:
		out["validation"] = v
	if p.has("attach_to") and str(p.attach_to) != "":
		var r = attach_script({"node_path": p.attach_to, "path": path})
		out["attach"] = r
	return out


func _reload_script(path: String, content: String) -> void:
	if ResourceLoader.has_cached(path):
		var s = load(path)
		if s is Script:
			s.source_code = content
			s.reload(true)
	u.update_file(path)


func edit_script(p: Dictionary):
	var path = res_path(p)
	var txt = u.read_text(path)
	if txt == null:
		return err("File not found: %s" % path, "Create it with create_script.", null, "NOT_FOUND")
	var code = str(txt)
	var new_code = code
	var mode = ""
	if p.has("content") and p.content != null:
		new_code = str(p.content)
		mode = "replace_all"
	elif p.has("search"):
		var s = str(p.search)
		var count = code.count(s)
		if count == 0:
			var hint = ""
			var first = s.strip_edges().split("\n")[0].strip_edges()
			var idx = code.find(first)
			if idx >= 0:
				hint = "First line found at line %d; check indentation (tabs vs spaces) and exact whitespace." % (code.substr(0, idx).count("\n") + 1)
			return err("Search text not found in %s." % path, hint if hint != "" else "Use read_script to copy the exact text.", null, "NOT_FOUND")
		if count > 1 and not p.get("replace_all", false):
			return err("Search text found %d times." % count, "Add more context to make it unique, or pass replace_all=true.", null, "AMBIGUOUS")
		new_code = code.replace(s, str(p.get("replace", ""))) if p.get("replace_all", false) else _replace_first(code, s, str(p.get("replace", "")))
		mode = "search_replace (%d)" % (count if p.get("replace_all", false) else 1)
	elif p.has("start_line"):
		var lines = Array(code.split("\n"))
		var a = int(p.start_line) - 1
		var ins = Array(str(p.get("text", "")).split("\n"))
		if a < 0 or a > lines.size():
			return err("start_line out of range (file has %d lines)." % lines.size())
		if p.get("insert", false) or not p.has("end_line"):
			for i in ins.size():
				lines.insert(a + i, ins[i])
			mode = "insert at %d" % (a + 1)
		else:
			var b = min(int(p.end_line), lines.size())
			for i in range(b - a):
				lines.remove_at(a)
			for i in ins.size():
				lines.insert(a + i, ins[i])
			mode = "replace lines %d-%d" % [a + 1, b]
		new_code = "\n".join(PackedStringArray(lines))
	else:
		return err("Nothing to do.", "Pass content, or search+replace, or start_line(+end_line)+text.", null, "MISSING_ARGUMENT")
	var we = u.write_text(path, new_code)
	if we != OK:
		return err("Write failed (error %d)." % we)
	_reload_script(path, new_code)
	var out = {"edited": path, "mode": mode, "lines": new_code.split("\n").size()}
	if path.ends_with(".gd"):
		out["validation"] = _validate_source(new_code, path)
	return out


func _replace_first(s: String, what: String, with: String) -> String:
	var i = s.find(what)
	return s.substr(0, i) + with + s.substr(i + what.length())


func attach_script(p: Dictionary):
	var e = need(p, ["node_path", "path"])
	if e: return e
	var n = node(p.node_path)
	if u.is_error(n): return n
	var path = res_path(p)
	if not ResourceLoader.exists(path):
		return err("Script not found: %s" % path, "Create it with create_script.", null, "NOT_FOUND")
	var s = load(path)
	if not s is Script:
		return err("%s is not a script." % path)
	var base = str(s.get_instance_base_type())
	if base != "" and not n.is_class(base):
		return err("Script extends %s but node is %s." % [base, n.get_class()], "Use change_node_type, or attach to a %s." % base, null, "TYPE_MISMATCH")
	var old = n.get_script()
	u.begin("Attach script to " + str(n.name))
	u.ur().add_do_method(n, "set_script", s)
	u.ur().add_undo_method(n, "set_script", old)
	u.commit()
	return {"node": u.rel(n), "script": path}


func detach_script(p: Dictionary):
	var n = node(p.get("node_path"))
	if u.is_error(n): return n
	var old = n.get_script()
	if old == null:
		return {"node": u.rel(n), "note": "Node had no script."}
	u.begin("Detach script from " + str(n.name))
	u.ur().add_do_method(n, "set_script", null)
	u.ur().add_undo_method(n, "set_script", old)
	u.commit()
	return {"node": u.rel(n), "detached": old.resource_path}


func _validate_source(source: String, path: String = "") -> Dictionary:
	# In-process compile (fast). Errors text is captured on Godot 4.5+ via Logger.
	var mark = logs.mark()
	var gd = GDScript.new()
	gd.source_code = source
	var code = gd.reload()
	if code == OK:
		return {"valid": true}
	var errors = []
	for m in logs.errors_since(mark):
		errors.append(m)
	if errors.is_empty():
		errors = _check_only(source, path)
	return {"valid": false, "error_code": error_string(code), "errors": errors}


## Fallback for Godot < 4.5: run the editor binary in --check-only mode to get messages with line numbers.
func _check_only(source: String, path: String) -> Array:
	var tmp = "res://.godot/mcp_validate_%d.gd" % Time.get_ticks_usec()
	u.write_text(tmp, source)
	var output = []
	OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--check-only", "--script", ProjectSettings.globalize_path(tmp)], output, true)
	DirAccess.remove_absolute(tmp)
	var errors = []
	var lines = "\n".join(output).split("\n")
	for i in lines.size():
		var l = lines[i]
		if l.contains("Parse Error") or l.contains("Compile Error") or l.contains("SCRIPT ERROR"):
			var msg = l.replace("SCRIPT ERROR:", "").strip_edges()
			if i + 1 < lines.size() and lines[i + 1].contains(".gd:"):
				var at = lines[i + 1]
				var ln = at.get_slice(":", at.get_slice_count(":") - 1).to_int()
				msg += " (line %d)" % ln
			if not msg.begins_with("Compile Error: Failed to compile depended"):
				errors.append(msg)
	return errors if errors.size() > 0 else ["Compile failed (no message captured)."]


func validate_script(p: Dictionary):
	var source = ""
	var path = ""
	if p.has("content") and p.content != null:
		source = str(p.content)
	elif p.has("path"):
		path = res_path(p)
		var t = u.read_text(path)
		if t == null:
			return err("File not found: %s" % path, "", null, "NOT_FOUND")
		source = str(t)
	else:
		return err("Pass path or content.", "", null, "MISSING_ARGUMENT")
	if path.ends_with(".cs"):
		return {"path": path, "valid": null, "note": "C# scripts are validated by building the .NET project (dotnet build), not by the GDScript compiler."}
	var v = _validate_source(source, path)
	v["path"] = path
	return v


func search_scripts(p: Dictionary):
	var e = need(p, ["query"])
	if e: return e
	var exts = p.get("extensions", ["gd", "cs", "gdshader"])
	var path = res_path(p) if p.has("path") else "res://"
	var max_results = int(p.get("max_results", 200))
	var re = null
	if p.get("regex", false):
		re = RegEx.new()
		if re.compile(str(p.query)) != OK:
			return err("Invalid regex.", "", null, "INVALID_ARGUMENT")
	var q = str(p.query)
	var results = []
	for f in u.list_files(path, exts):
		var txt = u.read_text(f)
		if txt == null:
			continue
		var lines = str(txt).split("\n")
		for i in lines.size():
			var hit = re.search(lines[i]) != null if re != null else lines[i].contains(q)
			if hit:
				results.append({"file": f, "line": i + 1, "text": lines[i].strip_edges().left(200)})
				if results.size() >= max_results:
					return {"count": results.size(), "results": results, "truncated": true}
	return {"count": results.size(), "results": results, "truncated": false}


func list_scripts(p: Dictionary):
	var path = res_path(p) if p.has("path") else "res://"
	var usage = {}
	var r = u.root()
	if r:
		for n in u.all_nodes(r):
			var s = n.get_script()
			if s and s.resource_path != "":
				if not usage.has(s.resource_path):
					usage[s.resource_path] = []
				usage[s.resource_path].append(u.rel(n))
	var out = []
	for f in u.list_files(path, ["gd", "cs"], true, [], true):
		var txt = u.read_text(f)
		var info = {"path": f}
		if txt != null:
			var lines = str(txt).split("\n")
			info["lines"] = lines.size()
			for l in lines.slice(0, 30):
				if l.begins_with("class_name "):
					info["class_name"] = l.substr(11).strip_edges().get_slice(" ", 0)
				elif l.begins_with("extends "):
					info["extends"] = l.substr(8).strip_edges()
				elif l.strip_edges() == "@tool":
					info["tool"] = true
		if usage.has(f):
			info["used_by"] = usage[f]
		out.append(info)
	return {"count": out.size(), "scripts": out}
