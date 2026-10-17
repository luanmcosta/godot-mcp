import { ALL_TOOLS } from "../tools/index.js";

const byCat = new Map<string, number>();
for (const t of ALL_TOOLS) byCat.set(t.category, (byCat.get(t.category) ?? 0) + 1);
for (const [c, n] of byCat) console.log(`${c.padEnd(16)} ${n}`);
console.log(`\nCategories: ${byCat.size}  Total: ${ALL_TOOLS.length}  Lite: ${ALL_TOOLS.filter((t) => t.lite).length}`);
