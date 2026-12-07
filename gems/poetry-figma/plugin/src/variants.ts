// Which node in the file is each variant of a plan's component.

// Each variant's node: the one carrying its id, else one carrying a name it had before
// an axis was added (Collapsible's open=true before its state axis). Ids are matched
// first, so a node left from before never takes the place of the one built since; a
// node goes to one variant at most. What is left unmatched is no longer in the plan.
export function matchVariants<V extends { id: string; aliases?: string[] }, N>(
  variants: V[], nodes: N[], idOf: (node: N) => string
): Map<V, N> {
  const matched = new Map<V, N>()
  const taken = new Set<N>()
  for (const pass of ["id", "alias"] as const) {
    for (const variant of variants) {
      if (matched.has(variant)) continue
      const ids = pass === "id" ? [variant.id] : variant.aliases || []
      const node = nodes.find((n) => !taken.has(n) && ids.includes(idOf(n)))
      if (node === undefined) continue
      matched.set(variant, node)
      taken.add(node)
    }
  }
  return matched
}
