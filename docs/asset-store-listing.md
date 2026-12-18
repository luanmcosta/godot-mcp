# Godot Asset Store listing

Text and settings for the listing at https://store.godotengine.org/. Copy each field into the upload form.

## Upload Asset (first screen)

| Field | Value |
|---|---|
| Asset Name | Godot MCP Server |
| Asset URL slug | `godot-mcp-server` |

## Settings tab

**Summary**

> Let AI assistants (Claude Code, Cursor, Windsurf, Cline) build, run, test and debug your Godot 4 game through the Model Context Protocol — 172 tools.

**Description**

> Godot MCP Server connects AI coding assistants to the Godot editor and to the running game through the Model Context Protocol (MCP). The assistant can create scenes and nodes, write and validate scripts, set up animations, physics, tilemaps, shaders and UI themes, then play the game, simulate input, click buttons, take screenshots and check the result — all without leaving the chat.
>
> Highlights:
> - 172 tools in 24 categories: scenes, nodes, scripts, animation and AnimationTree, sprite-sheet animations, 3D, physics, particles, navigation, audio, tilemaps, themes, shaders, resources, refactoring, analysis, testing, profiling and export.
> - Drives the running game: inspect the live scene tree, evaluate expressions, simulate keys, mouse and input actions, click UI by text, record and replay input, wait for conditions.
> - Script debugger: breakpoints, call stack, local variables, expression evaluation and stepping, through the editor's own debug adapter.
> - Every editor change is a normal undo step (Ctrl+Z).
> - Pure GDScript plugin: works with the standard Godot build, no .NET, runs 100% locally, no account or cloud service.
> - Lite mode (81 core tools) for clients with tool limits, and ready-made permission presets for Claude Code.
>
> Important: this asset is the editor plugin. AI assistants connect to it through a small Node.js server (Node 18+) that you get from the GitHub repository. Its installer copies the plugin, enables it and configures your AI client in one command. Step-by-step setup: https://github.com/luanmcosta/godot-mcp#quick-start
>
> Security: the plugin listens on 127.0.0.1 only by default, and the game bridge runs only in debug builds — release exports never open a connection.
>
> Godot MCP Server is an independent project, not affiliated with or endorsed by the Godot Foundation.

| Field | Value |
|---|---|
| Type | Addon |
| Tags | `ai`, `mcp`, `editor`, `tools`, `automation`, `testing`, `debugging`, `productivity` |
| License | MIT |
| Source link | https://github.com/luanmcosta/godot-mcp |
| Issues / support | https://github.com/luanmcosta/godot-mcp/discussions |
| AI disclosure | Yes — the code was written with the help of an AI coding assistant (Claude Code) and reviewed and tested by the author. |

## Media tab

- **Thumbnail (16:9, required):** e.g. 1280×720 — the editor with the AI chat side by side, or the project name over a screenshot. Do not use the Godot logo as the asset's logo (Godot Trademark Policy).
- **Screenshots:** the toolbar showing `MCP: connected`; an assistant creating a scene; the game running with a `runtime_screenshot` result; the debugger stopped at a breakpoint.
- **Video (optional, recommended):** 30–60 s showing a prompt turning into a working scene and the game running.

## Versions tab

| Field | Value |
|---|---|
| File | `dist/godot-mcp-addon-<version>.zip`, built by `bash dev/pack_addon.sh` |
| Version name | same as `version` in `addons/godot_mcp/plugin.cfg` |
| Minimum Godot version | 4.7 |
| Changelog | the matching entry of `docs/DEVLOG.md`, in English |

Changelog for 1.0.0:

> First public release: 172 tools in 24 categories, running-game control through the MCPRuntime autoload, script debugger (breakpoints, stack, variables, stepping), targeted camera/node screenshots, sprite-sheet animations, test runner and QA scenarios, Lite mode and permission presets.

## Before each new version

1. Bump `version` in `addons/godot_mcp/plugin.cfg` (and `server/package.json`).
2. Commit, then run `bash dev/pack_addon.sh`.
3. Upload the zip in the Versions tab with the changelog.
