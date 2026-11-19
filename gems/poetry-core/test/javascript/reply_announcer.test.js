import { afterEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"

// What a transcript says about a reply being written: a cue when it
// starts, nothing while it is drawn again and again, and its text once
// when it is finished in place. A finished row that replaces the busy one
// is the log's own to say, so here it is silence.

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))

const ANNOUNCER = "poetry--core--reply-announcer"

const el = (id) => document.getElementById(id)
// The shared live regions' text: what is said. A silenced row is not one of them.
const live = () => Array.from(document.querySelectorAll('[aria-live]:not([aria-live="off"])'))
  .map((region) => region.textContent).join("|")
const heard = (text) => vi.waitFor(() => expect(live()).toContain(text))
// Long enough for the shared region's warm-up and its spacing to pass.
const settled = () => new Promise((resolve) => setTimeout(resolve, 450))

const row = (id, text, { busy = false } = {}) =>
  `<div data-slot="message-scroller-item" data-message-id="${id}" id="row-${id}"
        ${busy ? 'data-streaming aria-live="off"' : ""}><p>${text}</p></div>`

const log = (rows = "", replying = "A reply is being written") => `
  <div id="log" role="log" aria-relevant="additions" data-slot="message-scroller-content"
       data-controller="${ANNOUNCER}" data-${ANNOUNCER}-replying-value="${replying}">${rows}</div>`

describe("poetry--core--reply-announcer", () => {
  let application

  const mount = async (html) => {
    document.body.innerHTML = `<div id="host"></div>`
    application = Application.start()
    registerPoetryControllers(application)
    await nextFrame()
    el("host").innerHTML = html
    await nextFrame()
  }

  // The server's replace: the row out, a new element in.
  const replace = async (id, html) => {
    el(`row-${id}`).outerHTML = html
    await nextFrame()
  }

  afterEach(async () => {
    el("host")?.replaceChildren()
    await nextFrame()
    application.stop()
  })

  it("says once that a reply is being written, however many times its row is drawn", async () => {
    await mount(log(row("q", "Which orders are late?")))

    el("log").insertAdjacentHTML("beforeend", row("r1", "", { busy: true }))
    await nextFrame()
    await heard("A reply is being written")

    await replace("r1", row("r1", "Two", { busy: true }))
    await replace("r1", row("r1", "Two orders", { busy: true }))
    await replace("r1", row("r1", "Two orders are late", { busy: true }))
    await settled()

    expect(live().match(/A reply is being written/g)).toHaveLength(1)
    expect(live()).not.toContain("Two")
  })

  it("leaves a finished row that replaces the busy one to the log, and says the next reply is being written", async () => {
    await mount(log())
    el("log").insertAdjacentHTML("beforeend", row("r1", "Two", { busy: true }))
    await nextFrame()
    await heard("A reply is being written")

    await replace("r1", row("r1", "Two orders are late."))
    await settled()

    expect(live()).not.toContain("Two orders are late.")
    expect(el("row-r1").hasAttribute("aria-live")).toBe(false)

    el("log").insertAdjacentHTML("beforeend", row("r2", "", { busy: true }))
    await nextFrame()
    await settled()

    expect(live().match(/A reply is being written/g)).toHaveLength(1)
    expect(live()).toContain("A reply is being written")
  })

  it("says a reply finished in place, once and whole, and keeps the row out of the log's hearing", async () => {
    await mount(log())
    el("log").insertAdjacentHTML("beforeend", row("r1", "Two orders", { busy: true }))
    await nextFrame()

    // A morph: the same element, its text longer, the marks gone, and a
    // last paragraph added in the same change.
    const finished = el("row-r1")
    finished.querySelector("p").textContent = "Two orders are late."
    finished.insertAdjacentHTML("beforeend", "<p>ORD-1041 is one.</p>")
    finished.removeAttribute("aria-live")
    finished.removeAttribute("data-streaming")
    await nextFrame()

    await heard("Two orders are late. ORD-1041 is one.")
    expect(el("row-r1")).toBe(finished)
    expect(finished.getAttribute("aria-live")).toBe("off")
  })

  it("a row that is marked in place is a reply being written too", async () => {
    await mount(log(row("r1", "")))

    el("row-r1").setAttribute("data-streaming", "")
    el("row-r1").setAttribute("aria-live", "off")
    await nextFrame()

    await heard("A reply is being written")
  })

  it("says nothing of a row already being written when the page opens, and still says it when finished", async () => {
    await mount(log(row("r1", "Two orders", { busy: true })))
    await settled()

    expect(live()).not.toContain("A reply is being written")

    el("row-r1").querySelector("p").textContent = "Two orders are late."
    el("row-r1").removeAttribute("data-streaming")
    el("row-r1").removeAttribute("aria-live")
    await nextFrame()

    await heard("Two orders are late.")
  })

  it("speaks for an element inside a row too, for a page that draws only that element again", async () => {
    await mount(log(`<div data-slot="message-scroller-item" data-message-id="7"><div id="inner"><p></p></div></div>`))
    const inner = el("inner")

    inner.setAttribute("data-streaming", "")
    inner.setAttribute("aria-live", "off")
    await nextFrame()
    await heard("A reply is being written")

    inner.querySelector("p").textContent = "Two orders are late."
    inner.removeAttribute("data-streaming")
    inner.removeAttribute("aria-live")
    await nextFrame()
    await heard("Two orders are late.")

    // A later drawing of the finished element takes the silence off
    // again: the reply was said, and is not said twice.
    await settled()
    const before = live()
    inner.insertAdjacentHTML("beforeend", "<p>Sources</p>")
    inner.removeAttribute("aria-live")
    await nextFrame()
    await settled()

    expect(live()).toBe(before)
  })

  it("a row that was never marked is the log's, and nothing is said for it", async () => {
    await mount(log())

    el("log").insertAdjacentHTML("beforeend", row("m1", "Hello from Ana"))
    await nextFrame()
    el("row-m1").setAttribute("aria-live", "off")
    await nextFrame()
    el("row-m1").removeAttribute("aria-live")
    await nextFrame()
    await settled()

    expect(live().replaceAll("|", "")).toBe("")
  })

  it("forgets a reply whose row is taken away, so the same id can be written again", async () => {
    await mount(log())
    el("log").insertAdjacentHTML("beforeend", row("r1", "Two", { busy: true }))
    await nextFrame()
    await heard("A reply is being written")
    await settled()

    el("row-r1").remove()
    await nextFrame()
    el("log").insertAdjacentHTML("beforeend", row("r1", "", { busy: true }))
    await nextFrame()
    await settled()

    expect(live().match(/A reply is being written/g)?.length ?? 0).toBeGreaterThanOrEqual(1)
  })

  it("with no words for it, a reply's start is not said, and its finish in place still is", async () => {
    await mount(log("", ""))
    el("log").insertAdjacentHTML("beforeend", row("r1", "Two", { busy: true }))
    await nextFrame()
    await settled()

    expect(live().replaceAll("|", "")).toBe("")

    el("row-r1").removeAttribute("data-streaming")
    el("row-r1").removeAttribute("aria-live")
    await nextFrame()

    await heard("Two")
  })

  it("changes inside a row, and a mark deeper than a row (the Markdown inside it), are not its business", async () => {
    await mount(log(row("r1", "Two", { busy: true })))

    el("row-r1").insertAdjacentHTML("beforeend", '<div id="inner" data-streaming><span>Two orders</span></div>')
    await nextFrame()
    el("inner").removeAttribute("data-streaming")
    await nextFrame()
    await settled()

    expect(live().replaceAll("|", "")).toBe("")
  })
})
