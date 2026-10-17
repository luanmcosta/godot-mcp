@tool
extends "res://addons/godot_mcp/handlers/base_handler.gd"


func get_commands() -> Dictionary:
	return {
		"add_audio_player": add_audio_player,
		"get_audio_buses": get_audio_buses,
		"add_audio_bus": add_audio_bus,
		"set_audio_bus": set_audio_bus,
		"add_audio_effect": add_audio_effect,
		"remove_audio_effect": remove_audio_effect,
	}


func _layout_path() -> String:
	return str(ProjectSettings.get_setting("audio/buses/default_bus_layout", "res://default_bus_layout.tres"))


func _save_layout() -> int:
	var path = _layout_path()
	var e = ResourceSaver.save(AudioServer.generate_bus_layout(), path)
	u.update_file(path)
	return e


func _bus(name: String):
	var idx = AudioServer.get_bus_index(name)
	if idx < 0:
		var names = []
		for i in AudioServer.bus_count:
			names.append(AudioServer.get_bus_name(i))
		return err("Audio bus '%s' not found." % name, "Buses: %s" % ", ".join(names), null, "NOT_FOUND")
	return idx


func add_audio_player(p: Dictionary):
	var t = str(p.get("type", "global"))
	var cls = {"global": "AudioStreamPlayer", "2d": "AudioStreamPlayer2D", "3d": "AudioStreamPlayer3D"}.get(t, "AudioStreamPlayer")
	var parent = u.parent_or_error(p.get("parent", "."))
	if u.is_error(parent): return parent
	var n = ClassDB.instantiate(cls)
	n.name = str(p.get("name", cls))
	if p.has("stream"):
		var s = load(str(p.stream)) if ResourceLoader.exists(str(p.stream)) else null
		if not s is AudioStream:
			n.free()
			return err("Audio stream not found: %s" % p.stream, "Use search_files with pattern \"*.ogg\" / \"*.wav\" / \"*.mp3\".", null, "NOT_FOUND")
		n.stream = s
	var bus = str(p.get("bus", "Master"))
	if AudioServer.get_bus_index(bus) < 0:
		n.free()
		return _bus(bus)
	n.bus = bus
	if p.has("volume_db"): n.volume_db = float(p.volume_db)
	if p.has("autoplay"): n.autoplay = bool(p.autoplay)
	if p.has("position") and t != "global":
		n.position = u.parse_value(p.position, TYPE_VECTOR3 if t == "3d" else TYPE_VECTOR2)
	var errors = u.apply_props_direct(n, p.get("properties", {}))
	u.add_node_undoable(parent, n, "Add " + cls)
	var out = {"created": u.rel(n), "type": cls, "bus": bus, "stream": p.get("stream")}
	if errors.size() > 0: out["property_errors"] = errors
	return out


func get_audio_buses(_p: Dictionary):
	var buses = []
	for i in AudioServer.bus_count:
		var fx = []
		for j in AudioServer.get_bus_effect_count(i):
			var eff = AudioServer.get_bus_effect(i, j)
			fx.append({"index": j, "type": eff.get_class().trim_prefix("AudioEffect"), "enabled": AudioServer.is_bus_effect_enabled(i, j)})
		buses.append({"index": i, "name": AudioServer.get_bus_name(i), "volume_db": AudioServer.get_bus_volume_db(i), "mute": AudioServer.is_bus_mute(i),
			"solo": AudioServer.is_bus_solo(i), "bypass_effects": AudioServer.is_bus_bypassing_effects(i), "send": str(AudioServer.get_bus_send(i)), "effects": fx})
	return {"layout_file": _layout_path(), "buses": buses}


func add_audio_bus(p: Dictionary):
	var e = need(p, ["name"])
	if e: return e
	var name = str(p.name)
	if p.get("remove", false):
		var idx = _bus(name)
		if u.is_error(idx): return idx
		if idx == 0:
			return err("Can't remove the Master bus.")
		AudioServer.remove_bus(idx)
		_save_layout()
		return {"removed": name}
	if AudioServer.get_bus_index(name) >= 0:
		return err("Bus '%s' already exists." % name, "", null, "ALREADY_EXISTS")
	var at = int(p.get("index", -1))
	AudioServer.add_bus(at)
	var nidx = AudioServer.bus_count - 1 if at < 0 else at
	AudioServer.set_bus_name(nidx, name)
	AudioServer.set_bus_send(nidx, StringName(str(p.get("send", "Master"))))
	var se = _save_layout()
	return {"added": name, "index": nidx, "send": str(p.get("send", "Master")), "saved": se == OK}


func set_audio_bus(p: Dictionary):
	var e = need(p, ["bus"])
	if e: return e
	var idx = _bus(str(p.bus))
	if u.is_error(idx): return idx
	if p.has("volume_db"): AudioServer.set_bus_volume_db(idx, float(p.volume_db))
	if p.has("mute"): AudioServer.set_bus_mute(idx, bool(p.mute))
	if p.has("solo"): AudioServer.set_bus_solo(idx, bool(p.solo))
	if p.has("bypass_effects"): AudioServer.set_bus_bypass_effects(idx, bool(p.bypass_effects))
	if p.has("send"):
		if AudioServer.get_bus_index(str(p.send)) < 0:
			return _bus(str(p.send))
		AudioServer.set_bus_send(idx, StringName(str(p.send)))
	if p.has("rename") and idx != 0: AudioServer.set_bus_name(idx, str(p.rename))
	_save_layout()
	return {"bus": AudioServer.get_bus_name(idx), "volume_db": AudioServer.get_bus_volume_db(idx), "mute": AudioServer.is_bus_mute(idx),
		"solo": AudioServer.is_bus_solo(idx), "send": str(AudioServer.get_bus_send(idx))}


func add_audio_effect(p: Dictionary):
	var e = need(p, ["bus", "effect"])
	if e: return e
	var idx = _bus(str(p.bus))
	if u.is_error(idx): return idx
	var cls = str(p.effect)
	if not cls.begins_with("AudioEffect"):
		cls = "AudioEffect" + cls
	if not ClassDB.class_exists(cls) or not ClassDB.can_instantiate(cls):
		var opts = []
		for c in ClassDB.get_inheriters_from_class("AudioEffect"):
			if ClassDB.can_instantiate(c):
				opts.append(str(c).trim_prefix("AudioEffect"))
		return err("Unknown audio effect '%s'." % p.effect, "Available: %s" % ", ".join(opts), null, "INVALID_TYPE")
	var fx = ClassDB.instantiate(cls)
	var errors = u.apply_props_direct(fx, p.get("properties", {}))
	AudioServer.add_bus_effect(idx, fx, int(p.get("index", -1)))
	_save_layout()
	var out = {"bus": p.bus, "effect": cls, "effect_count": AudioServer.get_bus_effect_count(idx), "properties": u.props_of(fx)}
	if errors.size() > 0: out["property_errors"] = errors
	return out


func remove_audio_effect(p: Dictionary):
	var e = need(p, ["bus"])
	if e: return e
	var idx = _bus(str(p.bus))
	if u.is_error(idx): return idx
	var fi = int(p.get("index", -1))
	if fi < 0 or fi >= AudioServer.get_bus_effect_count(idx):
		return err("Effect index %d out of range (bus has %d effects)." % [fi, AudioServer.get_bus_effect_count(idx)])
	if p.has("enabled"):
		AudioServer.set_bus_effect_enabled(idx, fi, bool(p.enabled))
		_save_layout()
		return {"bus": p.bus, "effect_index": fi, "enabled": bool(p.enabled)}
	var name = AudioServer.get_bus_effect(idx, fi).get_class()
	AudioServer.remove_bus_effect(idx, fi)
	_save_layout()
	return {"bus": p.bus, "removed": name}
