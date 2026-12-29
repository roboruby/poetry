import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { hasScope } from "@poetry/controllers/helpers/scope"
import { morphChildren } from "./support/morph"

// poetry--core--reorderable-list JS-unit. What this file proves: a drag by
// the grip moves the rows it passes around the held row and sends one move
// naming a record ("after" the row above, or "before" the row below at the
// top); an unchanged order sends nothing; Escape and pointercancel put the
// row back; the list is busy from the submit until the server's order is
// back and refuses a second move meanwhile; the server's answer decides
// what comes next (a stream is the answer, a redirect is Turbo's visit, a
// 204 asks for a refresh, a failure puts the row back and says so); and
// the move is announced from the rows on the page once it settles.

const ID = "poetry--core--reorderable-list"
const HEIGHT = 40
const TOP = 100
const MESSAGES = {
  before: "{label} moved before {other}.", after: "{label} moved after {other}.",
  first: "{label} moved to the top.", last: "{label} moved to the bottom.",
  unmoved: "{label} was not moved.", failed: "{label} could not be moved."
}

const wait = (ms = 0) => new Promise((resolve) => setTimeout(resolve, ms))
const frame = () => wait(20)
const el = (id) => document.getElementById(id)

const row = (key, label) => `
  <li id="reorderable-list-item-${key}" data-slot="reorderable-list-item" data-key="${key}" data-label="${label}">
    <span data-slot="reorderable-list-grip" id="grip-${key}"
          data-action="pointerdown->${ID}#grab pointermove->${ID}#drag pointerup->${ID}#drop pointercancel->${ID}#cancel"></span>
    <span>${label}</span>
    <form data-slot="reorderable-list-form" action="/slides/${key}" method="post" id="form-${key}">
      <input type="hidden" name="position" disabled data-slot="reorderable-list-field">
      <button type="submit" name="position" value="first" data-move="top" id="top-${key}">Top</button>
      <button type="submit" name="position" value='{"after":"z"}' data-move="down" id="down-${key}">Down</button>
    </form>
  </li>`

const markup = (rows = [["a", "Alpha"], ["b", "Bravo"], ["c", "Charlie"]], id = "slides") => `
  <div id="${id}" data-controller="${ID}" data-slot="reorderable-list"
       data-${ID}-messages-value='${JSON.stringify(MESSAGES)}'
       data-action="submit->${ID}#submit turbo:submit-end->${ID}#submitEnd">
    <ol data-${ID}-target="list" id="list-${id}">${rows.map(([key, label]) => row(key, label)).join("")}</ol>
    <p data-${ID}-target="status" id="status-${id}"></p>
  </div>`

const order = (id = "slides") => [...el(`list-${id}`).children].map((child) => child.dataset.key)
const polite = () => document.querySelector("[aria-live=polite]")?.textContent ?? ""
// An announcement lands after the live region's warmup and a frame, which a
// loaded machine stretches past any fixed wait: wait for the words instead.
const announced = (text) => vi.waitFor(() => expect(polite()).toContain(text), { timeout: 2000 })

// jsdom has no layout: each row's place is its index in its list, HEIGHT
// pixels apart, the list starting at TOP.
const lay = () => {
  for (const list of document.querySelectorAll("ol")) {
    list.getBoundingClientRect = () => ({ top: TOP, bottom: TOP + HEIGHT * list.children.length, left: 0, right: 300 })
    for (const item of list.children) {
      Object.defineProperty(item, "offsetTop", { configurable: true, get: () => [...item.parentElement.children].indexOf(item) * HEIGHT })
      Object.defineProperty(item, "offsetHeight", { configurable: true, get: () => HEIGHT })
    }
  }
}

const pointer = (type, target, y, id = 1) => {
  const event = new MouseEvent(type, { bubbles: true, cancelable: true, clientY: y, button: 0 })
  Object.defineProperty(event, "pointerId", { value: id })
  Object.defineProperty(event, "pointerType", { value: "mouse" })
  target.dispatchEvent(event)
  return event
}

// Where a row's grip is taken: the middle of its place.
const middle = (index) => TOP + index * HEIGHT + HEIGHT / 2

let application
let sent
let refused
let keep

async function mount(html = markup()) {
  document.body.innerHTML = html
  lay()
  Element.prototype.setPointerCapture ||= () => {}
  Element.prototype.releasePointerCapture ||= () => {}
  application = Application.start()
  registerPoetryControllers(application)
  await wait()
}

// Takes the page away the way a visit does, while the application still
// runs, so every controller disconnects (its listeners and the busy timer
// go with it), and only then stops the application. application.stop()
// alone stops watching the page but disconnects nothing: the controllers
// lived on, and a busy timer from an earlier test settled a later test's
// move SETTLE_WAIT later, once a loaded machine had made the file that long.
async function unmount() {
  document.body.innerHTML = ""
  await wait()
  application?.stop()
}

// Turbo's place: a submit that reaches the document is recorded and not
// sent, unless a controller refused it first.
const turbo = (event) => {
  if (event.defaultPrevented) {
    refused.push(event.target.id)
    return
  }
  event.preventDefault()
  sent.push({ form: event.target.id, position: new FormData(event.target, event.submitter).get("position") })
}

const submitEnd = (formId, detail) => {
  el(formId).dispatchEvent(new CustomEvent("turbo:submit-end", { bubbles: true, detail }))
}

const refreshes = () => document.querySelectorAll('turbo-stream[action="refresh"]').length

// Turbo's way of drawing a stream: turbo:before-stream-render on the
// <turbo-stream>, then the render step the event carries (which a
// listener may have wrapped).
const drawStream = async (action, draw) => {
  const stream = document.createElement("turbo-stream")
  stream.setAttribute("action", action)
  document.body.append(stream)
  const event = new CustomEvent("turbo:before-stream-render", { bubbles: true, cancelable: true, detail: { render: async () => draw() } })
  stream.dispatchEvent(event)
  await event.detail.render(stream)
  stream.remove()
}

describe("poetry--core--reorderable-list", () => {
  beforeEach(() => {
    sent = []
    refused = []
    keep = window.matchMedia
    document.addEventListener("submit", turbo)
  })

  afterEach(async () => {
    // The moves are kept beside the controllers: one a test answered and
    // never drew is settled here, or the next test's list, with the same
    // ids, would arrive as its answer.
    document.dispatchEvent(new Event("turbo:render"))
    await wait(40)
    document.removeEventListener("submit", turbo)
    await unmount()
    window.matchMedia = keep
  })

  it("moves the rows a held row passes, and sends it after the row above", async () => {
    await mount()

    pointer("pointerdown", el("grip-a"), middle(0))
    expect(el("slides").hasAttribute("data-dragging")).toBe(true)
    pointer("pointermove", el("grip-a"), middle(1) + 5)
    expect(order(), "Bravo made way").toEqual(["b", "a", "c"])
    expect(el("reorderable-list-item-a").style.transform).toBe("translateY(5px)")
    pointer("pointerup", el("grip-a"), middle(1) + 5)

    expect(sent).toEqual([{ form: "form-a", position: '{"after":"b"}' }])
    expect(el("form-a").querySelector("input[type=hidden]").disabled, "the field is off again").toBe(true)
    expect(el("reorderable-list-item-a").style.transform).toBe("")
    expect(el("reorderable-list-item-a").hasAttribute("data-dragging")).toBe(false)
    expect(el("slides").getAttribute("aria-busy")).toBe("true")
  })

  it("sends a row dropped at the top before the row below it", async () => {
    await mount()

    pointer("pointerdown", el("grip-c"), middle(2))
    pointer("pointermove", el("grip-c"), middle(0) - 5)
    expect(order()).toEqual(["c", "a", "b"])
    pointer("pointerup", el("grip-c"), middle(0) - 5)

    expect(sent).toEqual([{ form: "form-c", position: '{"before":"a"}' }])
  })

  it("sends nothing when the row is set down where it was", async () => {
    await mount()

    pointer("pointerdown", el("grip-b"), middle(1))
    pointer("pointermove", el("grip-b"), middle(1) + 10)
    pointer("pointerup", el("grip-b"), middle(1) + 10)

    expect(sent).toEqual([])
    expect(el("slides").hasAttribute("aria-busy")).toBe(false)
  })

  it("puts the row back on Escape and on pointercancel", async () => {
    await mount()

    pointer("pointerdown", el("grip-a"), middle(0))
    pointer("pointermove", el("grip-a"), middle(2) + 5)
    expect(order()).toEqual(["b", "c", "a"])
    const escape = new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true })
    document.dispatchEvent(escape)
    expect(order()).toEqual(["a", "b", "c"])
    expect(escape.defaultPrevented).toBe(true)
    pointer("pointerup", el("grip-a"), middle(2) + 5)

    pointer("pointerdown", el("grip-a"), middle(0))
    pointer("pointermove", el("grip-a"), middle(1) + 5)
    pointer("pointercancel", el("grip-a"), middle(1) + 5)
    expect(order()).toEqual(["a", "b", "c"])
    expect(sent).toEqual([])
  })

  it("ignores another pointer and a button other than the main one", async () => {
    await mount()

    const right = new MouseEvent("pointerdown", { bubbles: true, cancelable: true, clientY: middle(0), button: 2 })
    Object.defineProperty(right, "pointerId", { value: 1 })
    Object.defineProperty(right, "pointerType", { value: "mouse" })
    el("grip-a").dispatchEvent(right)
    expect(el("slides").hasAttribute("data-dragging")).toBe(false)

    pointer("pointerdown", el("grip-a"), middle(0), 1)
    pointer("pointermove", el("grip-a"), middle(2) + 5, 2)
    expect(order(), "a second finger moves nothing").toEqual(["a", "b", "c"])
  })

  it("is busy from a button's submit, and refuses a second move until the order is back", async () => {
    await mount()

    el("top-b").click()
    expect(sent).toEqual([{ form: "form-b", position: "first" }])
    expect(el("slides").getAttribute("aria-busy")).toBe("true")

    el("top-c").click()
    expect(refused).toEqual(["form-c"])
    pointer("pointerdown", el("grip-a"), middle(0))
    expect(el("slides").hasAttribute("data-dragging"), "no drag while busy").toBe(false)
  })

  it("asks for a refresh after a 204, and announces where the row went once the page is rendered", async () => {
    await mount()

    pointer("pointerdown", el("grip-a"), middle(0))
    pointer("pointermove", el("grip-a"), middle(1) + 5)
    pointer("pointerup", el("grip-a"), middle(1) + 5)
    submitEnd("form-a", { success: true, fetchResponse: { redirected: false, contentType: "" } })
    expect(refreshes()).toBe(1)

    document.dispatchEvent(new Event("turbo:morph"))
    await wait(250)

    await announced("Alpha moved after Bravo.")
    expect(el("slides").hasAttribute("aria-busy")).toBe(false)
  })

  it("leaves a redirect to Turbo and reads a stream as the answer", async () => {
    await mount()

    el("top-b").click()
    submitEnd("form-b", { success: true, fetchResponse: { redirected: true, contentType: "text/html" } })
    expect(refreshes(), "Turbo follows a redirect").toBe(0)

    el("list-slides").prepend(el("reorderable-list-item-b"))
    document.dispatchEvent(new Event("turbo:render"))
    await wait(250)
    await announced("Bravo moved to the top.")

    el("top-c").click()
    submitEnd("form-c", { success: true, fetchResponse: {
      redirected: false, contentType: "text/vnd.turbo-stream.html; charset=utf-8",
      responseText: Promise.resolve('<turbo-stream action="update" target="rows"><template></template></turbo-stream>')
    } })
    expect(refreshes(), "a stream is the answer").toBe(0)
    await wait(250)
    expect(refreshes(), "and nothing asks for the page while it waits").toBe(0)
    expect(el("slides").getAttribute("aria-busy"), "still waiting until the stream is drawn").toBe("true")
    await drawStream("update", () => el("list-slides").prepend(el("reorderable-list-item-c")))
    await wait(250)
    await announced("Charlie moved to the top.")
    expect(el("slides").hasAttribute("aria-busy")).toBe(false)
  })

  it("puts a refused row back, says so where it can be seen, and asks for the server's order", async () => {
    await mount()

    pointer("pointerdown", el("grip-a"), middle(0))
    pointer("pointermove", el("grip-a"), middle(2) + 5)
    pointer("pointerup", el("grip-a"), middle(2) + 5)
    expect(order()).toEqual(["b", "c", "a"])

    submitEnd("form-a", { success: false, fetchResponse: { redirected: false, contentType: "" } })
    expect(order(), "back at once").toEqual(["a", "b", "c"])
    expect(refreshes()).toBe(1)

    document.dispatchEvent(new Event("turbo:render"))
    await wait(250)
    await announced("Alpha could not be moved.")
    expect(el("status-slides").textContent).toBe("Alpha could not be moved.")
    expect(el("slides").hasAttribute("aria-busy")).toBe(false)
  })

  it("says a row was not moved when the server's order does not show the move", async () => {
    await mount()

    pointer("pointerdown", el("grip-a"), middle(0))
    pointer("pointermove", el("grip-a"), middle(1) + 5)
    pointer("pointerup", el("grip-a"), middle(1) + 5)
    submitEnd("form-a", { success: true, fetchResponse: { redirected: false, contentType: "" } })

    // The server's order: someone else's move won, Alpha is still first.
    el("list-slides").prepend(el("reorderable-list-item-a"))
    document.dispatchEvent(new Event("turbo:morph"))
    await wait(250)

    await announced("Alpha was not moved.")
  })

  it("asks for a refresh after a move the server took and answered 200 with nothing in it, and says where the row went", async () => {
    await mount(markup([["a", "Alpha"], ["z", "Zulu"], ["b", "Bravo"]]))

    el("down-a").click()
    submitEnd("form-a", { success: true, fetchResponse: {
      redirected: false, contentType: "text/vnd.turbo-stream.html; charset=utf-8", responseText: Promise.resolve("")
    } })
    await wait(20)
    expect(refreshes(), "as after a 204").toBe(1)
    expect(el("slides").getAttribute("aria-busy"), "busy until the server's order is drawn").toBe("true")

    el("reorderable-list-item-z").after(el("reorderable-list-item-a"))
    document.dispatchEvent(new Event("turbo:morph"))
    await wait(250)
    await announced("Alpha moved after Zulu.")
    expect(el("slides").hasAttribute("aria-busy")).toBe(false)
    expect(el("status-slides").textContent, "nothing is said to have failed").toBe("")
  })

  it("settles a move when the server's answer is a new list with the same rows", async () => {
    await mount(markup([["a", "Alpha"], ["z", "Zulu"], ["b", "Bravo"]]))

    el("down-a").click()
    expect(sent).toEqual([{ form: "form-a", position: '{"after":"z"}' }])
    submitEnd("form-a", { success: true, fetchResponse: { redirected: false, contentType: "text/vnd.turbo-stream.html", responseText: Promise.resolve('<turbo-stream action="update" target="rows"><template></template></turbo-stream>') } })

    // A stream replaced the list: Alpha after Zulu.
    const fresh = document.createElement("div")
    fresh.innerHTML = markup([["z", "Zulu"], ["a", "Alpha"], ["b", "Bravo"]])
    el("slides").replaceWith(fresh.firstElementChild)
    lay()
    await wait(250)

    await announced("Alpha moved after Zulu.")
    expect(el("slides").hasAttribute("aria-busy")).toBe(false)
  })

  it("names the row a button moves after, read from the list", async () => {
    await mount(markup([["a", "Alpha"], ["z", "Zulu"]]))

    el("down-a").click()
    submitEnd("form-a", { success: true, fetchResponse: { redirected: false, contentType: "" } })
    el("list-slides").append(el("reorderable-list-item-a"))
    document.dispatchEvent(new Event("turbo:morph"))
    await wait(250)

    await announced("Alpha moved after Zulu.")
  })

  it("leaves a nested list's rows and forms to that list", async () => {
    await mount(markup().replace('<span>Alpha</span>', `<div>${markup([["x", "Xray"], ["y", "Yankee"]], "inner")}</div>`))

    el("top-y").click()
    expect(el("inner").getAttribute("aria-busy")).toBe("true")
    expect(el("slides").hasAttribute("aria-busy"), "the outer list is not busy").toBe(false)
  })

  it("scrolls the box around the list while the pointer is near its edge", async () => {
    await mount(`<div id="box" style="overflow-y: auto">${markup()}</div>`)
    const box = el("box")
    let scrollTop = 0
    Object.defineProperty(box, "scrollHeight", { configurable: true, get: () => 1000 })
    Object.defineProperty(box, "clientHeight", { configurable: true, get: () => 200 })
    Object.defineProperty(box, "scrollTop", { configurable: true, get: () => scrollTop, set: (value) => { scrollTop = Math.max(0, Math.min(800, value)) } })
    box.getBoundingClientRect = () => ({ top: 0, bottom: 200, left: 0, right: 300 })

    pointer("pointerdown", el("grip-a"), middle(0))
    pointer("pointermove", el("grip-a"), 195)
    await wait(60)
    expect(scrollTop, "scrolled down at the bottom edge").toBeGreaterThan(0)

    pointer("pointermove", el("grip-a"), 100)
    const stopped = scrollTop
    await wait(60)
    expect(scrollTop, "stops away from the edge").toBe(stopped)
    pointer("pointerup", el("grip-a"), 100)
  })

  it("slides the rows that make way, and not under reduced motion", async () => {
    await mount()
    const slides = []
    for (const item of document.querySelectorAll("li")) item.animate = (keyframes) => slides.push([item.dataset.key, keyframes[0].transform])

    window.matchMedia = () => ({ matches: false })
    pointer("pointerdown", el("grip-a"), middle(0))
    pointer("pointermove", el("grip-a"), middle(1) + 5)
    expect(slides).toEqual([["b", "translateY(40px)"]])
    pointer("pointercancel", el("grip-a"), middle(1) + 5)

    slides.length = 0
    window.matchMedia = () => ({ matches: true })
    pointer("pointerdown", el("grip-a"), middle(0))
    pointer("pointermove", el("grip-a"), middle(1) + 5)
    expect(slides).toEqual([])
  })

  it('follows data-motion on <html>: no slide at "reduce" with motion on, a slide at "full" under the preference', async () => {
    await mount()
    const slides = []
    for (const item of document.querySelectorAll("li")) item.animate = (keyframes) => slides.push([item.dataset.key, keyframes[0].transform])
    // One row held past its neighbour and let go where it was taken from.
    const makeWay = (reduced, form) => {
      window.matchMedia = (query) => ({ matches: reduced && query === "(prefers-reduced-motion: reduce)" })
      if (form) document.documentElement.setAttribute("data-motion", form)
      else document.documentElement.removeAttribute("data-motion")
      slides.length = 0
      pointer("pointerdown", el("grip-a"), middle(0))
      pointer("pointermove", el("grip-a"), middle(1) + 5)
      const made = [...slides]
      pointer("pointercancel", el("grip-a"), middle(1) + 5)
      return made
    }

    try {
      expect(makeWay(false, "reduce"), "the app stills it").toEqual([])
      expect(makeWay(true, "full"), "the app keeps it").toEqual([["b", "translateY(40px)"]])
      expect(makeWay(true, null), "nothing said: the system's word").toEqual([])
      expect(makeWay(false, null)).toEqual([["b", "translateY(40px)"]])
    } finally {
      document.documentElement.removeAttribute("data-motion")
    }
  })

  it("moves the rows in the document whether or not it slides them", async () => {
    await mount()
    const order = () => [...document.querySelectorAll("li")].map((item) => item.dataset.key)

    document.documentElement.setAttribute("data-motion", "reduce")
    try {
      pointer("pointerdown", el("grip-a"), middle(0))
      pointer("pointermove", el("grip-a"), middle(1) + 5)

      expect(order(), "the neighbour made way, at once").toEqual(["b", "a", "c"])
      pointer("pointercancel", el("grip-a"), middle(1) + 5)
      expect(order()).toEqual(["a", "b", "c"])
    } finally {
      document.documentElement.removeAttribute("data-motion")
    }
  })

  it("puts focus back on the moved row's button when the new list dropped it to the page", async () => {
    await mount(markup([["a", "Alpha"], ["z", "Zulu"], ["b", "Bravo"]]))

    el("down-a").focus()
    el("down-a").click()
    submitEnd("form-a", { success: true, fetchResponse: { redirected: false, contentType: "text/vnd.turbo-stream.html", responseText: Promise.resolve('<turbo-stream action="update" target="rows"><template></template></turbo-stream>') } })
    const fresh = document.createElement("div")
    fresh.innerHTML = markup([["z", "Zulu"], ["a", "Alpha"], ["b", "Bravo"]])
    el("slides").replaceWith(fresh.firstElementChild)
    lay()
    expect(document.activeElement, "the replaced button took focus with it").toBe(document.body)
    await wait(250)

    expect(document.activeElement?.id).toBe("down-a")
  })

  it("leaves focus where the person moved it", async () => {
    await mount(`${markup([["a", "Alpha"], ["z", "Zulu"]])}<button id="elsewhere">Elsewhere</button>`)

    el("down-a").focus()
    el("down-a").click()
    el("elsewhere").focus()
    submitEnd("form-a", { success: true, fetchResponse: { redirected: false, contentType: "" } })
    el("list-slides").append(el("reorderable-list-item-a"))
    document.dispatchEvent(new Event("turbo:morph"))
    await wait(250)

    expect(document.activeElement?.id).toBe("elsewhere")
  })

  it("scrolls the page when the box around the list cannot scroll", async () => {
    // Chrome computes overflow-y: auto for a box with overflow-x: auto.
    await mount(`<div id="wrap" style="overflow-x: auto; overflow-y: auto">${markup()}</div>`)
    let page = 0
    const root = document.scrollingElement ?? document.documentElement
    Object.defineProperty(root, "scrollTop", { configurable: true, get: () => page, set: (value) => { page = Math.max(0, value) } })
    Object.defineProperty(root, "scrollHeight", { configurable: true, get: () => 2000 })
    Object.defineProperty(root, "clientHeight", { configurable: true, get: () => 600 })
    Object.defineProperty(window, "innerHeight", { configurable: true, value: 600 })
    el("wrap").getBoundingClientRect = () => ({ top: 0, bottom: 300, left: 0, right: 300 })
    // What Chrome reports for such a box: a pixel taller than it shows, and
    // a scroll position that never moves.
    Object.defineProperty(el("wrap"), "scrollHeight", { configurable: true, get: () => 301 })
    Object.defineProperty(el("wrap"), "clientHeight", { configurable: true, get: () => 300 })
    Object.defineProperty(el("wrap"), "scrollTop", { configurable: true, get: () => 0, set: () => {} })

    pointer("pointerdown", el("grip-a"), middle(0))
    pointer("pointermove", el("grip-a"), 590)
    await wait(60)
    expect(page, "the wrapper's overflow-y computes to auto, but it does not move").toBeGreaterThan(0)
    pointer("pointerup", el("grip-a"), 590)
  })

  it("never announces a move whose answer did not come", async () => {
    await mount()

    el("top-b").click()
    await unmount() // the page is left mid-request
    await mount()
    await wait(250)

    expect(polite()).not.toContain("Bravo")
    expect(el("slides").hasAttribute("aria-busy")).toBe(false)
  })

  it("does not settle on a refresh stream's render, which only starts a visit", async () => {
    await mount()

    el("top-b").click()
    submitEnd("form-b", { success: true, fetchResponse: { redirected: false, contentType: "" } })
    await drawStream("refresh", () => {})
    await wait(250)
    expect(el("slides").getAttribute("aria-busy")).toBe("true")

    el("list-slides").prepend(el("reorderable-list-item-b"))
    document.dispatchEvent(new Event("turbo:render"))
    await wait(250)
    await announced("Bravo moved to the top.")
  })

  it("does not settle a move still out when another render lands", async () => {
    await mount()

    el("top-b").click()
    document.dispatchEvent(new Event("turbo:morph"))
    await wait(250)
    expect(el("slides").getAttribute("aria-busy"), "someone else's render is not the answer").toBe("true")
    expect(polite()).not.toContain("Bravo")

    submitEnd("form-b", { success: true, fetchResponse: { redirected: false, contentType: "" } })
    el("list-slides").prepend(el("reorderable-list-item-b"))
    document.dispatchEvent(new Event("turbo:morph"))
    await wait(250)
    await announced("Bravo moved to the top.")
  })

  it("leaves nothing behind when it disconnects", async () => {
    await mount()
    const controller = application.getControllerForElementAndIdentifier(el("slides"), ID)

    pointer("pointerdown", el("grip-a"), middle(0))
    el("slides").remove()
    await frame()

    expect(hasScope(controller)).toBe(false)
  })

  it("a morph in the middle of a drag leaves the row held where the pointer has it", async () => {
    await mount()
    pointer("pointerdown", el("grip-a"), middle(0))
    pointer("pointermove", el("grip-a"), middle(0) + 6)
    expect(el("reorderable-list-item-a").style.transform).toBe("translateY(6px)")
    await morphChildren({ children: [el("slides")] }, markup())

    expect(el("reorderable-list-item-a").style.transform).toBe("translateY(6px)")
    expect([el("reorderable-list-item-a"), el("slides")].map((held) => held.hasAttribute("data-dragging"))).toEqual([true, true])
    pointer("pointercancel", el("grip-a"), middle(0))
    await morphChildren({ children: [el("slides")] }, markup())
    expect(document.querySelector("[data-dragging]")).toBeNull()
  })
})
