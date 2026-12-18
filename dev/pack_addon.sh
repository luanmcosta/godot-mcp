#!/usr/bin/env bash
# Build the zip uploaded to the Godot Asset Store: only addons/godot_mcp/,
# taken from the last commit (uncommitted changes are NOT included).
#   bash dev/pack_addon.sh            -> dist/godot-mcp-addon-<version>.zip
#   bash dev/pack_addon.sh <out.zip>  -> custom output path
set -euo pipefail
DEV="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(dirname "$DEV")"
cd "$ROOT"
VERSION="$(sed -n 's/^version="\(.*\)"$/\1/p' addons/godot_mcp/plugin.cfg)"
OUT="${1:-$ROOT/dist/godot-mcp-addon-$VERSION.zip}"
mkdir -p "$(dirname "$OUT")"
if ! git diff --quiet HEAD -- addons/godot_mcp; then
  echo "warning: addons/godot_mcp has uncommitted changes; they are not in the zip" >&2
fi
for f in LICENSE README.md plugin.cfg; do
  git cat-file -e "HEAD:addons/godot_mcp/$f" || { echo "missing addons/godot_mcp/$f in HEAD" >&2; exit 1; }
done
git archive --format=zip -o "$OUT" HEAD addons/godot_mcp
echo "$OUT ($(git ls-tree -r --name-only HEAD addons/godot_mcp | wc -l | tr -d ' ') files, version $VERSION)"
