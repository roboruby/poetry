import { afterEach, beforeEach, describe, expect, it } from "vitest"
import { useEdgeScroll } from "@poetry/controllers/behaviors/edge_scroll"
import { hasScope, teardown } from "@poetry/controllers/helpers/scope"

// The edge-scroll behavior with no controller of Poetry's around it: a
// box scrolls while the pointer is held near its top or bottom edge,
// never past the range it had when the hold began, a box that does not
// move hands on to the next one out and last to the page, and a release
// or a teardown stops it.

const wait = (ms = 0) => new Promise((resolve) => setTimeout(resolve, ms))

// A box jsdom cannot lay out, given a size, a scroll range and a place.
const box = (element, { top, bottom, range, moves = true }) => {
  let scrollTop = 0
  Object.defineProperty(element, "scrollHeight", { configurable: true, get: () => (bottom - top) + range })
  Object.defineProperty(element, "clientHeight", { configurable: true, get: () => bottom - top })
  Object.defineProperty(element, "scrollTop", {
    configurable: true,
    get: () => scrollTop,
    set: (value) => { if (moves) scrollTop = Math.max(0, value) }
  })
  element.getBoundingClientRect = () => ({ top, bottom, left: 0, right: 300 })
  return { at: () => scrollTop, to: (value) => { scrollTop = value } }
}

describe("useEdgeScroll", () => {
  let controller
  let steps

  beforeEach(() => {
    controller = {}
    steps = 0
    document.body.innerHTML = `
      <div id="outer" style="overflow-y: scroll">
        <div id="inner" style="overflow-y: auto">
          <div id="plain"><ul id="rows"></ul></div>
        </div>
      </div>`
  })

  afterEach(() => {
    teardown(controller)
    document.body.innerHTML = ""
  })

  const el = (id) => document.getElementById(id)
  const edges = () => useEdgeScroll(controller, { within: () => el("rows"), scrolled: () => { steps += 1 } })

  it("scrolls the nearest box down at its bottom edge and up at its top edge, and tells the controller each step", async () => {
    const inner = box(el("inner"), { top: 100, bottom: 300, range: 500 })
    const scroll = edges()

    scroll.hold()
    scroll.at(295)
    await wait(80)
    expect(inner.at(), "down at the bottom edge").toBeGreaterThan(0)
    expect(steps).toBeGreaterThan(0)

    scroll.at(200)
    await wait(40)
    const rested = inner.at()
    await wait(60)
    expect(inner.at(), "still in the middle").toBe(rested)

    scroll.at(105)
    await wait(80)
    expect(inner.at(), "up at the top edge").toBeLessThan(rested)
    scroll.release()
  })

  it("scrolls faster the nearer the pointer is to the edge", async () => {
    const inner = box(el("inner"), { top: 0, bottom: 300, range: 5000 })
    const scroll = edges()

    scroll.hold()
    scroll.at(255)
    await wait(20)
    scroll.release()
    const near = inner.at()

    inner.to(0)
    scroll.hold()
    scroll.at(299)
    await wait(20)
    scroll.release()
    expect(near, "three pixels into the edge: a small step").toBeGreaterThan(0)
    expect(inner.at() / near, "at the very edge: the largest").toBeGreaterThan(4)
  })

  it("never scrolls a box past the range it had when the hold began", async () => {
    const inner = box(el("inner"), { top: 0, bottom: 200, range: 30 })
    const scroll = edges()

    scroll.hold()
    // What is drawn under the pointer grows the box after the press.
    Object.defineProperty(el("inner"), "scrollHeight", { configurable: true, get: () => 5000 })
    scroll.at(199)
    await wait(150)
    expect(inner.at()).toBe(30)
    scroll.release()
  })

  it("hands on to the next box out, and last to the page, when a box does not move", async () => {
    // Chrome computes overflow-y: auto for a box with overflow-x: auto: a
    // range of a pixel, and a scroll position that never moves.
    box(el("inner"), { top: 0, bottom: 200, range: 1, moves: false })
    const outer = box(el("outer"), { top: 0, bottom: 200, range: 400 })
    const scroll = edges()

    scroll.hold()
    scroll.at(199)
    await wait(80)
    expect(outer.at(), "the outer box took over").toBeGreaterThan(0)
    scroll.release()

    box(el("outer"), { top: 0, bottom: 200, range: 0 })
    const root = document.scrollingElement ?? document.documentElement
    const page = box(root, { top: 0, bottom: 600, range: 1400 })
    Object.defineProperty(window, "innerHeight", { configurable: true, value: 600 })
    scroll.hold()
    scroll.at(590)
    await wait(80)
    expect(page.at(), "then the page, measured against the window").toBeGreaterThan(0)
    scroll.release()
  })

  it("leaves a box that is not a scrolling one alone", async () => {
    const plain = box(el("plain"), { top: 0, bottom: 200, range: 400 })
    box(el("inner"), { top: 0, bottom: 200, range: 400 })
    const scroll = edges()

    scroll.hold()
    scroll.at(199)
    await wait(60)
    expect(plain.at()).toBe(0)
    scroll.release()
  })

  it("does nothing before a hold, stops at a release, and stops at teardown", async () => {
    const inner = box(el("inner"), { top: 0, bottom: 200, range: 5000 })
    const scroll = edges()

    scroll.at(199)
    await wait(60)
    expect(inner.at(), "nothing is held").toBe(0)

    scroll.hold()
    scroll.at(199)
    await wait(60)
    scroll.release()
    const released = inner.at()
    expect(released).toBeGreaterThan(0)
    scroll.at(199)
    await wait(60)
    expect(inner.at(), "a pointer that moves after the release scrolls nothing").toBe(released)

    scroll.hold()
    scroll.at(199)
    await wait(40)
    teardown(controller)
    const torn = inner.at()
    await wait(60)
    expect(inner.at()).toBe(torn)
    expect(hasScope(controller)).toBe(false)
  })
})
