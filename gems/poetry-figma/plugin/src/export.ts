// Export selection (Matt's "Designer's way in", 2026-12-12): a frame designed in Figma, written as `poetry_*` ERB
// in the plugin's panel by Poetry's own ERB writer (lib/poetry/figma/erb.rb, unchanged), which runs there as
// Ruby compiled to WebAssembly (Matt's "Spike Ruby in the panel", then "CDN on first use"). The plugin's main
// thread has no WebAssembly; its panel, a browser frame, has.
//
// The writer takes a plan. A file has no plan in it, so each apply leaves on every component what the writer
// reads of it (erbRecord): its code hints and the layout of each of its slots. The export gathers them with the
// file's text styles into the plan the writer is given (erbPlan).

// The runtime: the Ruby project's build of Ruby 3.4 for WebAssembly, without its standard library (16.7 MB,
// about 3 to 5 MB as served), from jsDelivr's copy of the npm package, pinned. Fetched the first time a
// designer exports; the browser keeps it.
export const RUNTIME = "https://cdn.jsdelivr.net/npm/@ruby/3.4-wasm-wasi@2.10.1/dist/ruby.wasm"

export interface ErbRecord { code: unknown; slots: Record<string, unknown> }

interface TreeNode { slot?: string; layout?: unknown; children?: TreeNode[] }

// What the ERB writer reads of a component: its code hints, and each slot's layout in its first variant (the
// layout a slot falls back to when a design leaves it as it was).
export function erbRecord(component: { code?: unknown; variants: { tree: unknown }[] }): ErbRecord {
  const slots: Record<string, unknown> = {}
  const walk = (node: TreeNode | undefined) => {
    if (!node) return
    if (node.slot && !(node.slot in slots)) slots[node.slot] = node.layout ?? null
    for (const child of node.children || []) walk(child)
  }
  walk(component.variants[0] && (component.variants[0].tree as TreeNode))
  return { code: component.code ?? null, slots }
}

export interface ErbStyle { name: string; size: number; lineHeight: number | null }

// The plan the writer is given: each component's code and its slots as a first variant's tree, and the text
// styles by name with their size and line height.
export function erbPlan(components: { id: string; name: string; record: ErbRecord }[], styles: ErbStyle[]) {
  return {
    components: components.map(({ id, name, record }) => ({
      id, name, code: record.code,
      variants: [{ tree: { children: Object.entries(record.slots).map(([slot, layout]) => ({ slot, layout })) } }]
    })),
    textStyles: styles
  }
}

// A value as Ruby source: the runtime has no standard library, so no JSON, and the writer's data is handed to
// it as literals. Strings are single-quoted, where only a backslash and a quote are escapes, so nothing in a
// designer's text is read as code.
export function toRuby(value: unknown): string {
  if (value === null || value === undefined) return "nil"
  if (typeof value === "boolean") return String(value)
  if (typeof value === "number") {
    if (!Number.isFinite(value)) return "nil"
    return Number.isInteger(value) ? String(value) : JSON.stringify(value)
  }
  if (typeof value === "string") return `'${value.replace(/\\/g, "\\\\").replace(/'/g, "\\'")}'`
  if (Array.isArray(value)) return `[${value.map(toRuby).join(",")}]`
  return `{${Object.entries(value as Record<string, unknown>).map(([key, item]) => `${toRuby(key)}=>${toRuby(item)}`).join(",")}}`
}
