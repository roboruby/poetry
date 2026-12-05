import { describe, expect, it } from "vitest"
import { pngName } from "../src/names"

describe("pngName", () => {
  it("names a variant the way the Ruby side names Chrome's render", () => {
    expect(pngName("poetry/ui/button", "variant=outline, size=sm")).toBe("button--variant-outline--size-sm.png")
    expect(pngName("poetry/ui/card", "default")).toBe("card--default.png")
  })
})
