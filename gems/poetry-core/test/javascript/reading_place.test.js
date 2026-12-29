import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"

// What a page the browser loads again finds of the places its last visit
// left, in the tab's storage. A module of its own for each test, as each
// page has; the scroller's own part is in message_scroller.test.js.
const STORED = "poetry:message-scroller"
const place = { id: "m2", top: -30, last: "m9" }
const scroller = (attributes, content = "") => {
  const root = document.createElement("div")
  root.innerHTML = `<div data-poetry--core--message-scroller-target="content" ${content}></div>`
  for (const [name, value] of Object.entries(attributes)) root.setAttribute(name, value)
  return document.body.appendChild(root)
}

describe("helpers/reading_place", () => {
  let page

  const load = async (type) => {
    vi.resetModules()
    vi.spyOn(performance, "getEntriesByType").mockReturnValue(type ? [{ type }] : [])
    page = await import("@poetry/controllers/helpers/reading_place")
  }
  const leave = () => window.dispatchEvent(new Event("pagehide"))

  beforeEach(() => window.sessionStorage.clear())
  afterEach(() => {
    vi.restoreAllMocks()
    document.body.innerHTML = ""
    window.history.replaceState(null, "", "/")
  })

  it("gives a reloaded page the places it was left with, by the scroller's id or its list's", async () => {
    await load("navigate")
    const off = [page.answerForPlace(scroller({ id: "one" }), () => place), page.answerForPlace(scroller({}, 'id="two"'), () => ({ end: true })),
      page.answerForPlace(scroller({}), () => place), page.answerForPlace(scroller({ id: "none" }), () => null)]
    leave()
    off.forEach((stop) => stop())

    for (const type of ["reload", "back_forward"]) {
      await load(type)
      expect(page.placeBefore(scroller({ id: "one" }))).toEqual(place)
      expect(page.placeBefore(scroller({}, 'id="two"'))).toEqual({ end: true })
      expect(page.placeBefore(scroller({}))).toBe(null)
      expect(page.placeBefore(scroller({ id: "none" }))).toBe(null)
    }
  })

  it("gives none to a page gone to, to another page, or once a page is rendered over it", async () => {
    window.sessionStorage.setItem(STORED, JSON.stringify({ page: "/", places: { one: place } }))
    await load("navigate")
    expect(page.placeBefore(scroller({ id: "one" }))).toBe(null)

    await load("reload")
    document.dispatchEvent(new CustomEvent("turbo:before-render", { detail: { newBody: document.createElement("body") } }))
    expect(page.placeBefore(scroller({ id: "one" }))).toBe(null)

    window.history.replaceState(null, "", "/?page=2")
    await load("reload")
    expect(page.placeBefore(scroller({ id: "one" }))).toBe(null)
  })

  it("takes out what it said when there is no place to keep", async () => {
    window.sessionStorage.setItem(STORED, "{}")
    await load("navigate")
    const off = page.answerForPlace(scroller({ id: "one" }), () => null)
    leave()
    off()
    expect(window.sessionStorage.getItem(STORED)).toBe(null)
  })

  it("opens as asked where storage is refused or says something else", async () => {
    window.sessionStorage.setItem(STORED, "{not json")
    await load("reload")
    expect(page.placeBefore(scroller({ id: "one" }))).toBe(null)

    const refuse = () => { throw new DOMException("no", "SecurityError") }
    vi.spyOn(Storage.prototype, "getItem").mockImplementation(refuse)
    vi.spyOn(Storage.prototype, "setItem").mockImplementation(refuse)
    await load("reload")
    expect(page.placeBefore(scroller({ id: "one" }))).toBe(null)
    const off = page.answerForPlace(scroller({ id: "one" }), () => place)
    expect(leave).not.toThrow()
    off()
  })
})
