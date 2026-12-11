import { describe, expect, it } from "vitest"
import { oneLineWidth } from "../src/lines"

// A text that breaks below the given width, as Figma's would.
const breaksBelow = (least: number) => (width: number) => width < least

describe("oneLineWidth", () => {
  it("keeps Chrome's width while the line fits it", () => {
    expect(oneLineWidth(24.34, 25, breaksBelow(24.2))).toBe(24.34)
  })

  it("takes the least width that holds the line where it would wrap at Chrome's", () => {
    const width = oneLineWidth(17.39, 18, breaksBelow(17.437))
    expect(width).toBeGreaterThanOrEqual(17.437)
    expect(width).toBeLessThanOrEqual(17.45)
  })

  it("falls back to Figma's natural width when even that wraps", () => {
    expect(oneLineWidth(75.03, 76, breaksBelow(80))).toBe(76)
  })
})
