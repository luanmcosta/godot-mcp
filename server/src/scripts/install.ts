// Installs the Godot MCP addon into a Godot project and wires up an MCP client.
//   godot-mcp install <godot-project> [--force] [--lite] [--client claude|cursor|windsurf|cline[,..]] [--preset readonly|standard|full]
// (also: node server/dist/index.js install ..., or npm run setup -- ...). No dependencies beyond Node's stdlib.
import { cpSync, existsSync, mkdirSync, readFileSync, realpathSync, rmSync, statSync, writeFileSync } from "node:fs";
import { homedir, platform } from "node:os";
import { dirname, join, resolve } from "node:path";
import { createInterface } from "node:readline/promises";
import { fileURLToPath } from "node:url";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "..", "..", "..");
const ADDON_SRC = join(ROOT, "addons", "godot_mcp");
const SERVER_ENTRY = join(ROOT, "server", "dist", "index.js");
const PLUGIN_CFG = "res://addons/godot_mcp/plugin.cfg";
const AUTOLOAD_NAME = "MCPRuntime";
const AUTOLOAD_VALUE = '"*res://addons/godot_mcp/runtime/mcp_runtime.gd"';
const CLIENTS = ["claude", "cursor", "windsurf", "cline"] as const;
const PRESETS = ["readonly", "standard", "full"] as const;
type Client = (typeof CLIENTS)[number];

interface Options {
  project: string;
  force: boolean;
  lite: boolean;
  clients: Client[];
  preset?: (typeof PRESETS)[number];
}

class UsageError extends Error {}

const USAGE = `Usage: godot-mcp install <path-to-godot-project> [options]

Options:
  --force                 Overwrite addons/godot_mcp without asking
  --lite                  Expose only the core tools (GODOT_MCP_LITE=1)
  --client <name>[,..]    claude (default) | cursor | windsurf | cline
  --preset <name>         readonly | standard | full  -> merged into .claude/settings.json
  -h, --help              Show this help`;

function parseArgs(argv: string[]): Options {
  const o: Options = { project: "", force: false, lite: false, clients: [] };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    const value = () => {
      const v = a.includes("=") ? a.slice(a.indexOf("=") + 1) : argv[++i];
      if (!v) throw new UsageError(`${a} needs a value.`);
      return v;
    };
    if (a === "--force" || a === "-f") o.force = true;
    else if (a === "--lite") o.lite = true;
    else if (a.startsWith("--client")) {
      for (const c of value().split(",")) {
        if (!CLIENTS.includes(c as Client)) throw new UsageError(`Unknown client '${c}'. Use: ${CLIENTS.join(", ")}.`);
        if (!o.clients.includes(c as Client)) o.clients.push(c as Client);
      }
    } else if (a.startsWith("--preset")) {
      const p = value();
      if (!PRESETS.includes(p as Options["preset"] & string)) throw new UsageError(`Unknown preset '${p}'. Use: ${PRESETS.join(", ")}.`);
      o.preset = p as Options["preset"];
    } else if (a.startsWith("-")) throw new UsageError(`Unknown option ${a}.`);
    else if (!o.project) o.project = a;
    else throw new UsageError(`Unexpected argument '${a}'.`);
  }
  if (!o.project) throw new UsageError("Missing the Godot project path.");
  if (o.clients.length === 0) o.clients = ["claude"];
  return o;
}

// ---------------------------------------------------------------- project.godot

/** Minimal, line-preserving editor for project.godot (ConfigFile/INI). Only touches the keys it sets. */
class ProjectFile {
  lines: string[];
  eol: string;
  constructor(text: string) {
    this.eol = text.includes("\r\n") ? "\r\n" : "\n";
    this.lines = text.split(/\r?\n/);
  }
  toString() {
    return this.lines.join(this.eol);
  }
  private section(name: string): { start: number; end: number } | null {
    const start = this.lines.findIndex((l) => l.trim() === `[${name}]`);
    if (start < 0) return null;
    let end = this.lines.length;
    for (let i = start + 1; i < this.lines.length; i++) {
      if (/^\[[^\]]+\]\s*$/.test(this.lines[i])) { end = i; break; }
    }
    return { start, end };
  }
  /** Returns the current raw value of section/key, or undefined. */
  get(section: string, key: string): string | undefined {
    const s = this.section(section);
    if (!s) return undefined;
    for (let i = s.start + 1; i < s.end; i++) {
      const m = this.lines[i].match(/^([^=;#\s]+)\s*=\s*(.*)$/);
      if (m && m[1] === key) return m[2];
    }
    return undefined;
  }
  set(section: string, key: string, value: string) {
    let s = this.section(section);
    if (!s) {
      while (this.lines.length && this.lines[this.lines.length - 1].trim() === "") this.lines.pop();
      this.lines.push("", `[${section}]`, "", `${key}=${value}`, "");
      return;
    }
    for (let i = s.start + 1; i < s.end; i++) {
      const m = this.lines[i].match(/^([^=;#\s]+)\s*=/);
      if (m && m[1] === key) { this.lines[i] = `${key}=${value}`; return; }
    }
    // Insert after the last non-blank line of the section.
    let at = s.end;
    while (at > s.start + 1 && this.lines[at - 1].trim() === "") at--;
    if (at === s.start + 1) { this.lines.splice(at, 0, "", `${key}=${value}`); return; }
    this.lines.splice(at, 0, `${key}=${value}`);
  }
}

function enablePlugin(pf: ProjectFile): string[] {
  const done: string[] = [];
  const raw = pf.get("editor_plugins", "enabled");
  const list = raw ? [...raw.matchAll(/"([^"]*)"/g)].map((m) => m[1]) : [];
  if (!list.includes(PLUGIN_CFG)) {
    list.push(PLUGIN_CFG);
    pf.set("editor_plugins", "enabled", `PackedStringArray(${list.map((p) => `"${p}"`).join(", ")})`);
    done.push(`enabled the plugin ([editor_plugins] enabled)`);
  } else done.push("plugin already enabled");
  if (pf.get("autoload", AUTOLOAD_NAME) === undefined) {
    pf.set("autoload", AUTOLOAD_NAME, AUTOLOAD_VALUE);
    done.push(`added the ${AUTOLOAD_NAME} autoload`);
  } else done.push(`${AUTOLOAD_NAME} autoload already present`);
  return done;
}

// ---------------------------------------------------------------- JSON configs

function readJson(file: string): Record<string, any> {
  if (!existsSync(file)) return {};
  const text = readFileSync(file, "utf8").replace(/^﻿/, "");
  if (text.trim() === "") return {};
  try {
    const v = JSON.parse(text);
    if (v && typeof v === "object" && !Array.isArray(v)) return v;
  } catch { /* fall through */ }
  throw new Error(`${file} is not a valid JSON object; fix or remove it and run again (it was not modified).`);
}

function writeJson(file: string, data: unknown) {
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, JSON.stringify(data, null, 2) + "\n");
}

function vscodeUserDir(): string {
  const home = homedir();
  if (platform() === "win32") return join(process.env.APPDATA ?? join(home, "AppData", "Roaming"), "Code", "User");
  if (platform() === "darwin") return join(home, "Library", "Application Support", "Code", "User");
  return join(process.env.XDG_CONFIG_HOME ?? join(home, ".config"), "Code", "User");
}

/** Where each client reads MCP servers from. Claude Code and Cursor are per project; Windsurf and Cline are global. */
function clientConfigPath(client: Client, project: string): string {
  switch (client) {
    case "claude": return join(project, ".mcp.json");
    case "cursor": return join(project, ".cursor", "mcp.json");
    case "windsurf": return join(homedir(), ".codeium", "windsurf", "mcp_config.json");
    case "cline": return join(vscodeUserDir(), "globalStorage", "saoudrizwan.claude-dev", "settings", "cline_mcp_settings.json");
  }
}

function serverEntry(client: Client, lite: boolean): Record<string, unknown> {
  const e: Record<string, unknown> = { command: "node", args: [SERVER_ENTRY] };
  if (lite) e.env = { GODOT_MCP_LITE: "1" };
  if (client === "cline") Object.assign(e, { disabled: false, autoApprove: [] });
  return e;
}

function writeClientConfig(client: Client, project: string, lite: boolean): string {
  const file = clientConfigPath(client, project);
  const cfg = readJson(file);
  const existed = !!cfg.mcpServers?.godot;
  cfg.mcpServers = { ...(cfg.mcpServers ?? {}), godot: { ...(cfg.mcpServers?.godot ?? {}), ...serverEntry(client, lite) } };
  if (!lite && cfg.mcpServers.godot.env) {
    delete cfg.mcpServers.godot.env.GODOT_MCP_LITE;
    if (Object.keys(cfg.mcpServers.godot.env).length === 0) delete cfg.mcpServers.godot.env;
  }
  writeJson(file, cfg);
  return `${existed ? "updated" : "added"} the "godot" server in ${file}`;
}

function mergePreset(preset: string, project: string): string {
  const src = join(ROOT, "presets", `claude-settings.${preset}.json`);
  if (!existsSync(src)) throw new Error(`Preset file not found: ${src} (run npm run build in server/).`);
  const p = readJson(src).permissions ?? {};
  const file = join(project, ".claude", "settings.json");
  const cfg = readJson(file);
  const perms = (cfg.permissions ??= {});
  let added = 0;
  for (const key of ["allow", "ask", "deny"]) {
    if (!Array.isArray(p[key])) continue;
    const cur: string[] = Array.isArray(perms[key]) ? perms[key] : [];
    for (const rule of p[key]) if (!cur.includes(rule)) { cur.push(rule); added++; }
    perms[key] = cur;
  }
  writeJson(file, cfg);
  return `merged the "${preset}" permission preset into ${file} (${added} new rules)`;
}

// ---------------------------------------------------------------- addon copy

function samePath(a: string, b: string): boolean {
  try { return realpathSync(a).toLowerCase() === realpathSync(b).toLowerCase(); } catch { return false; }
}

async function confirm(question: string): Promise<boolean> {
  if (!process.stdin.isTTY) return false;
  const rl = createInterface({ input: process.stdin, output: process.stdout });
  const answer = await rl.question(`${question} [y/N] `);
  rl.close();
  return /^(y|yes|s|sim)$/i.test(answer.trim());
}

async function copyAddon(project: string, force: boolean): Promise<string> {
  const dest = join(project, "addons", "godot_mcp");
  if (samePath(dest, ADDON_SRC)) return `addons/godot_mcp already links to ${ADDON_SRC} (left as is)`;
  if (existsSync(dest)) {
    if (!force && !(await confirm(`${dest} already exists. Overwrite it?`))) {
      throw new Error(`${dest} already exists. Re-run with --force to overwrite it${process.stdin.isTTY ? "" : " (no terminal to ask)"}.`);
    }
    rmSync(dest, { recursive: true, force: true });
  }
  mkdirSync(dirname(dest), { recursive: true });
  cpSync(ADDON_SRC, dest, { recursive: true });
  return `copied the addon to ${dest}`;
}

// ---------------------------------------------------------------- main

export async function runInstall(argv: string[]): Promise<number> {
  let o: Options;
  try {
    if (argv.includes("-h") || argv.includes("--help")) { console.log(USAGE); return 0; }
    o = parseArgs(argv);
  } catch (e) {
    console.error(`Error: ${(e as Error).message}\n\n${USAGE}`);
    return 2;
  }
  const project = resolve(o.project);
  const projectFile = join(project, "project.godot");
  try {
    if (!existsSync(project) || !statSync(project).isDirectory()) throw new Error(`Folder not found: ${project}`);
    if (!existsSync(projectFile)) throw new Error(`${project} is not a Godot project (no project.godot). Pass the folder that contains project.godot.`);
    if (!existsSync(ADDON_SRC)) throw new Error(`Addon source not found at ${ADDON_SRC}.`);
    // Fail before touching anything if a config we must merge into is not valid JSON.
    for (const c of o.clients) readJson(clientConfigPath(c, project));
    if (o.preset) readJson(join(project, ".claude", "settings.json"));

    const done: string[] = [];
    done.push(await copyAddon(project, o.force));

    const pf = new ProjectFile(readFileSync(projectFile, "utf8"));
    const before = pf.toString();
    done.push(...enablePlugin(pf));
    if (pf.toString() !== before) writeFileSync(projectFile, pf.toString());

    for (const c of o.clients) done.push(writeClientConfig(c, project, o.lite));
    if (o.preset) done.push(mergePreset(o.preset, project));

    console.log(`\nGodot MCP installed into ${project}\n`);
    for (const d of done) console.log(`  ✓ ${d}`);
    if (!existsSync(SERVER_ENTRY)) console.log(`\n  ! ${SERVER_ENTRY} does not exist yet: run "npm install && npm run build" in ${join(ROOT, "server")}.`);
    console.log(`\nNext steps:
  1. Open the project in Godot 4.7+ (or restart the editor if it is open). The toolbar should show "MCP: waiting".
  2. ${restartHint(o.clients)}
  3. Ask the assistant e.g. "get the project info" to check the connection.
  The config points to ${SERVER_ENTRY}: keep this folder where it is (re-run the installer if you move it).`);
    if (!o.lite && o.clients.some((c) => c === "cursor" || c === "windsurf")) {
      console.log(`  Tip: Cursor/Windsurf limit the number of tools; re-run with --lite if tools go missing.`);
    }
    return 0;
  } catch (e) {
    console.error(`Error: ${(e as Error).message}`);
    return 1;
  }
}

function restartHint(clients: Client[]): string {
  const names: Record<Client, string> = { claude: "Claude Code (run it from the project folder; approve the server when asked)", cursor: "Cursor", windsurf: "Windsurf", cline: "VS Code (Cline)" };
  return `Restart ${clients.map((c) => names[c]).join(", ")} so it loads the "godot" MCP server.`;
}

// Run directly: node dist/scripts/install.js <project> ...
if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  process.exit(await runInstall(process.argv.slice(2)));
}
