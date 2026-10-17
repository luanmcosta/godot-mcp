# Tool list

| Category | Tool | Lite | Read-only | Destructive | Description |
|---|---|---|---|---|---|
| Project | `get_project_info` | ✓ | ✓ |  | Project name, Godot version, main scene, renderer, autoloads, open scene and plugin status. |
| Project | `get_filesystem_tree` | ✓ | ✓ |  | List project files and folders as a tree. |
| Project | `search_files` | ✓ | ✓ |  | Find files by name glob (e.g. "*player*") and/or by content substring. |
| Project | `get_project_settings` | ✓ | ✓ |  | Read project settings, filtered by prefix (e.g. "display/window"). |
| Project | `set_project_setting` | ✓ |  |  | Set a project setting and save project.godot. |
| Project | `uid_to_path` |  | ✓ |  | Convert a uid:// identifier to its res:// path. |
| Project | `path_to_uid` |  | ✓ |  | Get the uid:// of a res:// file. |
| Scene | `get_scene_tree` | ✓ | ✓ |  | Get the node tree of the edited scene (or a scene file) with types, scripts and key properties. |
| Scene | `create_scene` | ✓ |  |  | Create a new scene file with a root node of the given type and open it. |
| Scene | `open_scene` | ✓ |  |  | Open a scene in the editor. |
| Scene | `save_scene` | ✓ |  |  | Save the edited scene (optionally Save As to a new path). |
| Scene | `delete_scene` |  |  | ⚠ | Delete a scene file from disk (closes it if open). Not undoable. |
| Scene | `play_scene` | ✓ |  |  | Run the game: main scene, current scene, or a specific scene. |
| Scene | `stop_scene` | ✓ |  |  | Stop the running game. |
| Scene | `instance_scene` | ✓ |  |  | Instance a .tscn as a child node in the edited scene. |
| Scene | `get_open_scenes` | ✓ | ✓ |  | List scenes open in editor tabs and which one is active. |
| Node | `add_node` | ✓ |  |  | Add a node of any class to the edited scene (undoable). |
| Node | `delete_node` | ✓ |  | ⚠ | Delete a node and its children (undoable). |
| Node | `duplicate_node` | ✓ |  |  | Duplicate a node with its children (undoable). |
| Node | `move_node` | ✓ |  |  | Reparent a node and/or change its sibling index (undoable). |
| Node | `rename_node` | ✓ |  |  | Rename a node (undoable). |
| Node | `get_node_properties` | ✓ | ✓ |  | Get a node's properties (editor-visible by default) with current values. |
| Node | `set_node_property` | ✓ |  |  | Set one property on a node with smart type parsing (undoable). Supports sub-properties like "position:x". |
| Node | `set_node_properties` | ✓ |  |  | Set many properties on a node in one undo step. |
| Node | `list_node_signals` | ✓ | ✓ |  | List a node's signals with arguments and current connections. |
| Node | `connect_signal` | ✓ |  |  | Connect a signal to a method on another node (persisted in scene, undoable). |
| Node | `disconnect_signal` | ✓ |  |  | Disconnect a signal connection (undoable). |
| Node | `add_to_group` | ✓ |  |  | Add a node to a persistent group (undoable). |
| Node | `remove_from_group` |  |  |  | Remove a node from a group (undoable). |
| Node | `get_nodes_in_group` |  | ✓ |  | List nodes in a group (or all groups and members if group omitted). |
| Script | `read_script` | ✓ | ✓ |  | Read a script (.gd/.cs/.gdshader or any text file) with line numbers optional. |
| Script | `create_script` | ✓ |  |  | Create a GDScript file from content or a template. |
| Script | `edit_script` | ✓ |  |  | Edit a script: full replace, search/replace, or insert/replace a line range. Reloads it in the editor. |
| Script | `attach_script` | ✓ |  |  | Attach an existing script to a node (undoable). |
| Script | `detach_script` |  |  |  | Remove the script from a node (undoable). |
| Script | `validate_script` | ✓ | ✓ |  | Check GDScript syntax/compile errors for a file or a source string. |
| Script | `search_scripts` | ✓ | ✓ |  | Search all scripts for text or regex; returns file, line and snippet. |
| Script | `list_scripts` | ✓ | ✓ |  | List scripts with class_name, extends, and which nodes in the open scene use them. |
| Editor | `editor_screenshot` | ✓ | ✓ |  | Capture the editor (whole window, 2D viewport or 3D viewport) as PNG. |
| Editor | `screenshot_camera` | ✓ | ✓ |  | Render what a specific Camera2D/Camera3D sees as PNG, without making it current: in the editor (temporary SubViewport sharing the scene's world; CanvasLayer UI not included; 3D scenes without a WorldEnvironment show the editor's preview sky) or in the running game. |
| Editor | `screenshot_node` |  | ✓ |  | Render one node of the edited scene (2D, Control or 3D, with its children) in isolation, auto-framed on its bounds. 3D gets a temporary camera and light. The copy has no scripts, so tool-script drawing is not included. |
| Editor | `get_editor_errors` | ✓ | ✓ |  | Get recent errors/warnings/prints captured from the editor and the running game. |
| Editor | `clear_editor_output` |  |  |  | Clear the captured log buffer. |
| Editor | `execute_editor_script` | ✓ |  | ⚠ | Run GDScript code inside the editor. Code runs as the body of func run(editor, root) — 'return' a value to get it back. Escape hatch for anything not covered. |
| Editor | `reload_scene` |  |  | ⚠ | Reload the edited scene from disk (discarding unsaved changes). |
| Editor | `reload_filesystem` |  |  |  | Rescan the project filesystem (after external file changes) and reimport. |
| Editor | `get_editor_state` | ✓ | ✓ |  | Current scene, selected nodes, main screen, playing state, editor version. |
| Editor | `select_nodes` | ✓ |  |  | Select nodes in the editor (and inspect the first). |
| Editor | `set_main_screen` |  |  |  | Switch editor main screen. |
| Input | `simulate_key` | ✓ |  |  | Send a key press/release to the running game. |
| Input | `simulate_mouse_click` | ✓ |  |  | Click a mouse button at a position in the running game. |
| Input | `simulate_mouse_move` |  |  |  | Move the mouse (optionally dragging) in the running game. |
| Input | `simulate_action` | ✓ |  |  | Press/release an InputMap action (e.g. "jump", "ui_accept") in the running game. |
| Input | `simulate_input_sequence` | ✓ |  |  | Play an ordered sequence of input steps with waits — e.g. walk right 1s, jump, click. |
| Input | `get_input_map` | ✓ | ✓ |  | List InputMap actions and their bound events (project settings). |
| Input | `set_input_action` | ✓ |  |  | Create/update/delete an InputMap action and its key/mouse/joypad bindings (saved to project.godot). |
| Runtime | `runtime_status` | ✓ | ✓ |  | Is the game running and connected to the MCP bridge? FPS, current scene, paused state. |
| Runtime | `runtime_get_scene_tree` | ✓ | ✓ |  | Live node tree of the running game. |
| Runtime | `runtime_get_node` | ✓ | ✓ |  | Inspect a live node in the running game: properties, script vars, groups. |
| Runtime | `runtime_set_property` | ✓ |  |  | Set a property on a live node in the running game (not saved). |
| Runtime | `runtime_call_method` | ✓ |  |  | Call a method on a live node in the running game. |
| Runtime | `runtime_evaluate` | ✓ |  | ⚠ | Evaluate a GDScript Expression in the running game (self = node). E.g. "get_tree().get_nodes_in_group('enemies').size()". |
| Runtime | `runtime_screenshot` | ✓ | ✓ |  | Screenshot of the running game viewport. |
| Runtime | `runtime_get_logs` | ✓ | ✓ |  | Prints/errors/warnings from the running game. |
| Runtime | `runtime_start_recording` |  |  |  | Start recording player input in the running game for later replay. |
| Runtime | `runtime_stop_recording` |  |  |  | Stop recording and save it to res://.godot_mcp/recordings/<name>.json. |
| Runtime | `runtime_replay` |  |  |  | Replay a saved input recording in the running game. |
| Runtime | `runtime_list_recordings` |  | ✓ |  | List saved input recordings. |
| Runtime | `runtime_change_scene` |  |  |  | Navigate the running game to another scene (or reload current). |
| Runtime | `runtime_find_ui` | ✓ | ✓ |  | Find visible Control nodes in the running game, filterable by text/type/name. Returns paths, text and screen rects. |
| Runtime | `runtime_click_ui` | ✓ |  |  | Click a UI control in the running game by node path or visible text (real mouse events at its center). |
| Runtime | `runtime_type_text` |  |  |  | Type text into a LineEdit/TextEdit in the running game (focused or by path). |
| Runtime | `runtime_wait_for` | ✓ |  |  | Wait until a node exists, a property/expression becomes truthy, or a signal fires in the running game. |
| Runtime | `runtime_set_pause` |  |  |  | Pause or resume the running game tree. |
| Runtime | `runtime_set_time_scale` |  |  |  | Set Engine.time_scale in the running game (slow-mo / fast-forward). |
| Testing/QA | `run_tests` | ✓ |  |  | Run test scripts: files test_*.gd under a folder whose methods start with test_. Uses assert_* helpers injected by the runner. Returns pass/fail per test. |
| Testing/QA | `assert_node_exists` |  | ✓ |  | Assert a node exists (or not) in the running game or edited scene. |
| Testing/QA | `assert_property` |  | ✓ |  | Assert a node property compares to an expected value (==, !=, <, >, <=, >=, contains, approx). |
| Testing/QA | `run_qa_scenario` |  |  |  | Run a scripted QA scenario in the running game: input steps interleaved with assertions; stops at first failure and returns a report (with screenshot on failure). |
| Testing/QA | `capture_baseline_screenshot` |  |  |  | Save a baseline screenshot (game or editor) to res://tests/screenshots/<name>.png for visual regression. |
| Testing/QA | `compare_screenshot` |  | ✓ |  | Compare current screenshot against a baseline; returns diff ratio, pass/fail and a diff image. |
| Profiling | `get_performance_monitors` | ✓ | ✓ |  | Snapshot of performance monitors: FPS, frame/process/physics time, memory, objects, nodes, draw calls, primitives, video memory. |
| Profiling | `profile_frames` |  | ✓ |  | Sample performance over a duration; returns avg/min/max/p95 FPS and frame time, memory delta, draw calls, and spikes. |
| Debugger | `debug_set_breakpoints` | ✓ |  |  | Set the breakpoints of a GDScript file (replaces that file's list; [] clears). Works for games run from the editor, also while running. Returns which lines were verified. |
| Debugger | `debug_get_state` | ✓ | ✓ |  | Debugger state: running/paused, why it stopped (breakpoint, step, script error text), the call stack with source lines, and the locals/members of a frame. |
| Debugger | `debug_control` | ✓ |  |  | Drive the paused game: continue, next (step over), step_in, step_out, pause, or wait until a breakpoint/error stops it. Steps return the new location. |
| Debugger | `debug_evaluate` |  |  | ⚠ | Evaluate a GDScript expression in a paused stack frame (sees its locals and members), e.g. "velocity.length() > speed". |
| Animation | `list_animations` | ✓ | ✓ |  | List animations of an AnimationPlayer (or all players in the scene) with length, loop and track count. |
| Animation | `create_animation` | ✓ |  |  | Create an animation (creates the AnimationPlayer if node_path doesn't exist yet). |
| Animation | `get_animation` |  | ✓ |  | Get tracks and keyframes of an animation. |
| Animation | `add_animation_track` | ✓ |  |  | Add a track (value, position_3d, rotation_3d, scale_3d, method, bezier, audio, animation) to an animation. |
| Animation | `insert_keyframe` | ✓ |  |  | Insert keyframes with easing. Give track_index or track_path (track auto-created). keys: [{time, value, easing}]. |
| Animation | `remove_animation` |  |  | ⚠ | Delete an animation, or a single track/keyframe from it. |
| Animation | `add_sprite_animation` | ✓ |  |  | Create or replace a frame animation (walk, idle, attack...) in SpriteFrames from a spritesheet grid or a list of images, with fps and loop. Target an AnimatedSprite2D/3D (undoable) or a SpriteFrames .tres file. |
| AnimationTree | `create_animation_tree` |  |  |  | Create an AnimationTree linked to an AnimationPlayer, with a StateMachine or BlendTree root. |
| AnimationTree | `get_animation_tree` |  | ✓ |  | Describe an AnimationTree: root type, states, transitions, blend nodes, connections and parameters. |
| AnimationTree | `add_state` |  |  |  | Add a state to a state machine (an animation, nested state machine, blend space or blend tree). |
| AnimationTree | `remove_state` |  |  | ⚠ | Remove a state (and its transitions) from a state machine. |
| AnimationTree | `add_transition` |  |  |  | Add/replace a transition between states with switch mode, advance mode/condition/expression and crossfade. |
| AnimationTree | `add_blend_node` |  |  |  | Add a node to a BlendTree (Animation, Blend2, Blend3, Add2, OneShot, TimeScale, Transition, BlendSpace1D/2D, StateMachine...) or a point to a BlendSpace. |
| AnimationTree | `connect_blend_nodes` |  |  |  | Connect BlendTree node output to an input port ("output" is the final output). |
| AnimationTree | `set_tree_parameter` |  |  |  | Set/get AnimationTree parameters (blend amounts, conditions, travel to state, oneshot fire). |
| 3D Scene | `add_mesh_instance` | ✓ |  |  | Add a MeshInstance3D with a primitive (box, sphere, capsule, cylinder, plane, prism, torus, quad, text) or a mesh file, with optional color/material. |
| 3D Scene | `setup_camera_3d` | ✓ |  |  | Add or configure a Camera3D: position, look_at target, FOV/ortho, current. |
| 3D Scene | `add_light_3d` | ✓ |  |  | Add a DirectionalLight3D, OmniLight3D or SpotLight3D. |
| 3D Scene | `setup_environment` |  |  |  | Create/configure WorldEnvironment: sky (procedural/physical/color), ambient, tonemap, glow, fog, SSAO, SSR, SDFGI. |
| 3D Scene | `gridmap_set_cells` |  |  |  | Set/clear GridMap cells (creates GridMap if missing) using a MeshLibrary item id or name. |
| 3D Scene | `get_3d_scene_info` |  | ✓ |  | Summary of 3D content: cameras, lights, meshes (AABB), environment, GridMap items/used cells. |
| Physics | `add_physics_body` | ✓ |  |  | Add a physics body (2D or 3D: static, rigid, character, area, animatable) with an optional collision shape. |
| Physics | `add_collision_shape` | ✓ |  |  | Add a CollisionShape2D/3D with a shape to a body/area, or replace its shape. |
| Physics | `set_collision_layers` |  |  |  | Set collision layer/mask of a body/area by layer numbers or names. |
| Physics | `get_physics_layers` |  | ✓ |  | List named 2D/3D physics layers and (optionally) a node's layer/mask decoded. |
| Physics | `set_physics_layer_name` |  |  |  | Name a physics layer in project settings. |
| Physics | `physics_raycast` |  | ✓ |  | Cast a ray in the running game (or editor world) and return the hit node, point and normal. |
| Particle | `create_particles` |  |  |  | Add GPUParticles2D/3D with a ParticleProcessMaterial. |
| Particle | `set_particle_material` |  |  |  | Configure the ParticleProcessMaterial (direction, spread, gravity, velocity, scale, emission shape, color...). |
| Particle | `set_particle_gradient` |  |  |  | Set color-over-lifetime gradient (and optional scale curve) on particles. |
| Particle | `apply_particle_preset` | ✓ |  |  | Create or restyle particles from a preset: fire, smoke, sparks, explosion, rain, snow, magic, dust, confetti, bubbles. |
| Particle | `get_particle_info` |  | ✓ |  | Read a particles node's settings and process material. |
| Navigation | `add_navigation_region` |  |  |  | Add NavigationRegion2D/3D with a new navigation mesh/polygon (optionally an outline for 2D). |
| Navigation | `add_navigation_agent` |  |  |  | Add NavigationAgent2D/3D under a character with radius, speed, avoidance. |
| Navigation | `bake_navigation` |  |  |  | Bake navigation mesh/polygon of a region (or all regions). |
| Navigation | `get_navigation_info` |  | ✓ |  | Regions (polygon/vertex counts, layers), agents, links and layer names. |
| Navigation | `set_navigation_layers` |  |  |  | Set navigation_layers bitmask on a region/agent/link by numbers or names. |
| Navigation | `set_navigation_layer_name` |  |  |  | Name a navigation layer in project settings. |
| Audio | `add_audio_player` | ✓ |  |  | Add AudioStreamPlayer / 2D / 3D with a stream, bus, volume, autoplay. |
| Audio | `get_audio_buses` |  | ✓ |  | Current audio bus layout: buses, volume, mute/solo/bypass, sends, effects. |
| Audio | `add_audio_bus` |  |  |  | Add (or remove) an audio bus. |
| Audio | `set_audio_bus` |  |  |  | Set bus volume/mute/solo/bypass/send/rename and save the layout. |
| Audio | `add_audio_effect` |  |  |  | Add an effect (Reverb, Delay, Chorus, Compressor, Limiter, EQ, LowPassFilter, HighPassFilter, Distortion, Phaser, PitchShift, Amplify...) to a bus. |
| Audio | `remove_audio_effect` |  |  |  | Remove an effect from a bus (or toggle it). |
| TileMap | `set_tile_cell` | ✓ |  |  | Set one or many cells on a TileMapLayer (source_id + atlas_coords + alternative). Undoable. |
| TileMap | `fill_tile_rect` |  |  |  | Fill (or erase) a rectangle of cells, optionally only the border; or paint terrain. |
| TileMap | `get_tile_cell` |  | ✓ |  | Query cells: source id, atlas coords, alternative, tile custom data. |
| TileMap | `get_used_cells` | ✓ | ✓ |  | List used cells (optionally filtered by source/atlas) and the used rect. |
| TileMap | `clear_tiles` |  |  | ⚠ | Clear all cells or a rectangle. |
| TileMap | `get_tileset_info` |  | ✓ |  | TileSet details: tile size, sources (atlas textures, tiles, scenes), terrains, physics/nav layers, custom data layers. |
| Theme/UI | `create_theme` |  |  |  | Create a Theme resource (optionally default font/size) and optionally assign it to a Control or as project default. |
| Theme/UI | `set_theme_color` |  |  |  | Set theme color(s) for a type, e.g. Button font_color/font_hover_color. |
| Theme/UI | `set_theme_font` |  |  |  | Set font and/or font size for a type (e.g. Label font, font_size). |
| Theme/UI | `set_theme_constant` |  |  |  | Set theme constants (separation, margins, outline_size...). |
| Theme/UI | `set_theme_stylebox` |  |  |  | Create a StyleBoxFlat (bg, border, corner radius, padding, shadow) for a type/state like Button normal/hover/pressed. |
| Theme/UI | `get_theme_info` |  | ✓ |  | List all items of a Theme (or a Control's effective theme overrides). |
| Shader | `create_shader` | ✓ |  |  | Create a .gdshader from code or a template (canvas_item, spatial, particles, sky, fog). Templates: blank, dissolve, outline, flash, wave, toon, hologram, water. |
| Shader | `read_shader` |  | ✓ |  | Read shader code and its uniforms. |
| Shader | `edit_shader` |  |  |  | Edit shader code (full replace or search/replace). |
| Shader | `assign_shader_material` | ✓ |  |  | Assign a ShaderMaterial with a shader to a node (CanvasItem material / GeometryInstance material_override / surface). |
| Shader | `set_shader_parameter` |  |  |  | Set uniform values on a node's ShaderMaterial (undoable). |
| Shader | `get_shader_parameters` |  | ✓ |  | List uniforms (type, hint, default) and current values on a node's material. |
| Resource | `read_resource` | ✓ | ✓ |  | Read any resource (.tres/.res/.tscn sub-resources/imported files) as properties. |
| Resource | `edit_resource` | ✓ |  |  | Set properties on a resource file and save it. |
| Resource | `create_resource` | ✓ |  |  | Create a resource of any class (or custom script class) with properties and save as .tres. |
| Resource | `list_autoloads` |  | ✓ |  | List autoload singletons. |
| Resource | `add_autoload` |  |  |  | Register a script/scene as an autoload singleton. |
| Resource | `remove_autoload` |  |  | ⚠ | Unregister an autoload. |
| Resource | `delete_resource` |  |  | ⚠ | Delete a project file with its .import/.uid sidecars (to the OS trash when available). Refuses if other files reference it (returns the list) unless force=true. Not undoable. |
| Resource | `reimport_files` |  |  |  | Reimport specific imported assets (textures, audio, models, fonts) after changing their source or .import options, and wait until the import finishes. |
| Batch/Refactor | `find_nodes_by_type` | ✓ | ✓ |  | Find nodes of a class (including subclasses) in the edited scene or across all scenes. |
| Batch/Refactor | `find_nodes_by_script` |  | ✓ |  | Find nodes that use a script (or whose name matches a pattern) across scenes. |
| Batch/Refactor | `batch_set_property` |  |  | ⚠ | Set a property on many nodes at once: by type/group/name pattern in the edited scene or across scene files (saves files). |
| Batch/Refactor | `replace_resource_references` |  |  | ⚠ | Cross-scene update: replace every reference to one resource path with another in .tscn/.tres/.gd files. |
| Batch/Refactor | `get_dependencies` |  | ✓ |  | Dependencies of a file (what it loads), recursively optional. |
| Batch/Refactor | `find_references` |  | ✓ |  | Reverse dependencies: which files reference this resource/script/scene. |
| Batch/Refactor | `move_file` |  |  | ⚠ | Move/rename a file (with .import/.uid sidecars) and update references across the project. |
| Batch/Refactor | `change_node_type` |  |  |  | Change a node's class keeping name, children, compatible properties, script, groups and signals (undoable). |
| Analysis | `analyze_scene_complexity` | ✓ | ✓ |  | Scene metrics: node count by type, depth, scripts, instanced scenes, lights/shadows, physics bodies, particles; flags perf risks. |
| Analysis | `analyze_signal_flow` |  | ✓ |  | Map signal connections in a scene (source.signal -> target.method), find missing target methods and orphan handlers. |
| Analysis | `find_unused_resources` |  | ✓ |  | List project files not referenced by any scene/resource/script/project setting (candidates for deletion). |
| Analysis | `analyze_project` |  | ✓ |  | Project overview: file counts by type, size, script line counts, largest scenes, autoloads, import warnings, missing dependencies. |
| Export | `list_export_presets` |  | ✓ |  | List export presets from export_presets.cfg (platform, path, runnable, filters). |
| Export | `export_project` |  |  |  | Export with a preset using the Godot binary in headless mode (or return the command with dry_run). |
| Export | `get_export_templates_info` |  | ✓ |  | Installed export templates for this Godot version and their location; which platforms are ready. |
