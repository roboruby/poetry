import { describe, expect, it } from "vitest"
import { matchVariants } from "../src/variants"

const id = "poetry/ui/collapsible"
const variant = (key: string, aliases?: string[]) =>
  ({ id: `${id}#${key}`, aliases: aliases?.map((old) => `${id}#${old}`) })
const node = (key: string) => ({ variant: key ? `${id}#${key}` : "" })
const idOf = (n: { variant: string }) => n.variant

describe("matchVariants", () => {
  const plan = [variant("open=false, state=default", ["state=default", "open=false", "default"]),
    variant("open=false, state=disabled", ["state=disabled"]), variant("open=true, state=default", ["open=true"])]

  it("takes a node by a name it had before an axis was added", () => {
    const old = [node("open=false"), node("open=true")]
    const matched = matchVariants(plan, old, idOf)

    expect(matched.get(plan[0])).toBe(old[0])
    expect(matched.get(plan[1])).toBeUndefined()
    expect(matched.get(plan[2])).toBe(old[1])
  })

  it("prefers the node with the variant's id to one left from before, which stays unmatched", () => {
    // Collapsible after the faulty applies: the old pair, the new pair, two half-built opens.
    const nodes = [node("open=false"), node("open=true"), node("open=false, state=default"),
      node("open=false, state=disabled"), node(""), node("")]
    const matched = matchVariants(plan, nodes, idOf)

    expect(matched.get(plan[0])).toBe(nodes[2])
    expect(matched.get(plan[1])).toBe(nodes[3])
    expect(matched.get(plan[2])).toBe(nodes[1])
    expect(new Set(matched.values()).size).toBe(3)
  })
})
