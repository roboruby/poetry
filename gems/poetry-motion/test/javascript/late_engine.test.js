import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"

// The engine is fetched the first time an effect asks for it, so a change
// on the page can come before it. What a person sees in that wait, and when
// the fetch fails, is these tests' matter: the engine here comes when a
// test says so, or not at all.

const engine = vi.hoisted(() => ({ fail: null }))

vi.mock("@poetry/motion/load_engine", () => ({
  loadEngine: () => new Promise((_resolve, reject) => { engine.fail = () => reject(new Error("offline")) })
}))

import LayoutGroupController from "@poetry/motion/layout_group_controller"
import NumberTickerController from "@poetry/motion/number_ticker_controller"

const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms))
let application
let warned

beforeEach(() => {
  window.matchMedia = vi.fn(() => ({ matches: false, addEventListener: () => {} }))
  warned = vi.spyOn(console, "warn").mockImplementation(() => {})
  engine.fail = null
  application = Application.start()
  application.register("poetry--motion--number-ticker", NumberTickerController)
  application.register("poetry--motion--layout-group", LayoutGroupController)
})

afterEach(() => {
  application.stop()
  document.body.innerHTML = ""
  vi.restoreAllMocks()
})

describe("a number that changes before the engine is here", () => {
  const mount = async () => {
    document.body.innerHTML = `
      <span data-controller="poetry--motion--number-ticker" data-poetry--motion--number-ticker-value-value="1200"
            data-poetry--motion--number-ticker-from-value="1200" data-poetry--motion--number-ticker-trigger-value="load">
        <span class="sr-only" data-poetry--motion--number-ticker-target="reader">1,200</span>
        <span aria-hidden="true" data-poetry--motion--number-ticker-target="display">1,200</span>
      </span>`
    await wait(10)
    const root = document.body.firstElementChild
    return { root, display: root.querySelector("[aria-hidden]"), reader: root.querySelector(".sr-only") }
  }
  // As a Turbo morph does it: the server's text and the new value together.
  const morph = ({ root, display, reader }) => {
    display.textContent = reader.textContent = "2,400"
    root.setAttribute("data-poetry--motion--number-ticker-value-value", "2400")
  }

  it("stays on the number that was showing, which the count starts from", async () => {
    const number = await mount()
    morph(number)
    await wait(0)
    expect(number.display.textContent).toBe("1,200")
    expect(number.reader.textContent).toBe("2,400")
  })

  it("ends on the new number when the engine does not load", async () => {
    const number = await mount()
    morph(number)
    await wait(0)
    engine.fail()
    await wait(0)
    expect(number.display.textContent).toBe("2,400")
    expect(warned.mock.calls[0][0]).toContain("poetry--motion--number-ticker")
  })
})

describe("a shared element that moves before the engine is here", () => {
  it("rests at its new place when the engine does not load", async () => {
    document.body.innerHTML = `
      <div data-controller="poetry--motion--layout-group">
        <span data-layout-id="pill" id="a" style="border-radius: 8px"></span>
        <span data-layout-id="pill" id="b" style="border-radius: 8px" hidden></span>
      </div>`
    const [a, b] = ["a", "b"].map((id) => document.getElementById(id))
    const box = (element, left) => () => (element.hidden
      ? { left: 0, top: 0, width: 0, height: 0 } : { left, top: 0, width: 50, height: 20 })
    a.getBoundingClientRect = box(a, 0)
    b.getBoundingClientRect = box(b, 100)
    await wait(10)
    a.hidden = true
    b.hidden = false
    await vi.waitFor(() => expect(b.style.translate).toMatch(/^-100px/))
    engine.fail()
    await wait(0)
    expect(b.getAttribute("style")).toBe("border-radius: 8px;")
    expect(warned.mock.calls[0][0]).toContain("poetry--motion--layout-group")
  })
})
