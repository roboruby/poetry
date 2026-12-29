import { beforeEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { morphChildren } from "./support/morph.js"

// poetry--core--hover-card JS-unit: the trio's thinnest machine -
// pointerenter arms open_delay / opens; touch pointerType no-ops and the
// pointerdown latch swallows a tap's or click's focus (the double-guard -
// touchstart is never cancelled, so a tap keeps its click); focus opens
// immediately / blur closes; pair-leave arms close_delay and re-enter cancels; the
// selection hold defers the pointer-leave close but never Esc/outside; the
// tabindex strip runs per-open and catches streamed-in tabbables; timers
// and the body user-select suppression are cleared on disconnect. NO aria
// is ever added (the card is invisible to AT on purpose). Positioning is
// popper's; real drag-copy is the browser pass's job.

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))

const el = (id) => document.getElementById(id)

const DISMISS_TOKEN = "poetry--core--dismissable"

const controllersOf = (id) => (el(id).getAttribute("data-controller") ?? "").split(/\s+/).filter(Boolean)

const pointer = (element, type, { pointerType = "mouse", related = null } = {}) => {
  const event = new MouseEvent(type, { bubbles: true, cancelable: true, relatedTarget: related })

  Object.defineProperty(event, "pointerType", { value: pointerType })
  element.dispatchEvent(event)
  return event
}

const pressEscape = () =>
  window.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }))

const record = (type, target) => {
  const seen = []
  target.addEventListener(type, (event) => seen.push(event.detail))
  return seen
}

const markup = ({ open = false, openDelay = 600, closeDelay = 300 } = {}) => `
  <div id="root" data-slot="hover-card" data-component="hover-card"
       data-controller="poetry--core--hover-card"
       data-poetry--core--hover-card-open-value="${open}"
       data-poetry--core--hover-card-open-delay-value="${openDelay}"
       data-poetry--core--hover-card-close-delay-value="${closeDelay}">
    <a id="hc-trigger" data-slot="hover-card-trigger" href="/users/nextjs"
       ${open ? "data-popup-open" : ""}
       data-action="pointerenter->poetry--core--hover-card#pointerEnter pointerleave->poetry--core--hover-card#pointerLeave
                    focus->poetry--core--hover-card#focusOpen blur->poetry--core--hover-card#blurClose
                    pointerdown->poetry--core--hover-card#pointerDown">@nextjs</a>
    <div id="hc-content" data-slot="hover-card-content"
         ${open ? "data-open" : "data-closed"} ${open ? "" : "hidden"}>
      <a id="inside-link" href="/users/nextjs">full profile</a>
      <button id="inside-button" type="button">follow</button>
      The React framework.
    </div>
  </div>`

describe("poetry--core--hover-card", () => {
  let application

  beforeEach(async () => {
    vi.useRealTimers()
    vi.restoreAllMocks()
    document.body.innerHTML = `<button id="outside">outside</button><div id="host"></div>`
    application = Application.start()
    registerPoetryControllers(application)
    await nextFrame()
    return async () => {
      vi.useRealTimers()
      vi.restoreAllMocks()
      el("host")?.replaceChildren()
      await nextFrame()
      application.stop()
    }
  })

  async function mount(options = {}) {
    el("host").innerHTML = markup(options)
    await nextFrame()
  }

  describe("the pointer path (600/300 Base UI PreviewCard defaults)", () => {
    it("pointerenter opens after open_delay: data-open, the dismissable token, the strip, poetry:hover-card:open", async () => {
      await mount()
      const opens = record("poetry:hover-card:open", el("root"))

      vi.useFakeTimers()
      pointer(el("hc-trigger"), "pointerenter")

      await vi.advanceTimersByTimeAsync(599)
      expect(el("hc-content").hasAttribute("data-closed")).toBe(true)

      await vi.advanceTimersByTimeAsync(1)
      expect(el("hc-content").hasAttribute("data-open")).toBe(true)
      expect(el("hc-trigger").hasAttribute("data-popup-open")).toBe(true)
      expect(el("hc-content").hidden).toBe(false)
      expect(controllersOf("hc-content")).toContain(DISMISS_TOKEN)
      expect(el("inside-link").getAttribute("tabindex")).toBe("-1")
      expect(el("inside-button").getAttribute("tabindex")).toBe("-1")
      expect(opens.length).toBe(1)
    })

    it("pair-leave closes after close_delay; re-entering the content cancels the close", async () => {
      await mount()
      const closes = record("poetry:hover-card:closed", el("root"))

      vi.useFakeTimers()
      pointer(el("hc-trigger"), "pointerenter")
      await vi.advanceTimersByTimeAsync(600)

      pointer(el("hc-trigger"), "pointerleave")
      await vi.advanceTimersByTimeAsync(299)
      expect(el("hc-content").hasAttribute("data-open")).toBe(true)

      pointer(el("hc-content"), "pointerenter") // travel into the card: cancel
      await vi.advanceTimersByTimeAsync(1000)
      expect(el("hc-content").hasAttribute("data-open")).toBe(true)

      pointer(el("hc-content"), "pointerleave")
      await vi.advanceTimersByTimeAsync(300)

      expect(el("hc-content").hasAttribute("data-closed")).toBe(true)
      expect(el("hc-content").hidden).toBe(true)
      expect(controllersOf("hc-content")).toEqual([])
      expect(closes).toEqual([{ reason: "trigger-hover" }])
    })

    it("pointerleave before open_delay elapses cancels the pending open", async () => {
      await mount()

      vi.useFakeTimers()
      pointer(el("hc-trigger"), "pointerenter")
      await vi.advanceTimersByTimeAsync(400)
      pointer(el("hc-trigger"), "pointerleave")
      await vi.advanceTimersByTimeAsync(2000)

      expect(el("hc-content").hasAttribute("data-closed")).toBe(true)
    })

    it("open_delay / close_delay are Values", async () => {
      await mount({ openDelay: 100, closeDelay: 50 })

      vi.useFakeTimers()
      pointer(el("hc-trigger"), "pointerenter")
      await vi.advanceTimersByTimeAsync(100)
      expect(el("hc-content").hasAttribute("data-open")).toBe(true)

      pointer(el("hc-trigger"), "pointerleave")
      await vi.advanceTimersByTimeAsync(50)
      expect(el("hc-content").hasAttribute("data-closed")).toBe(true)
    })
  })

  describe("the touch double-guard", () => {
    it("touch pointerenter never arms the open timer", async () => {
      await mount()

      vi.useFakeTimers()
      pointer(el("hc-trigger"), "pointerenter", { pointerType: "touch" })
      await vi.advanceTimersByTimeAsync(2000)

      expect(el("hc-content").hasAttribute("data-closed")).toBe(true)
    })

    it("touchstart is never cancelled - a tap keeps its click and navigates the link", async () => {
      await mount()

      const event = new Event("touchstart", { bubbles: true, cancelable: true })

      el("hc-trigger").dispatchEvent(event)

      expect(event.defaultPrevented).toBe(false)
    })

    it("the pointerdown latch: the focus a click causes does not open; the mouseup releases it", async () => {
      await mount()

      pointer(el("hc-trigger"), "pointerdown")
      pointer(el("hc-trigger"), "mousedown")
      el("hc-trigger").focus()
      await nextFrame()

      expect(el("hc-content").hasAttribute("data-closed")).toBe(true)

      pointer(el("hc-trigger"), "pointerup")
      pointer(el("hc-trigger"), "mouseup")
      el("hc-trigger").blur()
      el("hc-trigger").focus()
      await nextFrame()

      expect(el("hc-content").hasAttribute("data-open")).toBe(true)
    })

    it("the latch outlasts a tap's pointerup: the compatibility mouse events (focus among them) land after it", async () => {
      await mount()

      // Chrome's order for a tap: pointerdown, touchstart, pointerup,
      // touchend, THEN mousedown, focus, mouseup, click.
      pointer(el("hc-trigger"), "pointerdown", { pointerType: "touch" })
      el("hc-trigger").dispatchEvent(new Event("touchstart", { bubbles: true, cancelable: true }))
      pointer(el("hc-trigger"), "pointerup", { pointerType: "touch" })
      el("hc-trigger").dispatchEvent(new Event("touchend", { bubbles: true, cancelable: true }))
      pointer(el("hc-trigger"), "mousedown")
      el("hc-trigger").focus()
      await nextFrame()

      expect(el("hc-content").hasAttribute("data-closed")).toBe(true)

      pointer(el("hc-trigger"), "mouseup")
      el("hc-trigger").blur()
      el("hc-trigger").focus()
      await nextFrame()

      expect(el("hc-content").hasAttribute("data-open")).toBe(true)
    })

    it("a cancelled touch or a key releases the latch (no stuck keyboard path)", async () => {
      await mount()

      pointer(el("hc-trigger"), "pointerdown", { pointerType: "touch" })
      pointer(el("hc-trigger"), "pointercancel", { pointerType: "touch" })
      el("hc-trigger").focus()
      await nextFrame()

      expect(el("hc-content").hasAttribute("data-open")).toBe(true)

      el("hc-trigger").blur()
      await nextFrame()
      pointer(el("hc-trigger"), "pointerdown")
      document.body.dispatchEvent(new KeyboardEvent("keydown", { key: "Tab", bubbles: true }))
      el("hc-trigger").focus()
      await nextFrame()

      expect(el("hc-content").hasAttribute("data-open")).toBe(true)
    })
  })

  describe("the focus mirror", () => {
    it("trigger focus opens IMMEDIATELY (no delay); blur closes immediately (reason trigger-focus)", async () => {
      await mount()
      const closes = record("poetry:hover-card:closed", el("root"))

      el("hc-trigger").focus()
      await nextFrame()

      expect(el("hc-content").hasAttribute("data-open")).toBe(true)

      el("hc-trigger").blur()
      await nextFrame()

      expect(el("hc-content").hasAttribute("data-closed")).toBe(true)
      expect(closes).toEqual([{ reason: "trigger-focus" }])
    })

    it("no aria surface appears at runtime: no aria-haspopup/expanded/controls/describedby anywhere", async () => {
      await mount()

      el("hc-trigger").focus()
      await nextFrame()

      for (const attribute of ["aria-haspopup", "aria-expanded", "aria-controls", "aria-describedby"]) {
        expect(el("hc-trigger").hasAttribute(attribute)).toBe(false)
      }
      expect(el("hc-content").hasAttribute("role")).toBe(false)
    })
  })

  describe("dismissal", () => {
    it("Esc closes via the token-activated layer (reason escape-key)", async () => {
      await mount()
      const closes = record("poetry:hover-card:closed", el("root"))

      el("hc-trigger").focus()
      await nextFrame() // the layer controller connects

      pressEscape()
      await nextFrame()

      expect(el("hc-content").hasAttribute("data-closed")).toBe(true)
      expect(closes).toEqual([{ reason: "escape-key" }])
    })

    it("outside press closes (reason outside-press)", async () => {
      await mount()
      const closes = record("poetry:hover-card:closed", el("root"))

      el("hc-trigger").focus()
      await nextFrame()

      el("outside").dispatchEvent(new MouseEvent("pointerdown", { bubbles: true }))
      await nextFrame()

      expect(closes).toEqual([{ reason: "outside-press" }])
    })
  })

  describe("the selection hold", () => {
    it("pointerdown on the content suppresses body user-select (webkit included); pointerup restores it", async () => {
      await mount()

      el("hc-trigger").focus()
      await nextFrame()

      pointer(el("hc-content"), "pointerdown")

      expect(document.body.style.userSelect).toBe("none")
      expect(document.body.style.webkitUserSelect).toBe("none")

      pointer(document.body, "pointerup")

      expect(document.body.style.userSelect).toBe("")
      expect(document.body.style.webkitUserSelect).toBe("")
    })

    it("an existing selection defers the pointer-leave close - but Esc still closes", async () => {
      await mount()

      el("hc-trigger").focus()
      await nextFrame()

      vi.useFakeTimers()
      vi.spyOn(document, "getSelection").mockReturnValue({ toString: () => "The React framework." })

      pointer(el("hc-content"), "pointerdown")
      pointer(document.body, "pointerup")
      await vi.advanceTimersByTimeAsync(0) // the selection snapshot rides one tick behind

      pointer(el("hc-content"), "pointerleave")
      await vi.advanceTimersByTimeAsync(5000)

      expect(el("hc-content").hasAttribute("data-open")).toBe(true) // held open for the copy

      pressEscape()
      await vi.advanceTimersByTimeAsync(0)

      expect(el("hc-content").hasAttribute("data-closed")).toBe(true) // the hold never blocks Esc
    })

    it("disconnect restores a suppressed body user-select (teardown contract)", async () => {
      await mount()

      el("hc-trigger").focus()
      await nextFrame()
      pointer(el("hc-content"), "pointerdown")
      expect(document.body.style.userSelect).toBe("none")

      el("host").replaceChildren()
      await nextFrame()

      expect(document.body.style.userSelect).toBe("")
    })
  })

  describe("the tabindex strip", () => {
    it("re-strips per-open: content streamed in while closed is stripped on the NEXT open", async () => {
      await mount()

      el("hc-trigger").focus()
      await nextFrame()
      el("hc-trigger").blur()
      await nextFrame()

      el("hc-content").insertAdjacentHTML(
        "beforeend", '<button id="streamed" type="button">late</button>'
      )

      el("hc-trigger").focus()
      await nextFrame()

      expect(el("streamed").getAttribute("tabindex")).toBe("-1")
    })

    const place = (id) => el(id).getAttribute("tabindex")
    const show = async () => { el("hc-trigger").focus(); await nextFrame() }
    const close = async () => { el("hc-trigger").blur(); await nextFrame(); await nextFrame() }

    it("takes out what a stream adds to an open card, and gives everything its place back on close", async () => {
      await mount({ closeDelay: 0 })
      el("inside-button").setAttribute("tabindex", "0")
      await show()
      el("hc-content").insertAdjacentHTML("beforeend", '<p><a id="late" href="/late">late</a></p><button id="off" type="button" disabled>off</button>')
      await nextFrame()
      expect(["inside-link", "inside-button", "late", "off"].map(place)).toEqual(["-1", "-1", "-1", null])

      // One that could not be reached, and now could.
      el("off").disabled = false
      await nextFrame()
      expect(place("off")).toBe("-1")

      await close()
      expect(el("hc-content").hidden).toBe(true)
      expect(["inside-link", "inside-button", "late", "off"].map(place)).toEqual([null, "0", null, null])

      // Closed, it is watched no longer; open, it is again.
      el("late").setAttribute("tabindex", "0")
      await nextFrame()
      expect(place("late")).toBe("0")
      await show()
      expect(place("late")).toBe("-1")
      await close()
      expect(place("late")).toBe("0")
    })

    it("takes every radio of a group out, not the one that is its stop alone", async () => {
      await mount({ closeDelay: 0 })
      el("hc-content").insertAdjacentHTML("beforeend", '<input type="radio" name="r" id="r1"><input type="radio" name="r" id="r2">')
      await show()
      expect(["r1", "r2"].map(place)).toEqual(["-1", "-1"])
      await close()
      expect(["r1", "r2"].map(place)).toEqual([null, null])
    })

    it("holds through a morph, and gives back the server's last word", async () => {
      await mount({ closeDelay: 0 })
      await show()
      const inside = (attributes, more = "") => `<div><a id="inside-link" href="/users/nextjs" ${attributes}>full profile</a>
        <button id="inside-button" type="button">follow</button>${more}</div>`
      const reach = (html) => morphChildren({ children: [el("hc-content")] }, el("hc-content").cloneNode(false).outerHTML.replace("></div>", `>${html}</div>`))
      el("hc-content").innerHTML = inside("")
      await nextFrame()

      await reach(inside("", '<a id="new" href="/new">new</a>'))
      expect(["inside-link", "inside-button", "new"].map(place)).toEqual(["-1", "-1", "-1"])
      await reach(inside('tabindex="0"'))
      expect(place("inside-link")).toBe("-1")

      await close()
      expect(["inside-link", "inside-button"].map(place)).toEqual(["0", null])

      // Closed, the attribute is the server's to change.
      await reach(inside('tabindex="3"'))
      expect(place("inside-link")).toBe("3")
    })

    it("gives everything its place back when the card leaves the page open", async () => {
      await mount({ open: true })
      const link = el("inside-link")
      expect(link.getAttribute("tabindex")).toBe("-1")
      el("root").removeAttribute("data-controller")
      await nextFrame()
      expect(link.hasAttribute("tabindex")).toBe(false)
    })
  })

  describe("controllable state + reconcile-on-connect", () => {
    it("a server-pinned card (open: true) activates the layer + the strip on connect", async () => {
      await mount({ open: true })

      expect(controllersOf("hc-content")).toContain(DISMISS_TOKEN)
      expect(el("inside-link").getAttribute("tabindex")).toBe("-1")
      expect(el("inside-button").getAttribute("tabindex")).toBe("-1")
    })

    it("flipping the open value drives the machine (reason none)", async () => {
      await mount()
      const closes = record("poetry:hover-card:closed", el("root"))

      el("root").setAttribute("data-poetry--core--hover-card-open-value", "true")
      await nextFrame()

      expect(el("hc-content").hasAttribute("data-open")).toBe(true)

      el("root").setAttribute("data-poetry--core--hover-card-open-value", "false")
      await nextFrame()

      expect(el("hc-content").hasAttribute("data-closed")).toBe(true)
      expect(closes).toEqual([{ reason: "none" }])
    })
  })

  describe("portal-on-open", () => {
    it("open portals the content to body + flips popper to absolute; close restores both", async () => {
      await mount()

      el("hc-trigger").focus() // focus opens immediately
      await nextFrame()

      expect(el("hc-content").hasAttribute("data-open")).toBe(true)
      expect(el("hc-content").parentNode).toBe(document.body)
      expect(el("root").getAttribute("data-poetry--core--popper-strategy-value")).toBe("absolute")

      el("hc-trigger").blur() // closes immediately
      await nextFrame()

      expect(el("hc-content").hasAttribute("data-closed")).toBe(true)
      expect(el("hc-content").parentNode).toBe(el("root"))
      expect(el("root").getAttribute("data-poetry--core--popper-strategy-value")).toBe("fixed")
    })

    it("a server-pinned open card portals one frame after connect (the popper cache order)", async () => {
      await mount({ open: true })

      // (the deferral itself is a rAF, so the test waits for the OUTCOME,
      // the pin, not a fixed time. Under load it once never came: an
      // earlier fake-timer test had stranded jsdom's frame clock, which
      // setup.js now lets go of before every test.)
      await vi.waitFor(() => {
        expect(el("hc-content").parentNode).toBe(document.body)
        expect(el("root").getAttribute("data-poetry--core--popper-strategy-value")).toBe("absolute")
      }, { timeout: 2000 })
    })

    it("disconnecting an open card never strands content at body (drop-never-strand)", async () => {
      await mount()

      el("hc-trigger").focus()
      await nextFrame()
      expect(el("hc-content").parentNode).toBe(document.body)

      el("host").replaceChildren()
      await nextFrame()

      expect(document.getElementById("hc-content")).toBe(null)
    })
  })
})
