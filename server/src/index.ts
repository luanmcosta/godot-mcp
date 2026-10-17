#!/usr/bin/env node
import { Server } from "@modelcontextprotocol/sdk/server/index.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import { CallToolRequestSchema, ListToolsRequestSchema } from "@modelcontextprotocol/sdk/types.js";
import { GodotCallError, GodotConnection } from "./connection.js";
import { ALL_TOOLS, selectTools } from "./tools/index.js";

// `godot-mcp install <project>`: run the installer instead of the MCP server.
if (process.argv[2] === "install") {
  const { runInstall } = await import("./scripts/install.js");
  process.exit(await runInstall(process.argv.slice(3)));
}

const PORT = Number(process.env.GODOT_MCP_PORT ?? 6505);
const HOST = process.env.GODOT_MCP_HOST ?? "127.0.0.1";
const LITE = ["1", "true", "yes"].includes(String(process.env.GODOT_MCP_LITE ?? "").toLowerCase()) || process.argv.includes("--lite");

const tools = selectTools(LITE);
const byName = new Map(tools.map((t) => [t.name, t]));
const godot = new GodotConnection(`ws://${HOST}:${PORT}`);

const server = new Server(
  { name: "godot-mcp", version: "1.0.0" },
  {
    capabilities: { tools: {} },
    instructions:
      "Tools drive a live Godot 4 editor. Node paths are relative to the edited scene root ('.' = root). " +
      "Values are smart-parsed: \"Vector2(100,200)\", \"#ff0000\", [x,y], \"res://...\". Editor mutations are undoable (Ctrl+Z). " +
      "Runtime_* and simulate_* tools need the game running (play_scene). Save with save_scene.",
  },
);

server.setRequestHandler(ListToolsRequestSchema, async () => ({
  tools: tools.map((t) => ({
    name: t.name,
    description: `[${t.category}] ${t.description}`,
    inputSchema: { type: "object" as const, properties: t.props, required: t.required },
    annotations: { readOnlyHint: t.readOnly, destructiveHint: t.destructive, openWorldHint: false },
  })),
}));

type Content = { type: "text"; text: string } | { type: "image"; data: string; mimeType: string };

function toContent(result: unknown): Content[] {
  const content: Content[] = [];
  if (result && typeof result === "object" && !Array.isArray(result)) {
    const r = { ...(result as Record<string, unknown>) };
    for (const key of ["image_base64", "diff_image_base64", "baseline_image_base64"]) {
      if (typeof r[key] === "string") {
        content.push({ type: "image", data: r[key] as string, mimeType: "image/png" });
        delete r[key];
      }
    }
    content.unshift({ type: "text", text: JSON.stringify(r, null, 2) });
    return content;
  }
  return [{ type: "text", text: typeof result === "string" ? result : JSON.stringify(result, null, 2) }];
}

server.setRequestHandler(CallToolRequestSchema, async (req) => {
  const name = req.params.name;
  const def = byName.get(name);
  if (!def) {
    return { isError: true, content: [{ type: "text", text: `Unknown tool '${name}'.${LITE ? ` (Lite mode is on: set GODOT_MCP_LITE=0 for all ${ALL_TOOLS.length} tools.)` : ""}` }] };
  }
  const args = (req.params.arguments ?? {}) as Record<string, unknown>;
  const missing = def.required.filter((k) => args[k] === undefined || args[k] === null);
  if (missing.length) {
    return { isError: true, content: [{ type: "text", text: `Missing required argument(s): ${missing.join(", ")}.` }] };
  }
  try {
    const result = await godot.call(name, args, def.timeoutMs ?? 30000);
    return { content: toContent(result) };
  } catch (e) {
    const info = e instanceof GodotCallError ? e.info : { code: "INTERNAL", message: String((e as Error)?.message ?? e) };
    const lines = [`Error [${info.code}]: ${info.message}`];
    if ((info as any).suggestion) lines.push(`Suggestion: ${(info as any).suggestion}`);
    if ((info as any).details !== undefined && (info as any).details !== null) lines.push(`Details: ${JSON.stringify((info as any).details, null, 2)}`);
    return { isError: true, content: [{ type: "text", text: lines.join("\n") }] };
  }
});

godot.start();
await server.connect(new StdioServerTransport());
console.error(`[godot-mcp] MCP server ready: ${tools.length} tools${LITE ? " (lite)" : ""}, Godot at ws://${HOST}:${PORT}`);

const shutdown = () => {
  godot.stop();
  process.exit(0);
};
process.on("SIGINT", shutdown);
process.on("SIGTERM", shutdown);
