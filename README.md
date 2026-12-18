# Godot MCP Server — 172 tools that let AI assistants build, run and debug Godot 4 games

[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)
![Godot 4.7+](https://img.shields.io/badge/Godot-4.7%2B-478cbf)
![Node.js 18+](https://img.shields.io/badge/Node.js-18%2B-339933)
![MCP](https://img.shields.io/badge/MCP-server-blueviolet)
![No .NET required](https://img.shields.io/badge/.NET-not%20required-lightgrey)

> An independent, community-made project. Not affiliated with or endorsed by the Godot Foundation (see [Trademark](#trademark)).

Connect AI assistants (Claude Code, Cursor, Windsurf, Cline) directly to your **Godot 4** editor — and to the **running game** — via the Model Context Protocol.

```
AI Assistant <──MCP (stdio)──> Node.js Server <──WebSocket :6505──> Godot Editor Plugin <──> Running game (MCPRuntime autoload)
```

Pure GDScript plugin: works with the **standard Godot build** (no .NET required), runs 100% locally, no account or cloud.

## Highlights

- **172 tools in 24 categories** — scenes, nodes, scripts, animation & AnimationTree, sprite-sheet animations, script debugger, 3D, physics, particles, navigation, audio, tilemaps, themes, shaders, resources, refactoring, analysis, testing/QA, profiling, export.
- **Drives the running game** — inspect the live tree, set properties, evaluate expressions, simulate keys/mouse/actions, click UI by text, type into fields, record & replay input, wait for conditions, screenshots (whole game or a specific camera), FPS/memory profiling.
- **UndoRedo integration** — every editor mutation is a normal undo step (Ctrl+Z / Ctrl+Shift+Z), including deletes and reparents (owners restored correctly).
- **Smart type parsing** — `"Vector2(100, 200)"`, `"100, 200"`, `[100, 200]`, `{"x":100,"y":200}`, `"#ff0000"`, `"red"`, `"Color(1,0,0)"`, `"res://icon.svg"`, `"BoxShape3D"`, `{"type":"BoxShape3D","size":"Vector3(1,2,1)"}`, enum names like `"floating"` — converted using the target property's real type.
- **Structured errors with hints** — e.g. `Node not found: 'Plyer'` → *Similar nodes: Player, Player/Sprite2D…*; unknown property → closest matches; unknown signal → available signals.
- **Auto-reconnect** — exponential backoff 1 s → 60 s; restart Godot any time, the next call reconnects transparently.
- **Heartbeat** — 10 s ping/pong; dead connections are recycled automatically.
- **Lite mode** — 81 core tools for clients with tool limits (Cursor, Windsurf).
- **Permission presets** — ready-made Claude Code settings (read-only / standard / full).
- **Script debugger** — breakpoints, call stack with source lines, locals/members, expression evaluation and stepping (over/in/out) in the running game, through the editor's own debug adapter. Runtime script errors stop the game and the AI gets the exact message and line.
- **Targeted screenshots** — render what any Camera2D/Camera3D sees (editor or running game), or a single node in isolation, auto-framed, on a transparent or colored background.
- **2D & 3D** workflows, TileMapLayer **and** legacy TileMap, GPU particles presets, shader templates.

## Requirements

- Godot **4.7+** (developed and tested on 4.7.2; older 4.x versions may work but are not tested)
- Node.js **18+**
- An MCP client: Claude Code, Cursor, Windsurf, VS Code + Cline, Claude Desktop…

## Quick start

### Option A — installer (recommended)

```bash
git clone https://github.com/luanmcosta/godot-mcp.git
cd godot-mcp/server
npm install
npm run build
node dist/index.js install /path/to/your/godot-project
```

The installer:

- checks that the folder contains `project.godot`;
- copies `addons/godot_mcp/` into the project (asks before overwriting; `--force` skips the question);
- enables the plugin and adds the `MCPRuntime` autoload in `project.godot`, without duplicating entries or touching the rest of the file;
- creates or merges `.mcp.json` in the project with the absolute path to `server/dist/index.js` (works on Windows, macOS and Linux);
- prints a summary and the next steps.

Options (combine freely):

| Flag | Effect |
|---|---|
| `--force` | Overwrite an existing `addons/godot_mcp` without asking |
| `--lite` | Add `GODOT_MCP_LITE=1` (81 core tools) to the server config |
| `--client claude\|cursor\|windsurf\|cline` | Which client config to write; comma-separate for several. `claude` → `<project>/.mcp.json` (default), `cursor` → `<project>/.cursor/mcp.json`, `windsurf` → `~/.codeium/windsurf/mcp_config.json`, `cline` → VS Code's `cline_mcp_settings.json` |
| `--preset readonly\|standard\|full` | Merge a Claude Code permission preset into `<project>/.claude/settings.json` |

Other ways to run it: `npm run setup -- <project> [flags]` from `server/`, or `godot-mcp install <project>` after `npm link` in `server/`. Existing configs are merged (other MCP servers and permissions are kept); an invalid JSON config stops the installer before anything is changed. Re-run it after moving the `godot-mcp` folder.

Then open the project in Godot (the toolbar shows `MCP: waiting`) and restart your AI client.

### Option B — manual

1. **Copy the plugin** — copy `addons/godot_mcp/` into your project's `addons/` folder.
2. **Enable it** — *Project → Project Settings → Plugins → Godot MCP → Enable*. The toolbar shows `MCP: waiting`. Enabling also registers the `MCPRuntime` autoload used by the runtime tools.
3. **Build the server**
   ```bash
   cd server
   npm install
   npm run build
   ```
4. **Configure your AI client** (use the absolute path to `server/dist/index.js`):

   **Claude Code** — `.mcp.json` in your project root (or `claude mcp add godot -- node /abs/path/server/dist/index.js`):
   ```json
   {
     "mcpServers": {
       "godot": {
         "command": "node",
         "args": ["/abs/path/to/godot-mcp/server/dist/index.js"]
       }
     }
   }
   ```

   **Cursor** (`.cursor/mcp.json`) / **Windsurf** (`~/.codeium/windsurf/mcp_config.json`) — same shape, with Lite mode:
   ```json
   {
     "mcpServers": {
       "godot": {
         "command": "node",
         "args": ["/abs/path/to/godot-mcp/server/dist/index.js"],
         "env": { "GODOT_MCP_LITE": "1" }
       }
     }
   }
   ```

   **VS Code + Cline** — *Cline → MCP Servers → Configure* and paste the same block.

   On Windows use `"C:\\path\\to\\godot-mcp\\server\\dist\\index.js"` (or forward slashes).

5. Open your project in Godot, then ask the assistant something like *"Create a CharacterBody2D player with a sprite and a capsule collision, add WASD input actions, run the game and check it moves right when D is held."*

Ready-made client configs are in [`config/`](config/).

## Configuration

| Where | Setting | Default | Meaning |
|---|---|---|---|
| Server env | `GODOT_MCP_PORT` | `6505` | Must match the plugin port |
| Server env | `GODOT_MCP_HOST` | `127.0.0.1` | Editor host |
| Server env | `GODOT_MCP_LITE` | off | `1` = expose only the 81 core tools (also `--lite`) |
| Project Settings | `godot_mcp/port` | `6505` | Plugin listening port |
| Project Settings | `godot_mcp/runtime_bridge_enabled` | `true` | Let debug runs of the game connect back to the editor |
| Project Settings | `godot_mcp/allow_remote_connections` | `false` | Listen on all interfaces instead of localhost only |

The runtime bridge only runs in **debug builds** (running from the editor). Release exports never open a connection.

## Permission presets (Claude Code)

`npm run build` generates `presets/`:

- `claude-settings.readonly.json` — auto-approve the 61 read-only tools.
- `claude-settings.standard.json` — auto-approve everything except the 14 destructive tools (delete scene/node/resource, batch edits, file moves, code execution/evaluation…), which still ask.
- `claude-settings.full.json` — approve all `mcp__godot` tools.

Merge the one you want into `.claude/settings.json` (project) or `~/.claude/settings.json` (user).

## Tool categories

| Category | # | Examples |
|---|---|---|
| Project | 7 | `get_project_info`, `search_files`, `set_project_setting`, `uid_to_path` |
| Scene | 9 | `get_scene_tree`, `create_scene`, `play_scene`, `instance_scene` |
| Node | 14 | `add_node`, `move_node`, `set_node_properties`, `connect_signal` (creates the handler stub) |
| Script | 8 | `create_script`, `edit_script` (search/replace, line ranges), `validate_script` (with line numbers) |
| Editor | 11 | `editor_screenshot`, `screenshot_camera`, `screenshot_node`, `get_editor_errors`, `execute_editor_script` |
| Input | 7 | `simulate_key`, `simulate_action`, `simulate_input_sequence`, `set_input_action` |
| Runtime | 19 | `runtime_get_node`, `runtime_evaluate`, `runtime_click_ui`, `runtime_start_recording`, `runtime_wait_for` |
| Animation | 7 | `create_animation`, `insert_keyframe` (easing names or curves), `add_sprite_animation` (sprite sheets → SpriteFrames) |
| AnimationTree | 8 | `add_state`, `add_transition` (conditions/expressions/xfade), `add_blend_node`, `set_tree_parameter` |
| 3D Scene | 6 | `add_mesh_instance` (+ auto collision), `setup_camera_3d` (look_at), `setup_environment`, `gridmap_set_cells` |
| Physics | 6 | `add_physics_body`, `add_collision_shape`, `set_collision_layers` (by name), `physics_raycast` |
| Particle | 5 | `apply_particle_preset` (fire, smoke, sparks, explosion, rain, snow, magic, dust, confetti, bubbles) |
| Navigation | 6 | `add_navigation_region`, `add_navigation_agent`, `bake_navigation` |
| Audio | 6 | `add_audio_player`, `add_audio_bus`, `add_audio_effect` (saves the bus layout) |
| TileMap | 6 | `set_tile_cell`, `fill_tile_rect` (border / terrain), `get_tileset_info` |
| Theme/UI | 6 | `create_theme`, `set_theme_stylebox` (StyleBoxFlat), control overrides |
| Shader | 6 | `create_shader` (templates: dissolve, outline, flash, wave, toon, hologram, water), `set_shader_parameter` |
| Resource | 8 | `create_resource`, `edit_resource`, `add_autoload`, `delete_resource` (checks references), `reimport_files` |
| Batch/Refactor | 8 | `batch_set_property` (across scenes), `move_file` (updates refs + UIDs), `change_node_type` |
| Analysis | 4 | `analyze_scene_complexity`, `analyze_signal_flow`, `find_unused_resources` |
| Testing/QA | 6 | `run_tests`, `run_qa_scenario`, `compare_screenshot` (visual regression with diff image) |
| Profiling | 2 | `get_performance_monitors`, `profile_frames` (avg/min/p95, spikes) |
| Export | 3 | `list_export_presets`, `export_project` (non-blocking), `get_export_templates_info` |
| Debugger | 4 | `debug_set_breakpoints`, `debug_get_state` (stack + variables + error text), `debug_control` (continue/next/step_in/step_out/pause/wait), `debug_evaluate` |

Full list with descriptions and flags: [`TOOLS.md`](TOOLS.md).

## Runtime tools (driving the running game)

`play_scene` launches the game; the `MCPRuntime` autoload connects back to the editor and every `runtime_*` / `simulate_*` call is relayed to the game process.

```text
play_scene {"mode":"main"}
runtime_find_ui {"type":"Button"}
runtime_click_ui {"text":"Start"}
simulate_input_sequence {"steps":[
  {"type":"action","action_name":"move_right","mode":"press"},
  {"type":"wait","ms":1000},
  {"type":"action","action_name":"move_right","mode":"release"}]}
runtime_wait_for {"expression":"get_node('Player').position.x > 200","timeout_ms":3000}
runtime_screenshot {}
```

Recordings are saved to `res://.godot_mcp/recordings/<name>.json` (a hidden folder Godot doesn't import).

## Writing tests for `run_tests`

```gdscript
# res://tests/test_player.gd
@tool
extends "res://addons/godot_mcp/testing/mcp_test_case.gd"

func test_default_speed():
	var p = preload("res://scripts/player.gd").new()
	assert_eq(p.speed, 200.0)
	p.free()

func test_scene_has_player():
	assert_not_null(editor_root.get_node_or_null("Player"))
```

Helpers: `assert_true/false`, `assert_eq/ne`, `assert_almost`, `assert_null/not_null`, `assert_has`, `fail`. Hooks: `before_all`, `after_all`, `before_each`, `after_each`. Tests can `await`. Test files must start with `@tool` (they run inside the editor). For end-to-end checks against the running game use `run_qa_scenario`.

## Security

- The plugin listens on **127.0.0.1** only, unless you enable `godot_mcp/allow_remote_connections`.
- `execute_editor_script`, `runtime_evaluate` and `debug_evaluate` run arbitrary code — they're marked destructive so the standard preset asks before running them.
- The runtime bridge is disabled in release exports.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `NOT_CONNECTED` | Godot isn't open, the plugin is disabled, or ports differ. The toolbar label should read `MCP: waiting/connected`. |
| `MCP: port 6505 busy` | Another editor instance holds the port. Change `godot_mcp/port` and `GODOT_MCP_PORT`. |
| `GAME_PAUSED` | The game is stopped at a breakpoint or script error. `debug_get_state` shows where and why; `debug_control {"action":"continue"}` resumes. |
| `DEBUGGER_UNAVAILABLE` | The editor's debug adapter isn't reachable: check *Editor Settings → Network → Debug Adapter → Remote Port* (default 6006); the plugin retries every 5 s. |
| `GAME_NOT_RUNNING` | Call `play_scene` first. If the game runs but never connects, check the `MCPRuntime` autoload exists (disable/enable the plugin re-adds it). |
| Runtime clicks report `signal_fallback` | Something covers the control or its `mouse_filter` blocks clicks; the tool still emitted `pressed`. |
| `get_editor_errors` is empty | Editor-side log capture uses the `Logger` API (Godot 4.5+); on older versions only game logs and validation errors are captured. |
| Unknown tool in Cursor/Windsurf | Lite mode hides non-core tools; unset `GODOT_MCP_LITE` if your client allows more tools. |

## Project layout

```
addons/godot_mcp/
  plugin.cfg, plugin.gd          editor plugin entry (starts server, registers handlers + autoload)
  core/mcp_server.gd             WebSocket server, request routing, runtime relay
  core/codec.gd                  smart type parsing + JSON serialization (shared with the game)
  core/utils.gd                  node lookup, UndoRedo helpers, files
  core/log_capture.gd            log ring buffer (Logger API)
  core/capture.gd                off-screen camera/node rendering (shared with the game)
  core/dap_client.gd             client of the editor's Debug Adapter (debugger tools)
  handlers/*.gd                  one file per tool category (24)
  runtime/mcp_runtime.gd         autoload inside the running game
  testing/mcp_test_case.gd       base class for run_tests
server/
  src/index.ts                   MCP server (stdio)
  src/connection.ts              WebSocket client: reconnect, heartbeat, timeouts
  src/tools/*.ts                 172 tool definitions (JSON Schema)
  src/scripts/install.ts         installer (godot-mcp install <project>)
presets/                         generated Claude Code permission presets
config/                          example client configs
```

## Contributing

Issues and pull requests are welcome. To add or change a tool, follow the checklist in [`CLAUDE.md`](CLAUDE.md) (tool definition in `server/src/tools/`, handler in `addons/godot_mcp/handlers/`, then `npm run build` and `node dev/check_registry.mjs`). Changes are logged in [`docs/DEVLOG.md`](docs/DEVLOG.md).

If this project saves you time, a ⭐ on the repository helps other Godot developers find it.

## License

[MIT](LICENSE) © 2026 Luan Mineu Costa and godot-mcp contributors.

## Trademark

Godot MCP Server is not affiliated with or endorsed by the Godot Foundation. The "Godot" name is used under the [Godot Trademark Policy](https://godot.foundation/policies-and-procedures/trademark-policy), only to describe that this tool is made for the Godot Engine. This project does not use the Godot logo.
