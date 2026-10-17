#!/usr/bin/env bash
# Start the Godot editor on a disposable test project with this addon.
#   bash dev/run_editor.sh        headless editor (default)
#   bash dev/run_editor.sh gui    windowed editor (needs a display; on Linux CI use Xvfb + DISPLAY=:99)
#   bash dev/run_editor.sh stop
set -u
DEV="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(dirname "$DEV")"
GODOT="${GODOT_BIN:-godot}"; PROJ="$DEV/testproj"; LOGS="$DEV/.logs"; mkdir -p "$LOGS"
stop() { [ -f "$LOGS/editor.pid" ] && kill "$(cat "$LOGS/editor.pid")" 2>/dev/null; rm -f "$LOGS/editor.pid"; }
if [ "${1:-}" = "stop" ]; then stop; exit 0; fi
stop; sleep 1
if [ ! -f "$PROJ/project.godot" ]; then
  mkdir -p "$PROJ/scenes" "$PROJ/addons"
  cp "$DEV/template/project.godot" "$PROJ/project.godot"
  cp "$DEV/template/main.tscn" "$PROJ/scenes/main.tscn"
fi
# link (or copy on systems without symlinks) the addon under test
if [ ! -e "$PROJ/addons/godot_mcp" ]; then
  ln -s "$ROOT/addons/godot_mcp" "$PROJ/addons/godot_mcp" 2>/dev/null || cp -r "$ROOT/addons/godot_mcp" "$PROJ/addons/"
fi
ARGS=(--editor --path "$PROJ" res://scenes/main.tscn)
if [ "${1:-}" = "gui" ]; then ARGS=(--rendering-driver opengl3 "${ARGS[@]}"); else ARGS=(--headless "${ARGS[@]}"); fi
"$GODOT" "${ARGS[@]}" > "$LOGS/editor.log" 2>&1 &
echo $! > "$LOGS/editor.pid"
for _ in $(seq 1 90); do grep -q "Listening on ws" "$LOGS/editor.log" 2>/dev/null && break; sleep 1; done
sleep 2
grep -E "Listening on ws|SCRIPT ERROR|Parse Error" "$LOGS/editor.log" | head -20
