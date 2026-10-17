import { category, P, s, ToolDef } from "../schema.js";

const project = category("Project");
const scene = category("Scene");
const node = category("Node");
const script = category("Script");
const editor = category("Editor");

export const coreTools: ToolDef[] = [
  // ---------------- Project (7) ----------------
  project("get_project_info", "Project name, Godot version, main scene, renderer, autoloads, open scene and plugin status.", {}, [], { lite: true, ro: true }),
  project("get_filesystem_tree", "List project files and folders as a tree.", {
    path: s.str('Root folder. Default "res://".'),
    max_depth: s.int("Max folder depth. Default 4."),
    extensions: s.arr('Only include these extensions, e.g. ["gd","tscn"].', { type: "string" }),
  }, [], { lite: true, ro: true }),
  project("search_files", "Find files by name glob (e.g. \"*player*\") and/or by content substring.", {
    pattern: s.str('Filename glob, e.g. "*.tscn" or "*enemy*". Default "*".'),
    content: s.str("Optional text that must appear inside the file."),
    path: s.str('Folder to search. Default "res://".'),
    max_results: s.int("Default 100."),
  }, [], { lite: true, ro: true }),
  project("get_project_settings", "Read project settings, filtered by prefix (e.g. \"display/window\").", {
    prefix: s.str("Setting path prefix filter."),
    keys: s.arr("Exact setting keys to read.", { type: "string" }),
  }, [], { lite: true, ro: true }),
  project("set_project_setting", "Set a project setting and save project.godot.", {
    key: s.str('e.g. "display/window/size/viewport_width".'),
    value: s.val("New value."),
  }, ["key", "value"], { lite: true }),
  project("uid_to_path", "Convert a uid:// identifier to its res:// path.", { uid: s.str('e.g. "uid://b2x7..."') }, ["uid"], { ro: true }),
  project("path_to_uid", "Get the uid:// of a res:// file.", { path: P.resPath }, ["path"], { ro: true }),

  // ---------------- Scene (9) ----------------
  scene("get_scene_tree", "Get the node tree of the edited scene (or a scene file) with types, scripts and key properties.", {
    scene_path: s.str("Optional .tscn to inspect without opening it."),
    max_depth: s.int("Default 20."),
    include_properties: s.bool("Include transform/visibility summary. Default false."),
  }, [], { lite: true, ro: true }),
  scene("create_scene", "Create a new scene file with a root node of the given type and open it.", {
    path: P.resPath,
    root_type: s.str('Root node class, e.g. "Node2D", "Node3D", "Control", "CharacterBody2D". Default "Node2D".'),
    root_name: s.str("Root node name. Default: file name in PascalCase."),
    open: s.bool("Open in editor after creating. Default true."),
  }, ["path"], { lite: true }),
  scene("open_scene", "Open a scene in the editor.", { path: P.resPath }, ["path"], { lite: true }),
  scene("save_scene", "Save the edited scene (optionally Save As to a new path).", { path: s.str("Optional new path (Save As).") }, [], { lite: true }),
  scene("delete_scene", "Delete a scene file from disk (closes it if open). Not undoable.", { path: P.resPath }, ["path"], { destructive: true }),
  scene("play_scene", "Run the game: main scene, current scene, or a specific scene.", {
    mode: s.enum(["main", "current", "custom"], 'Default "current".'),
    path: s.str('Scene path when mode="custom".'),
  }, [], { lite: true }),
  scene("stop_scene", "Stop the running game.", {}, [], { lite: true }),
  scene("instance_scene", "Instance a .tscn as a child node in the edited scene.", {
    path: P.resPath,
    parent: P.parent,
    name: s.str("Optional node name."),
    properties: s.obj("Optional properties to set on the instance, e.g. {\"position\":\"Vector2(10,20)\"}."),
  }, ["path"], { lite: true }),
  scene("get_open_scenes", "List scenes open in editor tabs and which one is active.", {}, [], { lite: true, ro: true }),

  // ---------------- Node (14) ----------------
  node("add_node", "Add a node of any class to the edited scene (undoable).", {
    type: s.str('Node class, e.g. "Sprite2D", "CharacterBody3D", "Button".'),
    parent: P.parent,
    name: s.str("Node name."),
    properties: s.obj('Properties to set, e.g. {"position":"Vector2(100,200)","modulate":"#ff0000"}.'),
    index: s.int("Optional child index."),
  }, ["type"], { lite: true }),
  node("delete_node", "Delete a node and its children (undoable).", { node_path: P.node }, ["node_path"], { lite: true, destructive: true }),
  node("duplicate_node", "Duplicate a node with its children (undoable).", {
    node_path: P.node,
    new_name: s.str("Optional name for the copy."),
    parent: s.str("Optional different parent."),
  }, ["node_path"], { lite: true }),
  node("move_node", "Reparent a node and/or change its sibling index (undoable).", {
    node_path: P.node,
    new_parent: s.str("New parent path. Omit to keep parent."),
    index: s.int("New sibling index."),
    keep_global_transform: s.bool("Default true."),
  }, ["node_path"], { lite: true }),
  node("rename_node", "Rename a node (undoable).", { node_path: P.node, new_name: s.str("New name.") }, ["node_path", "new_name"], { lite: true }),
  node("get_node_properties", "Get a node's properties (editor-visible by default) with current values.", {
    node_path: P.node,
    filter: s.str("Only properties whose name contains this text."),
    include_defaults: s.bool("Include properties equal to class defaults. Default false."),
  }, ["node_path"], { lite: true, ro: true }),
  node("set_node_property", "Set one property on a node with smart type parsing (undoable). Supports sub-properties like \"position:x\".", {
    node_path: P.node,
    property: s.str('Property name, e.g. "position", "texture", "modulate".'),
    value: s.val("New value."),
  }, ["node_path", "property", "value"], { lite: true }),
  node("set_node_properties", "Set many properties on a node in one undo step.", {
    node_path: P.node,
    properties: s.obj('Map of property -> value.'),
  }, ["node_path", "properties"], { lite: true }),
  node("list_node_signals", "List a node's signals with arguments and current connections.", {
    node_path: P.node,
    connected_only: s.bool("Only signals with connections. Default false."),
  }, ["node_path"], { lite: true, ro: true }),
  node("connect_signal", "Connect a signal to a method on another node (persisted in scene, undoable).", {
    source: s.str("Emitting node path."),
    signal: s.str('Signal name, e.g. "pressed", "body_entered".'),
    target: s.str("Receiving node path."),
    method: s.str("Method name on target, e.g. \"_on_button_pressed\"."),
    binds: s.arr("Optional extra bound arguments."),
    create_method: s.bool("If target has a script without this method, append a stub. Default true."),
  }, ["source", "signal", "target", "method"], { lite: true }),
  node("disconnect_signal", "Disconnect a signal connection (undoable).", {
    source: s.str("Emitting node path."),
    signal: s.str("Signal name."),
    target: s.str("Receiving node path."),
    method: s.str("Method name."),
  }, ["source", "signal", "target", "method"], { lite: true }),
  node("add_to_group", "Add a node to a persistent group (undoable).", { node_path: P.node, group: s.str("Group name.") }, ["node_path", "group"], { lite: true }),
  node("remove_from_group", "Remove a node from a group (undoable).", { node_path: P.node, group: s.str("Group name.") }, ["node_path", "group"]),
  node("get_nodes_in_group", "List nodes in a group (or all groups and members if group omitted).", { group: s.str("Group name.") }, [], { ro: true }),

  // ---------------- Script (8) ----------------
  script("read_script", "Read a script (.gd/.cs/.gdshader or any text file) with line numbers optional.", {
    path: P.resPath,
    line_numbers: s.bool("Prefix lines with numbers. Default false."),
    start_line: s.int("1-based first line."),
    end_line: s.int("1-based last line."),
  }, ["path"], { lite: true, ro: true }),
  script("create_script", "Create a GDScript file from content or a template.", {
    path: P.resPath,
    content: s.str("Full script source. If omitted, a template is generated."),
    extends: s.str('Base class for template. Default "Node".'),
    class_name: s.str("Optional class_name for template."),
    attach_to: s.str("Optional node path to attach the script to."),
    overwrite: s.bool("Default false."),
  }, ["path"], { lite: true }),
  script("edit_script", "Edit a script: full replace, search/replace, or insert/replace a line range. Reloads it in the editor.", {
    path: P.resPath,
    content: s.str("Replace the whole file with this."),
    search: s.str("Exact text to find."),
    replace: s.str("Replacement for search."),
    replace_all: s.bool("Replace every match. Default false."),
    start_line: s.int("1-based line for range edit."),
    end_line: s.int("1-based end line (inclusive). Omit with insert to insert before start_line."),
    text: s.str("Text for range insert/replace."),
    insert: s.bool("Insert text before start_line instead of replacing range."),
  }, ["path"], { lite: true }),
  script("attach_script", "Attach an existing script to a node (undoable).", { node_path: P.node, path: P.resPath }, ["node_path", "path"], { lite: true }),
  script("detach_script", "Remove the script from a node (undoable).", { node_path: P.node }, ["node_path"]),
  script("validate_script", "Check GDScript syntax/compile errors for a file or a source string.", {
    path: s.str("Script path."),
    content: s.str("Or validate this source text."),
  }, [], { lite: true, ro: true }),
  script("search_scripts", "Search all scripts for text or regex; returns file, line and snippet.", {
    query: s.str("Text or regex."),
    regex: s.bool("Treat query as regex. Default false."),
    path: s.str('Folder. Default "res://".'),
    extensions: s.arr('Default ["gd","cs","gdshader"].', { type: "string" }),
    max_results: s.int("Default 200."),
  }, ["query"], { lite: true, ro: true }),
  script("list_scripts", "List scripts with class_name, extends, and which nodes in the open scene use them.", { path: s.str('Folder. Default "res://".') }, [], { lite: true, ro: true }),

  // ---------------- Editor (11) ----------------
  editor("editor_screenshot", "Capture the editor (whole window, 2D viewport or 3D viewport) as PNG.", {
    viewport: s.enum(["window", "2d", "3d"], 'Default "window".'),
    max_width: s.int("Downscale to this width. Default 1280."),
  }, [], { lite: true, ro: true }),
  editor("screenshot_camera", "Render what a specific Camera2D/Camera3D sees as PNG, without making it current: in the editor (temporary SubViewport sharing the scene's world; CanvasLayer UI not included; 3D scenes without a WorldEnvironment show the editor's preview sky) or in the running game.", {
    node_path: s.str('Camera node path: relative to the edited scene root in the editor, or to the current scene (or absolute /root/...) at runtime.'),
    target: P.target,
    width: s.int("Render width. Default: project viewport width (editor) or game viewport width (runtime)."),
    height: s.int("Render height. Default: project viewport height / game viewport height."),
    max_width: s.int("Downscale the PNG to this width. Default 1280."),
  }, ["node_path"], { lite: true, ro: true }),
  editor("screenshot_node", "Render one node of the edited scene (2D, Control or 3D, with its children) in isolation, auto-framed on its bounds. 3D gets a temporary camera and light. The copy has no scripts, so tool-script drawing is not included.", {
    node_path: P.node,
    size: s.val('Output size: a number = longest side in pixels (aspect follows the node), or "Vector2(w, h)" / [w, h]. Default 512.'),
    background: s.str('"transparent" (default) or a color: "#202020", "black", "Color(0.1, 0.1, 0.1)".'),
    padding: s.int("Margin around the node in pixels. Default 16."),
  }, ["node_path"], { ro: true }),
  editor("get_editor_errors", "Get recent errors/warnings/prints captured from the editor and the running game.", {
    level: s.enum(["all", "error", "warning", "info"], 'Default "all".'),
    limit: s.int("Default 100."),
    since_seconds: s.num("Only entries from the last N seconds."),
  }, [], { lite: true, ro: true }),
  editor("clear_editor_output", "Clear the captured log buffer.", {}),
  editor("execute_editor_script", "Run GDScript code inside the editor. Code runs as the body of func run(editor, root) — 'return' a value to get it back. Escape hatch for anything not covered.", {
    code: s.str("GDScript statements (tabs or 4-space indentation). Example: return root.get_child_count()"),
  }, ["code"], { lite: true, destructive: true }),
  editor("reload_scene", "Reload the edited scene from disk (discarding unsaved changes).", { path: s.str("Scene to reload. Default current.") }, [], { destructive: true }),
  editor("reload_filesystem", "Rescan the project filesystem (after external file changes) and reimport.", {}),
  editor("get_editor_state", "Current scene, selected nodes, main screen, playing state, editor version.", {}, [], { lite: true, ro: true }),
  editor("select_nodes", "Select nodes in the editor (and inspect the first).", { node_paths: s.arr("Node paths to select.", { type: "string" }) }, ["node_paths"], { lite: true }),
  editor("set_main_screen", "Switch editor main screen.", { screen: s.enum(["2D", "3D", "Script", "AssetLib"], "Screen name.") }, ["screen"]),
];
