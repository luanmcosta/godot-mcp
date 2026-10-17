---
description: Run the full regression (build, editor, registry check, MCP e2e, runtime smoke test)
---
Run the Godot MCP regression and report a short pass/fail summary:
1. `cd server && npm run build && npm run count` (expect 23 categories / 163 tools / 76 lite unless intentionally changed).
2. `bash dev/run_editor.sh` (needs `GODOT_BIN`); stop if the log shows `SCRIPT ERROR` or `Parse Error` and fix those first.
3. `node dev/check_registry.mjs` and `node dev/mcp_e2e.mjs`.
4. `bash dev/run_game.sh start`, then `node dev/wsclient.mjs` with runtime_status, runtime_get_scene_tree, runtime_find_ui, simulate_key, runtime_evaluate; then `bash dev/run_game.sh stop`.
5. `grep -c "SCRIPT ERROR" dev/.logs/*.log` must be 0.
6. `bash dev/run_editor.sh stop`. Summarize failures with the file and fix suggestion.
