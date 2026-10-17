@tool
extends RefCounted
## Ring buffer of log entries from the editor (via Logger on Godot 4.5+) and from the running game.

const Codec = preload("res://addons/godot_mcp/core/codec.gd")
const MAX_ENTRIES := 2000

var entries: Array = [] # {seq, time, level, message, source}
var _seq := 0
var _mutex := Mutex.new()
var _logger = null

const LOGGER_SRC := """extends Logger
var sink
func _log_message(message, error):
	if sink != null:
		sink.add("error" if error else "info", message, "editor")
func _log_error(function, file, line, code, rationale, editor_notify, error_type, script_backtraces):
	if sink != null:
		var lvl = "warning" if error_type == 1 else "error"
		var msg = rationale if str(rationale) != "" else code
		sink.add(lvl, "%s (%s:%d in %s)" % [msg, file, line, function], "editor")
"""


func install() -> void:
	if not ClassDB.class_exists("Logger") or not OS.has_method("add_logger"):
		return
	var scr := GDScript.new()
	scr.source_code = LOGGER_SRC
	if scr.reload() != OK:
		return
	_logger = scr.new()
	_logger.sink = self
	OS.call("add_logger", _logger)


func uninstall() -> void:
	if _logger != null:
		_logger.sink = null
		if OS.has_method("remove_logger"):
			OS.call("remove_logger", _logger)
		_logger = null


func is_capturing_editor() -> bool:
	return _logger != null


func add(level: String, message: String, source: String = "editor") -> void:
	message = Codec.strip_ansi(message).strip_edges()
	# Headless editors print a progress bar ("[ 25% ] step | ...", "[ DONE ] step") for every task: noise that floods the buffer.
	if message == "" or (level == "info" and (message.begins_with("[ DONE ]") or (message.begins_with("[") and message.contains("% ]")))):
		return
	_mutex.lock()
	_seq += 1
	entries.append({"seq": _seq, "time": Time.get_unix_time_from_system(), "level": level, "message": message, "source": source})
	if entries.size() > MAX_ENTRIES:
		entries = entries.slice(entries.size() - MAX_ENTRIES)
	_mutex.unlock()


func mark() -> int:
	return _seq


func errors_since(seq: int) -> Array:
	var out := []
	_mutex.lock()
	for e in entries:
		if e.seq > seq and e.level != "info":
			out.append(e.message)
	_mutex.unlock()
	return out


func since(seq: int) -> Array:
	var out := []
	_mutex.lock()
	for e in entries:
		if e.seq > seq:
			out.append(e)
	_mutex.unlock()
	return out


func query(level: String, limit: int, since_seconds: float, source: String = "") -> Array:
	var now := Time.get_unix_time_from_system()
	var out := []
	_mutex.lock()
	for i in range(entries.size() - 1, -1, -1):
		var e: Dictionary = entries[i]
		if level != "all" and e.level != level:
			continue
		if source != "" and e.source != source:
			continue
		if since_seconds > 0 and now - e.time > since_seconds:
			break
		out.append(e)
		if out.size() >= limit:
			break
	_mutex.unlock()
	out.reverse()
	return out


func clear(source: String = "") -> void:
	_mutex.lock()
	if source == "":
		entries.clear()
	else:
		entries = entries.filter(func(e): return e.source != source)
	_mutex.unlock()
