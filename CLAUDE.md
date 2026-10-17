# CLAUDE.md — Godot MCP maintenance guide

MCP server (Node/TypeScript) + Godot 4.4+ editor plugin (GDScript) exposing **163 tools in 23 categories**, plus a runtime autoload that lets tools drive the running game.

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
| `addons/godot_mcp/plugin.gd` | Loads every handler in `HANDLERS`, merges `get_commands()`, starts the server, adds `MCPRuntime` autoload. |
| `addons/godot_mcp/core/mcp_server.gd` | TCP+WebSocket server, request dispatch, **runtime relay** (`runtime_call`). |
| `addons/godot_mcp/core/codec.gd` | Smart type parsing + JSON serialization. **No editor APIs** (also loaded by the game). |
| `addons/godot_mcp/core/utils.gd` | Extends codec: node lookup, UndoRedo helpers, file helpers, layer bits. Editor-only. |
| `addons/godot_mcp/handlers/<category>.gd` | One file per category; implements the tools. |
| `addons/godot_mcp/runtime/mcp_runtime.gd` | Autoload inside the game: input simulation, recording, UI automation, profiling. Its commands have short names (`key`, `click_ui`, `perf`…). |
| `addons/godot_mcp/testing/mcp_test_case.gd` | Base class for `run_tests`. |
| `dev/` | Test harness (see Testing). |

## Adding or changing a tool (checklist)

1. **Definition** — add to the right `server/src/tools/*.ts` with `category(...)`. Name in `snake_case`, params documented. Set `ro: true` if read-only, `destructive: true` if it deletes/overwrites/runs code, `lite: true` only if it belongs in the 76-tool core set, `timeoutMs` if it can take > 30s.
2. **Implementation** — in `addons/godot_mcp/handlers/<category>.gd`: add `"tool_name": tool_name` to `get_commands()` and write `func tool_name(p: Dictionary):` returning a Dictionary (or `err(...)`).
   - Runtime-side behaviour: add a `cmd_*` in `runtime/mcp_runtime.gd`, register it in `_register()`, and forward from the editor handler with `await rt("short_name", p, timeout_ms)`.
3. **Build** — `cd server && npm run build` (regenerates `TOOLS.md` and `presets/`).
4. **Verify names match** — `node dev/check_registry.mjs` (editor must be open). Must print `missing in Godot: []  extra in Godot: []`.
5. **Test** — call it via `node dev/wsclient.mjs '[["tool_name",{...}]]'`, then check `grep "SCRIPT ERROR" dev/.logs/editor.log` is empty.
6. If the count changes, update the numbers in `README.md` (163 / 76 / per-category table) and here.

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
- **Target Godot 4.4.** Anything newer must be guarded: `if EditorInterface.has_method("close_scene"): EditorInterface.call("close_scene")`. Known 4.5-only: `Logger`/`OS.add_logger`, `EditorInterface.close_scene`.
- `AnimationNodeBlendTree.can_connect_node` is **not exposed** to scripts; validate manually.
- State machines/blend trees have no public node list in 4.4 — read property names (`states/<name>/node`, `nodes/<name>/node`) like `_names()` does.
- Every handler/core script needs `@tool` (non-tool scripts become placeholders in the editor and their methods don't run). Same for user test files.
- `core/codec.gd` and `runtime/` must never reference `EditorInterface` or other editor classes: the game process doesn't have them.
- `Expression` can't see singletons/autoloads unless passed as inputs — runtime uses `_expr_env()`.
- The editor redraws on demand: before reading a viewport texture, `queue_redraw()` and wait frames (don't `await frame_post_draw`, it may never fire). Headless has no rendering → return `NO_RENDERING`.
- `pkill -f "<pattern>"` in shell scripts matches the shell itself; use `pkill -x godot` or PID files.
- New `res://` files: call `u.update_file(path)` (or `u.rescan()`) so the editor sees them.
- When moving files/changing references in `.tscn`, also fix `uid="..."` in `[ext_resource]` lines — Godot resolves UIDs before paths (see `_rewrite_refs` in `batch.gd`).

## Testing

Requirements: Node 18+, a Godot 4.4+ binary (set `GODOT_BIN`), the server built.

```bash
cd server && npm install && npm run build && cd ..
export GODOT_BIN=/path/to/godot            # editor binary
bash dev/run_editor.sh                     # creates dev/testproj (symlinks addons), starts headless editor on :6505
node dev/wsclient.mjs '[["get_scene_tree",{}],["add_node",{"type":"Sprite2D","name":"S"}]]'
node dev/check_registry.mjs                # server tool names == Godot commands (163)
node dev/mcp_e2e.mjs                       # real MCP protocol: tools/list, calls, lite mode, not-connected error
bash dev/run_game.sh start                 # run the game headless so runtime_* tools work; `stop` to end
bash dev/run_editor.sh stop
```

- Logs: `dev/.logs/editor.log`, `dev/.logs/game.log`. After any change: `grep -c "SCRIPT ERROR" dev/.logs/*.log` must be 0.
- Headless can't render: screenshots and real mouse hits need a window (on Linux: `Xvfb :99 &` then `DISPLAY=:99 ... --rendering-driver opengl3`, see `dev/run_editor.sh gui`).
- After editing GDScript, restart the editor (`bash dev/run_editor.sh`) — handlers are loaded once in `_enter_tree`.
- `dev/testproj/` is disposable; delete it to reset.

## Release checklist

1. `npm run build` → `npm run count` shows `Categories: 23  Total: 163  Lite: 76` (or the new numbers, documented).
2. `node dev/check_registry.mjs` clean; `node dev/mcp_e2e.mjs` passes; 0 `SCRIPT ERROR`.
3. Bump `version` in `server/package.json`, `addons/godot_mcp/plugin.cfg` and the `version` sent in `connection.ts`/`index.ts`.
4. Zip without `server/node_modules`, `server/dist`, `dev/testproj`, `dev/.logs`.
