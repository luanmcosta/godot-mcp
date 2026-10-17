@tool
extends EditorPlugin

const RUNTIME_AUTOLOAD := "MCPRuntime"
const RUNTIME_PATH := "res://addons/godot_mcp/runtime/mcp_runtime.gd"
const DEFAULT_PORT := 6505

const HANDLERS := [
	"project", "scene", "node", "script", "editor", "input", "runtime",
	"animation", "animation_tree", "scene_3d", "physics", "particle", "navigation",
	"audio", "tilemap", "theme", "shader", "resource", "batch", "analysis",
	"testing", "profiling", "export", "debugger",
]

var server: Node
var dap: Node # client of the editor's Debug Adapter (core/dap_client.gd)
var utils
var log_capture
var handlers: Array = []
var commands: Dictionary = {}
var status_label: Label


func _enter_tree() -> void:
	_ensure_settings()
	log_capture = preload("res://addons/godot_mcp/core/log_capture.gd").new()
	log_capture.install()
	utils = preload("res://addons/godot_mcp/core/utils.gd").new(self)

	server = preload("res://addons/godot_mcp/core/mcp_server.gd").new()
	server.name = "GodotMCPServer"
	server.plugin = self
	add_child(server)

	dap = preload("res://addons/godot_mcp/core/dap_client.gd").new()
	dap.name = "GodotMCPDebugger"
	add_child(dap)
	dap.start(int(EditorInterface.get_editor_settings().get_setting("network/debug_adapter/remote_port")) if EditorInterface.get_editor_settings().has_setting("network/debug_adapter/remote_port") else 6006)

	for h in HANDLERS:
		var scr = load("res://addons/godot_mcp/handlers/%s.gd" % h)
		if scr == null or not scr.can_instantiate():
			push_error("[Godot MCP] Failed to load handler '%s'." % h)
			continue
		var inst = scr.new()
		inst.setup(self, utils, server, log_capture)
		handlers.append(inst)
		var cmds: Dictionary = inst.get_commands()
		for k in cmds:
			commands[k] = cmds[k]

	status_label = Label.new()
	status_label.text = "MCP: starting"
	status_label.tooltip_text = "Godot MCP bridge status"
	add_control_to_container(EditorPlugin.CONTAINER_TOOLBAR, status_label)
	server.status_changed.connect(_on_status)

	# Make sure the runtime bridge autoload exists (it is skipped if the plugin was enabled by editing project.godot).
	if ProjectSettings.get_setting("godot_mcp/runtime_bridge_enabled", true) and not ProjectSettings.has_setting("autoload/" + RUNTIME_AUTOLOAD):
		add_autoload_singleton(RUNTIME_AUTOLOAD, RUNTIME_PATH)

	var port: int = int(ProjectSettings.get_setting("godot_mcp/port", DEFAULT_PORT))
	server.start(port)


func _exit_tree() -> void:
	if dap:
		dap.stop()
		dap.queue_free()
		dap = null
	if server:
		server.stop()
		server.queue_free()
		server = null
	if status_label:
		remove_control_from_container(EditorPlugin.CONTAINER_TOOLBAR, status_label)
		status_label.queue_free()
	if log_capture:
		log_capture.uninstall()
	handlers.clear()
	commands.clear()


func _enable_plugin() -> void:
	if not ProjectSettings.has_setting("autoload/" + RUNTIME_AUTOLOAD):
		add_autoload_singleton(RUNTIME_AUTOLOAD, RUNTIME_PATH)


func _disable_plugin() -> void:
	if ProjectSettings.has_setting("autoload/" + RUNTIME_AUTOLOAD):
		remove_autoload_singleton(RUNTIME_AUTOLOAD)


func _ensure_settings() -> void:
	var defs := {
		"godot_mcp/port": DEFAULT_PORT,
		"godot_mcp/runtime_bridge_enabled": true,
		"godot_mcp/allow_remote_connections": false,
	}
	for k in defs:
		if not ProjectSettings.has_setting(k):
			ProjectSettings.set_setting(k, defs[k])
		ProjectSettings.set_initial_value(k, defs[k])


func _on_status(text: String, color: Color) -> void:
	if status_label:
		status_label.text = text
		status_label.add_theme_color_override("font_color", color)
