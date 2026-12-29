import { beforeEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"

// poetry--core--carousel JS-unit: the native scroll-snap engine. What this
// file proves: prev/next page the VIEWPORT by a rect delta (start-aligned,
// scroll-margin-adjusted - never scrollIntoView, whose alignment bubbles
// to ancestors and whose "nearest" no-ops on multi-visible stacks),
// button state follows the nearest-slide index (rect-based, from the edge
// the text starts at) plus the end-of-scroller (contain-scroll parity),
// arrows page per orientation, and the select event carries the index.
// The real snap physics are the platform's (browser rig).

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))
const el = (id) => document.getElementById(id)

const markup = (orientation = "horizontal") => `
  <div id="root" role="region" aria-roledescription="carousel" aria-label="Artwork"
       data-controller="poetry--core--carousel"
       data-poetry--core--carousel-orientation-value="${orientation}"
       data-action="keydown->poetry--core--carousel#keydown">
    <div id="viewport" data-poetry--core--carousel-target="viewport"
         data-action="scroll->poetry--core--carousel#scrolled">
      <div id="slide-0" data-slot="carousel-item"></div>
      <div id="slide-1" data-slot="carousel-item"></div>
      <div id="slide-2" data-slot="carousel-item"></div>
    </div>
    <button id="prev" type="button" data-poetry--core--carousel-target="previous"
            data-action="click->poetry--core--carousel#previous">Prev</button>
    <button id="next" type="button" data-poetry--core--carousel-target="next"
            data-action="click->poetry--core--carousel#next">Next</button>
  </div>`

// jsdom has no layout - stub each slide's rect so "nearest to the
// viewport's start edge" resolves to `current`. Horizontal steps by 300,
// vertical by 100.
const layout = (current, { vertical = false } = {}) => {
  el("viewport").getBoundingClientRect = () => ({ left: 0, top: 0, width: 300, height: 100 })
  ;[0, 1, 2].forEach((index) => {
    el(`slide-${index}`).getBoundingClientRect = () => ({
      left: vertical ? 0 : (index - current) * 300,
      top: vertical ? (index - current) * 100 : 0,
      width: 300, height: 100
    })
  })
}

// The end-of-scroller geometry (#atEnd reads it; jsdom defaults are 0).
const scroller = (viewport, { size, extent, position }) => {
  Object.defineProperties(viewport, {
    scrollWidth: { value: extent, configurable: true },
    scrollHeight: { value: extent, configurable: true },
    clientWidth: { value: size, configurable: true },
    clientHeight: { value: size, configurable: true },
    scrollLeft: { value: position, configurable: true, writable: true },
    scrollTop: { value: position, configurable: true, writable: true }
  })
}

async function mount(orientation = "horizontal") {
  document.body.innerHTML = markup(orientation)
  layout(0, { vertical: orientation === "vertical" })
  el("viewport").scrollBy = vi.fn()
  const application = Application.start()
  registerPoetryControllers(application)
  await nextFrame()
  return application
}

describe("poetry--core--carousel", () => {
  let application

  beforeEach(async () => {
    application = await mount()
    return async () => {
      application.stop()
      document.body.replaceChildren()
      await nextFrame()
    }
  })

  it("connect syncs button state from the current slide", () => {
    expect(el("prev").disabled).toBe(true)
    expect(el("next").disabled).toBe(false)
  })

  it("opens the way to a slide a stream appends to the last one, and closes it when it goes", async () => {
    layout(2)
    el("viewport").dispatchEvent(new Event("scroll"))
    await new Promise((resolve) => setTimeout(resolve, 30))
    expect(el("next").disabled).toBe(true)

    el("viewport").insertAdjacentHTML("beforeend", '<div id="slide-3" data-slot="carousel-item"></div>')
    el("slide-3").getBoundingClientRect = () => ({ left: 300, top: 0, width: 300, height: 100 })
    await nextFrame()
    expect(el("next").disabled).toBe(false)

    el("slide-3").remove()
    await nextFrame()
    expect(el("next").disabled).toBe(true)
  })

  it("next pages the viewport by the target slide's start-aligned delta", () => {
    el("next").click()

    expect(el("viewport").scrollBy).toHaveBeenCalledWith({ behavior: "smooth", left: 300, top: 0 })
  })

  // The four states a person can be in: what the system asks, and what
  // <html> says in data-motion. Headless Chrome never animates a scroll,
  // so what the carousel asks the browser for is held here.
  const STATES = [
    ["with motion", false, null, "smooth"],
    ["under the system's preference", true, null, "auto"],
    ['with motion and data-motion="reduce"', false, "reduce", "auto"],
    ['under the preference and data-motion="full"', true, "full", "smooth"]
  ]
  const enter = (reduced, form) => {
    vi.stubGlobal("matchMedia", (query) => ({ matches: reduced && query === "(prefers-reduced-motion: reduce)" }))
    if (form) document.documentElement.setAttribute("data-motion", form)
    else document.documentElement.removeAttribute("data-motion")
  }
  const leave = () => {
    vi.unstubAllGlobals()
    document.documentElement.removeAttribute("data-motion")
  }

  it("next asks for a smooth scroll where motion is allowed, and for none where it is reduced", () => {
    try {
      for (const [name, reduced, form, behavior] of STATES) {
        enter(reduced, form)
        el("viewport").scrollBy.mockClear()
        el("next").click()

        expect(el("viewport").scrollBy.mock.calls, name).toEqual([[{ behavior, left: 300, top: 0 }]])
      }
    } finally {
      leave()
    }
  })

  it("previous, an arrow key and scrollTo ask as next does", () => {
    const controller = () => application.getControllerForElementAndIdentifier(el("root"), "poetry--core--carousel")
    const asked = () => el("viewport").scrollBy.mock.calls.map(([options]) => options.behavior)

    try {
      for (const [name, reduced, form, behavior] of STATES) {
        enter(reduced, form)
        layout(1)
        el("viewport").scrollBy.mockClear()
        el("prev").disabled = false
        el("prev").click()
        el("root").dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true, cancelable: true }))
        controller().scrollTo(2)

        expect(asked(), name).toEqual([behavior, behavior, behavior])
      }
    } finally {
      leave()
    }
  })

  it("asks at each press: a setting changed while the page is open is followed", () => {
    try {
      enter(false, null)
      el("next").click()
      document.documentElement.setAttribute("data-motion", "reduce")
      el("next").click()
      document.documentElement.removeAttribute("data-motion")
      el("next").click()

      expect(el("viewport").scrollBy.mock.calls.map(([options]) => options.behavior)).toEqual(["smooth", "auto", "smooth"])
    } finally {
      leave()
    }
  })

  it("the delta subtracts the slide's scroll-margin (the snap position, not the border box)", () => {
    // jsdom's cssstyle never parses scroll-margin - impersonate the
    // computed value the browser would report for the gutter item.
    const real = window.getComputedStyle.bind(window)
    vi.spyOn(window, "getComputedStyle").mockImplementation((target, ...rest) =>
      target === el("slide-1") ? { scrollMarginLeft: "-16px", scrollMarginTop: "-16px" } : real(target, ...rest)
    )

    el("next").click()

    expect(el("viewport").scrollBy).toHaveBeenCalledWith({ behavior: "smooth", left: 316, top: 0 })
    vi.restoreAllMocks()
  })

  it("button state follows scrolling from ANY source", async () => {
    layout(2)
    el("viewport").dispatchEvent(new Event("scroll"))
    await new Promise((resolve) => requestAnimationFrame(() => resolve()))

    expect(el("prev").disabled).toBe(false)
    expect(el("next").disabled).toBe(true)
  })

  it("next disables at max scroll even mid-roster (contain-scroll parity)", async () => {
    layout(1)
    scroller(el("viewport"), { size: 300, extent: 900, position: 600 })
    el("viewport").dispatchEvent(new Event("scroll"))
    await new Promise((resolve) => requestAnimationFrame(() => resolve()))

    expect(el("next").disabled).toBe(true)
    expect(el("prev").disabled).toBe(false)
  })

  it("arrows page per orientation", () => {
    el("root").dispatchEvent(
      new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true, cancelable: true })
    )

    expect(el("viewport").scrollBy).toHaveBeenCalled()
  })

  it("select events carry the nearest index", async () => {
    let detail = null
    el("root").addEventListener("poetry:carousel:select", (event) => { detail = event.detail })

    layout(1)
    el("viewport").dispatchEvent(new Event("scroll"))
    await new Promise((resolve) => requestAnimationFrame(() => resolve()))

    expect(detail).toEqual({ index: 1 })
  })

  // Right to left the slides run leftward from the viewport's right edge.
  describe("under dir=rtl", () => {
    const rtl = (current, { widths = [300, 300, 300] } = {}) => {
      el("root").setAttribute("dir", "rtl")
      el("viewport").getBoundingClientRect = () => ({ left: 0, right: 300, top: 0, width: 300, height: 100 })
      ;[0, 1, 2].forEach((index) => {
        const right = 300 + (current - index) * 300
        el(`slide-${index}`).getBoundingClientRect = () => ({
          left: right - widths[index], right, top: 0, width: widths[index], height: 100
        })
      })
      el("viewport").scrollBy.mockClear()
    }
    const press = (key) => {
      const event = new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true })
      el("root").dispatchEvent(event)
      return event
    }

    it("next scrolls to the left, to where the slide's right edge meets the viewport's", () => {
      rtl(0, { widths: [300, 200, 300] })
      el("next").click()

      expect(el("viewport").scrollBy.mock.calls).toEqual([[{ behavior: "smooth", left: -300, top: 0 }]])
    })

    it("the delta takes in the scroll margin on the right", () => {
      rtl(0)
      const real = window.getComputedStyle.bind(window)
      vi.spyOn(window, "getComputedStyle").mockImplementation((target, ...rest) =>
        target === el("slide-1") ? { scrollMarginLeft: "5px", scrollMarginRight: "-16px" } : real(target, ...rest)
      )
      el("next").click()
      vi.restoreAllMocks()

      expect(el("viewport").scrollBy.mock.calls).toEqual([[{ behavior: "smooth", left: -316, top: 0 }]])
    })

    it("ArrowLeft goes on and ArrowRight goes back, as the slides lie", () => {
      rtl(1)

      expect(press("ArrowLeft").defaultPrevented).toBe(true)
      expect(press("ArrowRight").defaultPrevented).toBe(true)
      expect(el("viewport").scrollBy.mock.calls.map(([options]) => options.left)).toEqual([-300, 300])
    })

    it("the current slide is the one nearest the right edge, however wide each is", async () => {
      let detail = null
      rtl(1, { widths: [300, 100, 300] })
      el("root").addEventListener("poetry:carousel:select", (event) => { detail = event.detail })
      el("viewport").dispatchEvent(new Event("scroll"))
      await new Promise((resolve) => requestAnimationFrame(() => resolve()))

      expect(detail).toEqual({ index: 1 })
    })
  })

  describe("vertical", () => {
    beforeEach(async () => {
      application.stop()
      document.body.replaceChildren()
      await nextFrame()
      application = await mount("vertical")
    })

    it("next pages the viewport on the block axis", () => {
      el("next").click()

      expect(el("viewport").scrollBy).toHaveBeenCalledWith({ behavior: "smooth", left: 0, top: 100 })
    })

    it("next pages on the block axis with no motion asked for where it is reduced", () => {
      document.documentElement.setAttribute("data-motion", "reduce")
      try {
        el("next").click()

        expect(el("viewport").scrollBy).toHaveBeenCalledWith({ behavior: "auto", left: 0, top: 100 })
      } finally {
        document.documentElement.removeAttribute("data-motion")
      }
    })

    it("runs downward right to left as well", () => {
      el("root").setAttribute("dir", "rtl")
      el("next").click()
      el("root").dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowLeft", bubbles: true, cancelable: true }))
      el("root").dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true, cancelable: true }))

      expect(el("viewport").scrollBy.mock.calls.map(([options]) => options)).toEqual([
        { behavior: "smooth", left: 0, top: 100 }, { behavior: "smooth", left: 0, top: 100 }
      ])
    })

    it("ArrowDown pages, ArrowRight does not", () => {
      el("root").dispatchEvent(
        new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true, cancelable: true })
      )
      expect(el("viewport").scrollBy).not.toHaveBeenCalled()

      el("root").dispatchEvent(
        new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true, cancelable: true })
      )
      expect(el("viewport").scrollBy).toHaveBeenCalled()
    })
  })
})
