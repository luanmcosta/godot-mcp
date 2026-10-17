# CLAUDE.md — Godot MCP maintenance guide

MCP server (Node/TypeScript) + Godot 4.7+ editor plugin (GDScript) exposing **172 tools in 24 categories** (81 in Lite), plus a runtime autoload that lets tools drive the running game. Running log of fixes/improvements/suggestions: `docs/DEVLOG.md`.

```
AI client ──stdio/MCP──> server/ (Node) ──WebSocket :6505──> addons/godot_mcp/ (editor) ──relay──> runtime/mcp_runtime.gd (game)
```

## Layout (where to change what)

| Path | Role |
|---|---|
| `server/src/tools/{core,runtime,content,workflow}.ts` | Tool **definitions** (name, category, JSON schema, flags). Source of truth for what the AI sees. |
| `server/src/schema.ts` | Schema DSL (`s.str`, `s.val`, `P.node`…) and `ToolDef` (`lite`, `ro`, `destructive`, `timeoutMs`). |
| `server/src/connection.ts` | WebSocket client: reconnect (1s→60s backoff), heartbeat (10s ping, 25s dead), per-call timeout. |
| `server/src/index.ts` | MCP stdio server; maps results (`image_base64` → image content) and errors (`code/message/suggestion/details`). |
| `server/src/scripts/gen-presets.ts` | Generates `presets/*.json` and `TOOLS.md` on `npm run build`. |
| `server/src/scripts/install.ts` | Installer: `node dist/index.js install <project>` (also `npm run setup -- <project>`, or `godot-mcp install` via the bin). Copies the addon, edits `project.godot` line by line, merges client JSON configs/presets. Stdlib only. |
| `addons/godot_mcp/plugin.gd` | Loads every handler in `HANDLERS`, merges `get_commands()`, starts the server, adds `MCPRuntime` autoload. |
| `addons/godot_mcp/core/mcp_server.gd` | TCP+WebSocket server, request dispatch, **runtime relay** (`runtime_call`). |
| `addons/godot_mcp/core/codec.gd` | Smart type parsing + JSON serialization (`json_text()` = wire format). **No editor APIs** (also loaded by the game). |
| `addons/godot_mcp/core/capture.gd` | Off-screen rendering in a temporary SubViewport (camera view, isolated node, bounds). **No editor APIs** (used by `screenshot_camera` on both sides). |
| `addons/godot_mcp/core/dap_client.gd` | Editor-only Node: client of the editor's **Debug Adapter** (TCP 6006). Connects at startup and retries; tracks `paused`/`stop_reason` so `runtime_call` and `play_scene` fail fast while the game sits at a breakpoint. Used by `handlers/debugger.gd`. |
| `addons/godot_mcp/core/utils.gd` | Extends codec: node lookup, UndoRedo helpers, file helpers, layer bits. Editor-only. |
| `addons/godot_mcp/handlers/<category>.gd` | One file per category; implements the tools. |
| `addons/godot_mcp/runtime/mcp_runtime.gd` | Autoload inside the game: input simulation, recording, UI automation, profiling. Its commands have short names (`key`, `click_ui`, `perf`…). |
| `addons/godot_mcp/testing/mcp_test_case.gd` | Base class for `run_tests`. |
| `dev/` | Test harness (see Testing). |

## Adding or changing a tool (checklist)

1. **Definition** — add to the right `server/src/tools/*.ts` with `category(...)`. Name in `snake_case`, params documented. Set `ro: true` if read-only, `destructive: true` if it deletes/overwrites/runs code, `lite: true` only if it belongs in the 81-tool core set, `timeoutMs` if it can take > 30s.
2. **Implementation** — in `addons/godot_mcp/handlers/<category>.gd`: add `"tool_name": tool_name` to `get_commands()` and write `func tool_name(p: Dictionary):` returning a Dictionary (or `err(...)`).
   - Runtime-side behaviour: add a `cmd_*` in `runtime/mcp_runtime.gd`, register it in `_register()`, and forward from the editor handler with `await rt("short_name", p, timeout_ms)`.
3. **Build** — `cd server && npm run build` (regenerates `TOOLS.md` and `presets/`).
4. **Verify names match** — `node dev/check_registry.mjs` (editor must be open). Must print `missing in Godot: []  extra in Godot: []`.
5. **Test** — call it via `node dev/wsclient.mjs '[["tool_name",{...}]]'`, then check `grep "SCRIPT ERROR" dev/.logs/editor.log` is empty.
6. If the count changes, update the numbers in `README.md` (172 / 81 / per-category table, preset counts), `plugin.cfg`, `.claude/commands/test-godot.md` and here.
7. Log what you changed (and any improvement you spotted but didn't do) in `docs/DEVLOG.md`.

## Handler conventions

- Return shape: success → plain Dictionary; failure → `err("What went wrong.", "How to fix it.", details, "CODE")`. Always give a suggestion; the AI relies on it.
- Arguments: `var e = need(p, ["a", "b"]); if e: return e`. Paths: `res_path(p)` (adds `res://`). Nodes: `var n = node(p.node_path, "Class|OtherClass"); if u.is_error(n): return n`.
- Values from the AI: **always** go through `u.parse_value(raw, TYPE_X)` or `u.parse_for_property(obj, prop, raw)` / `u.apply_props(obj, dict, action)` — this is the smart-type-parsing feature.
- Output values: return Variants; the server serializes with `u.to_json` (Vector2 → `"Vector2(1, 2)"`, Node → path, Resource → path/type).
- **Every editor mutation must be undoable.** Use the helpers instead of mutating directly:
  - `u.add_node_undoable(parent, node, action, index)` / `u.remove_node_undoable(node, action)` / `u.reparent_undoable(...)` — they restore `owner` on undo (removing a node clears owners of the whole subtree).
  - `u.set_props_undoable(obj, {prop: parsed}, action)` or `u.apply_props(...)`.
  - Custom: `u.begin("Action"); u.ur().add_do_method(...); u.ur().add_undo_method(...); u.commit()`.
  - Resources edited in place (Animation, AnimationTree root): snapshot pattern — see `commit_anim` in `animation.gd` and `_begin_edit/_commit` in `animation_tree.gd`.
  - A freshly created node can be configured directly (`u.apply_props_direct`) **before** `add_node_undoable`.
- Handlers may `await`; the server awaits every command. Long waits must poll with `await plugin.get_tree().process_frame` — never block the main thread (heartbeat dies after 25s). See `export_project` (`OS.create_process` + polling).

## GDScript gotchas (learned the hard way — keep these)

- **Do not use `:=` in handlers** when the right side comes from `u.*`, `p.*`, untyped arrays or other Variants → "Cannot infer the type" parse error that silently disables the whole handler file. Use `var x = ...`. (`:=` is fine in core/runtime with typed expressions.)
- **Target Godot 4.7** (tested on 4.7.2). Anything newer must be guarded: `if EditorInterface.has_method("x"): EditorInterface.call("x")`. Older code still carries 4.4 fallbacks (`Logger` guard in `log_capture.gd`, `_check_only` in `script.gd`, log-file tail in the runtime); they are harmless, see DEVLOG before removing.
- **Wire format:** always send with `Codec.json_text()`, never `JSON.stringify` directly — Godot leaves control chars (e.g. ANSI `ESC` in 4.5+ log lines) unescaped and Node's `JSON.parse` rejects the whole message.
- `str_to_var("Color(1,0,0)")` returns **null** (only the 4-component form parses); the codec handles 3 components in `_color_ctor`. Test smart parsing with real values, failures can be silent (it used to return black).
- Off-screen rendering (`capture.gd`): set `canvas_transform` only after the SubViewport is in the tree; copies made with `duplicate()` live outside the edited scene, so their `Camera2D/3D` become current (disable them) and Controls get the editor's auto-translation (`auto_translate_mode = DISABLED` on the viewport).
- The 2D/3D editor viewports are collapsed to 2×2 while their main screen is hidden; `capture_editor_image` switches screens temporarily.
- The editor won't open a scene with missing dependencies (GUI shows "Fix Dependencies"); `open_scene` reports `OPEN_FAILED` with the list.
- Godot 4.7 debug adapter quirks: `attach` fails without a running game (not needed: games from play_scene are already debugged); **no `stepOut`** response (emulated with `next` until the stack shrinks); `setVariable` is advertised but **ignored**; `setBreakpoints` needs `source.name` and `source.checksums` or the engine prints "Bug: Dictionary::operator[]". A user `print()` calls the runtime's Logger, so steps land in `res://addons/godot_mcp/` code: `_step` keeps stepping over it.
- While the game is paused in the debugger its main thread is frozen: MCPRuntime can't answer (handled by the `GAME_PAUSED` guard).
- After `fs.scan()` imports are queued a few frames later; wait for several consecutive idle frames (`reload_filesystem`), not the first one.
- `AnimationNodeBlendTree.can_connect_node` is **not exposed** to scripts; validate manually.
- State machines/blend trees have no public node list — read property names (`states/<name>/node`, `nodes/<name>/node`) like `_names()` does.
- Every handler/core script needs `@tool` (non-tool scripts become placeholders in the editor and their methods don't run). Same for user test files.
- `core/codec.gd` and `runtime/` must never reference `EditorInterface` or other editor classes: the game process doesn't have them.
- `Expression` can't see singletons/autoloads unless passed as inputs — runtime uses `_expr_env()`.
- The editor redraws on demand: before reading a viewport texture, `queue_redraw()` and wait frames (don't `await frame_post_draw`, it may never fire). Headless has no rendering → return `NO_RENDERING`.
- `pkill -f "<pattern>"` in shell scripts matches the shell itself; use `pkill -x godot` or PID files.
- New `res://` files: call `u.update_file(path)` (or `u.rescan()`) so the editor sees them.
- When moving files/changing references in `.tscn`, also fix `uid="..."` in `[ext_resource]` lines — Godot resolves UIDs before paths (see `_rewrite_refs` in `batch.gd`).

## Testing

Requirements: Node 18+, a Godot 4.7+ binary (set `GODOT_BIN`), the server built.

Windows (Git Bash): `GODOT_BIN` set as a *system* variable is not seen by sessions opened before it was set — pass it inline (`GODOT_BIN=/c/godot/Godot_v4.7.2-stable_win64.exe bash dev/run_editor.sh`). `run_editor.sh` links the addon with a directory junction (Git Bash `ln -s` silently copies). There is a real display, so `bash dev/run_editor.sh gui` / `bash dev/run_game.sh start gui` work without Xvfb.

```bash
cd server && npm install && npm run build && cd ..
export GODOT_BIN=/path/to/godot            # editor binary
bash dev/run_editor.sh                     # creates dev/testproj (symlinks addons), starts headless editor on :6505
node dev/wsclient.mjs '[["get_scene_tree",{}],["add_node",{"type":"Sprite2D","name":"S"}]]'
node dev/check_registry.mjs                # server tool names == Godot commands (172)
node dev/mcp_e2e.mjs                       # real MCP protocol: tools/list, calls, lite mode, not-connected error
bash dev/run_game.sh start                 # run the game headless so runtime_* tools work; `stop` to end
bash dev/run_editor.sh stop
```

- Logs: `dev/.logs/editor.log`, `dev/.logs/game.log`. After any change: `grep -c "SCRIPT ERROR" dev/.logs/*.log` must be 0.
- Headless can't render: screenshots and real mouse hits need a window (on Linux: `Xvfb :99 &` then `DISPLAY=:99 ... --rendering-driver opengl3`, see `dev/run_editor.sh gui`).
- After editing GDScript, restart the editor (`bash dev/run_editor.sh`) — handlers are loaded once in `_enter_tree`.
- `dev/testproj/` is disposable; delete it to reset.
- Installer: test on a throwaway project (`mkdir /tmp/p && printf 'config_version=5\n' > /tmp/p/project.godot`, then `node server/dist/index.js install /tmp/p ...`). For `--client windsurf|cline` override `HOME`/`USERPROFILE`/`APPDATA` so it doesn't write your real global configs.

## Release checklist

1. `npm run build` → `npm run count` shows `Categories: 24  Total: 172  Lite: 81` (or the new numbers, documented).
2. `node dev/check_registry.mjs` clean; `node dev/mcp_e2e.mjs` passes; 0 `SCRIPT ERROR`.
3. Bump `version` in `server/package.json`, `addons/godot_mcp/plugin.cfg` and the `version` sent in `connection.ts`/`index.ts`.
4. Zip without `server/node_modules`, `server/dist`, `dev/testproj`, `dev/.logs`.
