import { category, s, ToolDef } from "../schema.js";

const batch = category("Batch/Refactor");
const an = category("Analysis");
const exp = category("Export");

const scope = s.str('Folder of scenes to scan. Default "res://".');

export const workflowTools: ToolDef[] = [
  // ---------------- Batch/Refactor (8) ----------------
  batch("find_nodes_by_type", "Find nodes of a class (including subclasses) in the edited scene or across all scenes.", {
    type: s.str('Class, e.g. "Sprite2D", "Area2D", "Control".'), all_scenes: s.bool("Scan every .tscn. Default false."), path: scope,
    exact: s.bool("Exact class only (no subclasses). Default false."),
  }, ["type"], { lite: true, ro: true }),
  batch("find_nodes_by_script", "Find nodes that use a script (or whose name matches a pattern) across scenes.", {
    script_path: s.str("res:// script."), name_pattern: s.str('Or node name glob, e.g. "Enemy*".'), all_scenes: s.bool("Default true."), path: scope,
  }, [], { ro: true }),
  batch("batch_set_property", "Set a property on many nodes at once: by type/group/name pattern in the edited scene or across scene files (saves files).", {
    property: s.str("Property."), value: s.val("Value."),
    type: s.str("Filter by class."), group: s.str("Filter by group."), name_pattern: s.str("Filter by name glob."),
    node_paths: s.arr("Or explicit paths (edited scene).", { type: "string" }),
    all_scenes: s.bool("Apply across scene files. Default false (edited scene, undoable)."), path: scope,
    dry_run: s.bool("Only report matches. Default false."),
  }, ["property", "value"], { destructive: true }),
  batch("replace_resource_references", "Cross-scene update: replace every reference to one resource path with another in .tscn/.tres/.gd files.", {
    old_path: s.str("Old res:// path."), new_path: s.str("New res:// path."), path: scope, dry_run: s.bool("Default false."),
  }, ["old_path", "new_path"], { destructive: true }),
  batch("get_dependencies", "Dependencies of a file (what it loads), recursively optional.", {
    path: s.str("res:// file."), recursive: s.bool("Default false."),
  }, ["path"], { ro: true }),
  batch("find_references", "Reverse dependencies: which files reference this resource/script/scene.", {
    path: s.str("res:// file."), search_path: scope,
  }, ["path"], { ro: true }),
  batch("move_file", "Move/rename a file (with .import/.uid sidecars) and update references across the project.", {
    from: s.str("Current path."), to: s.str("New path."), update_references: s.bool("Default true."),
  }, ["from", "to"], { destructive: true }),
  batch("change_node_type", "Change a node's class keeping name, children, compatible properties, script, groups and signals (undoable).", {
    node_path: s.str("Node path."), new_type: s.str("New class."),
  }, ["node_path", "new_type"]),

  // ---------------- Analysis (4) ----------------
  an("analyze_scene_complexity", "Scene metrics: node count by type, depth, scripts, instanced scenes, lights/shadows, physics bodies, particles; flags perf risks.", {
    path: s.str("Scene file. Default edited scene."),
  }, [], { lite: true, ro: true }),
  an("analyze_signal_flow", "Map signal connections in a scene (source.signal -> target.method), find missing target methods and orphan handlers.", {
    path: s.str("Scene file. Default edited scene."), include_inherited: s.bool("Include connections from instanced scenes. Default false."),
  }, [], { ro: true }),
  an("find_unused_resources", "List project files not referenced by any scene/resource/script/project setting (candidates for deletion).", {
    extensions: s.arr('Default images, audio, fonts, materials, .tres, .tscn, .gd, .gdshader.', { type: "string" }), path: s.str('Default "res://".'),
  }, [], { ro: true, timeoutMs: 120000 }),
  an("analyze_project", "Project overview: file counts by type, size, script line counts, largest scenes, autoloads, import warnings, missing dependencies.", {}, [], { ro: true, timeoutMs: 120000 }),

  // ---------------- Export (3) ----------------
  exp("list_export_presets", "List export presets from export_presets.cfg (platform, path, runnable, filters).", {}, [], { ro: true }),
  exp("export_project", "Export with a preset using the Godot binary in headless mode (or return the command with dry_run).", {
    preset: s.str("Preset name."), output_path: s.str("Output file. Default preset's export_path."),
    mode: s.enum(["release", "debug", "pack"], 'Default "release".'), dry_run: s.bool("Only return the command. Default false."),
  }, ["preset"], { timeoutMs: 600000 }),
  exp("get_export_templates_info", "Installed export templates for this Godot version and their location; which platforms are ready.", {}, [], { ro: true }),
];
