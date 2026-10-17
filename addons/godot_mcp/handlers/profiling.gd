@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"

const Runtime = preload("res://addons/godot_mcp/runtime/mcp_runtime.gd")


func get_commands() -> Dictionary:
	return {
		"get_performance_monitors": get_performance_monitors,
		"profile_frames": profile_frames,
	}


func get_performance_monitors(p: Dictionary):
	if use_runtime(p):
		return await rt("perf", {})
	var m = Runtime.monitors()
	m["source"] = "editor"
	m["note"] = "Editor process metrics. Start the game (play_scene) for game metrics."
	return m


func profile_frames(p: Dictionary):
	var dur = clampi(int(p.get("duration_ms", 3000)), 100, 60000)
	if use_runtime(p):
		return await rt("profile", {"duration_ms": dur}, dur + 10000)
	var samples = []
	var draw = []
	var mem = Performance.get_monitor(Performance.MEMORY_STATIC)
	var start = Time.get_ticks_usec()
	var last = start
	while (Time.get_ticks_usec() - start) / 1000.0 < dur:
		await plugin.get_tree().process_frame
		var now = Time.get_ticks_usec()
		samples.append((now - last) / 1000.0)
		last = now
		draw.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	return Runtime.summarize(samples, draw, mem, "editor")
