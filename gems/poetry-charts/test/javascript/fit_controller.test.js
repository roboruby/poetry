import { afterEach, describe, expect, it } from "vitest"
import fs from "node:fs"
import path from "node:path"
import { fileURLToPath } from "node:url"
import { Application } from "@hotwired/stimulus"
import { registerPoetryChartsControllers } from "../../app/javascript/poetry/charts/index.js"

// The fit channel. The fixtures are REAL server renders (the live_fixtures
// fit cases, full frame wiring): the chart is laid out at the size its SVG
// measures when the controller connects and on every resize report, an
// unchanged or empty size is skipped, the entrance waits for the first
// layout, the tooltip re-reads its coordinates, and a live chart's
// updates land at the measured size. jsdom lays nothing out, so the SVG's
// box and the ResizeObserver are stand-ins the tests drive.

const ROOT = path.dirname(path.dirname(path.dirname(fileURLToPath(import.meta.url))))
const FIXTURES = JSON.parse(fs.readFileSync(path.join(ROOT, "test/fixtures/live_fixtures.json"), "utf8"))
const LINE = FIXTURES.cases.find((c) => c.name === "fit_line_phone")
const LIVE = FIXTURES.cases.find((c) => c.name === "fit_live_line_phone")
const WIDE = FIXTURES.cases.find((c) => c.name === "fit_area_wide")

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))

// Hands the controller a report the way a ResizeObserver does.
class FakeResizeObserver {
  static last = null
  constructor(callback) {
    this.callback = callback
    this.targets = []
    FakeResizeObserver.last = this
  }
  observe(target) { this.targets.push(target) }
  disconnect() { this.targets = [] }
  report(width, height) {
    this.callback(this.targets.map((target) => ({ target, contentRect: { width, height } })))
  }
}

describe("poetry--charts--fit", () => {
  let application
  let box

  // Mounts a server render, gives its SVG a laid-out box, starts Stimulus.
  async function mount(html, { width, height, reducedMotion = true } = {}) {
    globalThis.matchMedia = () => ({ matches: reducedMotion })
    globalThis.ResizeObserver = FakeResizeObserver
    box = { width, height }
    document.body.innerHTML = `<div data-chart="chart-fit">${html}</div>`
    const svg = document.querySelector('[data-slot="chart-svg"]')
    Object.defineProperty(svg, "clientWidth", { configurable: true, get: () => box.width })
    Object.defineProperty(svg, "clientHeight", { configurable: true, get: () => box.height })
    const frame = document.querySelector("[data-controller]")
    const fitted = []
    frame.addEventListener("poetry--charts--fit:fitted", (event) => fitted.push(event.detail))
    application = Application.start()
    registerPoetryChartsControllers(application)
    await nextFrame()
    return { frame, svg, fitted }
  }

  const expected = (html, selector, name) => {
    const host = document.createElement("div")
    host.innerHTML = html
    return host.querySelector(selector).getAttribute(name)
  }

  afterEach(async () => {
    application?.stop()
    document.body.replaceChildren()
    delete globalThis.matchMedia
    delete globalThis.ResizeObserver
    await nextFrame()
  })

  it("lays the chart out at its measured size when it connects", async () => {
    const { svg, fitted } = await mount(LINE.frame_a, { width: 343, height: 200 })

    expect(svg.getAttribute("viewBox")).toBe("0 0 343 200")
    expect(svg.getAttribute("data-fit")).toBe("fitted")
    expect(fitted).toEqual([{ width: 343, height: 200 }])
    const selector = 'path[data-slot="chart-line"][data-key="desktop"]'
    expect(svg.querySelector(selector).getAttribute("d")).toBe(expected(LINE.frame_b, selector, "d"))
    // The server's formatted tick text stands.
    expect(svg.querySelector('[data-slot="chart-x-axis"] text').textContent).toBe("JAN")
  })

  it("lays it out again on a resize, and skips a size already laid out", async () => {
    const { svg, fitted } = await mount(WIDE.frame_a, { width: 343, height: 200 })

    FakeResizeObserver.last.report(899.6, 506.2) // whole pixels: 900 x 506
    expect(svg.getAttribute("viewBox")).toBe("0 0 900 506")
    const selector = 'path[data-slot="chart-area"][data-key="desktop"]'
    expect(svg.querySelector(selector).getAttribute("d")).toBe(expected(WIDE.frame_b, selector, "d"))
    expect(svg.querySelector('[data-slot="chart-motion-reveal"]').getAttribute("width")).toBe("900")

    FakeResizeObserver.last.report(900, 506)
    expect(fitted).toEqual([{ width: 343, height: 200 }, { width: 900, height: 506 }])
  })

  it("waits for a size when the chart is not drawn", async () => {
    const { svg, fitted } = await mount(LINE.frame_a, { width: 0, height: 0 })

    expect(svg.getAttribute("data-fit")).toBe("pending")
    expect(svg.getAttribute("viewBox")).toBe("0 0 640 360")
    FakeResizeObserver.last.report(0, 0)
    expect(fitted).toEqual([])

    FakeResizeObserver.last.report(343, 200)
    expect(svg.getAttribute("data-fit")).toBe("fitted")
    expect(fitted).toEqual([{ width: 343, height: 200 }])
  })

  it("holds the entrance until the first layout", async () => {
    const { svg } = await mount(LINE.frame_a, { width: 0, height: 0, reducedMotion: false })

    // The motion controller connected first and waits: no lifecycle yet.
    expect(svg.hasAttribute("data-motion")).toBe(false)

    FakeResizeObserver.last.report(343, 200)
    // jsdom runs no CSS animations, so the entrance settles at once - but
    // only now, after the layout.
    expect(svg.getAttribute("data-fit")).toBe("fitted")
    expect(svg.getAttribute("data-motion")).toBe("settled")
  })

  it("the tooltip re-reads the coordinates of each layout", async () => {
    const { frame } = await mount(LINE.frame_a, { width: 343, height: 200 })
    const tooltip = application.getControllerForElementAndIdentifier(frame, "poetry--charts--tooltip")
    const coordinates = (html) => {
      const host = document.createElement("div")
      host.innerHTML = html
      return JSON.parse(host.querySelector('[data-slot="chart-coordinates"]').textContent)
    }

    expect(tooltip.centers).toEqual(coordinates(LINE.frame_b).x)
    expect(tooltip.centers).not.toEqual(coordinates(LINE.frame_a).x)
  })

  it("a live chart lays out through the live controller, and its updates land at the measured size", async () => {
    const { frame, svg } = await mount(LIVE.frame_a, { width: 343, height: 200 })
    expect(svg.getAttribute("viewBox")).toBe("0 0 343 200")

    frame.dispatchEvent(new CustomEvent("poetry-chart:update", { detail: { data: LIVE.data_b } }))
    await nextFrame()

    expect(svg.getAttribute("viewBox")).toBe("0 0 343 200")
    for (const key of ["desktop", "mobile"]) {
      const selector = `path[data-slot="chart-line"][data-key="${key}"]`
      expect(svg.querySelector(selector).getAttribute("d")).toBe(expected(LIVE.frame_b, selector, "d"))
    }
    // The payload keeps the server's size: the layout is the DOM's.
    const payload = JSON.parse(frame.querySelector('[data-slot="chart-live-payload"]').textContent)
    expect(payload.frame.width).toBe(640)
  })

  it("a resize of a live chart leaves the motion lifecycle alone when no update is in flight", async () => {
    const { svg } = await mount(LIVE.frame_a, { width: 343, height: 200 })
    svg.setAttribute("data-motion", "entrance")

    FakeResizeObserver.last.report(500, 280)

    expect(svg.getAttribute("viewBox")).toBe("0 0 500 280")
    expect(svg.getAttribute("data-motion")).toBe("entrance")
  })

  it("a Turbo page morph that draws the chart again is laid out again", async () => {
    const { svg, fitted } = await mount(LINE.frame_a, { width: 343, height: 200 })
    svg.setAttribute("viewBox", "0 0 640 360") // the server's render, morphed in
    svg.setAttribute("data-fit", "pending")

    document.dispatchEvent(new Event("turbo:morph"))

    expect(svg.getAttribute("viewBox")).toBe("0 0 343 200")
    expect(svg.getAttribute("data-fit")).toBe("fitted")
    expect(fitted.length).toBe(2)
  })
})
