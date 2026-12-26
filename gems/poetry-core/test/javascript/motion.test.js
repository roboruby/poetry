import { afterEach, describe, expect, it, vi } from "vitest"
import { prefersReducedMotion } from "@poetry/controllers/helpers/motion"

// helpers/motion.js: the one question a script asks before it moves
// something by itself. What this file proves: data-motion on <html> is
// read first and works both ways, the system's preference decides where
// the page says nothing, a document with no matchMedia is not reduced,
// and the answer is never kept.

const QUERY = "(prefers-reduced-motion: reduce)"

// The system's preference, as a matchMedia that knows the one query.
const system = (reduced) => {
  const asked = vi.fn((query) => ({ matches: reduced && query === QUERY }))
  vi.stubGlobal("matchMedia", asked)
  return asked
}
const says = (value) => document.documentElement.setAttribute("data-motion", value)

describe("prefersReducedMotion", () => {
  afterEach(() => {
    vi.unstubAllGlobals()
    document.documentElement.removeAttribute("data-motion")
    document.body.removeAttribute("data-motion")
  })

  it("is the system's preference where the page says nothing", () => {
    system(true)
    expect(prefersReducedMotion()).toBe(true)

    system(false)
    expect(prefersReducedMotion()).toBe(false)
  })

  it("asks the system the reduce query, and no other", () => {
    const asked = system(true)

    prefersReducedMotion()

    expect(asked.mock.calls).toEqual([[QUERY]])
  })

  it('is reduced where <html> says data-motion="reduce", whatever the system says', () => {
    says("reduce")

    system(false)
    expect(prefersReducedMotion()).toBe(true)
    system(true)
    expect(prefersReducedMotion()).toBe(true)
  })

  it('is not reduced where <html> says data-motion="full", though the system asks for less', () => {
    says("full")

    system(true)
    expect(prefersReducedMotion()).toBe(false)
    system(false)
    expect(prefersReducedMotion()).toBe(false)
  })

  it("leaves the system unasked where the page has said", () => {
    const asked = system(true)

    says("reduce")
    prefersReducedMotion()
    says("full")
    prefersReducedMotion()

    expect(asked).not.toHaveBeenCalled()
  })

  it("takes any other word on <html>, and the attribute on any other element, as nothing said", () => {
    for (const word of ["", "none", "reduced", "Reduce", "FULL", "true"]) {
      says(word)
      system(true)
      expect(prefersReducedMotion(), `${JSON.stringify(word)} under the preference`).toBe(true)
      system(false)
      expect(prefersReducedMotion(), `${JSON.stringify(word)} with motion`).toBe(false)
    }
    document.documentElement.removeAttribute("data-motion")

    document.body.setAttribute("data-motion", "reduce")
    system(false)
    expect(prefersReducedMotion(), "reduce on <body>").toBe(false)
    document.body.setAttribute("data-motion", "full")
    system(true)
    expect(prefersReducedMotion(), "full on <body>").toBe(true)
  })

  it("is asked each time: a setting changed while the page is open is the new answer", () => {
    system(false)
    expect(prefersReducedMotion()).toBe(false)

    says("reduce")
    expect(prefersReducedMotion()).toBe(true)

    says("full")
    system(true)
    expect(prefersReducedMotion()).toBe(false)

    document.documentElement.removeAttribute("data-motion")
    expect(prefersReducedMotion()).toBe(true)
  })

  it("is not reduced in a document with no matchMedia", () => {
    vi.stubGlobal("matchMedia", undefined)
    expect(prefersReducedMotion()).toBe(false)

    says("reduce")
    expect(prefersReducedMotion(), "the page's own word needs none").toBe(true)
  })
})
