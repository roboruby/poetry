import { beforeEach, describe, expect, it } from "vitest"
import fs from "node:fs"
import path from "node:path"
import { fileURLToPath } from "node:url"
import { Application } from "@hotwired/stimulus"
import { registerPoetryChartsControllers } from "../../app/javascript/poetry/charts/index.js"
import { morphChildren } from "../../../poetry-core/test/javascript/support/morph.js"

// The window: brush handle drags and drag-zoom both funnel into
// frame.window - the renderer slices the FULL data, the strip repaints
// from index fractions, double-click resets. The fixture is the real
// server render (live_fixtures area case) with the brush strip injected
// exactly as the server emits it.

const ROOT = path.dirname(path.dirname(path.dirname(fileURLToPath(import.meta.url))))
const FIXTURES = JSON.parse(fs.readFileSync(path.join(ROOT, "test/fixtures/live_fixtures.json"), "utf8"))
const AREA = FIXTURES.cases.find((c) => c.name === "area_stacked")

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))

const BRUSH = `
  <g data-slot="chart-brush" role="group" aria-label="Visible range"
     data-action="pointerdown->poetry--charts--window#startBrush keydown->poetry--charts--window#brushKey">
    <rect data-slot="chart-brush-track" x="12" y="322" width="616" height="30"></rect>
    <rect data-slot="chart-brush-window" tabindex="0" role="slider" aria-label="Range position"
          x="12" y="322" width="616" height="30"></rect>
    <rect data-slot="chart-brush-handle" data-edge="start" tabindex="0" role="slider" aria-label="Start of range"
          x="9" y="322" width="6" height="30"></rect>
    <rect data-slot="chart-brush-handle" data-edge="end" tabindex="0" role="slider" aria-label="End of range"
          x="625" y="322" width="6" height="30"></rect>
  </g>
  <rect data-slot="chart-zoom-selection" x="0" y="5" width="0" height="320" display="none"></rect>
  <g data-slot="chart-zoom-controls" role="group" aria-label="Zoom">
    ${["in", "out", "reset"].map((zoom) => `
      <g data-slot="chart-zoom-button" data-zoom="${zoom}" role="button" tabindex="0"
         data-action="click->poetry--charts--window#zoom keydown->poetry--charts--window#zoomKey"><rect></rect></g>`).join("")}
  </g>`

const STATUS = '<span data-slot="chart-window-status" role="status" aria-live="polite"></span>'

describe("poetry--charts--window", () => {
  let application
  let frame

  beforeEach(async () => {
    globalThis.matchMedia = () => ({ matches: true }) // snap renders
    document.body.innerHTML = `<div data-chart="chart-live-a">${AREA.frame_a}</div>`
    frame = document.querySelector("[data-controller]")
    frame.setAttribute("data-controller", `${frame.getAttribute("data-controller")} poetry--charts--window`)
    frame.setAttribute("data-poetry--charts--window-zoom-value", "true")
    frame.setAttribute("data-poetry--charts--window-plot-value", "[12, 628, 5, 325]")
    frame.setAttribute("data-poetry--charts--window-brush-value", "[12, 322, 616, 30]")
    frame.setAttribute("data-poetry--charts--window-showing-text-value", "Showing {from} to {to}")
    const svg = frame.querySelector("svg")
    svg.insertAdjacentHTML("beforeend", BRUSH)
    svg.insertAdjacentHTML("afterend", STATUS)
    svg.setAttribute(
      "data-action",
      `${svg.getAttribute("data-action") ?? ""} pointerdown->poetry--charts--window#startZoom ` +
        "dblclick->poetry--charts--window#reset"
    )
    // clientX == viewBox x under a 640-wide rect at origin.
    svg.getBoundingClientRect = () => ({ left: 0, top: 0, width: 640, height: 360 })

    application = Application.start()
    registerPoetryChartsControllers(application)
    await nextFrame()
    return async () => {
      application?.stop()
      document.body.replaceChildren()
      delete globalThis.matchMedia
      await nextFrame()
    }
  })

  const payload = () => JSON.parse(frame.querySelector('[data-slot="chart-live-payload"]').textContent)
  const tickCount = () => frame.querySelectorAll('[data-slot="chart-x-axis"] text').length

  it("dragging the end handle narrows the window and slices the chart", async () => {
    expect(tickCount()).toBe(6)

    const handle = frame.querySelector('[data-slot="chart-brush-handle"][data-edge="end"]')
    handle.dispatchEvent(new MouseEvent("pointerdown", { bubbles: true, clientX: 628 }))
    // 616px track over 5 index steps: -370px ~ -3 indexes -> window [0, 2].
    window.dispatchEvent(new MouseEvent("pointermove", { clientX: 258 }))
    window.dispatchEvent(new MouseEvent("pointerup", { clientX: 258 }))
    await nextFrame()

    expect(payload().frame.window).toEqual([0, 2])
    expect(tickCount()).toBe(3)
    // The strip repainted: the window rect shrank to 2/5 of the track.
    const windowRect = frame.querySelector('[data-slot="chart-brush-window"]')
    expect(Number(windowRect.getAttribute("width"))).toBeCloseTo(616 * (2 / 5), 1)
  })

  it("drag-zoom on the plot selects an index range; double-click resets", async () => {
    const svg = frame.querySelector("svg")
    // Drag across the middle: x 135 -> 382 over plot [12, 628] and 6
    // categories -> indexes 1..3.
    svg.dispatchEvent(new MouseEvent("pointerdown", { bubbles: true, clientX: 135 }))
    window.dispatchEvent(new MouseEvent("pointermove", { clientX: 382 }))
    const selection = frame.querySelector('[data-slot="chart-zoom-selection"]')
    expect(selection.getAttribute("display")).toBe(null) // visible mid-drag
    window.dispatchEvent(new MouseEvent("pointerup", { clientX: 382 }))
    await nextFrame()

    expect(payload().frame.window).toEqual([1, 3])
    expect(tickCount()).toBe(3)
    expect(selection.getAttribute("display")).toBe("none")

    svg.dispatchEvent(new MouseEvent("dblclick", { bubbles: true }))
    await nextFrame()

    expect(payload().frame.window).toEqual([0, 5])
    expect(tickCount()).toBe(6)
  })

  // A drag is never the only way to move the window. Six months of data:
  // the window is [0, 5] to begin with.
  const part = (selector) => frame.querySelector(selector)
  const startHandle = () => part('[data-slot="chart-brush-handle"][data-edge="start"]')
  const endHandle = () => part('[data-slot="chart-brush-handle"][data-edge="end"]')
  const windowSlider = () => part('[data-slot="chart-brush-window"]')
  const button = (zoom) => part(`[data-slot="chart-zoom-button"][data-zoom="${zoom}"]`)
  const key = (node, name) => {
    const event = new KeyboardEvent("keydown", { key: name, bubbles: true, cancelable: true })
    node.dispatchEvent(event)
    return event
  }
  const values = (node) => ["aria-valuemin", "aria-valuenow", "aria-valuemax"].map((name) => Number(node.getAttribute(name)))

  it("says each slider's value, bounds and words as soon as it connects", () => {
    expect(values(startHandle())).toEqual([0, 0, 5])
    expect(values(endHandle())).toEqual([0, 5, 5])
    expect(values(windowSlider())).toEqual([0, 0, 0])
    expect(startHandle().getAttribute("aria-valuetext")).toBe("January")
    expect(endHandle().getAttribute("aria-valuetext")).toBe("June")
    expect(windowSlider().getAttribute("aria-valuetext")).toBe("January to June")
  })

  it("a handle's keys move its edge a point at a time and never across the other", async () => {
    expect(key(endHandle(), "ArrowLeft").defaultPrevented).toBe(true)
    key(endHandle(), "ArrowLeft")
    await nextFrame()
    expect(payload().frame.window).toEqual([0, 3])
    expect(tickCount()).toBe(4)

    key(startHandle(), "End") // as far as the other edge, no further
    await nextFrame()
    expect(payload().frame.window).toEqual([3, 3])

    key(startHandle(), "Home")
    key(endHandle(), "End")
    await nextFrame()
    expect(payload().frame.window).toEqual([0, 5])
    expect(key(endHandle(), "a").defaultPrevented, "other keys are left alone").toBe(false)
  })

  it("the window's keys shift the whole window and keep its span", async () => {
    key(endHandle(), "ArrowLeft")
    key(endHandle(), "ArrowLeft")
    key(endHandle(), "ArrowLeft") // [0, 2]
    key(windowSlider(), "ArrowRight")
    await nextFrame()
    expect(payload().frame.window).toEqual([1, 3])

    key(windowSlider(), "End")
    await nextFrame()
    expect(payload().frame.window).toEqual([3, 5])
    expect(values(windowSlider())).toEqual([0, 3, 3])
    expect(windowSlider().getAttribute("aria-valuetext")).toBe("April to June")

    key(windowSlider(), "ArrowRight")
    await nextFrame()
    expect(payload().frame.window, "nothing past the end").toEqual([3, 5])
  })

  it("a press on the track outside the window brings the window there", async () => {
    key(endHandle(), "Home") // [0, 0]
    key(endHandle(), "ArrowRight") // [0, 1]
    await nextFrame()

    // 616px over 5 steps: x 505 is index 4; a span of 1 centres to [3, 4].
    part('[data-slot="chart-brush-track"]').dispatchEvent(new MouseEvent("pointerdown", { bubbles: true, clientX: 505 }))
    window.dispatchEvent(new MouseEvent("pointerup", { clientX: 505 }))
    await nextFrame()

    expect(payload().frame.window).toEqual([3, 4])
  })

  it("the zoom buttons narrow, widen and show everything, by a click or by Enter and Space", async () => {
    expect(button("out").getAttribute("aria-disabled"), "nothing wider than everything").toBe("true")
    expect(button("out").hasAttribute("data-disabled"), "the same state, for the stylesheet").toBe(true)
    expect(button("reset").getAttribute("aria-disabled")).toBe("true")
    expect(button("in").hasAttribute("aria-disabled")).toBe(false)

    button("in").dispatchEvent(new MouseEvent("click", { bubbles: true }))
    await nextFrame()
    expect(payload().frame.window).toEqual([1, 4])
    expect(button("out").hasAttribute("aria-disabled")).toBe(false)
    expect(button("out").hasAttribute("data-disabled")).toBe(false)

    expect(key(button("in"), "Enter").defaultPrevented).toBe(true)
    await nextFrame()
    expect(payload().frame.window).toEqual([2, 3])
    expect(button("in").getAttribute("aria-disabled"), "two points is as near as it goes").toBe("true")

    key(button("in"), " ")
    await nextFrame()
    expect(payload().frame.window, "a button with nothing to do does nothing").toEqual([2, 3])

    key(button("out"), " ")
    await nextFrame()
    expect(payload().frame.window).toEqual([1, 4])

    button("reset").dispatchEvent(new MouseEvent("click", { bubbles: true }))
    await nextFrame()
    expect(payload().frame.window).toEqual([0, 5])
    expect(key(button("in"), "Tab").defaultPrevented, "other keys are left alone").toBe(false)
  })

  it("a press on a zoom button starts no drag on the plot", () => {
    button("in").dispatchEvent(new MouseEvent("pointerdown", { bubbles: true, clientX: 300 }))
    window.dispatchEvent(new MouseEvent("pointermove", { clientX: 500 }))

    expect(part('[data-slot="chart-zoom-selection"]').getAttribute("display")).toBe("none")
    window.dispatchEvent(new MouseEvent("pointerup", { clientX: 500 }))
  })

  it("says the range after a move made without a drag, and nothing after a drag", async () => {
    const status = part('[data-slot="chart-window-status"]')

    key(endHandle(), "ArrowLeft")
    await new Promise((resolve) => setTimeout(resolve, 50))
    expect(status.textContent).toBe("Showing January to May")

    // What was said is not of the window a drag shows.
    endHandle().dispatchEvent(new MouseEvent("pointerdown", { bubbles: true, clientX: 505 }))
    window.dispatchEvent(new MouseEvent("pointermove", { clientX: 258 }))
    window.dispatchEvent(new MouseEvent("pointerup", { clientX: 258 }))
    await new Promise((resolve) => setTimeout(resolve, 50))
    expect(status.textContent, "the slider's own value is what a drag changes").toBe("")
  })

  describe("a Turbo morph", () => {
    // The chart as the server renders it: what stood before anyone touched it.
    let served
    const slider = (edge) => frame.querySelector(`[data-slot="chart-brush-handle"][data-edge="${edge}"]`)
    const legend = () => frame.querySelector('[data-slot="chart-legend-item"]')
    const press = (node, key) => node.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }))
    const morph = (change = () => {}) => {
      const next = served.cloneNode(true)
      const script = next.querySelector('[data-slot="chart-live-payload"]')
      const sent = JSON.parse(script.textContent)
      change(sent)
      script.textContent = JSON.stringify(sent)
      return morphChildren({ children: [frame] }, next.outerHTML)
    }

    beforeEach(async () => {
      frame.insertAdjacentHTML("beforeend", `<button data-slot="chart-legend-item" data-key="desktop"
        data-action="poetry--charts--live#toggleSeries" data-poetry--charts--live-key-param="desktop"></button>`)
      await nextFrame()
      served = frame.cloneNode(true)
      for (const node of served.querySelectorAll('[data-slot^="chart-brush"], [data-slot="chart-zoom-button"]')) {
        for (const name of ["aria-valuenow", "aria-valuetext", "aria-disabled", "data-disabled"]) node.removeAttribute(name)
      }
    })

    it("says again what the sliders and the zoom buttons do, where no one moved the window", async () => {
      await morph()

      expect(slider("start").getAttribute("aria-valuetext")).toBe("January")
      expect(slider("end").getAttribute("aria-valuenow")).toBe("5")
      expect(frame.querySelector('[data-zoom="out"]').getAttribute("aria-disabled")).toBe("true")
      expect(payload().frame.window ?? null).toBeNull()
    })

    it("keeps the window a person set, over the server's new data", async () => {
      press(slider("start"), "ArrowRight")
      press(slider("start"), "ArrowRight")
      await morph((sent) => { sent.spec.data = AREA.data_b })

      expect(payload().frame.window).toEqual([2, 5])
      expect(payload().spec.data).toEqual(AREA.data_b)
      expect(tickCount()).toBe(4)
      expect(slider("start").getAttribute("aria-valuetext")).toBe("March")
      expect(Number(slider("start").getAttribute("x"))).toBeCloseTo(12 + 616 * (2 / 5) - 3, 1)

      // Fewer rows than the window reaches: it ends where they do.
      await morph((sent) => { sent.spec.data = sent.spec.data.slice(0, 4) })
      expect(payload().frame.window).toEqual([2, 3])
    })

    it("gives way to another window the server renders", async () => {
      press(slider("start"), "ArrowRight")
      await morph((sent) => { sent.frame.window = [0, 2] })
      expect(payload().frame.window).toEqual([0, 2])
      await morph((sent) => { sent.frame.window = [0, 2] })
      expect(payload().frame.window).toEqual([0, 2])
      expect(slider("end").getAttribute("aria-valuetext")).toBe("March")
    })

    it("leaves the range that was said standing, and says it again only where it is another", async () => {
      const status = part('[data-slot="chart-window-status"]')
      const said = []
      const landed = new MutationObserver((records) => {
        for (const record of records) for (const node of record.addedNodes) said.push(node.textContent)
      })
      landed.observe(status, { childList: true })
      const settled = () => new Promise((resolve) => setTimeout(resolve, 50))

      // Nothing was said: nothing is.
      await morph((sent) => { sent.frame.window = [0, 4] })
      await settled()
      expect([status.textContent, said]).toEqual(["", []])

      press(slider("start"), "ArrowRight")
      await settled()
      await morph((sent) => { sent.frame.window = [0, 4] })
      await settled()
      expect([status.textContent, said]).toEqual(["Showing February to May", ["Showing February to May"]])

      await morph((sent) => { sent.frame.window = [0, 2] })
      expect([status.textContent, said.length]).toEqual(["Showing January to March", 2])

      // A morph between a move and its words: they are of the window shown.
      press(slider("end"), "ArrowRight")
      await morph((sent) => { sent.frame.window = [1, 2] })
      await settled()
      expect([status.textContent, said.length]).toEqual(["Showing February to March", 3])
      landed.disconnect()
    })

    it("keeps the series a person hid out, with its legend item, and a press brings it back", async () => {
      const desktop = () => frame.querySelector('path[data-slot="chart-area"][data-key="desktop"]').style.display
      legend().click()
      await morph()

      expect(legend().hasAttribute("data-hidden")).toBe(true)
      expect(payload().frame.hidden).toEqual(["desktop"])
      expect(desktop()).toBe("none")

      legend().click()
      await morph()
      expect(legend().hasAttribute("data-hidden")).toBe(false)
      expect(desktop()).toBe("")
    })
  })
})
