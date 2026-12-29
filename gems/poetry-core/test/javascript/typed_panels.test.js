import { afterEach, beforeEach, describe, expect, it } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { noteServedWord } from "@poetry/controllers/helpers/morph_panels"
import { isPortaled, portalContent, restoreContent } from "@poetry/controllers/helpers/portal"
import { morphChildren } from "./support/morph"

// Typed text and what is open, through one morph of the page. What is open
// is arranged before the morph, on the page too, so the typed text has to
// be read before that: a row put in to make room would count as one that
// stood there, and an id lent for the morph as one a caller gave.

const settled = () => new Promise((resolve) => setTimeout(resolve, 0))
const token = (letter) => letter.repeat(16)
const row = (value = "") => `<div data-row><input name="rows[][note]" value="${value}"></div>`
const popover = (letter, body = "Panel") => `
  <div data-slot="popover" data-component="popover">
    <button id="poetry-popover-${token(letter)}-trigger" data-slot="popover-trigger" aria-expanded="false">Open</button>
    <div id="poetry-popover-${token(letter)}-content" data-slot="popover-content" data-closed hidden>${body}</div>
  </div>`.replace('data-component="popover"', 'data-component="popover" data-controller="gate-popover" data-poetry--core--popover-open-value="false"')
const says = () => [...document.querySelectorAll("input:not([type=hidden])")].map((control) => `${control.name}=${control.value}`).join(" ")
const type = (control, text) => {
  control.focus()
  control.value = text
}

describe("typed text and open panels through a morph", () => {
  let application

  const open = () => {
    const root = document.querySelector("[data-slot=popover]")
    const content = root.querySelector("[data-slot=popover-content]")

    portalContent(content)
    content.hidden = false
    content.toggleAttribute("data-open", true)
    content.removeAttribute("data-closed")
    root.setAttribute("data-poetry--core--popover-open-value", "true")
    noteServedWord(root, "data-poetry--core--popover-open-value", "false")
    content.addEventListener("poetry--core--dismissable:dismiss", () => restoreContent(content))
    return content
  }

  // The page's morph as Turbo tells of it.
  const serve = async (html) => {
    const next = new DOMParser().parseFromString(`<body>${html}</body>`, "text/html").body
    let morphed
    const detail = {
      renderMethod: "morph", newBody: next,
      render: (_current, served) => {
        morphed = morphChildren(document.body, served.innerHTML)
        document.dispatchEvent(new CustomEvent("turbo:morph"))
      }
    }

    document.documentElement.dispatchEvent(new CustomEvent("turbo:before-render", { bubbles: true, cancelable: true, detail }))
    await detail.render(document.body, next)
    await morphed
  }
  const start = async (html) => {
    document.body.innerHTML = html
    await settled()
  }

  beforeEach(() => {
    application = Application.start()
    registerPoetryControllers(application)
  })
  afterEach(async () => {
    for (const content of document.querySelectorAll("[data-slot=popover-content]")) restoreContent(content)
    document.body.replaceChildren()
    await settled()
    application.stop()
  })

  it("does not count a row the morph makes room for as one that stood there", async () => {
    await start(`<main>${row()}${row()}${popover("a")}</main>`)
    type(document.querySelector("input"), "of the first")
    open()
    await serve(`<main>${row()}${row()}${row()}${popover("b")}</main>`)

    expect(document.querySelectorAll("[data-row]")).toHaveLength(3)
    expect(says()).toBe("rows[][note]= rows[][note]= rows[][note]=")
  })

  it("stays beside an open panel, in rows lent an id for the morph", async () => {
    await start(`<main>${row()}${row()}${popover("a")}</main>`)
    type(document.querySelector("input"), "of the first")
    open()
    await serve(`<main>${row()}${row()}${popover("b")}</main>`)

    expect(says()).toBe("rows[][note]=of the first rows[][note]=")
  })

  it("stays in an open panel of the same thing", async () => {
    await start(`<main>${popover("a", '<input name="title">')}</main>`)
    const content = open()
    type(content.querySelector("input"), "typed")
    await serve(`<main>${popover("b", '<input name="title">')}</main>`)

    expect(isPortaled(content)).toBe(true)
    expect(says()).toBe("title=typed")
  })

  it("is let go with the panel of another record", async () => {
    const edit = (id) => `<form action="/edit"><input type="hidden" name="id" value="${id}"><input name="title"></form>`

    await start(`<main>${popover("a", edit(1))}</main>`)
    const content = open()
    type(content.querySelector("[name=title]"), "of record 1")
    await serve(`<main>${popover("b", edit(2))}</main>`)

    expect(document.querySelector("[name=id]").value).toBe("2")
    expect(says()).toBe("title=")
  })
})
