import { ToolDef } from "../schema.js";
import { coreTools } from "./core.js";
import { runtimeTools } from "./runtime.js";
import { contentTools } from "./content.js";
import { workflowTools } from "./workflow.js";

export const ALL_TOOLS: ToolDef[] = [...coreTools, ...runtimeTools, ...contentTools, ...workflowTools];

export function selectTools(lite: boolean): ToolDef[] {
  return lite ? ALL_TOOLS.filter((t) => t.lite) : ALL_TOOLS;
}

const seen = new Set<string>();
for (const t of ALL_TOOLS) {
  if (seen.has(t.name)) throw new Error(`Duplicate tool name: ${t.name}`);
  seen.add(t.name);
}
