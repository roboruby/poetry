import { describe, expect, it } from "vitest"
import { leftoverStyle } from "../src/styles"

describe("leftoverStyle", () => {
  const named = new Set(["text/text-sm/medium", "text/text-xs/medium/tracking-widest"])

  it("deletes a style Poetry made that the plan no longer names and nothing uses", () => {
    expect(leftoverStyle("text/text-xs/medium", named, false)).toBe(true)
  })

  it("keeps a style the plan names, even unused", () => {
    expect(leftoverStyle("text/text-sm/medium", named, false)).toBe(false)
  })

  it("keeps an old Poetry style a layer still uses", () => {
    expect(leftoverStyle("text/text-xs/medium", named, true)).toBe(false)
  })

  it("never deletes a designer's own style", () => {
    expect(leftoverStyle("", named, false)).toBe(false)
  })
})
