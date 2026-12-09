import { beforeEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"

// poetry--core--select alignItemWithTrigger - the MODE/FALLBACK
// logic only: jsdom has no layout, so every geometry path resolves to the
// Base UI fallback (trigger at 0,0 sits inside the 20px collision
// threshold), which is exactly the branch worth pinning here. The real
// alignment geometry (item text over trigger text, list scroll, viewport
// vars) is browser-proven on the docs /components/select aligned example.

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))
const animationFrame = () => new Promise((resolve) => requestAnimationFrame(() => resolve()))
const el = (id) => document.getElementById(id)

const markup = ({ aligned = false, open = false, popper = false } = {}) => `
  <div id="root" data-slot="select" data-component="select"
       data-controller="poetry--core--select${popper ? " poetry--core--popper" : ""}"
       data-poetry--core--select-open-value="${open}"
       data-poetry--core--select-align-item-with-trigger-value="${aligned}">
    <select id="native" data-slot="select-native" aria-hidden="true" tabindex="-1" name="fruit"
            data-action="change->poetry--core--select#nativeChanged">
      <option value=""></option>
      <option value="apple" selected>Apple</option>
    </select>
    <button type="button" id="trigger" data-slot="select-trigger" role="combobox"
            aria-controls="content" aria-expanded="${open}"
            data-action="poetry--core--select#toggle"${popper ? ' data-poetry--core--popper-target="anchor"' : ""}>
      <span id="display" data-slot="select-value">Apple</span>
    </button>
    <div id="content" data-slot="select-content" role="listbox" tabindex="-1"
         ${open ? "data-open" : "data-closed hidden"}${popper ? ' data-poetry--core--popper-target="content"' : ""}>
      <div id="viewport" data-slot="select-viewport">
        <div id="item-apple" data-slot="select-item" role="option" tabindex="-1"
             data-poetry-collection-item data-value="apple" aria-selected="true" data-selected
             data-action="click->poetry--core--select#commit">
          <span id="text-apple" data-slot="select-item-text">Apple</span>
        </div>
      </div>
    </div>
  </div>`

// jsdom has no layout: a trigger 100px down an 800px viewport, its value
// text, and the popup with its selected row - room for aligned mode to
// place the popup instead of falling back: fixed, at a top it computes.
const layOut = () => {
  const rect = (left, top, width, height) => () =>
    ({ left, top, width, height, right: left + width, bottom: top + height, x: left, y: top })

  Object.defineProperty(document.documentElement, "clientHeight", { configurable: true, value: 800 })
  Object.defineProperty(document.documentElement, "clientWidth", { configurable: true, value: 1024 })
  el("trigger").getBoundingClientRect = rect(16, 100, 120, 36)
  el("display").getBoundingClientRect = rect(28, 108, 60, 20)
  el("content").getBoundingClientRect = rect(16, 140, 140, 80)
  el("text-apple").getBoundingClientRect = rect(28, 150, 60, 20)
}
// A layout that follows the placement: the popup (140px wide, its item's
// text 12px in) lands where its fixed left puts it, shifted by the box
// that contains it (offset), and starts at x 16 before it is placed.
const layOutAcross = ({ trigger, value, offset = 0 }) => {
  const rect = (left, top, width, height) =>
    ({ left, top, width, height, right: left + width, bottom: top + height, x: left, y: top })
  const contentLeft = () => {
    const placed = el("content").style.left

    return placed === "" ? 16 : parseFloat(placed) + offset
  }

  Object.defineProperty(document.documentElement, "clientHeight", { configurable: true, value: 800 })
  Object.defineProperty(document.documentElement, "clientWidth", { configurable: true, value: 1024 })
  el("trigger").getBoundingClientRect = () => rect(trigger, 100, 80, 36)
  el("display").getBoundingClientRect = () => rect(value, 108, 40, 20)
  el("content").getBoundingClientRect = () => rect(contentLeft(), 140, 140, 80)
  el("text-apple").getBoundingClientRect = () => rect(contentLeft() + 12, 150, 60, 20)
}
const placement = (content) =>
  [content.style.position, content.style.top, content.style.left, content.style.height]
const alignedPlacement = (content) => content.style.position === "fixed" && content.style.top !== ""

// jsdom has no CSS engine: the theme's exit animation, declared on the
// content the way the presence helper reads it.
const exitAnimates = (content) => {
  const computed = window.getComputedStyle.bind(window)

  vi.spyOn(window, "getComputedStyle").mockImplementation((element, pseudo) => {
    const style = computed(element, pseudo)

    if (element !== content) return style

    return new Proxy(style, {
      get(target, key) {
        if (key === "animationName") return "exit"
        if (key === "animationDuration") return "0.15s"
        const value = Reflect.get(target, key, target)
        return typeof value === "function" ? value.bind(target) : value
      }
    })
  })
}

async function mount(options = {}, setup = () => {}) {
  document.body.innerHTML = markup(options)
  setup()
  const application = Application.start()
  registerPoetryControllers(application)
  await nextFrame()
  return application
}

const open = async () => {
  el("trigger").click()
  await nextFrame()
  await nextFrame()
}

describe("poetry--core--select alignItemWithTrigger", () => {
  let application

  beforeEach(() => {
    return async () => {
      document.body.replaceChildren()
      await nextFrame()
      application.stop()
      vi.unstubAllGlobals()
      vi.restoreAllMocks()
      delete document.documentElement.clientHeight
      delete document.documentElement.clientWidth
    }
  })

  it("stays a plain popper select when the value is off (the default)", async () => {
    application = await mount({ aligned: false })
    await open()

    expect(el("content").hasAttribute("data-align-item-with-trigger")).toBe(false)
  })

  it("falls back on coarse pointers (the touch delta, Base UI parity)", async () => {
    vi.stubGlobal("matchMedia", vi.fn().mockReturnValue({ matches: true }))
    application = await mount({ aligned: true })
    await open()

    expect(el("content").hasAttribute("data-align-item-with-trigger")).toBe(false)
    expect(el("content").hidden).toBe(false)
  })

  it("collision fallback removes the marker and leaves no aligned styles behind", async () => {
    // jsdom rects are all zeros: triggerRect.top(0) < 20 -> the collision
    // fallback path runs after the marker was set for the measure.
    vi.stubGlobal("matchMedia", vi.fn().mockReturnValue({ matches: false }))
    application = await mount({ aligned: true })
    await open()

    const content = el("content")
    expect(content.hasAttribute("data-align-item-with-trigger")).toBe(false)
    expect(content.style.position).toBe("")
    expect(content.style.height).toBe("")
    expect(content.style.getPropertyValue("--radix-select-trigger-height")).toBe("")
    expect(content.hidden).toBe(false) // the open itself survives the fallback
  })

  it("close clears the aligned state even if a run left it on", async () => {
    application = await mount({ aligned: true })
    await open()

    const content = el("content")
    content.setAttribute("data-align-item-with-trigger", "")
    content.style.position = "fixed"
    content.style.height = "300px"

    el("trigger").click()
    await nextFrame()

    expect(content.hasAttribute("data-align-item-with-trigger")).toBe(false)
    expect(content.style.position).toBe("")
    expect(content.style.height).toBe("")
  })

  it("the exit plays where the aligned popup sits, and aligned mode lets go once it has", async () => {
    vi.stubGlobal("matchMedia", vi.fn().mockReturnValue({ matches: false }))
    application = await mount({ aligned: true }, layOut)
    await open()

    const content = el("content")
    expect(content.hasAttribute("data-align-item-with-trigger")).toBe(true)
    expect(alignedPlacement(content)).toBe(true)
    expect(content.style.animation).toBe("none") // no entrance in aligned mode

    const placed = placement(content)

    exitAnimates(content)
    el("trigger").click()
    await nextFrame()

    // Mid-exit: closed and still showing, where it sat, popper still held
    // off, and the motion the open suppressed given back to the exit.
    expect([content.hasAttribute("data-closed"), content.hidden]).toEqual([true, false])
    expect(placement(content)).toEqual(placed)
    expect(content.hasAttribute("data-align-item-with-trigger")).toBe(true)
    expect([content.style.animation, content.style.transition, content.style.transform]).toEqual(["", "", ""])

    content.dispatchEvent(new Event("animationend"))

    expect(content.hidden).toBe(true)
    expect(content.hasAttribute("data-align-item-with-trigger")).toBe(false)
    expect(placement(content)).toEqual(["", "", "", ""])
  })

  it("a select rendered open is placed aligned once its late portal has run", async () => {
    vi.stubGlobal("matchMedia", vi.fn().mockReturnValue({ matches: false }))
    application = await mount({ aligned: true, open: true }, layOut)
    await animationFrame()
    await nextFrame()

    const content = el("content")
    expect(content.parentElement).toBe(document.body)
    expect(content.hasAttribute("data-align-item-with-trigger")).toBe(true)
    expect(content.hasAttribute("data-side")).toBe(false)
    expect(alignedPlacement(content)).toBe(true)
  })

  it("a select rendered open without the option stays with popper", async () => {
    vi.stubGlobal("matchMedia", vi.fn().mockReturnValue({ matches: false }))
    application = await mount({ aligned: false, open: true }, layOut)
    await animationFrame()
    await nextFrame()

    const content = el("content")
    expect(content.parentElement).toBe(document.body)
    expect(content.hasAttribute("data-align-item-with-trigger")).toBe(false)
    expect(content.style.top).toBe("")
  })

  it("an open that interrupts an aligned exit drops the old placement, and popper places it", async () => {
    vi.stubGlobal("matchMedia", vi.fn().mockReturnValue({ matches: false }))
    application = await mount({ aligned: true, popper: true }, layOut)
    await open()

    const content = el("content")
    expect(content.hasAttribute("data-align-item-with-trigger")).toBe(true)

    exitAnimates(content)
    el("trigger").click()
    await nextFrame()
    expect([content.hasAttribute("data-closed"), content.hidden]).toEqual([true, false])

    const popper = application.getControllerForElementAndIdentifier(el("root"), "poetry--core--popper")
    const reposition = vi.spyOn(popper, "reposition")
    el("root").setAttribute("data-poetry--core--select-align-item-with-trigger-value", "false")
    await nextFrame()
    await open()

    expect([content.hasAttribute("data-open"), content.hidden]).toEqual([true, false])
    expect(content.hasAttribute("data-align-item-with-trigger")).toBe(false)
    expect([content.style.height, content.style.bottom]).toEqual(["", ""])
    expect(reposition).toHaveBeenCalled()
  })

  // The item's text goes over the trigger's, as far as the viewport's
  // side edges let it: 5px in from either.
  it("keeps a wide popup by a trigger at the right edge inside the viewport", async () => {
    vi.stubGlobal("matchMedia", vi.fn().mockReturnValue({ matches: false }))
    application = await mount({ aligned: true }, () => layOutAcross({ trigger: 940, value: 952 }))
    await open()

    expect(alignedPlacement(el("content"))).toBe(true)
    expect(el("content").style.left).toBe(`${1024 - 5 - 140}px`)
  })

  it("keeps the popup by a trigger at the left edge inside the viewport", async () => {
    vi.stubGlobal("matchMedia", vi.fn().mockReturnValue({ matches: false }))
    application = await mount({ aligned: true }, () => layOutAcross({ trigger: 0, value: 12 }))
    await open()

    expect(alignedPlacement(el("content"))).toBe(true)
    expect(el("content").style.left).toBe("5px")
  })

  // A box that contains the fixed popup shifts it: the text still lands
  // on the trigger's, and the edges are kept where the popup lands.
  it("lines the text up through a containing box's offset", async () => {
    vi.stubGlobal("matchMedia", vi.fn().mockReturnValue({ matches: false }))
    application = await mount({ aligned: true }, () => layOutAcross({ trigger: 16, value: 28, offset: 30 }))
    await open()

    expect(el("content").style.left).toBe("-14px")
    expect(el("text-apple").getBoundingClientRect().left).toBe(el("display").getBoundingClientRect().left)
  })
})
