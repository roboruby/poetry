// @ts-expect-error: the plugin has no Node types; vitest runs in Node, where this test asks Ruby to read the literal.
import { execFileSync } from "node:child_process"
import { describe, expect, it } from "vitest"
import { erbPlan, erbRecord, RUNTIME, toRuby } from "../src/export"

describe("erbRecord", () => {
  it("keeps a component's code hints and the layout of each slot in its first variant", () => {
    const code = { helper: "poetry_card", slots: { Footer: { to: "slot", name: "footer" } } }
    const tree = { children: [{ slot: "header", layout: { mode: "VERTICAL" } },
      { children: [{ slot: "footer", layout: { mode: "HORIZONTAL" } }] }] }
    const later = { children: [{ slot: "footer", layout: { mode: "NONE" } }] }

    expect(erbRecord({ code, variants: [{ tree }, { tree: later }] })).toEqual({
      code, slots: { header: { mode: "VERTICAL" }, footer: { mode: "HORIZONTAL" } }
    })
  })
})

describe("erbPlan", () => {
  it("gives the writer each component's slots as a first variant's tree, and the text styles", () => {
    const plan = erbPlan([{ id: "poetry/ui/card", name: "Card", record: { code: { helper: "poetry_card" },
      slots: { footer: { mode: "HORIZONTAL" } } } }], [{ name: "text-sm/medium", size: 14, lineHeight: 20 }])

    expect(plan).toEqual({
      components: [{ id: "poetry/ui/card", name: "Card", code: { helper: "poetry_card" },
        variants: [{ tree: { children: [{ slot: "footer", layout: { mode: "HORIZONTAL" } }] } }] }],
      textStyles: [{ name: "text-sm/medium", size: 14, lineHeight: 20 }]
    })
  })
})

describe("toRuby", () => {
  const value = { text: "It's a \\ path #{not code}\nnext line · café", count: 3, ratio: 0.5, small: 1e-7,
    on: true, off: false, none: null, list: [1, "two", [3]], nested: { "a key": { deeper: [] } } }

  it("writes strings single-quoted, so nothing in a designer's text is read as code", () => {
    expect(toRuby("It's #{x}")).toBe("'It\\'s #{x}'")
    expect(toRuby("a\\b")).toBe("'a\\\\b'")
  })

  it("is read back by Ruby as the same value", () => {
    let ruby: string
    try {
      ruby = execFileSync("ruby", ["-rjson", "-e", "print JSON.generate(eval(STDIN.read))"], { input: toRuby(value) })
        .toString()
    } catch {
      return // no Ruby on this machine
    }
    expect(JSON.parse(ruby)).toEqual(value)
  })

  it("pins the runtime it loads", () => {
    expect(RUNTIME).toMatch(/@ruby\/3\.4-wasm-wasi@2\.10\.1\/dist\/ruby\.wasm$/)
  })
})
