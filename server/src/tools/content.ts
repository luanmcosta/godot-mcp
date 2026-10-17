import { category, P, s, ToolDef } from "../schema.js";

const anim = category("Animation");
const tree = category("AnimationTree");
const d3 = category("3D Scene");
const phys = category("Physics");
const part = category("Particle");
const nav = category("Navigation");
const audio = category("Audio");
const tile = category("TileMap");
const theme = category("Theme/UI");
const shader = category("Shader");
const res = category("Resource");

const player = s.str("AnimationPlayer node path.");
const animName = s.str('Animation name (use "library/name" for non-default libraries).');
const atree = s.str("AnimationTree node path.");
const smPath = s.str('Path to a state machine inside the tree, e.g. "" (root) or "Locomotion". Default root.');
const props = s.obj("Extra properties to set.");
const tileNode = s.str("TileMapLayer (or legacy TileMap) node path.");
const coords = s.val('Cell coords, e.g. "Vector2i(3,4)" or [3,4].');
const themeTarget = {
  theme_path: s.str("Theme .tres to edit (created if missing)."),
  node_path: s.str("Or: Control node to apply a theme override on."),
  type: s.str('Theme type / control class, e.g. "Button", "Label", "Panel".'),
};

export const contentTools: ToolDef[] = [
  // ---------------- Animation (7) ----------------
  anim("list_animations", "List animations of an AnimationPlayer (or all players in the scene) with length, loop and track count.", { node_path: s.str("AnimationPlayer path. Omit for all players.") }, [], { lite: true, ro: true }),
  anim("create_animation", "Create an animation (creates the AnimationPlayer if node_path doesn't exist yet).", {
    node_path: player, name: animName, length: s.num("Seconds. Default 1."),
    loop_mode: s.enum(["none", "linear", "pingpong"], 'Default "none".'), step: s.num("Snap step. Default 0.1."),
    parent: s.str("Parent for a new AnimationPlayer. Default root."), autoplay: s.bool("Set as autoplay."),
  }, ["node_path", "name"], { lite: true }),
  anim("get_animation", "Get tracks and keyframes of an animation.", { node_path: player, name: animName }, ["node_path", "name"], { ro: true }),
  anim("add_animation_track", "Add a track (value, position_3d, rotation_3d, scale_3d, method, bezier, audio, animation) to an animation.", {
    node_path: player, name: animName,
    track_path: s.str('Track path relative to the player\'s root node, e.g. "Sprite2D:position" or "Enemy:modulate".'),
    track_type: s.enum(["value", "position_3d", "rotation_3d", "scale_3d", "blend_shape", "method", "bezier", "audio", "animation"], 'Default "value".'),
    interpolation: s.enum(["nearest", "linear", "cubic", "linear_angle", "cubic_angle"], 'Default "linear".'),
    update_mode: s.enum(["continuous", "discrete", "capture"], 'Value tracks. Default "continuous".'),
  }, ["node_path", "name", "track_path"], { lite: true }),
  anim("insert_keyframe", "Insert keyframes with easing. Give track_index or track_path (track auto-created). keys: [{time, value, easing}].", {
    node_path: player, name: animName,
    track_path: s.str("Track path (auto-creates a value track)."), track_index: s.int("Or existing track index."),
    time: s.num("Single key time."), value: s.val("Single key value."),
    easing: s.str('Easing: "linear", "ease_in", "ease_out", "ease_in_out", "out_in" or a transition float (1=linear, <1 ease-out, >1 ease-in).'),
    keys: s.arr('Multiple keys: [{"time":0,"value":"Vector2(0,0)","easing":"ease_out"}, ...].', { type: "object" }),
    method: s.str("For method tracks: method name (value = args array)."),
  }, ["node_path", "name"], { lite: true }),
  anim("remove_animation", "Delete an animation, or a single track/keyframe from it.", {
    node_path: player, name: animName, track_index: s.int("Remove only this track."), key_index: s.int("Remove only this key (needs track_index)."),
  }, ["node_path", "name"], { destructive: true }),
  anim("add_sprite_animation", "Create or replace a frame animation (walk, idle, attack...) in SpriteFrames from a spritesheet grid or a list of images, with fps and loop. Target an AnimatedSprite2D/3D (undoable) or a SpriteFrames .tres file.", {
    node_path: s.str("AnimatedSprite2D/AnimatedSprite3D to edit (its SpriteFrames is created if missing)."),
    resource_path: s.str("Or: SpriteFrames .tres to create/edit."),
    animation: s.str('Animation name. Default "default".'),
    texture: s.str("Spritesheet image (res://). Split with hframes/vframes or frame_size."),
    hframes: s.int("Columns in the sheet. Default 1."),
    vframes: s.int("Rows in the sheet. Default 1."),
    frame_size: s.val("Or: cell size in pixels, e.g. \"Vector2(32, 32)\" (columns/rows computed from the texture)."),
    frames: s.val('Cells to use, numbered left-to-right, top-to-bottom from 0: [0,1,2], "0-5", "5-0", "0,2,4" or "row:1". Default all.'),
    textures: s.arr("Or: one image per frame, in order (instead of texture).", { type: "string" }),
    fps: s.num("Frames per second. Default 10 (when appending, the current value is kept)."),
    loop: s.bool("Default true (when appending, the current value is kept)."),
    replace: s.bool("Replace the frames if the animation exists (false appends). Default true."),
    autoplay: s.bool("Make this the node's autoplay animation. Default false."),
  }, [], { lite: true }),

  // ---------------- AnimationTree (8) ----------------
  tree("create_animation_tree", "Create an AnimationTree linked to an AnimationPlayer, with a StateMachine or BlendTree root.", {
    parent: P.parent, name: s.str('Default "AnimationTree".'), anim_player: s.str("AnimationPlayer node path."),
    root_type: s.enum(["state_machine", "blend_tree", "blend_space_1d", "blend_space_2d"], 'Default "state_machine".'), active: s.bool("Default true."),
  }, ["anim_player"]),
  tree("get_animation_tree", "Describe an AnimationTree: root type, states, transitions, blend nodes, connections and parameters.", { node_path: atree }, ["node_path"], { ro: true }),
  tree("add_state", "Add a state to a state machine (an animation, nested state machine, blend space or blend tree).", {
    node_path: atree, state_machine: smPath, state: s.str("State name."),
    animation: s.str("Animation to play (for animation states)."),
    state_type: s.enum(["animation", "state_machine", "blend_space_1d", "blend_space_2d", "blend_tree"], 'Default "animation".'),
    position: s.val("Graph position, e.g. [200,100]."),
  }, ["node_path", "state"]),
  tree("remove_state", "Remove a state (and its transitions) from a state machine.", { node_path: atree, state_machine: smPath, state: s.str("State name.") }, ["node_path", "state"], { destructive: true }),
  tree("add_transition", "Add/replace a transition between states with switch mode, advance mode/condition/expression and crossfade.", {
    node_path: atree, state_machine: smPath, from: s.str('From state ("Start" for entry).'), to: s.str('To state ("End" for exit).'),
    switch_mode: s.enum(["immediate", "sync", "at_end"], 'Default "immediate".'),
    advance_mode: s.enum(["disabled", "enabled", "auto"], 'Default "enabled".'),
    advance_condition: s.str('Condition name; set via parameters/conditions/<name>.'),
    advance_expression: s.str("Expression evaluated on the tree's advance_expression_base_node."),
    xfade_time: s.num("Crossfade seconds. Default 0."), priority: s.int("Default 1."),
    remove: s.bool("Remove the transition instead."),
  }, ["node_path", "from", "to"]),
  tree("add_blend_node", "Add a node to a BlendTree (Animation, Blend2, Blend3, Add2, OneShot, TimeScale, Transition, BlendSpace1D/2D, StateMachine...) or a point to a BlendSpace.", {
    node_path: atree, blend_tree: s.str("Path to the BlendTree/BlendSpace inside the tree. Default root."),
    node_name: s.str("Name for the new node (BlendTree)."),
    node_type: s.str('AnimationNode class without prefix: "Animation", "Blend2", "OneShot", "TimeScale", "Transition", "BlendSpace2D"...'),
    animation: s.str("Animation for Animation nodes / blend space points."),
    position: s.val("Graph position (BlendTree) or blend position (BlendSpace: number or Vector2)."),
  }, ["node_path"]),
  tree("connect_blend_nodes", "Connect BlendTree node output to an input port (\"output\" is the final output).", {
    node_path: atree, blend_tree: s.str("Path to BlendTree. Default root."),
    from: s.str("Source node."), to: s.str('Destination node or "output".'), port: s.int("Input port. Default 0."),
  }, ["node_path", "from", "to"]),
  tree("set_tree_parameter", "Set/get AnimationTree parameters (blend amounts, conditions, travel to state, oneshot fire).", {
    node_path: atree,
    parameter: s.str('e.g. "parameters/conditions/is_running", "parameters/Blend2/blend_amount". Omit to list all.'),
    value: s.val("Value to set."),
    travel_to: s.str("Shortcut: travel the root state machine playback to this state."),
  }, ["node_path"]),

  // ---------------- 3D Scene (6) ----------------
  d3("add_mesh_instance", "Add a MeshInstance3D with a primitive (box, sphere, capsule, cylinder, plane, prism, torus, quad, text) or a mesh file, with optional color/material.", {
    parent: P.parent, name: s.str("Node name."),
    mesh: s.str('Primitive name ("box","sphere",...) or res:// mesh/scene.'),
    size: s.val("Primitive size (Vector3 for box, radius number for sphere...)."),
    position: s.val("Vector3."), rotation_degrees: s.val("Vector3."), scale: s.val("Vector3."),
    color: s.val("Albedo color creates a StandardMaterial3D."), material: s.str("res:// material."),
    collision: s.enum(["none", "static", "convex", "trimesh"], 'Add a StaticBody3D collision. Default "none".'),
  }, [], { lite: true }),
  d3("setup_camera_3d", "Add or configure a Camera3D: position, look_at target, FOV/ortho, current.", {
    node_path: s.str("Existing camera path, or created under parent."), parent: P.parent, name: s.str('Default "Camera3D".'),
    position: s.val("Vector3."), look_at: s.val("Vector3 target."), fov: s.num("Degrees."),
    projection: s.enum(["perspective", "orthogonal"], "Projection."), size: s.num("Ortho size."), current: s.bool("Default true."),
  }, [], { lite: true }),
  d3("add_light_3d", "Add a DirectionalLight3D, OmniLight3D or SpotLight3D.", {
    type: s.enum(["directional", "omni", "spot"], 'Default "directional".'), parent: P.parent, name: s.str("Name."),
    position: s.val("Vector3."), rotation_degrees: s.val("Vector3."), color: s.val("Color."),
    energy: s.num("Default 1."), range: s.num("Omni/Spot range."), spot_angle: s.num("Degrees."), shadows: s.bool("Default true."),
  }, [], { lite: true }),
  d3("setup_environment", "Create/configure WorldEnvironment: sky (procedural/physical/color), ambient, tonemap, glow, fog, SSAO, SSR, SDFGI.", {
    background: s.enum(["sky", "color", "clear"], 'Default "sky".'), sky_type: s.enum(["procedural", "physical"], 'Default "procedural".'),
    background_color: s.val("For color mode."), sky_top_color: s.val("Procedural sky top."), sky_horizon_color: s.val("Horizon."),
    ambient_energy: s.num("Ambient light energy."), tonemap: s.enum(["linear", "reinhard", "filmic", "aces", "agx"], "Tonemapper."),
    glow: s.bool("Enable glow."), fog: s.bool("Enable fog."), fog_density: s.num("Fog density."),
    ssao: s.bool("SSAO."), ssr: s.bool("SSR."), sdfgi: s.bool("SDFGI."), properties: s.obj("Any other Environment properties."),
  }),
  d3("gridmap_set_cells", "Set/clear GridMap cells (creates GridMap if missing) using a MeshLibrary item id or name.", {
    node_path: s.str("GridMap path."), mesh_library: s.str("res:// MeshLibrary (sets it)."),
    cells: s.arr('[{"pos":[x,y,z],"item":0 or "ItemName","orientation":0}] — item -1 clears.', { type: "object" }),
    fill_from: s.val("Box fill start Vector3i."), fill_to: s.val("Box fill end Vector3i."), fill_item: s.val("Item for box fill."),
    cell_size: s.val("Vector3 cell size."),
  }, ["node_path"]),
  d3("get_3d_scene_info", "Summary of 3D content: cameras, lights, meshes (AABB), environment, GridMap items/used cells.", {
    node_path: s.str("Inspect only this subtree / GridMap."),
  }, [], { ro: true }),

  // ---------------- Physics (6) ----------------
  phys("add_physics_body", "Add a physics body (2D or 3D: static, rigid, character, area, animatable) with an optional collision shape.", {
    type: s.enum(["StaticBody2D", "RigidBody2D", "CharacterBody2D", "Area2D", "AnimatableBody2D", "StaticBody3D", "RigidBody3D", "CharacterBody3D", "Area3D", "AnimatableBody3D"], "Body class."),
    parent: P.parent, name: s.str("Name."), position: s.val("Position."),
    shape: s.str('Optional shape: "rectangle","circle","capsule","segment" (2D) / "box","sphere","capsule","cylinder" (3D).'),
    shape_size: s.val("Shape size (Vector2/3 or radius)."), properties: props,
  }, ["type"], { lite: true }),
  phys("add_collision_shape", "Add a CollisionShape2D/3D with a shape to a body/area, or replace its shape.", {
    node_path: s.str("Body/Area path (parent of the shape)."), shape: s.str("rectangle|circle|capsule|segment|world_boundary|box|sphere|cylinder|convex_from_mesh|trimesh_from_mesh"),
    size: s.val("Vector2/Vector3 extents or radius."), height: s.num("Capsule/cylinder height."), radius: s.num("Radius."),
    position: s.val("Local offset."), name: s.str("Shape node name."), mesh_node: s.str("MeshInstance3D for *_from_mesh."),
  }, ["node_path", "shape"], { lite: true }),
  phys("set_collision_layers", "Set collision layer/mask of a body/area by layer numbers or names.", {
    node_path: s.str("Collision object path."), layers: s.arr("Layer numbers (1-32) or names it is ON.", {}), mask: s.arr("Layer numbers or names it SCANS.", {}),
  }, ["node_path"]),
  phys("get_physics_layers", "List named 2D/3D physics layers and (optionally) a node's layer/mask decoded.", { node_path: s.str("Optional node.") }, [], { ro: true }),
  phys("set_physics_layer_name", "Name a physics layer in project settings.", {
    dimension: s.enum(["2d", "3d"], "Physics dimension."), layer: s.int("1-32."), name: s.str("Layer name."),
  }, ["dimension", "layer", "name"]),
  phys("physics_raycast", "Cast a ray in the running game (or editor world) and return the hit node, point and normal.", {
    from: s.val("Vector2/Vector3 start."), to: s.val("Vector2/Vector3 end."), mask: s.int("Collision mask. Default all."),
    dimension: s.enum(["2d", "3d"], "Default inferred from vector size."), target: P.target,
  }, ["from", "to"], { ro: true }),

  // ---------------- Particle (5) ----------------
  part("create_particles", "Add GPUParticles2D/3D with a ParticleProcessMaterial.", {
    dimension: s.enum(["2d", "3d"], 'Default "2d".'), parent: P.parent, name: s.str("Name."), position: s.val("Position."),
    amount: s.int("Default 32."), lifetime: s.num("Default 1."), one_shot: s.bool("Default false."), explosiveness: s.num("0..1."),
    texture: s.str("res:// texture (2D)."), properties: props,
  }, []),
  part("set_particle_material", "Configure the ParticleProcessMaterial (direction, spread, gravity, velocity, scale, emission shape, color...).", {
    node_path: s.str("Particles node."), properties: s.obj('e.g. {"direction":"Vector3(0,-1,0)","spread":30,"gravity":"Vector3(0,98,0)","initial_velocity_min":50,"initial_velocity_max":100,"scale_min":0.5,"emission_shape":"sphere","emission_sphere_radius":10}'),
  }, ["node_path", "properties"]),
  part("set_particle_gradient", "Set color-over-lifetime gradient (and optional scale curve) on particles.", {
    node_path: s.str("Particles node."), colors: s.arr('Gradient stops: ["#ffff00", "#ff0000", "#00000000"] or [{"offset":0,"color":"#fff"}].'),
    scale_curve: s.arr("Optional scale points [[0,1],[1,0]] (offset,value)."),
  }, ["node_path", "colors"]),
  part("apply_particle_preset", "Create or restyle particles from a preset: fire, smoke, sparks, explosion, rain, snow, magic, dust, confetti, bubbles.", {
    preset: s.enum(["fire", "smoke", "sparks", "explosion", "rain", "snow", "magic", "dust", "confetti", "bubbles"], "Preset."),
    node_path: s.str("Existing particles node to restyle."), parent: P.parent, name: s.str("Name for new node."),
    dimension: s.enum(["2d", "3d"], 'Default "2d".'), position: s.val("Position."), scale: s.num("Size multiplier. Default 1."),
  }, ["preset"], { lite: true }),
  part("get_particle_info", "Read a particles node's settings and process material.", { node_path: s.str("Particles node.") }, ["node_path"], { ro: true }),

  // ---------------- Navigation (6) ----------------
  nav("add_navigation_region", "Add NavigationRegion2D/3D with a new navigation mesh/polygon (optionally an outline for 2D).", {
    dimension: s.enum(["2d", "3d"], 'Default "2d".'), parent: P.parent, name: s.str("Name."),
    outline: s.arr("2D outline points [[x,y],...].", {}), agent_radius: s.num("Agent radius used for baking."),
    cell_size: s.num("Cell size."), bake: s.bool("Bake after creating. Default true."),
  }),
  nav("add_navigation_agent", "Add NavigationAgent2D/3D under a character with radius, speed, avoidance.", {
    parent: s.str("Character node path."), dimension: s.enum(["2d", "3d"], "Default inferred from parent."),
    radius: s.num("Agent radius."), max_speed: s.num("Max speed."), avoidance: s.bool("Enable avoidance."),
    path_desired_distance: s.num(""), target_desired_distance: s.num(""),
  }, ["parent"]),
  nav("bake_navigation", "Bake navigation mesh/polygon of a region (or all regions).", { node_path: s.str("Region path. Omit for all.") }, [], { timeoutMs: 120000 }),
  nav("get_navigation_info", "Regions (polygon/vertex counts, layers), agents, links and layer names.", {}, [], { ro: true }),
  nav("set_navigation_layers", "Set navigation_layers bitmask on a region/agent/link by numbers or names.", {
    node_path: s.str("Region/agent/link."), layers: s.arr("Layer numbers or names.", {}),
  }, ["node_path", "layers"]),
  nav("set_navigation_layer_name", "Name a navigation layer in project settings.", {
    dimension: s.enum(["2d", "3d"], "Dimension."), layer: s.int("1-32."), name: s.str("Name."),
  }, ["dimension", "layer", "name"]),

  // ---------------- Audio (6) ----------------
  audio("add_audio_player", "Add AudioStreamPlayer / 2D / 3D with a stream, bus, volume, autoplay.", {
    type: s.enum(["global", "2d", "3d"], 'Default "global".'), parent: P.parent, name: s.str("Name."),
    stream: s.str("res:// audio file."), bus: s.str('Default "Master".'), volume_db: s.num("Volume."),
    autoplay: s.bool("Autoplay."), position: s.val("Position for 2D/3D."), properties: props,
  }, [], { lite: true }),
  audio("get_audio_buses", "Current audio bus layout: buses, volume, mute/solo/bypass, sends, effects.", {}, [], { ro: true }),
  audio("add_audio_bus", "Add (or remove) an audio bus.", {
    name: s.str("Bus name."), send: s.str('Send target. Default "Master".'), index: s.int("Position."), remove: s.bool("Remove bus instead."),
  }, ["name"]),
  audio("set_audio_bus", "Set bus volume/mute/solo/bypass/send/rename and save the layout.", {
    bus: s.str("Bus name."), volume_db: s.num(""), mute: s.bool(""), solo: s.bool(""), bypass_effects: s.bool(""), send: s.str(""), rename: s.str(""),
  }, ["bus"]),
  audio("add_audio_effect", "Add an effect (Reverb, Delay, Chorus, Compressor, Limiter, EQ, LowPassFilter, HighPassFilter, Distortion, Phaser, PitchShift, Amplify...) to a bus.", {
    bus: s.str("Bus name."), effect: s.str('AudioEffect class without prefix, e.g. "Reverb".'), properties: props, index: s.int("Position."),
  }, ["bus", "effect"]),
  audio("remove_audio_effect", "Remove an effect from a bus (or toggle it).", {
    bus: s.str("Bus name."), index: s.int("Effect index."), enabled: s.bool("Instead of removing: enable/disable."),
  }, ["bus", "index"]),

  // ---------------- TileMap (6) ----------------
  tile("set_tile_cell", "Set one or many cells on a TileMapLayer (source_id + atlas_coords + alternative). Undoable.", {
    node_path: tileNode, coords, source_id: s.int("TileSet source id. Default 0."), atlas_coords: s.val("Atlas coords, e.g. [0,0]."),
    alternative: s.int("Default 0."), cells: s.arr('Batch: [{"coords":[x,y],"source_id":0,"atlas_coords":[1,0]}]. source_id -1 erases.', { type: "object" }),
    layer: s.int("Legacy TileMap layer index. Default 0."),
  }, ["node_path"], { lite: true }),
  tile("fill_tile_rect", "Fill (or erase) a rectangle of cells, optionally only the border; or paint terrain.", {
    node_path: tileNode, from: s.val("Start cell."), to: s.val("End cell (inclusive)."),
    source_id: s.int("Default 0. -1 erases."), atlas_coords: s.val("Atlas coords."), alternative: s.int(""),
    border_only: s.bool("Only outline. Default false."), terrain_set: s.int("Use terrain painting with this set."), terrain: s.int("Terrain index."),
    layer: s.int("Legacy layer."),
  }, ["node_path", "from", "to"]),
  tile("get_tile_cell", "Query cells: source id, atlas coords, alternative, tile custom data.", {
    node_path: tileNode, coords, cells: s.arr("Multiple coords.", {}), layer: s.int("Legacy layer."),
  }, ["node_path"], { ro: true }),
  tile("get_used_cells", "List used cells (optionally filtered by source/atlas) and the used rect.", {
    node_path: tileNode, source_id: s.int("Filter."), atlas_coords: s.val("Filter."), limit: s.int("Default 2000."), layer: s.int("Legacy layer."),
  }, ["node_path"], { lite: true, ro: true }),
  tile("clear_tiles", "Clear all cells or a rectangle.", { node_path: tileNode, from: s.val("Optional rect start."), to: s.val("Rect end."), layer: s.int("Legacy layer.") }, ["node_path"], { destructive: true }),
  tile("get_tileset_info", "TileSet details: tile size, sources (atlas textures, tiles, scenes), terrains, physics/nav layers, custom data layers.", {
    node_path: s.str("TileMap node."), tileset_path: s.str("Or a .tres TileSet."),
  }, [], { ro: true }),

  // ---------------- Theme/UI (6) ----------------
  theme("create_theme", "Create a Theme resource (optionally default font/size) and optionally assign it to a Control or as project default.", {
    path: P.resPath, default_font: s.str("res:// font."), default_font_size: s.int(""), assign_to: s.str("Control path."),
    project_default: s.bool("Set gui/theme/custom."),
  }, ["path"]),
  theme("set_theme_color", "Set theme color(s) for a type, e.g. Button font_color/font_hover_color.", {
    ...themeTarget, colors: s.obj('{"font_color":"#ffffff","font_hover_color":"#ffcc00"}'),
  }, ["type", "colors"]),
  theme("set_theme_font", "Set font and/or font size for a type (e.g. Label font, font_size).", {
    ...themeTarget, font: s.str("res:// font file (ttf/otf/woff) or SystemFont name like \"sys:Arial\"."),
    font_name: s.str('Theme item name. Default "font".'), size: s.int("Font size."), size_name: s.str('Default "font_size".'),
  }, ["type"]),
  theme("set_theme_constant", "Set theme constants (separation, margins, outline_size...).", {
    ...themeTarget, constants: s.obj('{"separation":8,"outline_size":2}'),
  }, ["type", "constants"]),
  theme("set_theme_stylebox", "Create a StyleBoxFlat (bg, border, corner radius, padding, shadow) for a type/state like Button normal/hover/pressed.", {
    ...themeTarget, style_name: s.str('"normal","hover","pressed","focus","disabled","panel"...'),
    bg_color: s.val("Background."), border_color: s.val(""), border_width: s.int("All sides."), corner_radius: s.int("All corners."),
    content_margin: s.num("All sides padding."), shadow_color: s.val(""), shadow_size: s.int(""), properties: s.obj("Other StyleBoxFlat properties."),
    stylebox_path: s.str("Or use an existing StyleBox .tres."),
  }, ["type", "style_name"]),
  theme("get_theme_info", "List all items of a Theme (or a Control's effective theme overrides).", {
    theme_path: s.str("Theme .tres."), node_path: s.str("Or Control node."), type: s.str("Only this type."),
  }, [], { ro: true }),

  // ---------------- Shader (6) ----------------
  shader("create_shader", "Create a .gdshader from code or a template (canvas_item, spatial, particles, sky, fog). Templates: blank, dissolve, outline, flash, wave, toon, hologram, water.", {
    path: P.resPath, code: s.str("Full shader code."),
    shader_type: s.enum(["canvas_item", "spatial", "particles", "sky", "fog"], 'Template type. Default "canvas_item".'),
    template: s.enum(["blank", "dissolve", "outline", "flash", "wave", "toon", "hologram", "water"], 'Default "blank".'),
    assign_to: s.str("Node to assign as ShaderMaterial."),
  }, ["path"], { lite: true }),
  shader("read_shader", "Read shader code and its uniforms.", { path: P.resPath }, ["path"], { ro: true }),
  shader("edit_shader", "Edit shader code (full replace or search/replace).", {
    path: P.resPath, code: s.str("New full code."), search: s.str("Find."), replace: s.str("Replace."), replace_all: s.bool(""),
  }, ["path"]),
  shader("assign_shader_material", "Assign a ShaderMaterial with a shader to a node (CanvasItem material / GeometryInstance material_override / surface).", {
    node_path: P.node, shader_path: s.str("res:// .gdshader."), parameters: s.obj("Initial uniform values."),
    slot: s.enum(["auto", "material", "material_override", "surface"], 'Default "auto".'), surface: s.int("Surface index."),
    save_material_path: s.str("Optional: also save the material as .tres."),
  }, ["node_path", "shader_path"], { lite: true }),
  shader("set_shader_parameter", "Set uniform values on a node's ShaderMaterial (undoable).", {
    node_path: P.node, parameters: s.obj('{"dissolve_amount":0.5,"tint":"#ff00ff"}'),
  }, ["node_path", "parameters"]),
  shader("get_shader_parameters", "List uniforms (type, hint, default) and current values on a node's material.", {
    node_path: s.str("Node with a ShaderMaterial."), shader_path: s.str("Or a shader file."),
  }, [], { ro: true }),

  // ---------------- Resource (8) ----------------
  res("read_resource", "Read any resource (.tres/.res/.tscn sub-resources/imported files) as properties.", {
    path: P.resPath, include_defaults: s.bool("Default false."),
  }, ["path"], { lite: true, ro: true }),
  res("edit_resource", "Set properties on a resource file and save it.", { path: P.resPath, properties: s.obj("Property -> value.") }, ["path", "properties"], { lite: true }),
  res("create_resource", "Create a resource of any class (or custom script class) with properties and save as .tres.", {
    path: P.resPath, type: s.str('e.g. "StandardMaterial3D", "Curve", "Gradient", "LabelSettings" or a class_name / script path.'),
    properties: s.obj("Initial properties."), overwrite: s.bool("Default false."),
  }, ["path", "type"], { lite: true }),
  res("list_autoloads", "List autoload singletons.", {}, [], { ro: true }),
  res("add_autoload", "Register a script/scene as an autoload singleton.", { name: s.str("Singleton name."), path: P.resPath }, ["name", "path"]),
  res("remove_autoload", "Unregister an autoload.", { name: s.str("Singleton name.") }, ["name"], { destructive: true }),
  res("delete_resource", "Delete a project file with its .import/.uid sidecars (to the OS trash when available). Refuses if other files reference it (returns the list) unless force=true. Not undoable.", {
    path: P.resPath,
    force: s.bool("Delete even if other files reference it. Default false."),
  }, ["path"], { destructive: true }),
  res("reimport_files", "Reimport specific imported assets (textures, audio, models, fonts) after changing their source or .import options, and wait until the import finishes.", {
    paths: s.arr('Files to reimport, e.g. ["res://art/player.png"]. Files without a .import sidecar are skipped.', { type: "string" }),
  }, ["paths"], { timeoutMs: 600000 }),
];
