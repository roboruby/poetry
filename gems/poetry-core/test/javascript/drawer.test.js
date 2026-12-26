import { beforeEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { resetScrollLock } from "@poetry/controllers/helpers/scroll_lock"

// poetry--core--drawer JS-unit: the swipe gesture + the presence-hold
// close, on top of the inherited dialog machinery. What this file proves:
// the CSS-var contract (--drawer-swipe-movement-*/progress written to the
// <dialog> during a drag, data-swiping after the slop), the release
// physics (past-half or flicked -> strength-scaled dismissal; short+slow
// -> snap back), gesture guards (interactive targets and toward-gesture
// scrollable content own the pointer; the handle always swipes), and the
// animated close path flipping the open/closed pair. Real transition
// timing is the browser rig's job - jsdom reports no transitions, so
// exitPresence settles synchronously here.

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))
const el = (id) => document.getElementById(id)

const markup = ({ direction = "down", modal = true, snap = null, overscroll = false, inner = "" } = {}) => `
  <div id="root" data-controller="poetry--core--drawer"
       data-poetry--core--drawer-direction-value="${direction}"
       data-poetry--core--drawer-modal-value="${modal}"
       ${overscroll ? 'data-poetry--core--drawer-overscroll-value="true"' : ""}
       ${snap ? `data-poetry--core--drawer-snap-points-value='${JSON.stringify(snap)}'
                 data-poetry--core--drawer-snap-announcement-value="Height {point} of {count}"` : ""}>
    <button id="trigger" type="button" data-action="click->poetry--core--drawer#open">Open</button>
    <dialog id="dialog" data-slot="drawer-content" data-closed
            data-poetry--core--drawer-target="dialog"
            data-action="cancel->poetry--core--drawer#close click->poetry--core--drawer#backdropClose
                         keydown->poetry--core--drawer#escapeClose
                         ${snap ? "focusin->poetry--core--drawer#revealFocused" : ""}
                         pointerdown->poetry--core--drawer#swipeStart pointermove->poetry--core--drawer#swipeMove
                         pointerup->poetry--core--drawer#swipeEnd pointercancel->poetry--core--drawer#swipeCancel">
      ${snap
        ? `<button type="button" data-slot="drawer-swipe-handle" id="handle" aria-label="Change the drawer's height"
                   data-action="click->poetry--core--drawer#stepSnap keydown->poetry--core--drawer#snapKeydown"></button>`
        : '<div data-slot="drawer-swipe-handle" id="handle" aria-hidden="true"></div>'}
      <p id="body-text">Drawer body</p>
      <button id="inner-button" type="button">Action</button>
      ${inner}
    </dialog>
  </div>`

async function mount(html) {
  document.body.innerHTML = html
  // jsdom lacks the dialog methods (the known shim, see dialog tests).
  if (!HTMLDialogElement.prototype.showModal || HTMLDialogElement.prototype.__vitestShim) {
    HTMLDialogElement.prototype.__vitestShim = true
    HTMLDialogElement.prototype.showModal = function () { this.setAttribute("open", "") }
    HTMLDialogElement.prototype.show = function () { this.setAttribute("open", "") }
    HTMLDialogElement.prototype.close = function () { this.removeAttribute("open") }
  }
  Element.prototype.setPointerCapture ||= () => {}
  Element.prototype.releasePointerCapture ||= () => {}
  const application = Application.start()
  registerPoetryControllers(application)
  await nextFrame()
  return application
}

const pointer = (type, target, { x = 0, y = 0, id = 1, time } = {}) => {
  const event = new MouseEvent(type, { bubbles: true, cancelable: true, clientX: x, clientY: y, button: 0 })
  Object.defineProperty(event, "pointerId", { value: id })
  Object.defineProperty(event, "pointerType", { value: "touch" })
  if (time !== undefined) Object.defineProperty(event, "timeStamp", { value: time })
  target.dispatchEvent(event)
}

const dragFromHandle = async (movements, { time = 0 } = {}) => {
  const handle = el("handle")
  pointer("pointerdown", handle, { y: 100, time })
  for (const [y, t] of movements) pointer("pointermove", el("dialog"), { y, time: t })
}

describe("poetry--core--drawer", () => {
  let application

  beforeEach(async () => {
    application = await mount(markup())
    el("trigger").click()
    await nextFrame()
    // Give the dialog a measurable height for progress math.
    Object.defineProperty(el("dialog"), "offsetHeight", { value: 400, configurable: true })
    return async () => {
      application.stop()
      document.body.replaceChildren()
      await nextFrame()
    }
  })

  it("open flips the pair and rides the starting-style two-frame trick", () => {
    const dialog = el("dialog")

    expect(dialog.hasAttribute("open")).toBe(true)
    expect(dialog.hasAttribute("data-open")).toBe(true)
    expect(dialog.hasAttribute("data-closed")).toBe(false)
  })

  it("a drag past the slop writes the CSS-var contract onto the dialog", async () => {
    await dragFromHandle([[110, 16], [200, 32]])
    const dialog = el("dialog")

    expect(dialog.hasAttribute("data-swiping")).toBe(true)
    expect(dialog.style.getPropertyValue("--drawer-swipe-movement-y")).toBe("100px")
    expect(dialog.style.getPropertyValue("--drawer-swipe-progress")).toBe("0.25")
  })

  it("released past half the height dismisses with a strength-scaled exit", async () => {
    const dialog = el("dialog")
    // jsdom has no transitions, so exitPresence settles (and resets the
    // vars) synchronously - observe the strength write via a spy.
    const setProperty = vi.spyOn(dialog.style, "setProperty")

    await dragFromHandle([[150, 16], [350, 48]])
    pointer("pointerup", dialog, { y: 350, time: 64 })
    await nextFrame()

    // 250px of 400 = 0.625 progress -> strength 0.375.
    expect(setProperty).toHaveBeenCalledWith("--drawer-swipe-strength", "0.375")
    expect(dialog.hasAttribute("data-swiping")).toBe(false)
    expect(dialog.hasAttribute("data-closed")).toBe(true)
    expect(dialog.hasAttribute("open")).toBe(false)
  })

  it("a fast flick dismisses even from a short distance", async () => {
    // 80px in 40ms = 2 px/ms - far past the velocity threshold.
    await dragFromHandle([[140, 20], [180, 40]])
    pointer("pointerup", el("dialog"), { y: 180, time: 40 })
    await nextFrame()

    expect(el("dialog").hasAttribute("data-closed")).toBe(true)
  })

  it("one trailing stationary move keeps the flick (Base UI #5658, some Android devices)", async () => {
    await dragFromHandle([[140, 20], [180, 40], [180, 48]])
    pointer("pointerup", el("dialog"), { y: 180, time: 50 })
    await nextFrame()

    expect(el("dialog").hasAttribute("data-closed")).toBe(true)
  })

  it("two stationary moves are a hold: the flick is gone", async () => {
    await dragFromHandle([[140, 20], [180, 40], [180, 48], [180, 56]])
    pointer("pointerup", el("dialog"), { y: 180, time: 58 })
    await nextFrame()

    expect(el("dialog").hasAttribute("data-open")).toBe(true)
  })

  it("a release long after the last move carries no flick", async () => {
    await dragFromHandle([[140, 20], [180, 40]])
    pointer("pointerup", el("dialog"), { y: 180, time: 240 }) // held still, no move events
    await nextFrame()

    expect(el("dialog").hasAttribute("data-open")).toBe(true)
  })

  it("a short slow drag snaps back instead of dismissing", async () => {
    await dragFromHandle([[120, 300], [160, 900]])
    pointer("pointerup", el("dialog"), { y: 160, time: 1500 })
    // The snap-back write rides requestAnimationFrame - wait for a real frame.
    await new Promise((resolve) => requestAnimationFrame(() => resolve()))
    await nextFrame()

    const dialog = el("dialog")

    expect(dialog.hasAttribute("data-open")).toBe(true)
    expect(dialog.hasAttribute("data-swiping")).toBe(false)
    expect(dialog.style.getPropertyValue("--drawer-swipe-movement-y")).toBe("0px")
  })

  it("the click after a press that started inside the panel never dismisses (the ghost click)", async () => {
    const dialog = el("dialog")
    dialog.getBoundingClientRect = () => ({ top: 400, bottom: 800, left: 0, right: 1000, width: 1000, height: 400 })
    const click = (y) => dialog.dispatchEvent(new MouseEvent("click", { bubbles: true, clientX: 500, clientY: y }))

    // A press on the panel, dragged up against the clamp, released over
    // the backdrop: the browser's compat click lands at the release point.
    pointer("pointerdown", el("body-text"), { x: 500, y: 420 })
    pointer("pointermove", dialog, { x: 500, y: 300, time: 200 })
    pointer("pointerup", dialog, { x: 500, y: 300, time: 300 })
    click(300)

    expect(dialog.hasAttribute("data-open")).toBe(true)

    // A press that started on the backdrop still dismisses.
    pointer("pointerdown", dialog, { x: 500, y: 100 })
    pointer("pointerup", dialog, { x: 500, y: 100 })
    click(100)
    await nextFrame()

    expect(dialog.hasAttribute("data-open")).toBe(false)
  })

  it("interactive targets own the pointer - no drag starts from a button", () => {
    pointer("pointerdown", el("inner-button"), { y: 100 })
    pointer("pointermove", el("dialog"), { y: 200 })

    expect(el("dialog").hasAttribute("data-swiping")).toBe(false)
  })

  it("content scrolled toward the gesture owns the pointer", async () => {
    application.stop()
    application = await mount(markup({
      inner: '<div id="scroller"><p>tall content</p></div>'
    }))
    el("trigger").click()
    await nextFrame()
    const scroller = el("scroller")
    Object.defineProperty(scroller, "scrollHeight", { value: 500, configurable: true })
    Object.defineProperty(scroller, "clientHeight", { value: 200, configurable: true })
    scroller.scrollTop = 50 // scrolled down - a down-swipe would fight scroll-up

    pointer("pointerdown", scroller, { y: 100 })
    pointer("pointermove", el("dialog"), { y: 200 })

    expect(el("dialog").hasAttribute("data-swiping")).toBe(false)
  })

  it("the swipe vars reset once the drawer is closed", async () => {
    await dragFromHandle([[150, 16], [350, 48]])
    pointer("pointerup", el("dialog"), { y: 350, time: 64 })
    await nextFrame()

    const dialog = el("dialog")

    expect(dialog.style.getPropertyValue("--drawer-swipe-progress")).toBe("")
    expect(dialog.style.getPropertyValue("--drawer-swipe-strength")).toBe("")
  })

  it("a modal drawer leaves Esc to the native cancel - escapeClose no-ops", async () => {
    el("inner-button").dispatchEvent(
      new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true })
    )
    await nextFrame()

    expect(el("dialog").hasAttribute("open")).toBe(true)
  })
})

// modal: false - the source's modal={false}: show() instead of
// showModal(), page interactive, no scroll lock, Esc via escapeClose
// (a non-modal dialog never fires cancel).
describe("poetry--core--drawer non-modal", () => {
  let application

  beforeEach(async () => {
    resetScrollLock()
    document.body.style.overflow = ""
    application = await mount(markup({ direction: "right", modal: false }))
    return async () => {
      application.stop()
      document.body.replaceChildren()
      await nextFrame()
    }
  })

  it("opens with show() - no top layer entry, no scroll lock", async () => {
    const dialog = el("dialog")
    const show = vi.spyOn(dialog, "show")
    const showModal = vi.spyOn(dialog, "showModal")

    el("trigger").click()
    await nextFrame()

    expect(show).toHaveBeenCalledOnce()
    expect(showModal).not.toHaveBeenCalled()
    expect(dialog.hasAttribute("data-open")).toBe(true)
    expect(document.body.style.overflow).toBe("")
  })

  it("Escape closes it through the animated path", async () => {
    el("trigger").click()
    await nextFrame()

    el("inner-button").dispatchEvent(
      new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true })
    )
    await nextFrame()

    const dialog = el("dialog")

    expect(dialog.hasAttribute("open")).toBe(false)
    expect(dialog.hasAttribute("data-closed")).toBe(true)
  })

  it("a claimed Escape stays claimed - defaultPrevented is respected", async () => {
    el("trigger").click()
    await nextFrame()

    const event = new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true })
    event.preventDefault()
    el("inner-button").dispatchEvent(event)
    await nextFrame()

    expect(el("dialog").hasAttribute("open")).toBe(true)
  })
})

// The entry. A browser works out a dialog's style inside showModal() and
// show(), so the starting style has to be on the dialog before either is
// called: put on after, the drawer is drawn at rest and only dips. jsdom
// draws nothing, so what is held here is the order; the slide is held in
// a browser, with motion on, by poetry-ui's rake test:drawer.
describe("poetry--core--drawer entry", () => {
  let application

  beforeEach(() => {
    return async () => {
      application.stop()
      document.body.replaceChildren()
      await nextFrame()
    }
  })

  const twoFrames = () => new Promise((resolve) => {
    requestAnimationFrame(() => requestAnimationFrame(() => resolve()))
  })

  it.each([
    ["a modal drawer", true, "showModal"],
    ["a non-modal drawer", false, "show"]
  ])("%s wears the starting style before it is shown, and for its first frames", async (_name, modal, method) => {
    application = await mount(markup({ modal }))
    const dialog = el("dialog")
    const native = dialog[method]
    let worn = null
    dialog[method] = function () {
      worn = this.hasAttribute("data-starting-style")
      return native.call(this)
    }

    el("trigger").click()

    expect(worn, "on the dialog while it is still closed").toBe(true)
    expect(dialog.hasAttribute("open")).toBe(true)
    expect(dialog.hasAttribute("data-starting-style"), "still on: the first frame is drawn with it").toBe(true)

    await twoFrames()

    expect(dialog.hasAttribute("data-starting-style"), "off: the entry runs from there").toBe(false)
    expect(dialog.hasAttribute("data-open")).toBe(true)
  })

  it("a sheet with snap points wears it before it is shown too, and rests at its first point", async () => {
    application = await mount(markup({ snap: [0.25, 1] }))
    const dialog = el("dialog")
    Object.defineProperty(dialog, "offsetHeight", { value: 400, configurable: true })
    const native = dialog.showModal
    let worn = null
    dialog.showModal = function () {
      worn = this.hasAttribute("data-starting-style")
      return native.call(this)
    }

    el("trigger").click()

    expect(worn).toBe(true)
    expect(dialog.style.getPropertyValue("--drawer-snap-point-offset")).toBe("300px")
    expect(dialog.hasAttribute("data-starting-style"), "the offset lands under the starting style").toBe(true)
  })
})

// Snap points (source parity: snapPoints) - a down sheet with preset
// resting heights: opens at the compact peek, drags BOTH ways between
// points, dismisses only past the peek's half. Height 400 here, points
// [0.25, 1] -> offsets [300, 0]; "5rem" = 80px under the 16px root.
describe("poetry--core--drawer snap points", () => {
  let application

  const settle = async () => {
    await new Promise((resolve) => requestAnimationFrame(() => resolve()))
    await nextFrame()
  }

  const drag = async (movements) => {
    const [[startY, startTime = 0], ...rest] = movements
    pointer("pointerdown", el("handle"), { y: startY, time: startTime })
    for (const [y, time] of rest) {
      pointer("pointermove", el("dialog"), { y, time })
    }
  }

  const mountSnap = async (snap) => {
    application = await mount(markup({ snap }))
    Object.defineProperty(el("dialog"), "offsetHeight", { value: 400, configurable: true })
    el("trigger").click()
    await nextFrame()
  }

  beforeEach(() => {
    return async () => {
      application.stop()
      document.body.replaceChildren()
      await nextFrame()
    }
  })

  it("opens at the first snap point", async () => {
    await mountSnap([0.25, 1])
    const dialog = el("dialog")

    expect(dialog.style.getPropertyValue("--drawer-snap-point-offset")).toBe("300px")
    // Progress stays unwritten until a drag - the backdrop calc's
    // var(--drawer-swipe-progress, 0) fallback reads it as zero.
    expect(dialog.style.getPropertyValue("--drawer-swipe-progress")).toBe("")
  })

  it("CSS-length points resolve px and rem against the root font size", async () => {
    await mountSnap(["5rem", "150px"])

    expect(el("dialog").style.getPropertyValue("--drawer-snap-point-offset")).toBe("320px")
  })

  it("an up-drag settles on the nearest fuller point", async () => {
    await mountSnap([0.25, 1])
    await drag([[350, 0], [100, 40]]) // -250px of the 300px offset
    pointer("pointerup", el("dialog"), { y: 100, time: 900 }) // slow release
    await settle()

    const dialog = el("dialog")

    expect(dialog.style.getPropertyValue("--drawer-snap-point-offset")).toBe("0px")
    expect(dialog.style.getPropertyValue("--drawer-swipe-movement-y")).toBe("0px")
    expect(dialog.hasAttribute("open")).toBe(true)
  })

  it("a down-flick from the full point steps down one snap, never out", async () => {
    await mountSnap([0.25, 1])
    await drag([[350, 0], [100, 40]])
    pointer("pointerup", el("dialog"), { y: 100, time: 900 })
    await settle()

    await drag([[100, 1000], [180, 1010]]) // fast: 80px in 10ms
    pointer("pointerup", el("dialog"), { y: 180, time: 1010 })
    await settle()

    const dialog = el("dialog")

    expect(dialog.style.getPropertyValue("--drawer-snap-point-offset")).toBe("300px")
    expect(dialog.hasAttribute("open")).toBe(true)
  })

  it("released past half the peek dismisses", async () => {
    await mountSnap([0.25, 1])
    await drag([[300, 0], [360, 200]]) // +60 of the 100px peek, slow
    pointer("pointerup", el("dialog"), { y: 360, time: 900 })
    await settle()

    expect(el("dialog").hasAttribute("open")).toBe(false)
  })

  // A drag is never the only way between the points: the handle is a
  // button. Points [0.25, 0.5, 1] of 400px -> offsets [300, 200, 0].
  const offset = () => el("dialog").style.getPropertyValue("--drawer-snap-point-offset")
  const key = (name) => {
    const event = new KeyboardEvent("keydown", { key: name, bubbles: true, cancelable: true })
    el("handle").dispatchEvent(event)
    return event
  }

  it("a press on the handle moves the sheet to its next point, and the click after it is not a second one", async () => {
    await mountSnap([0.25, 0.5, 1])
    expect(el("dialog").getAttribute("data-snap-index")).toBe("0")

    pointer("pointerdown", el("handle"), { y: 350, time: 0 })
    pointer("pointerup", el("dialog"), { y: 350, time: 80 })

    expect(offset()).toBe("200px")
    expect(el("dialog").getAttribute("data-snap-index")).toBe("1")

    el("handle").click() // the click the browser fires for the same press

    expect(offset(), "one press is one step").toBe("200px")
    expect(el("dialog").hasAttribute("open"), "the press was inside: no backdrop dismissal").toBe(true)
  })

  it("a click with no press before it steps too, and from the highest point back to the first", async () => {
    await mountSnap([0.25, 0.5, 1])

    el("handle").click() // Enter, Space and an assistive technology's press arrive as a click
    expect(offset()).toBe("200px")
    el("handle").click()
    expect(offset()).toBe("0px")
    el("handle").click()
    expect(offset()).toBe("300px")
    expect(el("dialog").getAttribute("data-snap-index")).toBe("0")
  })

  it("the arrows, Home and End move it a point at a time and never out", async () => {
    await mountSnap([0.25, 0.5, 1])

    expect(key("ArrowUp").defaultPrevented).toBe(true)
    expect(offset()).toBe("200px")
    key("End")
    expect(offset()).toBe("0px")
    key("ArrowUp")
    expect(offset(), "nothing above the highest point").toBe("0px")
    key("ArrowDown")
    expect(offset()).toBe("200px")
    key("Home")
    expect(offset()).toBe("300px")
    key("ArrowDown")
    expect(offset(), "nothing below the first point").toBe("300px")
    expect(el("dialog").hasAttribute("open"), "a key never dismisses").toBe(true)
    expect(key("a").defaultPrevented, "other keys are left alone").toBe(false)
  })

  it("says where the sheet rests after a move", async () => {
    await mountSnap([0.25, 0.5, 1])

    key("ArrowUp")

    // the words land after the live region's warmup and a frame, which a
    // loaded machine stretches past a fixed wait: wait for them instead
    await vi.waitFor(() => {
      expect(document.querySelector("[aria-live=polite]")?.textContent).toContain("Height 2 of 3")
    }, { timeout: 2000 })
  })

  it("raises the sheet when a control below the window takes focus, and leaves it for one in view", async () => {
    await mountSnap([0.25, 0.5, 1])
    const button = el("inner-button")
    const bottom = (value) => { button.getBoundingClientRect = () => ({ top: value - 20, bottom: value }) }

    bottom(window.innerHeight - 10)
    button.dispatchEvent(new FocusEvent("focusin", { bubbles: true }))
    expect(offset(), "in view: nothing moves").toBe("300px")

    bottom(window.innerHeight + 240)
    button.dispatchEvent(new FocusEvent("focusin", { bubbles: true }))
    expect(offset(), "below the window: the highest point").toBe("0px")
  })

  // A sheet on its way in comes up from under the window, so for a moment
  // everything in it is drawn below the window's edge. Rests at 300px
  // here; drawn at 450px, it is 150px short of its resting place.
  it("judges a focused control by where it is once the sheet rests, not where a moving sheet holds it", async () => {
    await mountSnap([0.25, 0.5, 1])
    const button = el("inner-button")
    const bottom = (value) => { button.getBoundingClientRect = () => ({ top: value - 20, bottom: value }) }
    el("dialog").style.transform = "matrix(1, 0, 0, 1, 0, 450)"

    bottom(window.innerHeight + 100)
    button.dispatchEvent(new FocusEvent("focusin", { bubbles: true }))
    expect(offset(), "drawn below the window, in view once the sheet rests: nothing moves").toBe("300px")

    bottom(window.innerHeight + 150)
    button.dispatchEvent(new FocusEvent("focusin", { bubbles: true }))
    expect(offset(), "its lower edge on the window's edge once the sheet rests: still in view").toBe("300px")

    bottom(window.innerHeight + 151)
    button.dispatchEvent(new FocusEvent("focusin", { bubbles: true }))
    expect(offset(), "below the window even once the sheet rests: the highest point").toBe("0px")
  })

  // Moving down to a lower point, the sheet is drawn above where it will
  // rest: a control still in view now is out of view once it gets there.
  it("raises the sheet for a control in view now that the resting sheet would hold below the window", async () => {
    await mountSnap([0.25, 0.5, 1])
    const button = el("inner-button")
    button.getBoundingClientRect = () => ({ top: window.innerHeight - 70, bottom: window.innerHeight - 50 })
    el("dialog").style.transform = "matrix(1, 0, 0, 1, 0, 200)"

    button.dispatchEvent(new FocusEvent("focusin", { bubbles: true }))

    expect(offset(), "100px above its resting place: the control rests 50px under the window").toBe("0px")
  })

  it("reads a drawn place that is a 3D transform, and takes a sheet with no transform as at rest", async () => {
    await mountSnap([0.25, 0.5, 1])
    const button = el("inner-button")
    const bottom = (value) => { button.getBoundingClientRect = () => ({ top: value - 20, bottom: value }) }

    el("dialog").style.transform = "none"
    bottom(window.innerHeight - 10)
    button.dispatchEvent(new FocusEvent("focusin", { bubbles: true }))
    expect(offset(), "no transform to read: judged where it is drawn, in view").toBe("300px")

    el("dialog").style.transform = "matrix3d(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 450, 0, 1)"
    bottom(window.innerHeight + 100)
    button.dispatchEvent(new FocusEvent("focusin", { bubbles: true }))
    expect(offset(), "150px short of its resting place: in view once it rests").toBe("300px")
  })

  it("leaves a sheet with no snap points as it was: its handle is a grip, and a press on it does nothing", async () => {
    application = await mount(markup())
    el("trigger").click()
    await nextFrame()

    pointer("pointerdown", el("handle"), { y: 350, time: 0 })
    pointer("pointerup", el("dialog"), { y: 350, time: 80 })

    expect(el("dialog").hasAttribute("data-snap-index")).toBe(false)
    expect(el("dialog").hasAttribute("open")).toBe(true)
  })
})

// overscroll: a drag against the open edge gives by the square root of
// the distance past it and springs back. Off by default. The rules, each
// held below: the slop is measured on the pointer's travel, the progress
// (and so the backdrop) does not move, a release past the edge always
// goes home, the give is decided at the press (always from the handle,
// elsewhere only where no content can still scroll that way), and a
// person who asked for reduced motion gets none. Height 400 throughout.
describe("poetry--core--drawer overscroll", () => {
  let application

  const frame = async () => {
    await new Promise((resolve) => requestAnimationFrame(() => resolve()))
    await nextFrame()
  }

  const openDrawer = async (options = {}) => {
    application = await mount(markup(options))
    Object.defineProperty(el("dialog"), "offsetHeight", { value: 400, configurable: true })
    Object.defineProperty(el("dialog"), "offsetWidth", { value: 400, configurable: true })
    el("trigger").click()
    await nextFrame()
    return el("dialog")
  }

  // A press at `from` on `target`, then captured moves: [position, time].
  const pull = (target, from, moves, axis = "y") => {
    pointer("pointerdown", target, { [axis]: from, time: 0 })
    for (const [position, time] of moves) pointer("pointermove", el("dialog"), { [axis]: position, time })
  }

  const movement = (axis = "y") => el("dialog").style.getPropertyValue(`--drawer-swipe-movement-${axis}`)
  const progress = () => el("dialog").style.getPropertyValue("--drawer-swipe-progress")
  const snapOffset = () => el("dialog").style.getPropertyValue("--drawer-snap-point-offset")

  // A box of the body that scrolls, or one that only overflows.
  const box = (style) => `<div id="scroller" style="${style}"><p id="inside">tall content</p></div>`
  const sized = (node, { scrollHeight, clientHeight, scrollTop = 0 }) => {
    Object.defineProperty(node, "scrollHeight", { value: scrollHeight, configurable: true })
    Object.defineProperty(node, "clientHeight", { value: clientHeight, configurable: true })
    node.scrollTop = scrollTop
  }

  beforeEach(() => {
    return async () => {
      application.stop()
      document.body.replaceChildren()
      delete window.matchMedia
      await nextFrame()
    }
  })

  it("is off by default: a drag against the open edge leaves the drawer where it is", async () => {
    const dialog = await openDrawer()

    pull(el("handle"), 300, [[250, 16], [200, 32]])

    expect(dialog.hasAttribute("data-swiping")).toBe(false)
    expect(movement()).toBe("")
    expect(progress()).toBe("")

    pointer("pointerup", dialog, { y: 200, time: 48 })
    await frame()

    expect(dialog.hasAttribute("data-open")).toBe(true)
    expect(movement()).toBe("")
  })

  it("gives by the square root of the distance past the edge, and the backdrop's progress stays at 0", async () => {
    const dialog = await openDrawer({ overscroll: true })

    pull(el("handle"), 300, [[250, 16], [200, 32]])

    expect(dialog.hasAttribute("data-swiping")).toBe(true)
    expect(movement(), "100px of pointer is 10px of drawer").toBe("-10px")
    expect(progress()).toBe("0")

    pointer("pointermove", dialog, { y: -600, time: 48 })

    expect(movement(), "900px of pointer is 30px of drawer").toBe("-30px")
    expect(progress()).toBe("0")
  })

  it("measures the slop on the pointer's travel, not on the damped figure", async () => {
    const dialog = await openDrawer({ overscroll: true })

    pull(el("handle"), 300, [[297, 16]])

    expect(dialog.hasAttribute("data-swiping"), "3px is still a press").toBe(false)

    pointer("pointermove", dialog, { y: 291, time: 32 })

    expect(dialog.hasAttribute("data-swiping"), "9px of pointer is a drag, though the drawer moved 3px").toBe(true)
    expect(movement()).toBe("-3px")
  })

  it("follows the pointer toward dismissal as it always did, and a drag back over the edge gives again", async () => {
    const dialog = await openDrawer({ overscroll: true })

    pull(el("handle"), 100, [[200, 16]])

    expect(movement()).toBe("100px")
    expect(progress()).toBe("0.25")

    pointer("pointermove", dialog, { y: 84, time: 32 })

    expect(movement()).toBe("-4px")
    expect(progress()).toBe("0")
  })

  it("springs back on a release past the edge", async () => {
    const dialog = await openDrawer({ overscroll: true })

    pull(el("handle"), 300, [[250, 300], [200, 900]])
    pointer("pointerup", dialog, { y: 200, time: 1500 })
    await frame()

    expect(dialog.hasAttribute("data-open")).toBe(true)
    expect(dialog.hasAttribute("data-swiping")).toBe(false)
    expect(movement()).toBe("0px")
    expect(progress()).toBe("0")
  })

  it("never dismisses on a release past the edge, whichever way the pointer was flicked", async () => {
    const dialog = await openDrawer({ overscroll: true })

    // Away from dismissal: 100px in 10ms.
    pull(el("handle"), 300, [[290, 10], [200, 20]])
    pointer("pointerup", dialog, { y: 200, time: 20 })
    await frame()

    expect(dialog.hasAttribute("data-open"), "an away flick").toBe(true)
    expect(movement()).toBe("0px")

    // Toward dismissal, released while the drawer is still past its edge:
    // 100px in 10ms, a speed that dismisses anywhere else.
    pull(el("handle"), 300, [[100, 100], [200, 110]])
    pointer("pointerup", dialog, { y: 200, time: 110 })
    await frame()

    expect(dialog.hasAttribute("data-open"), "a flick toward dismissal, released past the edge").toBe(true)
    expect(dialog.hasAttribute("data-swiping")).toBe(false)
    expect(movement()).toBe("0px")
  })

  it("still dismisses a drawer dragged out past half its height", async () => {
    const dialog = await openDrawer({ overscroll: true })

    pull(el("handle"), 100, [[60, 300], [350, 900]])
    pointer("pointerup", dialog, { y: 350, time: 1500 })
    await frame()

    expect(dialog.hasAttribute("open")).toBe(false)
  })

  it("gives a sheet with snap points past its full height, and rests it at its highest point", async () => {
    // Points [0.25, 0.5, 1] of 400px: offsets [300, 200, 0], open at the first.
    const dialog = await openDrawer({ overscroll: true, snap: [0.25, 0.5, 1] })

    // 400px up from the peek: 300 to the full height, then 100 past it.
    pull(el("handle"), 500, [[300, 300], [100, 900]])

    expect(movement()).toBe("-310px")
    expect(progress()).toBe("0")

    // An away flick is a step to the next point anywhere else (to the
    // second here); past the edge the sheet rests at its highest.
    pointer("pointermove", dialog, { y: 0, time: 910 })
    pointer("pointerup", dialog, { y: 0, time: 910 })
    await frame()

    expect(snapOffset()).toBe("0px")
    expect(dialog.getAttribute("data-snap-index")).toBe("2")
    expect(movement()).toBe("0px")

    // From the highest point, a flick toward dismissal released past the
    // edge is not a step down either.
    pull(el("handle"), 300, [[100, 2000], [200, 2010]])

    expect(movement()).toBe("-10px")

    pointer("pointerup", dialog, { y: 200, time: 2010 })
    await frame()

    expect(snapOffset()).toBe("0px")
    expect(dialog.getAttribute("data-snap-index")).toBe("2")
    expect(dialog.hasAttribute("open")).toBe(true)
  })

  it("leaves a sheet with snap points that does not give stopped at its full height", async () => {
    await openDrawer({ snap: [0.25, 1] })

    pull(el("handle"), 500, [[300, 300], [100, 900]])

    expect(movement()).toBe("-300px")
  })

  it("does not give under a press on content that can still scroll that way", async () => {
    const dialog = await openDrawer({ overscroll: true, inner: box("overflow-y: auto") })
    sized(el("scroller"), { scrollHeight: 500, clientHeight: 200 })

    pull(el("inside"), 300, [[250, 16], [200, 32]])

    expect(dialog.hasAttribute("data-swiping"), "the drag up is the content's scroll").toBe(false)
    expect(movement()).toBe("")

    // The swipe toward dismissal still starts there.
    pointer("pointermove", dialog, { y: 400, time: 48 })

    expect(movement()).toBe("100px")
  })

  it("decides the give at the press: content scrolled to its end mid-drag changes nothing", async () => {
    const dialog = await openDrawer({ overscroll: true, inner: box("overflow-y: auto") })
    sized(el("scroller"), { scrollHeight: 500, clientHeight: 200 })

    pointer("pointerdown", el("inside"), { y: 300, time: 0 })
    sized(el("scroller"), { scrollHeight: 200, clientHeight: 200 })
    pointer("pointermove", dialog, { y: 200, time: 16 })

    expect(dialog.hasAttribute("data-swiping")).toBe(false)
  })

  it("gives under a press on a box that scrolls but has nothing left to scroll, and on one that only overflows", async () => {
    let dialog = await openDrawer({ overscroll: true, inner: box("overflow-y: auto") })
    sized(el("scroller"), { scrollHeight: 200, clientHeight: 200 })

    pull(el("inside"), 300, [[200, 16]])

    expect(movement(), "content that fits").toBe("-10px")

    application.stop()
    dialog = await openDrawer({ overscroll: true, inner: box("") })
    sized(el("scroller"), { scrollHeight: 500, clientHeight: 200 })

    pull(el("inside"), 300, [[200, 16]])

    expect(dialog.hasAttribute("data-swiping")).toBe(true)
    expect(movement(), "overflow that shows is not a scroll").toBe("-10px")
  })

  it("gives from the handle whatever the content around it can do", async () => {
    // A handle inside a box that can still scroll: the press is on the
    // handle, so the drag is the drawer's.
    const grip = '<div id="scroller" style="overflow-y: auto"><div id="grip" data-slot="drawer-swipe-handle"></div></div>'
    await openDrawer({ overscroll: true, inner: grip })
    sized(el("scroller"), { scrollHeight: 500, clientHeight: 200 })

    pull(el("grip"), 300, [[200, 16]])

    expect(movement()).toBe("-10px")
  })

  it("reads the scroll the other way for a drawer that dismisses upward", async () => {
    // direction up: away from dismissal is down, and content scrolled
    // down can still be dragged back, so there is no give under it.
    const dialog = await openDrawer({ overscroll: true, direction: "up", inner: box("overflow-y: auto") })
    sized(el("scroller"), { scrollHeight: 500, clientHeight: 200, scrollTop: 300 })

    pull(el("inside"), 100, [[200, 16]])

    expect(dialog.hasAttribute("data-swiping")).toBe(false)

    pointer("pointerup", dialog, { y: 200, time: 32 })
    sized(el("scroller"), { scrollHeight: 200, clientHeight: 200 })
    pull(el("inside"), 100, [[200, 16]])

    expect(movement(), "nothing to scroll back: the top sheet gives downward").toBe("-10px")
  })

  it("gives an edge panel along the x axis", async () => {
    const dialog = await openDrawer({ overscroll: true, direction: "right" })

    pull(el("body-text"), 300, [[200, 16]], "x")

    expect(dialog.hasAttribute("data-swiping")).toBe(true)
    expect(movement("x")).toBe("-10px")
    expect(movement("y")).toBe("")
    expect(progress()).toBe("0")

    pointer("pointerup", dialog, { x: 200, time: 900 })
    await frame()

    expect(movement("x")).toBe("0px")
    expect(dialog.hasAttribute("data-open")).toBe(true)
  })

  it("reads sideways scroll for an edge panel", async () => {
    const dialog = await openDrawer({ overscroll: true, direction: "right", inner: box("overflow-x: auto") })
    const scroller = el("scroller")
    Object.defineProperty(scroller, "scrollWidth", { value: 500, configurable: true })
    Object.defineProperty(scroller, "clientWidth", { value: 200, configurable: true })

    pull(el("inside"), 300, [[200, 16]], "x")

    expect(dialog.hasAttribute("data-swiping"), "the content can still scroll right").toBe(false)
  })

  it("stays put for a person who asked for reduced motion", async () => {
    window.matchMedia = (query) => ({ matches: query === "(prefers-reduced-motion: reduce)" })
    const dialog = await openDrawer({ overscroll: true })

    pull(el("handle"), 300, [[250, 16], [200, 32]])

    expect(dialog.hasAttribute("data-swiping")).toBe(false)
    expect(movement()).toBe("")

    // The swipe to dismiss is theirs as before.
    pointer("pointermove", dialog, { y: 400, time: 48 })

    expect(movement()).toBe("100px")
  })

  it('follows data-motion on <html>: stays put at "reduce" with motion on, and gives at "full" under the preference', async () => {
    // A press on the handle pulled 100px up against the open edge: what
    // the drawer's movement reads, then the drawer closed again.
    const pulled = async (reduced, form) => {
      window.matchMedia = (query) => ({ matches: reduced && query === "(prefers-reduced-motion: reduce)" })
      if (form) document.documentElement.setAttribute("data-motion", form)
      else document.documentElement.removeAttribute("data-motion")
      const dialog = await openDrawer({ overscroll: true })

      pull(el("handle"), 300, [[250, 16], [200, 32]])
      const read = [dialog.hasAttribute("data-swiping"), movement()]
      pointer("pointerup", dialog, { y: 200, time: 48 })
      application.stop()
      document.body.replaceChildren()
      await nextFrame()
      return read
    }

    try {
      expect(await pulled(false, "reduce"), "the app stills it").toEqual([false, ""])
      expect(await pulled(true, "full"), "the app keeps it").toEqual([true, "-10px"])
      expect(await pulled(true, null), "nothing said: the system's word").toEqual([false, ""])
      expect(await pulled(false, null)).toEqual([true, "-10px"])
    } finally {
      document.documentElement.removeAttribute("data-motion")
    }
  })

  it("keeps every other way to close: Escape, the backdrop and a wired button", async () => {
    const close = '<button id="close" type="button" data-action="click->poetry--core--drawer#close">Close</button>'
    const reopen = async () => {
      el("trigger").click()
      await nextFrame()
      expect(el("dialog").hasAttribute("data-open")).toBe(true)
    }
    const dialog = await openDrawer({ overscroll: true, inner: close })
    dialog.getBoundingClientRect = () => ({ top: 400, bottom: 800, left: 0, right: 1000, width: 1000, height: 400 })

    // Escape reaches a modal dialog as the platform's cancel event.
    const cancel = new Event("cancel", { cancelable: true })
    dialog.dispatchEvent(cancel)
    await nextFrame()

    expect(cancel.defaultPrevented, "Escape closes through the drawer's own exit").toBe(true)
    expect(dialog.hasAttribute("open"), "Escape").toBe(false)

    await reopen()
    pointer("pointerdown", dialog, { x: 500, y: 100 })
    pointer("pointerup", dialog, { x: 500, y: 100 })
    dialog.dispatchEvent(new MouseEvent("click", { bubbles: true, clientX: 500, clientY: 100 }))
    await nextFrame()

    expect(dialog.hasAttribute("open"), "a press on the backdrop").toBe(false)

    await reopen()
    el("close").click()
    await nextFrame()

    expect(dialog.hasAttribute("open"), "a wired close button").toBe(false)

    // And after a give: the release over the backdrop is not a backdrop
    // press, and the ways out are still there.
    await reopen()
    pull(el("handle"), 420, [[300, 300]])
    pointer("pointerup", dialog, { x: 500, y: 300, time: 900 })
    dialog.dispatchEvent(new MouseEvent("click", { bubbles: true, clientX: 500, clientY: 300 }))
    await frame()

    expect(dialog.hasAttribute("open"), "the click that ends a give dismisses nothing").toBe(true)

    dialog.dispatchEvent(new Event("cancel", { cancelable: true }))
    await nextFrame()

    expect(dialog.hasAttribute("open"), "Escape after a give").toBe(false)
  })
})
