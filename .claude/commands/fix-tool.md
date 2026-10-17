---
description: Diagnose and fix a failing MCP tool from an error message
argument-hint: <tool_name> <error text or what went wrong>
---
A Godot MCP tool misbehaves: $ARGUMENTS

1. Find the definition (`grep -rn '"<tool_name>"' server/src/tools`) and the handler (`grep -rn '<tool_name>' addons/godot_mcp`).
2. Reproduce with `bash dev/run_editor.sh` + `node dev/wsclient.mjs '[["<tool_name>",{...}]]'`; read `dev/.logs/editor.log` (and `game.log` for runtime tools) for `SCRIPT ERROR` lines with file:line.
3. A `SCRIPT_ERROR` result with empty details means GDScript raised an error inside the handler — the log has the real message.
4. Fix following CLAUDE.md conventions, restart the editor, re-run the reproduction plus `node dev/check_registry.mjs`.
