@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"


func get_commands() -> Dictionary:
	return {
		"list_export_presets": list_export_presets,
		"export_project": export_project,
		"get_export_templates_info": get_export_templates_info,
	}


func _presets() -> Array:
	var cfg = ConfigFile.new()
	if cfg.load("res://export_presets.cfg") != OK:
		return []
	var out = []
	for sec in cfg.get_sections():
		if not sec.begins_with("preset.") or sec.ends_with(".options"):
			continue
		out.append({"name": cfg.get_value(sec, "name", ""), "platform": cfg.get_value(sec, "platform", ""), "runnable": cfg.get_value(sec, "runnable", false),
			"export_path": cfg.get_value(sec, "export_path", ""), "export_filter": cfg.get_value(sec, "export_filter", ""),
			"include_filter": cfg.get_value(sec, "include_filter", ""), "exclude_filter": cfg.get_value(sec, "exclude_filter", ""), "section": sec})
	return out


func list_export_presets(_p: Dictionary):
	var pr = _presets()
	if pr.is_empty():
		return {"presets": [], "hint": "No export_presets.cfg. Create presets in Project > Export (one-time setup per platform)."}
	return {"presets": pr}


func _version_dir() -> String:
	var v = Engine.get_version_info()
	var s = "%d.%d" % [v.major, v.minor]
	if v.patch > 0:
		s += ".%d" % v.patch
	return s + "." + str(v.status)


func _templates_dir() -> String:
	return EditorInterface.get_editor_paths().get_data_dir().path_join("export_templates").path_join(_version_dir())


func get_export_templates_info(_p: Dictionary):
	var dir = _templates_dir()
	var files = []
	if DirAccess.dir_exists_absolute(dir):
		for f in DirAccess.get_files_at(dir):
			files.append(f)
	var platforms = {
		"Windows": files.any(func(f): return f.begins_with("windows_")),
		"Linux": files.any(func(f): return f.begins_with("linux_")),
		"macOS": files.has("macos.zip"),
		"Web": files.any(func(f): return f.begins_with("web_")),
		"Android": files.any(func(f): return f.begins_with("android_")),
		"iOS": files.has("ios.zip"),
	}
	return {"version": _version_dir(), "templates_dir": dir, "installed": files.size() > 0, "files": files, "platforms_ready": platforms,
		"hint": "" if files.size() > 0 else "Install via Editor > Manage Export Templates > Download and Install."}


func export_project(p: Dictionary):
	var e = need(p, ["preset"])
	if e: return e
	var preset = null
	for pr in _presets():
		if pr.name == str(p.preset):
			preset = pr
	if preset == null:
		var names = []
		for pr in _presets():
			names.append(pr.name)
		return err("Export preset '%s' not found." % p.preset, "Presets: %s" % (", ".join(names) if names.size() > 0 else "none - create one in Project > Export"), null, "NOT_FOUND")
	var out_path = str(p.get("output_path", preset.export_path))
	if out_path == "":
		return err("No output path.", "Pass output_path, or set an export path in the preset.", null, "MISSING_ARGUMENT")
	var abs_out = ProjectSettings.globalize_path(out_path) if out_path.begins_with("res://") or out_path.begins_with("user://") else (ProjectSettings.globalize_path("res://").path_join(out_path) if not out_path.is_absolute_path() else out_path)
	var mode = str(p.get("mode", "release"))
	var flag = {"release": "--export-release", "debug": "--export-debug", "pack": "--export-pack"}.get(mode, "--export-release")
	var args = ["--headless", "--path", ProjectSettings.globalize_path("res://"), flag, str(p.preset), abs_out]
	var exe = OS.get_executable_path()
	var cmd = "\"%s\" %s" % [exe, " ".join(args.map(func(a): return "\"%s\"" % a if str(a).contains(" ") else str(a)))]
	if p.get("dry_run", false):
		return {"command": cmd, "output": abs_out}
	if mode != "pack" and not get_export_templates_info({}).installed:
		return err("Export templates for %s are not installed." % _version_dir(), "Editor > Manage Export Templates > Download and Install. (Or mode=pack to export only the .pck.)", null, "NO_TEMPLATES")
	if EditorInterface.get_open_scenes().size() > 0:
		EditorInterface.save_all_scenes()
	DirAccess.make_dir_recursive_absolute(abs_out.get_base_dir())
	var before_mtime = FileAccess.get_modified_time(abs_out) if FileAccess.file_exists(abs_out) else 0
	var pid = OS.create_process(exe, args, false)
	if pid <= 0:
		return err("Could not start the export process.")
	var t0 = Time.get_ticks_msec()
	while OS.is_process_running(pid):
		if Time.get_ticks_msec() - t0 > 590000:
			OS.kill(pid)
			return err("Export timed out after ~10 min.", "Run the command manually: " + cmd, null, "TIMEOUT")
		await plugin.get_tree().create_timer(0.25).timeout
	var code = OS.call("get_process_exit_code", pid) if OS.has_method("get_process_exit_code") else null
	var ok = FileAccess.file_exists(abs_out) and FileAccess.get_modified_time(abs_out) >= before_mtime
	var size_mb = snappedf(FileAccess.open(abs_out, FileAccess.READ).get_length() / 1048576.0, 0.01) if ok else 0
	if not ok or (code != null and code != 0):
		return err("Export failed (exit code %s)." % str(code), "Run the command in a terminal to see the full log: " + cmd, {"command": cmd}, "EXPORT_FAILED")
	return {"exported": abs_out, "preset": p.preset, "platform": preset.platform, "mode": mode, "size_mb": size_mb, "seconds": (Time.get_ticks_msec() - t0) / 1000.0, "exit_code": code}
