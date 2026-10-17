// Tiny JSON-Schema DSL so the ~170 tool definitions stay readable.

export type Prop = Record<string, unknown>;

export const s = {
  str: (description: string, extra: Prop = {}): Prop => ({ type: "string", description, ...extra }),
  num: (description: string, extra: Prop = {}): Prop => ({ type: "number", description, ...extra }),
  int: (description: string, extra: Prop = {}): Prop => ({ type: "integer", description, ...extra }),
  bool: (description: string, extra: Prop = {}): Prop => ({ type: "boolean", description, ...extra }),
  /** Any JSON value. Godot applies smart type parsing ("Vector2(1,2)", "#ff0000", [1,2], {x,y}, "res://..."). */
  val: (description: string): Prop => ({
    description: `${description} Smart-parsed: "Vector2(100, 200)", "#ff0000", "Color(1,0,0)", [x,y], {"x":..}, "res://path", class names for resources.`,
  }),
  enum: (values: string[], description: string, extra: Prop = {}): Prop => ({ type: "string", enum: values, description, ...extra }),
  arr: (description: string, items: Prop = {}, extra: Prop = {}): Prop => ({ type: "array", description, items, ...extra }),
  obj: (description: string, extra: Prop = {}): Prop => ({ type: "object", description, additionalProperties: true, ...extra }),
};

// Frequently reused parameters
export const P = {
  node: s.str('Node path relative to the edited scene root (e.g. "Player/Sprite2D"). Use "." for the root.'),
  parent: s.str('Parent node path relative to scene root. Default ".".'),
  resPath: s.str('Project path, e.g. "res://scenes/main.tscn".'),
  name: s.str("Node name."),
  target: s.enum(["auto", "editor", "runtime"], 'Where to act: "runtime" = running game, "editor" = edited scene, "auto" = runtime if the game is running.'),
};

export interface ToolDef {
  name: string;
  category: string;
  description: string;
  props: Record<string, Prop>;
  required: string[];
  lite: boolean;
  readOnly: boolean;
  destructive: boolean;
  timeoutMs?: number;
}

export interface ToolOpts {
  lite?: boolean;
  ro?: boolean; // read only
  destructive?: boolean;
  timeoutMs?: number;
}

export function category(cat: string) {
  return (name: string, description: string, props: Record<string, Prop> = {}, required: string[] = [], o: ToolOpts = {}): ToolDef => ({
    name,
    category: cat,
    description,
    props,
    required,
    lite: !!o.lite,
    readOnly: !!o.ro,
    destructive: !!o.destructive,
    timeoutMs: o.timeoutMs,
  });
}
