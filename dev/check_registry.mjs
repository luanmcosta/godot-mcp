// Verifies that every tool defined in server/src/tools exists as a Godot command and vice-versa.
// Needs: server built (npm run build) and the editor running with the plugin.
import { createRequire } from "node:module";
const require = createRequire(new URL("../server/package.json", import.meta.url));
const WebSocket = require("ws");
const { ALL_TOOLS } = await import(new URL("../server/dist/tools/index.js", import.meta.url));
const ws = new WebSocket(`ws://127.0.0.1:${process.env.PORT ?? 6505}`);
ws.on("error", (e) => { console.error("Cannot reach Godot:", e.message); process.exit(2); });
ws.on("open", () => ws.send(JSON.stringify({ id: 1, method: "__list_commands", params: {} })));
ws.on("message", (d) => {
  const m = JSON.parse(d.toString()); if (m.id !== 1) return;
  const g = new Set(m.result.commands), s = new Set(ALL_TOOLS.map((t) => t.name));
  const missing = [...s].filter((n) => !g.has(n)), extra = [...g].filter((n) => !s.has(n));
  console.log(`server tools=${s.size} godot commands=${g.size}  missing in Godot: ${JSON.stringify(missing)}  extra in Godot: ${JSON.stringify(extra)}`);
  ws.close(); process.exit(missing.length || extra.length ? 1 : 0);
});
