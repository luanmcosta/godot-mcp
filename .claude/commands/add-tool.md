---
description: Add a new MCP tool end-to-end (definition, Godot handler, build, registry check, test)
argument-hint: <tool_name> <category> <what it should do>
---
Add a new Godot MCP tool: $ARGUMENTS

Follow the "Adding or changing a tool" checklist in CLAUDE.md exactly:
1. Add the definition to the right file in `server/src/tools/` (correct category, documented params, `ro`/`destructive`/`lite`/`timeoutMs` flags).
2. Implement it in `addons/godot_mcp/handlers/<category>.gd` (register in `get_commands()`; use `need()`, `node()`, `u.parse_value`/`u.apply_props`, undoable helpers, `err()` with a suggestion). If it must act on the running game, add a `cmd_*` in `runtime/mcp_runtime.gd` and forward with `rt()`.
3. Respect the GDScript gotchas in CLAUDE.md (no `:=` with Variant values in handlers, Godot 4.7 API; anything newer must be guarded).
4. `cd server && npm run build`, restart the editor (`bash dev/run_editor.sh`), run `node dev/check_registry.mjs`, exercise the tool with `node dev/wsclient.mjs`, including one error case, and confirm 0 `SCRIPT ERROR` in `dev/.logs/editor.log`.
5. Update tool counts in README.md / CLAUDE.md if they changed.
