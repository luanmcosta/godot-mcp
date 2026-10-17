// Usage: node dev/wsclient.mjs '[["method",{params}], ...]'   (talks to the Godot plugin directly; env T=timeout ms, MAX=chars, PORT)
import { createRequire } from "node:module";
const require = createRequire(new URL("../server/package.json", import.meta.url));
const WebSocket = require("ws");

const calls = JSON.parse(process.argv[2] ?? "[]");
const ws = new WebSocket(`ws://127.0.0.1:${process.env.PORT ?? 6505}`);
let id = 0;
const pending = new Map();
ws.on("message", (d) => {
  const m = JSON.parse(d.toString());
  if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id); }
});
const call = (method, params = {}) => new Promise((res) => { const i = ++id; pending.set(i, res); ws.send(JSON.stringify({ id: i, method, params })); });
ws.on("open", async () => {
  ws.send(JSON.stringify({ type: "hello", role: "mcp" }));
  for (const [m, p] of calls) {
    const r = await Promise.race([call(m, p), new Promise((r) => setTimeout(() => r({ timeout: true }), +(process.env.T ?? 20000)))]);
    let s = JSON.stringify(r.error ? { ERROR: r.error } : r.result ?? r);
    s = s.replace(/"(image_base64|diff_image_base64)":"[^"]{40}[^"]*"/g, '"$1":"<png>"');
    const max = +(process.env.MAX ?? 700);
    console.log(`${r.error ? "✗" : "✓"} ${m}: ${s.length > max ? s.slice(0, max) + "…" : s}`);
  }
  ws.close();
});
ws.on("error", (e) => { console.log("ws error", e.message); process.exit(1); });
