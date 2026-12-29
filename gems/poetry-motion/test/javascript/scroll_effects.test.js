import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"

import { registerPoetryMotionControllers } from "@poetry/motion"
import { useScrollValue } from "@poetry/motion/behaviors/scroll_value"

// The rank-five scroll effects: a progress bar follows the reader's own
// scrolling even under reduced motion; parallax stays put there; both
// clear their property at teardown and before the Turbo cache.

let application
let reduce = false
const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms))

beforeEach(async () => {
  reduce = false
  window.matchMedia = vi.fn((query) => ({
    get matches() { return query.includes("reduced-motion") ? reduce : false },
    addEventListener: () => {},
  }))
  application = Application.start()
  await registerPoetryMotionControllers(application)
})

afterEach(() => {
  delete document.documentElement.dataset.motion
  application.stop()
  document.body.innerHTML = ""
})

const mount = async (html, identifier) => {
  document.body.innerHTML = html
  const element = document.body.firstElementChild
  for (let i = 0; i < 100 && !application.getControllerForElementAndIdentifier(element, identifier); i++) await wait(10)
  return element
}

describe("useScrollValue follow:", () => {
  it("decoration reports the finished state under reduced motion; follow: does not", () => {
    reduce = true
    const decoration = []
    const feedback = []
    useScrollValue({}, (progress) => decoration.push(progress))
    useScrollValue({}, (progress) => feedback.push(progress), { follow: true })
    expect(decoration).toEqual([1])
    expect(feedback).toEqual([])
  })
})

describe("scroll progress", () => {
  const bar = `<div data-slot="scroll-progress" aria-hidden="true" data-controller="poetry--motion--scroll-progress"></div>`

  it("empties the bar before the Turbo cache and when it disconnects", async () => {
    const root = await mount(bar, "poetry--motion--scroll-progress")
    root.style.setProperty("--scroll-progress", "0.4")
    document.dispatchEvent(new Event("turbo:before-cache"))
    expect(root.style.getPropertyValue("--scroll-progress")).toBe("")
    root.style.setProperty("--scroll-progress", "0.7")
    root.remove()
    await wait(10)
    expect(root.style.getPropertyValue("--scroll-progress")).toBe("")
  })

  // jsdom lays nothing out, so the panel's sizes are given to it. The
  // engine keeps the last test's reduced state until something changes it.
  const panel = async (attributes = "") => {
    document.documentElement.dataset.motion = reduce ? "reduce" : "full"
    await wait(0)
    document.body.innerHTML = `${bar.replace("aria-hidden", `${attributes} data-poetry--motion--scroll-progress-container-id-value="log" aria-hidden`)}
      <div id="log"></div>`
    const log = document.getElementById("log")
    for (const [name, value] of Object.entries({ scrollHeight: 1100, clientHeight: 100, scrollWidth: 100, clientWidth: 100 })) {
      Object.defineProperty(log, name, { value, configurable: true })
    }
    const root = document.body.firstElementChild
    for (let i = 0; i < 100 && !application.getControllerForElementAndIdentifier(root, "poetry--motion--scroll-progress"); i++) await wait(10)
    await wait(80)
    const read = () => parseFloat(root.style.getPropertyValue("--scroll-progress"))
    return { root, read, scroll: (top) => { log.scrollTop = top; log.dispatchEvent(new Event("scroll")) } }
  }

  it("follows an element that scrolls inside the page", async () => {
    const { read, scroll } = await panel()
    scroll(500)
    await vi.waitFor(() => expect(read()).toBeCloseTo(0.5, 5), { timeout: 2000, interval: 5 })
  })

  it("trails the scroll on a spring and stops within a thousandth of it", async () => {
    const { root, read, scroll } = await panel(`data-poetry--motion--scroll-progress-spring-value="200 50 1"`)
    scroll(1000)
    const seen = []
    await vi.waitFor(() => { seen.push(read()); expect(read()).toBe(1) }, { timeout: 5000, interval: 8 })
    expect(seen.some((progress) => progress > 0 && progress < 0.9)).toBe(true)
    expect(seen.filter((progress) => progress < 1).at(-1), "no step at the end").toBeGreaterThan(0.98)
    document.dispatchEvent(new Event("turbo:before-cache"))
    expect(root.style.getPropertyValue("--scroll-progress")).toBe("")
  })

  it("follows exactly under reduced motion, spring or not", async () => {
    reduce = true
    const { read, scroll } = await panel(`data-poetry--motion--scroll-progress-spring-value="200 50 1"`)
    scroll(300)
    await vi.waitFor(() => expect(read()).toBeCloseTo(0.3, 5), { timeout: 2000, interval: 5 })
  })

  // A window over a page of 4000, with one element 1500 down it. jsdom has
  // no sizes and no scrolling element, so the page gets both for the test.
  describe("past one element", () => {
    const page = document.documentElement
    const sizes = (element, values) => {
      for (const [name, value] of Object.entries(values)) Object.defineProperty(element, name, { value, configurable: true })
    }

    afterEach(() => {
      for (const name of ["clientHeight", "scrollHeight", "clientWidth", "scrollWidth"]) delete page[name]
      delete document.scrollingElement
      page.scrollTop = 0
    })

    const past = async ({ window: high, element, names = `target-id-value="article"` }) => {
      document.documentElement.dataset.motion = "full"
      sizes(page, { clientHeight: high, scrollHeight: 4000, clientWidth: 100, scrollWidth: 100 })
      sizes(document, { scrollingElement: page })
      document.body.innerHTML = `${bar.replace("aria-hidden", `data-poetry--motion--scroll-progress-${names} aria-hidden`)}
        <div id="article"></div>`
      sizes(document.getElementById("article"), { clientHeight: element, offsetTop: 1500, clientWidth: 100, offsetLeft: 0 })
      const root = document.body.firstElementChild
      for (let i = 0; i < 100 && !application.getControllerForElementAndIdentifier(root, "poetry--motion--scroll-progress"); i++) await wait(10)
      await wait(80)
      const at = async (top, progress) => {
        page.scrollTop = top
        window.dispatchEvent(new Event("scroll"))
        await vi.waitFor(() => {
          expect(parseFloat(root.style.getPropertyValue("--scroll-progress")), `scrolled to ${top}`).toBeCloseTo(progress, 5)
        }, { timeout: 2000, interval: 5 })
      }
      return { root, at }
    }

    it("fills from its start at the top to its end in view, when it is taller than the window", async () => {
      const { at } = await past({ window: 700, element: 1700 })
      await at(1400, 0)
      await at(2000, 0.5)
      await at(2500, 1)
    })

    it("fills forwards as it comes into view, when it fits in the window", async () => {
      const { at } = await past({ window: 700, element: 200 })
      await at(700, 0)
      await at(900, 0.5)
      await at(1000, 1)
      await at(1600, 1)
    })

    it("fills forwards past an element exactly as tall as the window", async () => {
      const { at } = await past({ window: 700, element: 700 })
      await at(700, 0)
      await at(1150, 0.5)
      await at(1500, 1)
    })

    it("asks again whether it fits when the window changes, and follows once", async () => {
      const { root, at } = await past({ window: 700, element: 1000 })
      await at(1400, 0)
      sizes(page, { clientHeight: 1200 })
      window.dispatchEvent(new Event("resize"))
      await at(1400, 1)
      const written = vi.spyOn(root.style, "setProperty")
      await at(800, 0.5)
      expect(new Set(written.mock.calls.map(([, value]) => value)), "one follower writes").toEqual(new Set(["0.5"]))
    })

    it.each(["target", "container"])("stays empty and says so when nothing has its %s's id", async (name) => {
      const warn = vi.spyOn(console, "warn").mockImplementation(() => {})
      const { root } = await past({ window: 700, element: 200, names: `${name}-id-value="no-such-id"` })
      page.scrollTop = 2000
      window.dispatchEvent(new Event("scroll"))
      await wait(80)
      expect(root.style.getPropertyValue("--scroll-progress")).toBe("")
      expect(warn.mock.calls.flat().filter((text) => String(text).includes("no-such-id"))).toHaveLength(1)
      warn.mockRestore()
    })
  })
})

describe("parallax", () => {
  const parallax = `<div data-slot="parallax" data-controller="poetry--motion--parallax"
      data-poetry--motion--parallax-distance-value="80">x</div>`

  it("stays where the server put it under reduced motion", async () => {
    reduce = true
    const root = await mount(parallax, "poetry--motion--parallax")
    await wait(60)
    expect(root.getAttribute("style")).toBeNull()
  })

  it("clears its drift before the Turbo cache and when it disconnects", async () => {
    const root = await mount(parallax, "poetry--motion--parallax")
    root.style.setProperty("--parallax-y", "12px")
    document.dispatchEvent(new Event("turbo:before-cache"))
    expect(root.style.getPropertyValue("--parallax-y")).toBe("")
    root.style.setProperty("--parallax-y", "12px")
    root.remove()
    await wait(10)
    expect(root.style.getPropertyValue("--parallax-y")).toBe("")
  })
})
