# Godot MCP Server — editor plugin

This folder is the **Godot side** of Godot MCP Server: an editor plugin that lets AI assistants (Claude Code, Cursor, Windsurf, Cline) build, run, test and debug your game through the Model Context Protocol — 172 tools in 24 categories.

## Important: the plugin needs the MCP server

AI assistants talk to a small **Node.js server** (Node 18+), and the server talks to this plugin over WebSocket (`127.0.0.1:6505`). The server is not part of this folder. Get it from the repository:

```bash
git clone https://github.com/luanmcosta/godot-mcp.git
cd godot-mcp/server
npm install
npm run build
node dist/index.js install /path/to/your/godot-project
```

The installer also configures your AI client. Then open the project in Godot: the toolbar shows `MCP: waiting`, and `MCP: connected` once the assistant connects.

## Enable the plugin

*Project → Project Settings → Plugins → Godot MCP → Enable.* Enabling also registers the `MCPRuntime` autoload, used to drive the running game (debug builds only; release exports never open a connection).

## More

- Full documentation, configuration and troubleshooting: https://github.com/luanmcosta/godot-mcp
- Tool list: https://github.com/luanmcosta/godot-mcp/blob/main/TOOLS.md
- Questions: https://github.com/luanmcosta/godot-mcp/discussions

Requires Godot 4.7+. MIT License (see `LICENSE`). Not affiliated with or endorsed by the Godot Foundation.
