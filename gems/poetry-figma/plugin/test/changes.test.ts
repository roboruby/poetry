import { describe, expect, it } from "vitest"
import { changesBetween, checkContrast, contrast } from "../src/changes"
import type { NodeState } from "../src/state"

const black = { r: 0.09, g: 0.09, b: 0.09, opacity: 1, var: "primary" }

function button(over: Partial<NodeState> = {}): NodeState {
  return {
    name: "size=default", type: "COMPONENT", layout: "HORIZONTAL", padding: [8, 16, 8, 16], gap: 8,
    radius: [8, 8, 8, 8], fills: [black], strokes: [], strokeWeights: [0, 0, 0, 0], opacity: 1, effects: [],
    children: [{ name: "text", type: "TEXT", path: "0", characters: "Button", style: "text-sm/medium" }], ...over
  }
}

describe("changesBetween", () => {
  it("names sides that moved together once", () => {
    expect(changesBetween(button(), button({ padding: [8, 20, 8, 20] })))
      .toEqual(["size=default: padding right and left 16 → 20"])
    expect(changesBetween(button(), button({ radius: [6, 6, 6, 6] }))).toEqual(["size=default: corner radius 8 → 6"])
  })

  it("names a rebound fill by its variables, and a typed one by its color", () => {
    expect(changesBetween(button(), button({ fills: [{ ...black, var: "accent" }] })))
      .toEqual(["size=default: fill primary → accent"])
    expect(changesBetween(button(), button({ fills: [{ r: 1, g: 0, b: 0, opacity: 1 }] })))
      .toEqual(["size=default: fill primary → #ff0000"])
  })

  it("names layers added, removed and rewritten", () => {
    const added = button({ children: [...button().children!, { name: "status", type: "FRAME" }] })
    expect(changesBetween(button(), added)).toEqual(['size=default: added a layer "status"'])
    expect(changesBetween(button(), button({ children: [] }))).toEqual(['size=default: removed the layer "text"'])
    const rewritten = button({ children: [{ ...button().children![0], characters: "Save" }] })
    expect(changesBetween(button(), rewritten)).toEqual(['text: text "Button" → "Save"'])
  })

  it("says nothing of a variant as built", () => {
    expect(changesBetween(button(), button())).toEqual([])
  })
})

describe("contrast", () => {
  it("measures WCAG 2 contrast", () => {
    expect(contrast({ r: 1, g: 1, b: 1 }, { r: 0, g: 0, b: 0 })).toBeCloseTo(21, 5)
  })

  it("checks only the pairs a changed token touches, compositing a translucent surface", () => {
    const colors = new Map([
      ["muted-foreground", { r: 0.83, g: 0.83, b: 0.83 }], ["muted", { r: 0.96, g: 0.96, b: 0.96 }],
      ["background", { r: 1, g: 1, b: 1 }], ["destructive", { r: 0.86, g: 0.15, b: 0.15 }],
      ["foreground", { r: 0.04, g: 0.04, b: 0.04 }]
    ])
    const pairs = [{ fg: "muted-foreground", bg: "muted" }, { fg: "foreground", bg: "background" },
      { fg: "white", bg: "destructive", bgAlpha: 0.6, bgOver: "background" }]
    const results = checkContrast(pairs, colors, new Set(["muted-foreground", "destructive"]))
    expect(results.map((r) => [r.label, r.pass])).toEqual([
      ["muted-foreground on muted", false], ["white on destructive/60% over background", false]])
  })
})

describe("fingerprints", () => {
  it("see a bound value as its binding, so a token's new value is not an edit", async () => {
    const { stateDigest } = await import("../src/state")
    const before = button({ vars: { paddingLeft: "spacing/4" } })
    const retinted = button({ fills: [{ ...black, r: 0.76, g: 0.25, b: 0.05 }], padding: [8, 16, 8, 18],
      vars: { paddingLeft: "spacing/4" } })
    expect(stateDigest(retinted)).toEqual(stateDigest(before))
    expect(changesBetween(before, retinted)).toEqual([])
    const typed = button({ padding: [8, 18, 8, 16], vars: { paddingLeft: "spacing/4" } })
    expect(changesBetween(before, typed)).toEqual(["size=default: padding right 16 → 18"])
    expect(stateDigest(button({ fills: [{ ...black, var: "accent" }] }))).not.toEqual(stateDigest(before))
  })

  it("still recognize a fingerprint kept before bindings were", async () => {
    const { matchesBuilt } = await import("../src/state")
    const state = button()
    let hash = 5381
    const text = JSON.stringify(state)
    for (let i = 0; i < text.length; i++) hash = ((hash << 5) + hash + text.charCodeAt(i)) | 0
    expect(matchesBuilt(state, (hash >>> 0).toString(16))).toBe(true)
    expect(matchesBuilt(button({ gap: 12 }), (hash >>> 0).toString(16))).toBe(false)
  })
})
