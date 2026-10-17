import { category, P, s, ToolDef } from "../schema.js";

const input = category("Input");
const rt = category("Runtime");
const test = category("Testing/QA");
const prof = category("Profiling");
const dbg = category("Debugger");

const frame = s.int("Stack frame index (0 = innermost). Default 0.");

const key = s.str('Key name: "A", "Space", "Enter", "Escape", "Left", "Shift", "F1"... or a Godot keycode.');
const mods = s.arr('Modifiers: "shift","ctrl","alt","meta".', { type: "string" });
const pos = s.val('Screen position in the game viewport, e.g. "Vector2(320,240)" or [320,240].');

export const runtimeTools: ToolDef[] = [
  // ---------------- Input (7) ----------------
  input("simulate_key", "Send a key press/release to the running game.", {
    key, action: s.enum(["tap", "press", "release"], 'Default "tap".'), modifiers: mods,
    duration_ms: s.int('Hold time for "tap". Default 50.'),
  }, ["key"], { lite: true }),
  input("simulate_mouse_click", "Click a mouse button at a position in the running game.", {
    position: pos,
    button: s.enum(["left", "right", "middle", "wheel_up", "wheel_down"], 'Default "left".'),
    double_click: s.bool("Default false."),
    action: s.enum(["click", "press", "release"], 'Default "click".'),
  }, ["position"], { lite: true }),
  input("simulate_mouse_move", "Move the mouse (optionally dragging) in the running game.", {
    to: pos, from: s.val("Optional start position."),
    steps: s.int("Interpolation steps. Default 10."),
    drag_button: s.enum(["none", "left", "right", "middle"], 'Hold this button while moving (drag). Default "none".'),
    duration_ms: s.int("Default 200."),
  }, ["to"]),
  input("simulate_action", "Press/release an InputMap action (e.g. \"jump\", \"ui_accept\") in the running game.", {
    action_name: s.str("InputMap action."),
    mode: s.enum(["tap", "press", "release"], 'Default "tap".'),
    strength: s.num("0..1, default 1."),
    duration_ms: s.int("Hold for tap. Default 100."),
  }, ["action_name"], { lite: true }),
  input("simulate_input_sequence", "Play an ordered sequence of input steps with waits — e.g. walk right 1s, jump, click.", {
    steps: s.arr('Steps: {"type":"key|action|click|move|wait|text", ...params, "wait_ms": N}. Example: [{"type":"action","action_name":"move_right","mode":"press"},{"type":"wait","ms":1000},{"type":"action","action_name":"move_right","mode":"release"}]', { type: "object" }),
  }, ["steps"], { lite: true, timeoutMs: 120000 }),
  input("get_input_map", "List InputMap actions and their bound events (project settings).", {
    include_builtin: s.bool("Include ui_* actions. Default false."),
  }, [], { lite: true, ro: true }),
  input("set_input_action", "Create/update/delete an InputMap action and its key/mouse/joypad bindings (saved to project.godot).", {
    action_name: s.str("Action name."),
    events: s.arr('Bindings: "key:Space", "key:W", "mouse:left", "joy_button:0", "joy_axis:0:-1". Replaces existing unless append=true.', { type: "string" }),
    append: s.bool("Keep existing bindings. Default false."),
    deadzone: s.num("Default 0.5."),
    delete: s.bool("Remove the action."),
  }, ["action_name"], { lite: true }),

  // ---------------- Runtime (19) ----------------
  rt("runtime_status", "Is the game running and connected to the MCP bridge? FPS, current scene, paused state.", {}, [], { lite: true, ro: true }),
  rt("runtime_get_scene_tree", "Live node tree of the running game.", {
    root: s.str('Start node path (absolute like "/root/Main" or relative to current scene). Default current scene.'),
    max_depth: s.int("Default 8."),
    include_internal: s.bool("Include autoloads/root children. Default false."),
  }, [], { lite: true, ro: true }),
  rt("runtime_get_node", "Inspect a live node in the running game: properties, script vars, groups.", {
    node_path: s.str("Path relative to current scene or absolute /root/..."),
    properties: s.arr("Only these properties.", { type: "string" }),
  }, ["node_path"], { lite: true, ro: true }),
  rt("runtime_set_property", "Set a property on a live node in the running game (not saved).", {
    node_path: s.str("Runtime node path."), property: s.str("Property (supports a:b)."), value: s.val("Value."),
  }, ["node_path", "property", "value"], { lite: true }),
  rt("runtime_call_method", "Call a method on a live node in the running game.", {
    node_path: s.str("Runtime node path."), method: s.str("Method name."), args: s.arr("Arguments (smart parsed)."),
  }, ["node_path", "method"], { lite: true }),
  rt("runtime_evaluate", "Evaluate a GDScript Expression in the running game (self = node). E.g. \"get_tree().get_nodes_in_group('enemies').size()\".", {
    expression: s.str("Expression."), node_path: s.str("Node used as 'self'. Default current scene."),
  }, ["expression"], { lite: true, destructive: true }),
  rt("runtime_screenshot", "Screenshot of the running game viewport.", { max_width: s.int("Default 1280.") }, [], { lite: true, ro: true }),
  rt("runtime_get_logs", "Prints/errors/warnings from the running game.", {
    level: s.enum(["all", "error", "warning", "info"], 'Default "all".'), limit: s.int("Default 100."), clear: s.bool("Clear after reading."),
  }, [], { lite: true, ro: true }),
  rt("runtime_start_recording", "Start recording player input in the running game for later replay.", {
    name: s.str('Recording name. Default "recording".'),
  }),
  rt("runtime_stop_recording", "Stop recording and save it to res://.godot_mcp/recordings/<name>.json.", {}),
  rt("runtime_replay", "Replay a saved input recording in the running game.", {
    name: s.str("Recording name."), speed: s.num("Playback speed multiplier. Default 1."),
  }, ["name"], { timeoutMs: 300000 }),
  rt("runtime_list_recordings", "List saved input recordings.", {}, [], { ro: true }),
  rt("runtime_change_scene", "Navigate the running game to another scene (or reload current).", {
    path: s.str("Scene path. Omit to reload current."),
  }),
  rt("runtime_find_ui", "Find visible Control nodes in the running game, filterable by text/type/name. Returns paths, text and screen rects.", {
    text: s.str("Text contained in the control (case-insensitive)."),
    type: s.str('Class filter, e.g. "Button".'),
    name: s.str("Name contains."),
    include_hidden: s.bool("Default false."),
  }, [], { lite: true, ro: true }),
  rt("runtime_click_ui", "Click a UI control in the running game by node path or visible text (real mouse events at its center).", {
    node_path: s.str("Control path."), text: s.str("Or: click the first visible control with this text."),
    button: s.enum(["left", "right"], 'Default "left".'),
  }, [], { lite: true }),
  rt("runtime_type_text", "Type text into a LineEdit/TextEdit in the running game (focused or by path).", {
    text: s.str("Text."), node_path: s.str("Target control. Default focused control."),
    submit: s.bool("Press Enter after. Default false."), clear: s.bool("Clear existing text first. Default false."),
  }, ["text"]),
  rt("runtime_wait_for", "Wait until a node exists, a property/expression becomes truthy, or a signal fires in the running game.", {
    node_path: s.str("Wait for this node to exist."),
    expression: s.str("Wait until this expression is truthy (self = node_path or current scene)."),
    signal: s.str("Wait for this signal on node_path."),
    timeout_ms: s.int("Default 5000."),
  }, [], { lite: true, timeoutMs: 125000 }),
  rt("runtime_set_pause", "Pause or resume the running game tree.", { paused: s.bool("Pause state.") }, ["paused"]),
  rt("runtime_set_time_scale", "Set Engine.time_scale in the running game (slow-mo / fast-forward).", { scale: s.num("e.g. 0.25 or 4.") }, ["scale"]),

  // ---------------- Testing / QA (6) ----------------
  test("run_tests", "Run test scripts: files test_*.gd under a folder whose methods start with test_. Uses assert_* helpers injected by the runner. Returns pass/fail per test.", {
    path: s.str('Folder or single test file. Default "res://tests".'),
    filter: s.str("Only tests whose name contains this."),
  }, [], { lite: true, timeoutMs: 120000 }),
  test("assert_node_exists", "Assert a node exists (or not) in the running game or edited scene.", {
    node_path: s.str("Node path."), should_exist: s.bool("Default true."), target: P.target,
  }, ["node_path"], { ro: true }),
  test("assert_property", "Assert a node property compares to an expected value (==, !=, <, >, <=, >=, contains, approx).", {
    node_path: s.str("Node path."), property: s.str("Property."), expected: s.val("Expected value."),
    op: s.enum(["==", "!=", "<", ">", "<=", ">=", "contains", "approx"], 'Default "==".'),
    tolerance: s.num('For "approx". Default 0.01.'), target: P.target,
  }, ["node_path", "property", "expected"], { ro: true }),
  test("run_qa_scenario", "Run a scripted QA scenario in the running game: input steps interleaved with assertions; stops at first failure and returns a report (with screenshot on failure).", {
    steps: s.arr('Mixed steps: input steps (see simulate_input_sequence) plus {"type":"assert","node_path","property","expected","op"}, {"type":"assert_exists","node_path"}, {"type":"wait_for",...}, {"type":"screenshot"}.', { type: "object" }),
    screenshot_on_fail: s.bool("Default true."),
  }, ["steps"], { timeoutMs: 300000 }),
  test("capture_baseline_screenshot", "Save a baseline screenshot (game or editor) to res://tests/screenshots/<name>.png for visual regression.", {
    name: s.str("Baseline name."), source: s.enum(["runtime", "editor_2d", "editor_3d", "editor_window"], 'Default "runtime".'),
  }, ["name"]),
  test("compare_screenshot", "Compare current screenshot against a baseline; returns diff ratio, pass/fail and a diff image.", {
    name: s.str("Baseline name."), source: s.enum(["runtime", "editor_2d", "editor_3d", "editor_window"], 'Default "runtime".'),
    threshold: s.num("Max fraction of differing pixels to pass. Default 0.01."),
    pixel_tolerance: s.num("Per-channel tolerance 0..1. Default 0.05."),
  }, ["name"], { ro: true }),

  // ---------------- Profiling (2) ----------------
  prof("get_performance_monitors", "Snapshot of performance monitors: FPS, frame/process/physics time, memory, objects, nodes, draw calls, primitives, video memory.", {
    target: P.target,
  }, [], { lite: true, ro: true }),
  prof("profile_frames", "Sample performance over a duration; returns avg/min/max/p95 FPS and frame time, memory delta, draw calls, and spikes.", {
    duration_ms: s.int("Default 3000."), target: P.target,
  }, [], { ro: true, timeoutMs: 70000 }),

  // ---------------- Debugger (4) ----------------
  dbg("debug_set_breakpoints", "Set the breakpoints of a GDScript file (replaces that file's list; [] clears). Works for games run from the editor, also while running. Returns which lines were verified.", {
    path: s.str('Script, e.g. "res://player.gd".'),
    lines: s.arr("1-based line numbers. [] removes all breakpoints of the file.", { type: "integer" }),
  }, ["path", "lines"], { lite: true }),
  dbg("debug_get_state", "Debugger state: running/paused, why it stopped (breakpoint, step, script error text), the call stack with source lines, and the locals/members of a frame.", {
    frame,
    depth: s.int("How many levels to expand dictionaries/arrays/objects (0-3). Default 1."),
    include_globals: s.bool("Also list globals (autoloads, constants). Default false."),
  }, [], { lite: true, ro: true }),
  dbg("debug_control", "Drive the paused game: continue, next (step over), step_in, step_out, pause, or wait until a breakpoint/error stops it. Steps return the new location.", {
    action: s.enum(["continue", "next", "step_in", "step_out", "pause", "wait"], "What to do."),
    timeout_ms: s.int('Max wait for the game to stop. Default 10000 for "wait", 5000 otherwise.'),
  }, ["action"], { lite: true, timeoutMs: 125000 }),
  dbg("debug_evaluate", "Evaluate a GDScript expression in a paused stack frame (sees its locals and members), e.g. \"velocity.length() > speed\".", {
    expression: s.str("Expression."), frame,
  }, ["expression"], { destructive: true }),
];
