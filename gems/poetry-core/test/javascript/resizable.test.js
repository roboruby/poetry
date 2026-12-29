import { beforeEach, describe, expect, it } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"

// poetry--core--resizable JS-unit: the APG window splitter. What this file
// proves: a drag redistributes the two adjacent panels' flex-grow
// percentages (both panels' min/max honored), arrows step and Home/End
// jump the range, aria-valuenow tracks the preceding panel, and the
// resize event reports all sizes.

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))
const el = (id) => document.getElementById(id)

const markup = () => `
  <div id="group" data-controller="poetry--core--resizable" data-orientation="horizontal"
       data-slot="resizable-panel-group">
    <div id="a" data-slot="resizable-panel" data-min-size="20" style="flex: 50 1 0px"></div>
    <div id="handle" data-slot="resizable-handle" role="separator" tabindex="0" aria-orientation="vertical"
         data-action="pointerdown->poetry--core--resizable#dragStart
                      pointermove->poetry--core--resizable#dragMove
                      pointerup->poetry--core--resizable#dragEnd
                      keydown->poetry--core--resizable#keydown"></div>
    <div id="b" data-slot="resizable-panel" data-min-size="20" style="flex: 50 1 0px"></div>
  </div>`

const pointer = (type, target, { x = 0, id = 1 } = {}) => {
  const event = new MouseEvent(type, { bubbles: true, cancelable: true, clientX: x, button: 0 })
  Object.defineProperty(event, "pointerId", { value: id })
  Object.defineProperty(event, "pointerType", { value: "touch" })
  target.dispatchEvent(event)
}

const sizes = () => [parseFloat(el("a").style.flexGrow), parseFloat(el("b").style.flexGrow)]

async function mount() {
  document.body.innerHTML = markup()
  Element.prototype.setPointerCapture ||= () => {}
  el("group").getBoundingClientRect = () => ({ left: 0, top: 0, width: 400, height: 200 })
  const application = Application.start()
  registerPoetryControllers(application)
  await nextFrame()
  return application
}

describe("poetry--core--resizable", () => {
  let application

  beforeEach(async () => {
    application = await mount()
    return async () => {
      application.stop()
      document.body.replaceChildren()
      await nextFrame()
    }
  })

  it("connect reflects the preceding panel onto the handle", () => {
    const handle = el("handle")

    expect(handle.getAttribute("aria-valuenow")).toBe("50")
    expect(handle.getAttribute("aria-valuemin")).toBe("20")
    expect(handle.getAttribute("aria-valuemax")).toBe("90")
  })

  it("a drag redistributes the two adjacent panels", () => {
    pointer("pointerdown", el("handle"), { x: 200 })
    pointer("pointermove", el("handle"), { x: 240 }) // +40px of 400 = +10%

    expect(sizes()).toEqual([60, 40])
    expect(el("handle").getAttribute("aria-valuenow")).toBe("60")
  })

  it("min sizes clamp the drag for BOTH panels", () => {
    pointer("pointerdown", el("handle"), { x: 200 })
    pointer("pointermove", el("handle"), { x: 390 }) // would leave b at 2.5%

    expect(sizes()).toEqual([80, 20], "b's min-size (20) holds the line")
  })

  it("arrows step and Home/End jump the range", () => {
    const handle = el("handle")

    handle.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true, cancelable: true }))

    expect(sizes()).toEqual([55, 45])

    handle.dispatchEvent(new KeyboardEvent("keydown", { key: "Home", bubbles: true, cancelable: true }))

    expect(sizes()).toEqual([20, 80], "Home collapses the preceding panel to its min")

    handle.dispatchEvent(new KeyboardEvent("keydown", { key: "End", bubbles: true, cancelable: true }))

    expect(sizes()).toEqual([80, 20], "End gives the preceding panel everything the next one can spare")
  })

  it("the resize event reports every panel's size", () => {
    let detail = null
    el("group").addEventListener("poetry:resizable:resize", (event) => { detail = event.detail })

    el("handle").dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowLeft", bubbles: true, cancelable: true }))

    expect(detail).toEqual({ sizes: [45, 55] })
  })

  describe("with sizes that do not add up to 100", () => {
    const press = (key) => el("handle").dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }))
    const start = async (a, b) => {
      el("group").removeAttribute("data-controller")
      await nextFrame()
      el("a").style.flexGrow = a
      el("b").style.flexGrow = b
      el("group").setAttribute("data-controller", "poetry--core--resizable")
      await nextFrame()
    }

    it("the handle says the share its panel is drawn at, and nothing is written until a resize", async () => {
      await start(25, 50)

      expect(el("handle").getAttribute("aria-valuenow")).toBe("33")
      expect(sizes()).toEqual([25, 50])
      pointer("pointerdown", el("handle"), { x: 200 })
      expect(sizes()).toEqual([25, 50])
    })

    it("a drag goes as far as the pointer, and the sizes are percentages from then on", async () => {
      await start(25, 50)
      let detail = null
      el("group").addEventListener("poetry:resizable:resize", (event) => { detail = event.detail })

      pointer("pointerdown", el("handle"), { x: 200 })
      pointer("pointermove", el("handle"), { x: 240 }) // +10% of the group

      expect(sizes()).toEqual([43.33, 56.67])
      expect(detail).toEqual({ sizes: [43.33, 56.67] })
      expect(el("handle").getAttribute("aria-valuenow")).toBe("43")
    })

    it("the keys step and jump by percentages, within the bounds the handle says", async () => {
      await start(100, 100)

      press("ArrowRight")
      expect(sizes()).toEqual([55, 45])
      press("Home")
      expect(sizes()).toEqual([20, 80])
      press("End")
      expect(sizes()).toEqual([80, 20])
    })

    it("a third panel keeps the share it is drawn at", async () => {
      await start(10, 20)
      el("b").insertAdjacentHTML("afterend", '<div id="c" data-slot="resizable-panel" style="flex: 30 1 0px"></div>')

      press("ArrowRight")
      expect([...sizes(), parseFloat(el("c").style.flexGrow)]).toEqual([21.67, 28.33, 50])
    })

    it("shares rounded to a hair off 100 are percentages as they are", async () => {
      await start(33.33, 66.66)

      press("ArrowRight")
      expect(sizes()).toEqual([38.33, 61.66])
    })
  })

  describe("under dir=\"rtl\", where the preceding panel is on the right", () => {
    const press = (key) => el("handle").dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }))

    beforeEach(() => { el("group").setAttribute("dir", "rtl") })

    it("an arrow sends the handle to its side, and Home and End keep their ends of the range", () => {
      press("ArrowRight")
      expect(sizes()).toEqual([45, 55])
      expect(el("handle").getAttribute("aria-valuenow")).toBe("45")

      press("ArrowLeft")
      press("ArrowLeft")
      expect(sizes()).toEqual([55, 45])

      press("Home")
      expect(sizes()).toEqual([20, 80])
      press("End")
      expect(sizes()).toEqual([80, 20])
    })

    it("a drag to the left widens it", () => {
      pointer("pointerdown", el("handle"), { x: 200 })
      pointer("pointermove", el("handle"), { x: 160 }) // -40px of 400

      expect(sizes()).toEqual([60, 40])
      expect(el("handle").getAttribute("aria-valuenow")).toBe("60")
    })

    it("a vertical group goes up and down as before", () => {
      el("group").setAttribute("data-poetry--core--resizable-orientation-value", "vertical")

      press("ArrowLeft")
      press("ArrowRight")
      expect(sizes()).toEqual([50, 50])
      press("ArrowDown")
      expect(sizes()).toEqual([55, 45])
    })
  })
})
