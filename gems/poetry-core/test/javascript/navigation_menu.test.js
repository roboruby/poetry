import { beforeEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { prepareMorph } from "@poetry/controllers/helpers/morph_panels"

// The viewport tests mount the popper on the nav root; jsdom computes no
// layout, so the vendored floating-ui is mocked (the popper suite's own
// convention) - real positioning is the browser rig's job.
vi.mock("@poetry/controllers/vendor/floating_ui_dom", () => {
  const middleware = () => vi.fn(() => ({}))

  return {
    computePosition: vi.fn(async () => ({
      x: 0, y: 40, placement: "bottom-start", strategy: "absolute", middlewareData: {}
    })),
    autoUpdate: vi.fn((_reference, _content, update) => {
      update()
      return () => {}
    }),
    offset: middleware(),
    shift: middleware(),
    flip: middleware(),
    size: middleware(),
    arrow: middleware(),
    hide: middleware(),
    limitShift: vi.fn(() => ({}))
  }
})

// poetry--core--navigation-menu JS-unit: the disclosure-bar coordinator.
// What this file proves: click toggling with ONE panel open at a time
// (the vocabulary flip: aria-expanded + data-popup-open on triggers,
// presence pair + hidden on panels), hover intent (cold entry waits the
// open delay; switching while open is instant; leave waits the close
// delay), Esc closing + refocusing the trigger, focus-out closing,
// outside press closing, and arrow keys moving between the bar's stops
// WITHOUT any tabindex management (a disclosure, not a menu).

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))
const el = (id) => document.getElementById(id)

const item = (value, { link = false, disabled = false } = {}) => link
  ? `<div id="item-${value}" data-slot="navigation-menu-item" data-value="${value}" class="relative">
       <a id="link-${value}" href="/${value}">${value}</a>
     </div>`
  : `<div id="item-${value}" data-slot="navigation-menu-item" data-value="${value}" class="relative"
         data-action="pointerenter->poetry--core--navigation-menu#scheduleOpen
                      pointerleave->poetry--core--navigation-menu#scheduleClose">
       <button id="trigger-${value}" type="button" data-slot="navigation-menu-trigger"
               aria-expanded="false" aria-controls="panel-${value}"${disabled ? " disabled data-disabled" : ""}
               data-action="click->poetry--core--navigation-menu#toggle">${value}</button>
       <div id="panel-${value}" data-slot="navigation-menu-content" data-closed hidden>
         <a href="/${value}/one">${value} one</a>
       </div>
     </div>`

const markup = () => `
  <nav id="root" aria-label="Main" data-controller="poetry--core--navigation-menu"
       data-action="keydown->poetry--core--navigation-menu#keydown
                    focusout->poetry--core--navigation-menu#focusLeft">
    <div data-slot="navigation-menu-list">
      ${item("products")}
      ${item("solutions")}
      ${item("docs", { link: true })}
    </div>
  </nav>
  <button id="elsewhere" type="button">Elsewhere</button>`

const hover = (type, target) => {
  const event = new MouseEvent(type, { bubbles: true })
  Object.defineProperty(event, "pointerType", { value: "mouse" })
  target.dispatchEvent(event)
}

const stateOf = (value) => ({
  expanded: el(`trigger-${value}`)?.getAttribute("aria-expanded"),
  popupOpen: el(`trigger-${value}`)?.hasAttribute("data-popup-open"),
  hidden: el(`panel-${value}`)?.hidden
})

async function mount() {
  document.body.innerHTML = markup()
  const application = Application.start()
  registerPoetryControllers(application)
  await nextFrame()
  return application
}

describe("poetry--core--navigation-menu", () => {
  let application

  beforeEach(async () => {
    application = await mount()
    // Fake timers only AFTER Stimulus has booted (the Tabs lesson).
    vi.useFakeTimers()
    return async () => {
      vi.useRealTimers()
      application.stop()
      document.body.replaceChildren()
      await nextFrame()
    }
  })

  it("click opens with the full vocabulary; a second click closes", () => {
    el("trigger-products").click()

    expect(stateOf("products")).toEqual({ expanded: "true", popupOpen: true, hidden: false })

    el("trigger-products").click()

    expect(stateOf("products")).toEqual({ expanded: "false", popupOpen: false, hidden: true })
  })

  it("only one panel is open at a time", () => {
    el("trigger-products").click()
    el("trigger-solutions").click()

    expect(stateOf("solutions").hidden).toBe(false)
    expect(stateOf("products")).toEqual({ expanded: "false", popupOpen: false, hidden: true })
  })

  it("hover waits the open delay cold, switches instantly while open", () => {
    hover("pointerenter", el("item-products"))

    expect(stateOf("products").hidden).toBe(true, "intent delay - not yet")
    vi.advanceTimersByTime(60)
    expect(stateOf("products").hidden).toBe(false)

    hover("pointerenter", el("item-solutions"))
    vi.advanceTimersByTime(0)

    expect(stateOf("solutions").hidden).toBe(false, "already open - instant switch")
    expect(stateOf("products").hidden).toBe(true)
  })

  it("leaving waits the close delay - re-entering cancels it", () => {
    el("trigger-products").click()
    hover("pointerleave", el("item-products"))
    vi.advanceTimersByTime(100)

    expect(stateOf("products").hidden).toBe(false, "still inside the close window")

    hover("pointerenter", el("item-products"))
    vi.advanceTimersByTime(500)

    expect(stateOf("products").hidden).toBe(false, "re-entry cancelled the close")
  })

  // A press as a hand makes one: the pointer has come to the trigger, and
  // what its arrival opens is open by the time the button goes down.
  describe("a press on a trigger the pointer has just come to", () => {
    const press = (id) => el(id).dispatchEvent(new MouseEvent("click", { bubbles: true, detail: 1 }))
    const arrive = (value) => {
      hover("pointerenter", el(`item-${value}`))
      vi.advanceTimersByTime(60)
    }

    it.each([["another panel is open", true], ["the menu is closed", false]])(
      "leaves the panel its arrival opened open where %s, and the next press closes it", (_name, open) => {
        if (open) el("trigger-products").click()
        arrive("solutions")
        expect(stateOf("solutions").expanded, "opened by the arrival").toBe("true")

        press("trigger-solutions")

        expect(stateOf("solutions")).toEqual({ expanded: "true", popupOpen: true, hidden: false })
        expect(stateOf("products").expanded).toBe("false")

        press("trigger-solutions")

        expect(stateOf("solutions")).toEqual({ expanded: "false", popupOpen: false, hidden: true })
      }
    )

    it("closes a panel a press opened, though the pointer left it and came back", () => {
      press("trigger-products")
      hover("pointerleave", el("item-products"))
      arrive("products")

      press("trigger-products")

      expect(stateOf("products").expanded).toBe("false")
    })

    it("opens a panel the pointer was too quick for, and the next press closes it", () => {
      hover("pointerenter", el("item-products"))
      press("trigger-products")
      expect(stateOf("products").expanded).toBe("true")

      press("trigger-products")

      expect(stateOf("products").expanded).toBe("false")
    })

    it("is the pointer's: a key on the trigger closes what an arrival opened", () => {
      arrive("products")

      el("trigger-products").click() // detail 0, as a click from Enter or Space is

      expect(stateOf("products").expanded).toBe("false")
    })
  })

  it("Escape closes and refocuses the open trigger", () => {
    el("trigger-products").click()
    el("root").dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true }))

    expect(stateOf("products").hidden).toBe(true)
    expect(document.activeElement).toBe(el("trigger-products"))
  })

  it("focus leaving the bar closes it", () => {
    el("trigger-products").click()
    el("root").dispatchEvent(new FocusEvent("focusout", { bubbles: true, relatedTarget: el("elsewhere") }))

    expect(stateOf("products").hidden).toBe(true)
  })

  it("an outside press closes; presses inside do not", () => {
    el("trigger-products").click()

    el("panel-products").dispatchEvent(new MouseEvent("pointerdown", { bubbles: true }))
    expect(stateOf("products").hidden).toBe(false)

    document.body.dispatchEvent(new MouseEvent("pointerdown", { bubbles: true }))
    expect(stateOf("products").hidden).toBe(true)
  })

  it("ArrowDown opens the focused trigger's panel and leaves focus on the trigger", () => {
    const arrowDown = () => new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true, cancelable: true })
    el("trigger-products").focus()
    const opening = arrowDown()
    el("trigger-products").dispatchEvent(opening)

    expect(opening.defaultPrevented).toBe(true)
    expect(stateOf("products")).toEqual({ expanded: "true", popupOpen: true, hidden: false })
    expect(document.activeElement).toBe(el("trigger-products"), "focus stays on the trigger - Tab enters the panel")

    // Again on the open trigger: still open, never a toggle.
    el("trigger-products").dispatchEvent(arrowDown())
    expect(stateOf("products").expanded).toBe("true")

    // A top-level link is not a trigger: the key passes through untouched.
    const onLink = arrowDown()
    el("link-docs").dispatchEvent(onLink)
    expect(onLink.defaultPrevented).toBe(false)
  })

  it("removing the open item closes cleanly and the next trigger opens fresh", async () => {
    el("trigger-products").click()
    expect(stateOf("products").expanded).toBe("true")

    el("item-products").remove()
    await Promise.resolve() // MutationObserver delivery (a microtask)
    await Promise.resolve()

    document.body.dispatchEvent(new MouseEvent("pointerdown", { bubbles: true })) // never throws on the vanished trigger
    el("trigger-solutions").click()
    expect(stateOf("solutions").expanded).toBe("true")
  })

  it("arrows move between triggers AND top-level links, no tabindex writes", () => {
    el("trigger-products").focus()
    el("trigger-products")
      .dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true, cancelable: true }))

    expect(document.activeElement).toBe(el("trigger-solutions"))

    el("trigger-solutions")
      .dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true, cancelable: true }))

    expect(document.activeElement).toBe(el("link-docs"), "plain links are arrow stops too")
    expect(el("trigger-products").hasAttribute("tabindex")).toBe(false, "a disclosure never roves tabindex")
  })

  it("under dir=rtl an arrow goes to the stop on its side: the next is to the left", () => {
    el("root").setAttribute("dir", "rtl")
    const press = (id, key) =>
      el(id).dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }))

    el("trigger-products").focus()
    press("trigger-products", "ArrowRight")
    expect(document.activeElement).toBe(el("trigger-products"))

    press("trigger-products", "ArrowLeft")
    expect(document.activeElement).toBe(el("trigger-solutions"))

    press("trigger-solutions", "ArrowRight")
    expect(document.activeElement).toBe(el("trigger-products"))
  })
})

// -- the morphing viewport --------------------------------------------------

const viewportMarkup = () => `
  <nav id="root" aria-label="Main" data-viewport="true"
       data-controller="poetry--core--navigation-menu poetry--core--popper"
       data-poetry--core--popper-strategy-value="absolute"
       data-action="keydown->poetry--core--navigation-menu#keydown
                    focusout->poetry--core--navigation-menu#focusLeft">
    <div data-slot="navigation-menu-list">
      ${item("products")}
      ${item("solutions")}
    </div>
    <div id="positioner" data-slot="navigation-menu-positioner" hidden
         data-poetry--core--popper-target="content"
         data-action="pointerenter->poetry--core--navigation-menu#cancelClose
                      pointerleave->poetry--core--navigation-menu#scheduleClose">
      <div id="popup" data-slot="navigation-menu-popup" data-closed>
        <div id="viewport" data-slot="navigation-menu-viewport"></div>
      </div>
    </div>
  </nav>`

async function mountViewport() {
  document.body.innerHTML = viewportMarkup()
  // Deterministic trigger geometry so the direction stamp has a delta.
  el("trigger-products").getBoundingClientRect = () => ({ left: 0, top: 0, right: 80, bottom: 36, width: 80, height: 36 })
  el("trigger-solutions").getBoundingClientRect = () => ({ left: 100, top: 0, right: 180, bottom: 36, width: 80, height: 36 })
  const application = Application.start()
  application.handleError = (error, message) => {
    console.log(`STIMULUS ERROR: ${message}: ${error?.message}\n${error?.stack}`)
  }
  registerPoetryControllers(application)
  await nextFrame()
  return application
}

describe("poetry--core--navigation-menu disabled trigger", () => {
  let application

  beforeEach(async () => {
    document.body.innerHTML = `
      <nav id="root" aria-label="Main" data-controller="poetry--core--navigation-menu"
           data-action="keydown->poetry--core--navigation-menu#keydown
                        focusout->poetry--core--navigation-menu#focusLeft">
        <div data-slot="navigation-menu-list">
          ${item("products")}
          ${item("labs", { disabled: true })}
          ${item("docs", { link: true })}
        </div>
      </nav>`
    application = Application.start()
    registerPoetryControllers(application)
    await nextFrame()
    vi.useFakeTimers()
    return async () => {
      vi.useRealTimers()
      application.stop()
      document.body.replaceChildren()
      await nextFrame()
    }
  })

  it("never opens - not by hover, not by click", () => {
    hover("pointerenter", el("item-labs"))
    vi.advanceTimersByTime(1000)
    expect(stateOf("labs")).toEqual({ expanded: "false", popupOpen: false, hidden: true })

    el("trigger-labs").dispatchEvent(new MouseEvent("click", { bubbles: true }))
    expect(stateOf("labs")).toEqual({ expanded: "false", popupOpen: false, hidden: true })

    el("trigger-labs").dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true, cancelable: true }))
    expect(stateOf("labs")).toEqual({ expanded: "false", popupOpen: false, hidden: true })
  })

  it("the arrows step over it", () => {
    el("trigger-products").focus()
    el("trigger-products").dispatchEvent(
      new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true, cancelable: true })
    )
    expect(document.activeElement).toBe(el("link-docs"))
  })
})

describe("poetry--core--navigation-menu viewport mode", () => {
  let application

  beforeEach(() => async () => {
    application?.stop()
    document.body.replaceChildren()
    await nextFrame()
  })

  it("first activation adopts the panel, shows the positioner, pins the size vars", async () => {
    application = await mountViewport()
    el("trigger-products").click()
    await nextFrame()

    const panel = el("panel-products")
    expect(panel.parentElement).toBe(el("viewport"), "lazy adoption into the shared viewport")
    expect(panel.hasAttribute("data-viewport-panel")).toBe(true)
    expect(panel.hidden).toBe(false)
    expect(el("positioner").hidden).toBe(false)
    expect(el("popup").hasAttribute("data-open")).toBe(true)
    // jsdom has no layout: the pins are 0px, and the reset (no animations
    // to await) lands synchronously - vars end at auto.
    expect(el("popup").style.getPropertyValue("--popup-width")).toBe("auto")
    expect(el("positioner").style.getPropertyValue("--positioner-height")).toBe("auto")
  })

  // The server renders every panel in its item.
  it("before a morph, the server's panel is put in the viewport where the page's stands", async () => {
    application = await mountViewport()
    const served = new DOMParser().parseFromString(viewportMarkup(), "text/html").body
    el("trigger-products").click()
    await nextFrame()
    prepareMorph(document.body, served)()

    expect(served.querySelector("#viewport > #panel-products")).not.toBe(null)
    expect(served.querySelector("#item-solutions #panel-solutions")).not.toBe(null)
    expect(el("trigger-products").getAttribute("aria-expanded")).toBe("true")
  })

  it("a morph whose render has no such menu closes the panel at once", async () => {
    application = await mountViewport()
    el("trigger-products").click()
    await nextFrame()
    prepareMorph(document.body, document.createDocumentFragment())()

    expect(el("trigger-products").getAttribute("aria-expanded")).toBe("false")
    expect(el("panel-products").hidden).toBe(true)
    expect(el("positioner").hidden).toBe(true)
  })

  it("switching stamps the travel direction on BOTH panels and swaps them", async () => {
    application = await mountViewport()
    el("trigger-products").click()
    await nextFrame()
    el("trigger-solutions").click()
    await nextFrame()

    expect(el("panel-products").getAttribute("data-activation-direction")).toBe("right")
    expect(el("panel-solutions").getAttribute("data-activation-direction")).toBe("right")
    expect(el("panel-solutions").parentElement).toBe(el("viewport"))
    expect(el("panel-solutions").hidden).toBe(false)
    expect(el("trigger-solutions").getAttribute("aria-expanded")).toBe("true")
    expect(el("trigger-products").getAttribute("aria-expanded")).toBe("false")
  })

  // The first panel gave way to the second, so it wears the way that change
  // went, and the menu then closed. What it wears when it is opened next is
  // what its starting style slides it in from.
  it("a panel opened by itself wears no direction left by an earlier change", async () => {
    application = await mountViewport()
    el("trigger-products").click()
    el("trigger-solutions").click()
    expect(el("panel-products").getAttribute("data-activation-direction")).toBe("right")
    el("trigger-solutions").click()
    expect(el("positioner").hidden).toBe(true)

    el("trigger-products").click()

    expect(el("panel-products").hidden).toBe(false)
    expect(el("panel-products").hasAttribute("data-activation-direction")).toBe(false)
  })

  it("a change to a trigger straight below travels neither way", async () => {
    application = await mountViewport()
    el("trigger-products").click()
    el("trigger-solutions").click()
    el("trigger-products").getBoundingClientRect = el("trigger-solutions").getBoundingClientRect

    el("trigger-products").click()

    for (const panel of ["panel-products", "panel-solutions"]) {
      expect(el(panel).hasAttribute("data-activation-direction"), panel).toBe(false)
    }
  })

  it("removing the open trigger's item closes the bar and drops its orphaned panel", async () => {
    application = await mountViewport()
    el("trigger-products").click()
    await nextFrame()
    expect(el("panel-products").parentElement).toBe(el("viewport"))

    el("item-products").remove()
    await nextFrame() // MutationObserver delivery

    expect(el("positioner").hidden).toBe(true)
    expect(el("panel-products")).toBeNull()

    // The bar keeps working: the surviving trigger opens alone.
    el("trigger-solutions").click()
    await nextFrame()
    expect(el("positioner").hidden).toBe(false)
    expect(el("viewport").querySelectorAll("[data-viewport-panel]").length).toBe(1)
  })

  it("Escape closes the viewport composite", async () => {
    application = await mountViewport()
    el("trigger-products").click()
    await nextFrame()

    const escape = new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true })
    el("trigger-products").dispatchEvent(escape)

    expect(el("positioner").hidden).toBe(true)
    expect(el("popup").hasAttribute("data-closed")).toBe(true)
    expect(el("panel-products").hidden).toBe(true)
  })

  // The entry. A panel is unhidden and then measured, and the measure
  // makes the browser work out its style. The starting style has to be on
  // by then: put on after, the panel is styled at rest, moves toward its
  // starting style and turns back two frames later. jsdom draws nothing,
  // so what is held here is the order; the entry itself is held in a
  // browser, with motion on, by poetry-ui's rake test:motion.
  describe("entry", () => {
    const twoFrames = () => new Promise((resolve) => {
      requestAnimationFrame(() => requestAnimationFrame(() => resolve()))
    })

    // What an element wore each time it was unhidden, and what a panel
    // wore when its width was read.
    const watch = (element, worn = element) => {
      const seen = { unhidden: [], measured: [] }
      const hidden = Object.getOwnPropertyDescriptor(HTMLElement.prototype, "hidden")
      Object.defineProperty(element, "hidden", {
        configurable: true,
        get() { return hidden.get.call(this) },
        set(value) {
          if (!value) seen.unhidden.push(worn.hasAttribute("data-starting-style"))
          hidden.set.call(this, value)
        }
      })
      Object.defineProperty(element, "offsetWidth", {
        configurable: true,
        get() {
          seen.measured.push(worn.hasAttribute("data-starting-style"))
          return 320
        }
      })
      return seen
    }

    // An exit that lasts: jsdom computes no transitions, so the surface
    // the presence helper reads is stubbed.
    const exitsThatLast = () => vi.spyOn(window, "getComputedStyle").mockReturnValue({
      animationName: "none", animationDuration: "0s", animationDelay: "0s",
      transitionDuration: "0.35s", transitionDelay: "0s"
    })

    it.each([
      ["the first panel, on a cold open", []],
      ["a second panel", ["trigger-products"]]
    ])("%s wears its starting style before it is unhidden and measured", async (_name, opened) => {
      application = await mountViewport()
      for (const id of opened) {
        el(id).click()
        await twoFrames()
      }
      const panel = el("panel-solutions")
      const seen = watch(panel)

      el("trigger-solutions").click()

      expect(seen.unhidden, "on the panel while it is still hidden").toEqual([true])
      expect(seen.measured, "on the panel when its size is read").toEqual([true])
      expect(panel.hidden).toBe(false)
      expect(panel.hasAttribute("data-starting-style"), "still on: the first frame is drawn with it").toBe(true)

      await twoFrames()

      expect(panel.hasAttribute("data-starting-style"), "off: the entry runs from there").toBe(false)
      expect(panel.hasAttribute("data-open")).toBe(true)
    })

    it("a cold open enters the popup too: it wears its starting style before the positioner is unhidden", async () => {
      application = await mountViewport()
      const popup = el("popup")
      const seen = watch(el("positioner"), popup)

      el("trigger-products").click()

      expect(seen.unhidden, "on the popup while the positioner is still hidden").toEqual([true])
      expect(popup.hasAttribute("data-open")).toBe(true)
      expect(popup.hasAttribute("data-closed")).toBe(false)
      expect(popup.hasAttribute("data-starting-style"), "still on: the first frame is drawn with it").toBe(true)

      await twoFrames()

      expect(popup.hasAttribute("data-starting-style"), "off: the entry runs from there").toBe(false)
    })

    it("a popup that is already open does not enter again when the panel changes", async () => {
      application = await mountViewport()
      el("trigger-products").click()
      await twoFrames()
      const popup = el("popup")

      el("trigger-solutions").click()

      expect(popup.hasAttribute("data-starting-style")).toBe(false)
      expect(popup.hasAttribute("data-open")).toBe(true)
    })

    it("a panel shown again while it is still leaving runs on from where it is", async () => {
      application = await mountViewport()
      el("trigger-products").click()
      await twoFrames()
      const lasting = exitsThatLast()
      try {
        el("trigger-solutions").click()
        const panel = el("panel-products")
        expect(panel.hidden, "held in the page through its exit").toBe(false)
        expect(panel.hasAttribute("data-ending-style")).toBe(true)

        el("trigger-products").click()

        expect(panel.hasAttribute("data-open")).toBe(true)
        expect(panel.hasAttribute("data-ending-style")).toBe(false)
        expect(panel.hasAttribute("data-starting-style"), "it is drawn already: no step back to the start")
          .toBe(false)
      } finally {
        lasting.mockRestore()
      }
    })
  })

  // The exit. The popup leaves in the ending style its theme gives it, so
  // it is held in the page until that has run, at the size it was drawn
  // at: the panel in it is lifted out of flow as its own exit begins.
  // jsdom runs no transition, so what the presence helper and the
  // controller ask of the page is given; the exit itself is held in a
  // browser, with motion on, by poetry-ui's rake test:testers.
  describe("exit", () => {
    const frame = () => new Promise((resolve) => requestAnimationFrame(() => resolve()))
    const escape = () => el("root").dispatchEvent(
      new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true })
    )
    const ends = (element) => element.dispatchEvent(new Event("transitionend"))
    const popupWidth = () => el("popup").style.getPropertyValue("--popup-width")
    let lasting

    // A menu open at its first panel, in a page where every exit lasts.
    // running: the properties the popup says it is easing, undefined for a
    // browser that cannot say.
    const opened = async (running) => {
      application = await mountViewport()
      Object.defineProperty(el("popup"), "offsetWidth", { configurable: true, get: () => 274 })
      Object.defineProperty(el("popup"), "offsetHeight", { configurable: true, get: () => 132 })
      el("trigger-products").click()
      await frame()
      await frame()
      if (running) {
        el("popup").getAnimations = () => running.map((transitionProperty) => (
          { transitionProperty, finished: new Promise(() => {}) }
        ))
      }
      lasting = vi.spyOn(window, "getComputedStyle").mockReturnValue({
        animationName: "none", animationDuration: "0s", animationDelay: "0s",
        transitionDuration: "0.35s", transitionDelay: "0s"
      })
    }

    beforeEach(() => () => lasting?.mockRestore())

    it.each([
      ["says it is easing", ["opacity", "scale"]],
      ["cannot say, and declares a transition", undefined]
    ])("a popup that %s is held in its ending style, at its size, until that has run", async (_name, running) => {
      await opened(running)
      const popup = el("popup")

      escape()

      expect(el("trigger-products").getAttribute("aria-expanded"), "the menu is closed at once").toBe("false")
      expect(el("positioner").hidden, "the popup is still drawn").toBe(false)
      expect(popup.hasAttribute("data-ending-style")).toBe(true)
      expect(popup.hasAttribute("data-closed")).toBe(true)
      expect(popupWidth(), "at the size it had with its panel in flow").toBe("274px")
      expect(popup.style.getPropertyValue("--popup-height")).toBe("132px")
      expect(el("positioner").style.getPropertyValue("--positioner-width")).toBe("274px")

      ends(popup)

      expect(el("positioner").hidden).toBe(true)
      expect(popup.hasAttribute("data-ending-style")).toBe(false)
      expect(popupWidth(), "sized by its panel again").toBe("auto")
    })

    it.each([
      ["nothing: its theme gives it no ending style", []],
      ["a change of size alone, left by a change of panel", ["width", "height"]]
    ])("a popup that eases %s is gone at once", async (_name, running) => {
      await opened(running)

      escape()

      expect(el("positioner").hidden).toBe(true)
      expect(el("popup").hasAttribute("data-ending-style")).toBe(false)
      expect(el("popup").hasAttribute("data-closed")).toBe(true)
      expect(popupWidth()).toBe("auto")
    })

    it.each([["the same panel", "products"], ["another", "solutions"]])(
      "a menu opened again at %s while its popup leaves comes back from where it is", async (_name, value) => {
        await opened(["opacity"])
        const popup = el("popup")
        escape()

        el(`trigger-${value}`).click()

        expect(popup.hasAttribute("data-open")).toBe(true)
        expect(popup.hasAttribute("data-ending-style")).toBe(false)
        expect(popup.hasAttribute("data-starting-style"), "it is drawn already: no step back to the start").toBe(false)
        expect(popup.hasAttribute("data-instant"), "and what it eases is not cut").toBe(false)
        expect(popupWidth(), "from the size it is drawn at").toBe("274px")

        ends(popup)

        expect(el("positioner").hidden, "the exit it left behind hides nothing").toBe(false)
        expect(el(`panel-${value}`).hidden).toBe(false)
      }
    )

    it("a close in the first frames of a change of panel keeps the popup's size", async () => {
      await opened(["opacity"])
      el("trigger-solutions").click()

      escape()
      await frame()
      await frame()
      await frame()

      expect(popupWidth(), "neither the size of the panel that came nor auto").toBe("274px")
    })

    it("a panel that closes with its popup slides nowhere of its own", async () => {
      await opened(["opacity"])
      el("trigger-solutions").click()
      expect(el("panel-solutions").getAttribute("data-activation-direction")).toBe("right")

      escape()

      expect(el("panel-solutions").hasAttribute("data-activation-direction")).toBe(false)
      expect(el("panel-solutions").hasAttribute("data-ending-style")).toBe(true)
    })

    it("a popup whose panel left the page with its trigger is gone at once", async () => {
      await opened(["opacity"])

      el("item-products").remove()
      await nextFrame() // MutationObserver delivery

      expect(el("positioner").hidden).toBe(true)
    })
  })

  // The size the popup changes from. The popup is as large as the panel in
  // it, and the panel that is leaving is lifted out of flow as its exit
  // begins: a popup sized by its panel then measures nothing. Its size is
  // read before that, or every change of panel starts from 0 by 0 and the
  // popup grows out of nothing. jsdom lays nothing out, so the sizes here
  // are given: the popup's while the first panel is in flow, none once it
  // is lifted or hidden.
  it("a change of panel starts from the size the popup had, read before the panel that leaves is lifted", async () => {
    application = await mountViewport()
    el("trigger-products").click()
    await new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(() => resolve())))
    const popup = el("popup")
    const leaving = el("panel-products")
    const sized = () => !leaving.hidden && !leaving.hasAttribute("data-ending-style")
    const given = (element, name, read) => Object.defineProperty(element, name, { configurable: true, get: read })
    given(popup, "offsetWidth", () => (sized() ? 274 : 0))
    given(popup, "offsetHeight", () => (sized() ? 132 : 0))
    given(el("panel-solutions"), "offsetWidth", () => 402)
    given(el("panel-solutions"), "offsetHeight", () => 92)

    el("trigger-solutions").click()

    expect(popup.style.getPropertyValue("--popup-width"), "pinned to the size it had").toBe("274px")
    expect(popup.style.getPropertyValue("--popup-height")).toBe("132px")
    expect(el("positioner").style.getPropertyValue("--positioner-width")).toBe("274px")
    expect(el("positioner").style.getPropertyValue("--positioner-height")).toBe("132px")

    await new Promise((resolve) => requestAnimationFrame(() => resolve()))

    expect(popup.style.getPropertyValue("--popup-width"), "a frame later, to the size of the panel that came")
      .toBe("402px")
    expect(popup.style.getPropertyValue("--popup-height")).toBe("92px")
  })

  it("entering the positioner cancels a pending close", async () => {
    application = await mountViewport()
    // Fake timers only AFTER Stimulus has booted (the Tabs lesson) - and
    // after mount, whose nextFrame is a real setTimeout.
    vi.useFakeTimers()
    try {
      el("trigger-products").click()

      hover("pointerleave", el("item-products")) // schedules the 150ms close
      hover("pointerenter", el("positioner")) // crossing into the popup cancels it
      vi.advanceTimersByTime(500)

      expect(el("positioner").hidden).toBe(false)
      expect(el("trigger-products").getAttribute("aria-expanded")).toBe("true")
    } finally {
      vi.useRealTimers()
    }
  })
})
