// The plugin's review: what a designer has changed in this file since
// Poetry last built it, in their words, with the contrast of every text
// pair a color edit touches; and the same changes as a review file for the
// developer, which `poetry-figma review` turns into Poetry's token file,
// overrides and change requests.

import { componentEdits, componentIds, tokenState } from "./apply"
import { changesBetween, checkContrast, type ContrastPair, type ContrastResult, type Rgba } from "./changes"
import type { NodeState } from "./state"
import { describe as describeValue, same } from "./variables"

const NS = "poetry"

export interface TokenChange { name: string; mode: string; from: string; to: string; derived: boolean; alias?: string }
export interface ComponentChange { component: string; variant: string; changes: string[] }

export interface Review {
  summary: {
    library: string
    tokens: TokenChange[]
    strays: { name: string; collection: string }[]
    components: ComponentChange[]
    contrast: ContrastResult[]
    restored: number
  }
  file: Record<string, unknown>
}

interface TokenVariable {
  name: string; collection: string; derived: boolean
  values: Record<string, unknown>; aliases: Record<string, string>; base: Record<string, unknown> | null
}

export async function review(): Promise<Review> {
  const library = figma.root.getSharedPluginData(NS, "library")
  const state = await tokenState() as { library: string; variables: TokenVariable[]; strays: { name: string; collection: string }[] }
  const tokens: TokenChange[] = []
  for (const variable of state.variables) {
    for (const [mode, value] of Object.entries(variable.values)) {
      const base = variable.base ? variable.base[mode] : undefined
      if (base === undefined || value === undefined || same(base, value)) continue
      tokens.push({ name: variable.name, mode, from: describeValue(base), to: describeValue(value),
        derived: variable.derived, alias: variable.aliases[mode] })
    }
  }

  const components: ComponentChange[] = []
  const edits: unknown[] = []
  let restored = 0
  for (const id of await componentIds()) {
    const found = await componentEdits(id)
    restored += found ? found.restored : 0
    if (!found || found.edited.length === 0) continue
    edits.push(found)
    for (const entry of found.edited as { key: string; tree: NodeState; before: NodeState | null }[]) {
      components.push({ component: found.name, variant: entry.key,
        changes: (entry.before ? changesBetween(entry.before, entry.tree) : ["changed since it was built"])
          .map((line) => (line.startsWith(`${entry.key}: `) ? line.slice(entry.key.length + 2) : line)) })
    }
  }

  return {
    summary: { library, tokens, strays: state.strays, components, contrast: contrastOf(state.variables, tokens),
      restored },
    file: { format: 1, kind: "poetry-figma-review", library, at: new Date().toISOString(), tokens: state,
      components: edits }
  }
}

// The text pairs the token edits touch, on the file's colors in its own mode.
function contrastOf(variables: TokenVariable[], changes: TokenChange[]): ContrastResult[] {
  const raw = figma.root.getSharedPluginData(NS, "contrast")
  if (!raw || changes.length === 0) return []
  const pairs = JSON.parse(raw) as ContrastPair[]
  const results: ContrastResult[] = []
  const modes = new Set(changes.map((change) => change.mode))
  for (const mode of modes) {
    const colors = new Map<string, Rgba>()
    for (const variable of variables) {
      const value = variable.values[mode] as Rgba | undefined
      if (variable.collection === "poetry/color" && value && typeof value === "object" && "r" in value) {
        colors.set(variable.name, value)
      }
    }
    const changed = new Set(changes.filter((change) => change.mode === mode).map((change) => change.name))
    results.push(...checkContrast(pairs, colors, changed))
  }
  return results
}
