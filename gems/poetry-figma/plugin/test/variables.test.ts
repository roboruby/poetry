import { describe, expect, it } from "vitest"
import { describe as describeValue, reconcile, same } from "../src/variables"

const black = { r: 0, g: 0, b: 0, a: 1 }
const red = { r: 1, g: 0, b: 0, a: 1 }
const blue = { r: 0, g: 0, b: 1, a: 1 }
const alias = { type: "VARIABLE_ALIAS", id: "VariableID:1:2" }

describe("reconcile", () => {
  it("writes a new variable, and a file left as Poetry wrote it when the plan changes", () => {
    expect(reconcile(undefined, undefined, black)).toBe("write")
    expect(reconcile(black, black, red)).toBe("write")
  })

  it("does nothing when nothing changed, and records a base the first time it sees one", () => {
    expect(reconcile(black, black, black)).toBe("unchanged")
    expect(reconcile(undefined, black, black)).toBe("adopt")
  })

  it("keeps a designer's edit while the plan is unchanged", () => {
    expect(reconcile(black, red, black)).toBe("keep")
    expect(reconcile(black, alias, black)).toBe("keep")
    expect(reconcile(10, 4, 10)).toBe("keep")
  })

  it("adopts an edit that came back through code, rounding and all", () => {
    expect(reconcile(black, red, { r: 0.997, g: 0.003, b: 0, a: 1 })).toBe("adopt")
  })

  it("reports a conflict when both sides changed, unless forced", () => {
    expect(reconcile(black, red, blue)).toBe("conflict")
    expect(reconcile(black, alias, blue)).toBe("conflict")
    expect(reconcile(black, red, blue, true)).toBe("write")
  })

  it("lets the plan win in a file built before bases were kept", () => {
    expect(reconcile(undefined, red, black)).toBe("write")
  })
})

describe("same", () => {
  it("compares colors to two 8-bit steps and sizes to a hundredth of a pixel", () => {
    expect(same(black, { r: 1.9 / 255, g: 0, b: 0, a: 1 })).toBe(true)
    expect(same(black, { r: 3 / 255, g: 0, b: 0, a: 1 })).toBe(false)
    expect(same(10, 10.005)).toBe(true)
    expect(same(10, red)).toBe(false)
  })
})

describe("describe", () => {
  it("writes a color as hex with its alpha, and a size in pixels", () => {
    expect(describeValue(red)).toBe("#ff0000")
    expect(describeValue({ r: 1, g: 1, b: 1, a: 0.1 })).toBe("#ffffff at 10%")
    expect(describeValue(10)).toBe("10px")
    expect(describeValue(alias)).toBe("an alias to another variable")
  })
})

describe("alike", () => {
  it("takes colors within two 8-bit steps and sizes within half a pixel as the same", async () => {
    const { alike } = await import("../src/state")
    expect(alike({ fills: [{ r: 0.059, g: 0.463, b: 0.431, opacity: 1 }], padding: [8, 20] },
      { fills: [{ r: 0.062, g: 0.461, b: 0.43, opacity: 1 }], padding: [8, 20.2] })).toBe(true)
    expect(alike({ fills: [{ r: 0.059, g: 0.463, b: 0.431, opacity: 1 }] },
      { fills: [{ r: 0.08, g: 0.463, b: 0.431, opacity: 1 }] })).toBe(false)
    expect(alike({ padding: [8, 20] }, { padding: [8, 24] })).toBe(false)
    expect(alike({ children: [{ type: "TEXT" }] }, { children: [{ type: "TEXT" }, { type: "FRAME" }] })).toBe(false)
  })
})
