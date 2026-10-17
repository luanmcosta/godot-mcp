// Full MCP-protocol test (node dev/mcp_e2e.mjs): spawns server/dist over stdio like Claude Code does. Editor must be running.
import { fileURLToPath, pathToFileURL } from "node:url";
import { createRequire } from "node:module";
const require = createRequire(new URL("../server/package.json", import.meta.url));
const { Client } = await import(pathToFileURL(require.resolve("@modelcontextprotocol/sdk/client/index.js")).href);
const { StdioClientTransport } = await import(pathToFileURL(require.resolve("@modelcontextprotocol/sdk/client/stdio.js")).href);
const WebSocket = require("ws");

async function connect(env = {}) {
  const transport = new StdioClientTransport({ command: "node", args: [fileURLToPath(new URL("../server/dist/index.js", import.meta.url))], env: { ...process.env, ...env }, stderr: "pipe" });
  const client = new Client({ name: "e2e", version: "1.0.0" });
  await client.connect(transport);
  return client;
}

// 1) Tool lists
const full = await connect();
const tools = (await full.listTools()).tools;
const lite = await connect({ GODOT_MCP_LITE: "1" });
const liteTools = (await lite.listTools()).tools;
console.log(`tools/list: full=${tools.length} lite=${liteTools.length}`);

// 2) Compare with commands registered in Godot
const godotCmds = await new Promise((res) => {
  const ws = new WebSocket("ws://127.0.0.1:6505");
  ws.on("open", () => ws.send(JSON.stringify({ id: 1, method: "__list_commands", params: {} })));
  ws.on("message", (d) => { const m = JSON.parse(d); if (m.id === 1) { res(m.result.commands); ws.close(); } });
});
const names = new Set(tools.map((t) => t.name));
const g = new Set(godotCmds);
const missingInGodot = [...names].filter((n) => !g.has(n));
const extraInGodot = [...g].filter((n) => !names.has(n));
console.log(`godot commands=${g.size}  missing in Godot: ${JSON.stringify(missingInGodot)}  extra in Godot: ${JSON.stringify(extraInGodot)}`);

// 3) A few real calls through MCP
const show = (r) => r.content.map((c) => (c.type === "text" ? c.text.replace(/\s+/g, " ").slice(0, 220) : `[${c.type} ${c.mimeType}]`)).join(" | ");
for (const [name, args] of [
  ["get_scene_tree", { max_depth: 1 }],
  ["add_node", { type: "Label", name: "Hello", properties: { text: "Hi from MCP", position: "Vector2(20, 300)" } }],
  ["set_node_property", { node_path: "Hello", property: "modulate", value: "#00ff88" }],
  ["set_node_property", { node_path: "Nope", property: "x", value: 1 }],
  ["delete_node", {}],
]) {
  const r = await full.callTool({ name, arguments: args });
  console.log(`${r.isError ? "✗" : "✓"} ${name}: ${show(r)}`);
}
const r = await lite.callTool({ name: "run_qa_scenario", arguments: { steps: [] } });
console.log(`lite non-lite tool -> ${r.isError ? "✗" : "✓"} ${show(r)}`);
await full.close();
await lite.close();

// 4) Not-connected behaviour (wrong port)
const off = await connect({ GODOT_MCP_PORT: "6599" });
const t0 = Date.now();
const r2 = await off.callTool({ name: "get_project_info", arguments: {} });
console.log(`no godot (${Date.now() - t0}ms): ${show(r2)}`);
await off.close();
process.exit(0);
