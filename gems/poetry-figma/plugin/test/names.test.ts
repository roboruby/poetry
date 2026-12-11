import { describe, expect, it } from "vitest"
import { nearestStyle, pngName } from "../src/names"

describe("pngName", () => {
  it("names a variant the way the Ruby side names Chrome's render", () => {
    expect(pngName("poetry/ui/button", "variant=outline, size=sm")).toBe("button--variant-outline--size-sm.png")
    expect(pngName("poetry/ui/card", "default")).toBe("card--default.png")
  })
})

describe("nearestStyle", () => {
  const inter = ["Thin", "Extra Light", "Light", "Regular", "Medium", "Semi Bold", "Bold", "Extra Bold", "Black",
    "Italic", "Bold Italic"]
  const menlo = ["Regular", "Bold", "Italic", "Bold Italic"]

  it("finds a family's style at the weight itself", () => {
    expect([400, 500, 600, 700].map((weight) => nearestStyle(inter, weight)))
      .toEqual(["Regular", "Medium", "Semi Bold", "Bold"])
  })

  it("draws a weight the family lacks as CSS does: 500 lighter, 600 heavier, 300 lighter", () => {
    expect([500, 600, 300].map((weight) => nearestStyle(menlo, weight))).toEqual(["Regular", "Bold", "Regular"])
    expect(nearestStyle(["Light", "Bold"], 450)).toBe("Light")
  })

  it("leaves out italics, and has nothing for a family it does not know", () => {
    expect(nearestStyle(["Italic", "Bold Italic"], 400)).toBeUndefined()
    expect(nearestStyle([], 400)).toBeUndefined()
  })

  it("matches an italic among the family's italics", () => {
    const inter = ["Regular", "Italic", "Medium", "Medium Italic", "Semi Bold", "Semi Bold Italic"]
    expect([400, 500, 600].map((weight) => nearestStyle(inter, weight, true)))
      .toEqual(["Italic", "Medium Italic", "Semi Bold Italic"])
    expect(nearestStyle(["Regular", "Bold"], 400, true)).toBeUndefined()
  })
})
