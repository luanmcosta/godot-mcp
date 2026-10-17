#!/usr/bin/env bash
# Run the test project's main scene (debug build) so runtime_* / simulate_* tools work.
#   bash dev/run_game.sh start [gui]  |  bash dev/run_game.sh stop
set -u
DEV="$(cd "$(dirname "$0")" && pwd)"; GODOT="${GODOT_BIN:-godot}"; LOGS="$DEV/.logs"; mkdir -p "$LOGS"
[ -f "$LOGS/game.pid" ] && kill "$(cat "$LOGS/game.pid")" 2>/dev/null; rm -f "$LOGS/game.pid"
[ "${1:-start}" = "stop" ] && exit 0
MODE=(--headless); [ "${2:-}" = "gui" ] && MODE=(--rendering-driver opengl3)
"$GODOT" "${MODE[@]}" --path "$DEV/testproj" res://scenes/main.tscn > "$LOGS/game.log" 2>&1 &
echo $! > "$LOGS/game.pid"; sleep 4; echo "game started (pid $(cat "$LOGS/game.pid"))"
