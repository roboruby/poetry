import { afterEach, describe, expect, it, vi } from "vitest"
import { prefersReducedMotion, watchReducedMotion } from "@poetry/charts/motion/reduced"

// motion/reduced.js: the one question a controller asks before it moves
// a chart. What this file proves: data-motion on <html> is
// read first and works both ways, the system's preference decides where
// the page says nothing, a document with no matchMedia is not reduced,
// the answer is never kept, and one who watches is told when it changes.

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

describe("watchReducedMotion", () => {
  // The system's preference as one list that can change while a page is open.
  const changing = () => {
    const list = new EventTarget()
    list.matches = false
    list.change = (matches) => {
      list.matches = matches
      list.dispatchEvent(new Event("change"))
    }
    vi.stubGlobal("matchMedia", () => list)
    return list
  }
  // A MutationObserver answers after the script that made the change.
  const told = () => new Promise((resolve) => setTimeout(resolve, 0))
  let stop

  afterEach(() => {
    stop?.()
    vi.unstubAllGlobals()
    document.documentElement.removeAttribute("data-motion")
  })

  it("tells of a change of the system's preference, and of the page's own setting", async () => {
    const list = changing()
    const changed = vi.fn()
    stop = watchReducedMotion(changed)

    list.change(true)
    expect(changed.mock.calls).toEqual([[true]])

    says("full")
    await told()
    expect(changed.mock.calls).toEqual([[true], [false]])

    document.documentElement.removeAttribute("data-motion")
    await told()
    expect(changed.mock.calls).toEqual([[true], [false], [true]])
  })

  it("tells of nothing where the answer is the one it was", async () => {
    const list = changing()
    says("reduce")
    const changed = vi.fn()
    stop = watchReducedMotion(changed)

    list.change(true)
    list.change(false)
    document.documentElement.removeAttribute("data-motion")
    says("reduce")
    await told()

    expect(changed).not.toHaveBeenCalled()
  })

  it("tells no one after it is stopped", async () => {
    const list = changing()
    const changed = vi.fn()
    watchReducedMotion(changed)()

    list.change(true)
    says("full")
    await told()

    expect(changed).not.toHaveBeenCalled()
  })

  it("follows the page's setting in a document with no matchMedia", async () => {
    vi.stubGlobal("matchMedia", undefined)
    const changed = vi.fn()
    stop = watchReducedMotion(changed)

    says("reduce")
    await told()

    expect(changed.mock.calls).toEqual([[true]])
  })
})
