import { beforeEach, describe, expect, it, vi } from "vitest"
import { isHeld, isStaying, noteServedWord, placeInMorphs, prepareMorph } from "@poetry/controllers/helpers/morph_panels"
import { installMorphGuard } from "@poetry/controllers/helpers/morph_guard"
import { portalContent, restoreContent, isPortaled } from "@poetry/controllers/helpers/portal"

// What a morph of the page is given to go by: the server's tree, arranged
// after what is open on the page. The morph itself is the browser gate's
// to prove (rake test:morph_state).

const token = (letter) => letter.repeat(16).replace(/[^0-9a-f]/g, "0")
const popover = (letter, { name = "Open", body = "Panel", open = false } = {}) => `
  <div data-slot="popover" data-component="popover" data-controller="poetry--core--popover"
    data-poetry--core--popover-open-value="${open}">
    <button id="poetry-popover-${token(letter)}-trigger" data-slot="popover-trigger" data-component="button"
      aria-controls="poetry-popover-${token(letter)}-content" aria-expanded="${open}">${name}</button>
    <div id="poetry-popover-${token(letter)}-content" data-slot="popover-content" ${open ? "data-open" : "data-closed hidden"}>${body}</div>
  </div>`

const page = (html) => { document.body.innerHTML = html }
const render = (html) => new DOMParser().parseFromString(`<body>${html}</body>`, "text/html").body
const contents = (tree) => [...tree.querySelectorAll("[data-slot=popover-content]")]

// Opens the popover at a place on the page as its controller would, and
// closes it at the dismissal a morph sends.
const openAt = (index) => {
  const content = contents(document)[index]
  const root = content.closest("[data-slot=popover]")

  portalContent(content)
  content.hidden = false
  content.toggleAttribute("data-open", true)
  content.removeAttribute("data-closed")
  root.setAttribute("data-poetry--core--popover-open-value", "true")
  noteServedWord(root, "data-poetry--core--popover-open-value", "false")
  content.addEventListener("poetry--core--dismissable:dismiss", () => restoreContent(content))
  return { root, content }
}

describe("helpers/morph_panels", () => {
  beforeEach(() => {
    for (const content of contents(document)) restoreContent(content)
    page("")
  })

  it("gives the server's popup the page's ids and its place in the container, with a mark at home", () => {
    page(popover("a"))
    const { root, content } = openAt(0)
    const served = render(popover("b", { body: "News" }))
    const part = contents(served)[0]
    const settle = prepareMorph(document.body, served)

    expect(part.id).toBe(content.id)
    expect(part.parentElement).toBe(served)
    const twin = served.querySelector("[data-slot=popover]")
    expect(twin.lastChild.previousSibling.nodeType).toBe(Node.COMMENT_NODE)
    expect(twin.querySelector("button").getAttribute("aria-controls")).toBe(content.id)
    expect(twin.id).not.toBe("")
    expect(twin.id).toBe(root.id)
    expect(isHeld(content, "hidden")).toBe(true)
    expect(isHeld(content, "class")).toBe(false)

    settle()
    expect(root.hasAttribute("id")).toBe(false)
    expect(twin.hasAttribute("id")).toBe(false)
    expect(isHeld(content, "hidden")).toBe(false)
    expect(isPortaled(content)).toBe(true)
  })

  it("closes the open one of two that are called the same, and puts the focus where it stood", () => {
    page(popover("a") + popover("b"))
    const { content } = openAt(1)
    content.tabIndex = -1
    content.focus()
    const served = render(popover("c") + popover("d"))
    const settle = prepareMorph(document.body, served)

    expect(isPortaled(content)).toBe(false)
    expect(contents(served).map((part) => part.id)).toEqual([`poetry-popover-${token("c")}-content`, `poetry-popover-${token("d")}-content`])
    content.blur()
    settle()
    expect(document.activeElement).toBe(document.querySelectorAll("button")[1])
  })

  it("tells two of a name by the ids around them", () => {
    const rows = (one, two) => `<ul><li id="row-1">${popover(one)}</li><li id="row-2">${popover(two)}</li></ul>`
    page(rows("a", "b"))
    const { content } = openAt(1)
    const served = render(rows("c", "d"))
    prepareMorph(document.body, served)()

    expect(isPortaled(content)).toBe(true)
    expect(served.querySelector("#row-2 button").id).toBe(`poetry-popover-${token("b")}-trigger`)
    expect(served.querySelector("#row-1 button").id).toBe(`poetry-popover-${token("c")}-trigger`)
  })

  it("takes one that leads elsewhere for another", () => {
    page(popover("a", { body: '<a href="/orders/1">Show</a>' }))
    const { content } = openAt(0)
    prepareMorph(document.body, render(popover("b", { body: '<a href="/orders/2">Show</a>' })))()

    expect(isPortaled(content)).toBe(false)
  })

  // What stands open on the page against what the server renders in its
  // place, both with one trigger and with ids made up on each render.
  const staysOpen = (before, after, { around = "", served = around } = {}) => {
    page(popover("a", { body: before }) + around)
    const { content } = openAt(0)
    prepareMorph(document.body, render(popover("b", { body: after }) + served))()
    return isPortaled(content)
  }
  const send = (id, inside = "") => `<form action="/records/${id}" method="post">${inside}<button>Delete</button></form>`
  const help = '<a href="/help">Help</a>'

  it("takes one for another where each leads somewhere the other does not, whatever they share", () => {
    expect(staysOpen(send(1) + help, send(2) + help)).toBe(false)
    expect(staysOpen(`<a href="/orders/1">Show</a>${help}`, `<a href="/orders/2">Show</a>${help}`)).toBe(false)
  })

  it("keeps one that only gained or lost an address", () => {
    expect(staysOpen(send(1), send(1) + help)).toBe(true)
    expect(staysOpen(send(1) + help, help)).toBe(true)
    expect(staysOpen("Loading", send(1))).toBe(true)
  })

  it.each([
    ["a hidden field", (id) => send(0, `<input type="hidden" name="id" value="${id}">`)],
    ["a formaction", (id) => send(0, `<button formaction="/records/${id}/archive">Archive</button>`)],
    ["a submit button's value", (id) => send(0, `<button name="record" value="${id}">Delete</button>`)],
    ["a submit input's value", (id) => send(0, `<input type="submit" name="record" value="${id}">`)],
    ["the form its button names", (id) => `<button form="delete-${id}">Delete</button>`],
  ])("tells two of one address by %s", (_name, body) => {
    expect(staysOpen(body(1) + help, body(2) + help)).toBe(false)
    expect(staysOpen(body(1) + help, body(1) + help)).toBe(true)
  })

  it("reads the form elsewhere on the page that a button in it sends", () => {
    const button = '<button form="delete">Delete</button>'
    const form = (id) => `<form id="delete" action="/records/${id}"></form>`
    expect(staysOpen(button, button, { around: form(1), served: form(2) })).toBe(false)
    expect(staysOpen(button, button, { around: form(1) })).toBe(true)
  })

  it("does not go by the fields Rails adds, which differ on every render, nor by a day a person picked", () => {
    const rails = (token) => send(1, `<input type="hidden" name="authenticity_token" value="${token}"><input type="hidden" name="_method" value="${token}">`)
    const day = (value) => `<div data-component="calendar"><input type="hidden" name="due" value="${value}"></div>`
    expect(staysOpen(rails("x"), rails("y"))).toBe(true)
    expect(staysOpen(day("2026-06-12"), day("2026-06-01"))).toBe(true)
  })

  it("asks what stands in a container of its own, opened from inside it", () => {
    const nest = (outer, inner, id) => popover(outer, { body: popover(inner, { name: "More", body: send(id) }) })
    page(nest("a", "b", 1))
    const { content: outer } = openAt(0)
    const { content: inner } = openAt(1)
    prepareMorph(document.body, render(nest("c", "d", 2)))()

    expect(isPortaled(outer)).toBe(false)
    expect(isPortaled(inner)).toBe(false)
  })

  describe("a dialog", () => {
    // Known by its trigger, or with none by its title.
    const dialog = (letter, body, { trigger = "Delete", open = false } = {}) => `
      <div data-slot="dialog" data-component="dialog" data-controller="poetry--core--dialog" data-poetry--core--dialog-open-value="${open}">
        ${trigger && `<button data-slot="dialog-trigger" aria-controls="poetry-dialog-${token(letter)}-content">${trigger}</button>`}
        <dialog id="poetry-dialog-${token(letter)}-content" data-slot="dialog-content" aria-labelledby="poetry-dialog-${token(letter)}-title" ${open ? "open" : ""}>
          <h2 id="poetry-dialog-${token(letter)}-title" data-slot="dialog-title">Delete this record?</h2>${body}
        </dialog>
      </div>`
    const closes = (before, after, options) => {
      page(dialog("a", before, { ...options, open: true }))
      const cancelled = vi.fn()
      document.querySelector("dialog").addEventListener("cancel", cancelled)
      prepareMorph(document.body, render(dialog("b", after, options)))()
      return cancelled.mock.calls.length > 0
    }

    it.each([["its trigger", "Delete"], ["its title", ""]])("found by %s is another's where it would do something else", (_name, trigger) => {
      expect(closes(send(1) + help, send(2) + help, { trigger })).toBe(true)
      expect(closes(send(1) + help, send(1) + help, { trigger })).toBe(false)
    })

    it("that sent nothing is not the one that now sends something", () => {
      expect(closes("Loading", send(2))).toBe(true)
      expect(closes("Loading", '<input type="hidden" name="id" value="2">')).toBe(true)
      expect(closes("Loading", "Loaded")).toBe(false)
    })
  })

  it("closes one the server has no more", () => {
    page(popover("a"))
    const { content } = openAt(0)
    prepareMorph(document.body, render("<p>Gone</p>"))()

    expect(isPortaled(content)).toBe(false)
  })

  it("puts what the server added above it on the page first, so the morph has nothing to walk past", () => {
    page(`<p id="old">Old</p>${popover("a")}`)
    const { root } = openAt(0)
    const settle = prepareMorph(document.body, render(`<section>New</section><p id="old">Old</p>${popover("b")}`))

    expect(document.body.querySelector("section").nextElementSibling.id).toBe("old")
    expect(root.previousElementSibling.id).toBe("old")
    settle()
    expect(document.body.querySelector("section").hasAttribute("id")).toBe(false)
  })

  it("brings up from below what the server now has above it", () => {
    page(`${popover("a")}<p id="note">Note</p>`)
    const note = document.getElementById("note")
    const { root } = openAt(0)
    prepareMorph(document.body, render(`<p id="note">Note</p>${popover("b")}`))()

    expect(root.previousElementSibling).toBe(note)
  })

  it("leaves alone one the morph goes past", () => {
    const kept = (letter) => `<div id="kept" data-turbo-permanent>${popover(letter)}</div>`
    page(kept("a"))
    const { content } = openAt(0)
    const served = render(kept("b"))
    const settle = prepareMorph(document.body, served)

    expect(isStaying(content)).toBe(true)
    expect(served.lastElementChild.id).toBe(content.id)
    settle()
    expect(isStaying(content)).toBe(false)
  })

  it("passes on the server's word where it has changed, and no other", () => {
    const name = "data-poetry--core--popover-open-value"
    page(popover("a"))
    const root = document.querySelector("[data-slot=popover]")
    const serve = (open) => prepareMorph(document.body, render(popover("a", { open })))()

    // A person closed what the server had opened.
    root.setAttribute(name, "false")
    noteServedWord(root, name, "true")
    serve(true)
    expect(root.getAttribute(name)).toBe("false")
    serve(false)
    serve(true)
    expect(root.getAttribute(name)).toBe("true")
  })

  it("asks a controller that moves its own parts to place the server's", () => {
    page('<nav data-slot="navigation-menu" data-controller="x" aria-label="Main"></nav>')
    const place = vi.fn()
    const close = vi.fn()
    const forget = placeInMorphs(document.querySelector("nav"), { active: () => true, place, close })
    const served = render('<nav data-slot="navigation-menu" data-controller="x" aria-label="Main"></nav>')

    prepareMorph(document.body, served)()
    expect(place).toHaveBeenCalledWith(served.querySelector("nav"), expect.any(Function))
    prepareMorph(document.body, render(""))()
    expect(close).toHaveBeenCalledOnce()
    forget()
    prepareMorph(document.body, render(""))()
    expect(close).toHaveBeenCalledOnce()
  })

  it("closes what is open in each of several places one stream morphs", async () => {
    installMorphGuard()
    page(`<div class="spot">${popover("a")}</div><div class="spot"></div>`)
    const { content } = openAt(0)
    const stream = document.createElement("div")
    stream.setAttribute("method", "morph")
    stream.setAttribute("action", "update")
    stream.targetElements = [...document.querySelectorAll(".spot")]
    stream.templateElement = document.createElement("template")
    const detail = { newStream: stream, render: vi.fn() }
    const { render: rendered } = detail

    document.dispatchEvent(new CustomEvent("turbo:before-stream-render", { detail }))
    expect(isPortaled(content)).toBe(true)
    await detail.render(stream)
    expect(rendered).toHaveBeenCalledWith(stream)
    expect(isPortaled(content)).toBe(false)
  })
})
