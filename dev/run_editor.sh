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
# link the addon under test. On Windows (Git Bash/MSYS) `ln -s` silently copies, so use a directory junction;
# a stale plain copy left by an older run is replaced (never rm -rf a link: it would delete the real addon).
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) WIN=1 ;; *) WIN=0 ;; esac
if [ -e "$PROJ/addons/godot_mcp" ] && [ ! -L "$PROJ/addons/godot_mcp" ] && [ "$WIN" = 1 ]; then
  rm -rf "$PROJ/addons/godot_mcp"
fi
if [ ! -e "$PROJ/addons/godot_mcp" ]; then
  if [ "$WIN" = 1 ]; then
    powershell.exe -NoProfile -Command "New-Item -ItemType Junction -Path '$(cygpath -w "$PROJ/addons/godot_mcp")' -Target '$(cygpath -w "$ROOT/addons/godot_mcp")'" > /dev/null
  else
    ln -s "$ROOT/addons/godot_mcp" "$PROJ/addons/godot_mcp" 2>/dev/null || cp -r "$ROOT/addons/godot_mcp" "$PROJ/addons/"
  fi
fi
ARGS=(--editor --path "$PROJ" res://scenes/main.tscn)
if [ "${1:-}" = "gui" ]; then ARGS=(--rendering-driver opengl3 "${ARGS[@]}"); else ARGS=(--headless "${ARGS[@]}"); fi
"$GODOT" "${ARGS[@]}" > "$LOGS/editor.log" 2>&1 &
echo $! > "$LOGS/editor.pid"
for _ in $(seq 1 90); do grep -q "Listening on ws" "$LOGS/editor.log" 2>/dev/null && break; sleep 1; done
sleep 2
grep -E "Listening on ws|SCRIPT ERROR|Parse Error" "$LOGS/editor.log" | head -20
