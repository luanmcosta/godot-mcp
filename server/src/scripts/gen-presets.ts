// Generates Claude Code permission presets and a tool list into ../presets
import { mkdirSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { ALL_TOOLS } from "../tools/index.js";

const root = join(dirname(fileURLToPath(import.meta.url)), "..", "..", "..");
const out = join(root, "presets");
mkdirSync(out, { recursive: true });

const id = (n: string) => `mcp__godot__${n}`;
const readOnly = ALL_TOOLS.filter((t) => t.readOnly).map((t) => id(t.name));
const nonDestructive = ALL_TOOLS.filter((t) => !t.destructive).map((t) => id(t.name));
const destructive = ALL_TOOLS.filter((t) => t.destructive).map((t) => id(t.name));

const write = (file: string, data: unknown) => writeFileSync(join(out, file), JSON.stringify(data, null, 2) + "\n");

write("claude-settings.readonly.json", { permissions: { allow: readOnly } });
write("claude-settings.standard.json", { permissions: { allow: nonDestructive, ask: destructive } });
write("claude-settings.full.json", { permissions: { allow: ["mcp__godot"] } });

const md = ["# Tool list", "", "| Category | Tool | Lite | Read-only | Destructive | Description |", "|---|---|---|---|---|---|"];
for (const t of ALL_TOOLS) md.push(`| ${t.category} | \`${t.name}\` | ${t.lite ? "✓" : ""} | ${t.readOnly ? "✓" : ""} | ${t.destructive ? "⚠" : ""} | ${t.description.replace(/\|/g, "\\|")} |`);
writeFileSync(join(root, "TOOLS.md"), md.join("\n") + "\n");

console.log(`presets written: ${readOnly.length} read-only, ${nonDestructive.length} non-destructive, ${destructive.length} destructive; TOOLS.md updated`);
