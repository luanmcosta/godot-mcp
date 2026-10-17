@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"


func get_commands() -> Dictionary:
	return {
		"simulate_key": func(p): return await rt("key", p, 20000),
		"simulate_mouse_click": func(p): return await rt("mouse_click", p),
		"simulate_mouse_move": func(p): return await rt("mouse_move", p, 30000),
		"simulate_action": func(p): return await rt("action", p, 20000),
		"simulate_input_sequence": func(p): return await rt("sequence", p, 115000),
		"get_input_map": get_input_map,
		"set_input_action": set_input_action,
	}


func describe_event(ev) -> String:
	if ev is InputEventKey:
		var code = ev.physical_keycode if ev.physical_keycode != 0 else ev.keycode
		var s = OS.get_keycode_string(code)
		if ev.ctrl_pressed: s = "Ctrl+" + s
		if ev.shift_pressed: s = "Shift+" + s
		if ev.alt_pressed: s = "Alt+" + s
		return "key:" + s
	if ev is InputEventMouseButton:
		return "mouse:" + {MOUSE_BUTTON_LEFT: "left", MOUSE_BUTTON_RIGHT: "right", MOUSE_BUTTON_MIDDLE: "middle", MOUSE_BUTTON_WHEEL_UP: "wheel_up", MOUSE_BUTTON_WHEEL_DOWN: "wheel_down"}.get(ev.button_index, str(ev.button_index))
	if ev is InputEventJoypadButton:
		return "joy_button:%d" % ev.button_index
	if ev is InputEventJoypadMotion:
		return "joy_axis:%d:%s" % [ev.axis, "+1" if ev.axis_value > 0 else "-1"]
	return str(ev)


func get_input_map(p: Dictionary):
	var out = {}
	var builtin = bool(p.get("include_builtin", false))
	for prop in ProjectSettings.get_property_list():
		var n = str(prop.name)
		if not n.begins_with("input/"):
			continue
		var action = n.substr(6)
		if action.begins_with("ui_") and not builtin:
			continue
		var v = ProjectSettings.get_setting(n)
		if typeof(v) != TYPE_DICTIONARY:
			continue
		var evs = []
		for ev in v.get("events", []):
			evs.append(describe_event(ev))
		out[action] = {"deadzone": v.get("deadzone", 0.5), "events": evs}
	return {"actions": out, "count": out.size()}


func parse_event(spec: String):
	var parts = spec.split(":")
	var kind = parts[0].to_lower()
	match kind:
		"key":
			if parts.size() < 2:
				return null
			var keyspec = parts[1]
			var e = InputEventKey.new()
			for m in keyspec.split("+"):
				match m.to_lower():
					"ctrl": e.ctrl_pressed = true
					"shift": e.shift_pressed = true
					"alt": e.alt_pressed = true
					"meta", "cmd": e.meta_pressed = true
					_:
						var code = OS.find_keycode_from_string(m)
						if code == KEY_NONE:
							code = OS.find_keycode_from_string(m.to_upper())
						if code == KEY_NONE:
							return null
						e.physical_keycode = code
			return e
		"mouse":
			var e = InputEventMouseButton.new()
			e.button_index = {"left": MOUSE_BUTTON_LEFT, "right": MOUSE_BUTTON_RIGHT, "middle": MOUSE_BUTTON_MIDDLE, "wheel_up": MOUSE_BUTTON_WHEEL_UP, "wheel_down": MOUSE_BUTTON_WHEEL_DOWN}.get(parts[1].to_lower() if parts.size() > 1 else "left", MOUSE_BUTTON_LEFT)
			return e
		"joy_button", "joypad_button":
			var e = InputEventJoypadButton.new()
			e.button_index = int(parts[1]) if parts.size() > 1 else 0
			return e
		"joy_axis", "joypad_axis":
			var e = InputEventJoypadMotion.new()
			e.axis = int(parts[1]) if parts.size() > 1 else 0
			e.axis_value = float(parts[2]) if parts.size() > 2 else 1.0
			return e
	return null


func set_input_action(p: Dictionary):
	var e = need(p, ["action_name"])
	if e: return e
	var key = "input/" + str(p.action_name)
	if p.get("delete", false):
		if not ProjectSettings.has_setting(key):
			return err("Action '%s' doesn't exist." % p.action_name, "", null, "NOT_FOUND")
		ProjectSettings.clear(key)
		u.save_project_settings()
		return {"deleted": p.action_name}
	var existing = ProjectSettings.get_setting(key, {"deadzone": 0.5, "events": []})
	var events = existing.get("events", []).duplicate() if p.get("append", false) else []
	var bad = []
	for spec in p.get("events", []):
		var ev = parse_event(str(spec))
		if ev == null:
			bad.append(spec)
		else:
			events.append(ev)
	if bad.size() > 0:
		return err("Invalid binding(s): %s" % ", ".join(bad), "Formats: key:Space, key:Ctrl+S, mouse:left, joy_button:0, joy_axis:1:-1", null, "INVALID_ARGUMENT")
	ProjectSettings.set_setting(key, {"deadzone": float(p.get("deadzone", existing.get("deadzone", 0.5))), "events": events})
	u.save_project_settings()
	var desc = []
	for ev in events:
		desc.append(describe_event(ev))
	return {"action": p.action_name, "events": desc, "note": "Saved to project.godot. A running game picks up new actions after restart."}
