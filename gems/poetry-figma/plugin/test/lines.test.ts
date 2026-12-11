import { describe, expect, it } from "vitest"
import { oneLineWidth } from "../src/lines"

describe("oneLineWidth", () => {
  it("keeps Chrome's width while the line fits it", () => {
    expect(oneLineWidth(24.34, 25, 20, 20)).toBe(24.34)
  })

  it("is as wide as Figma's glyphs when they would wrap at Chrome's width", () => {
    expect(oneLineWidth(75.03, 76, 20, 40)).toBe(76)
  })
})
