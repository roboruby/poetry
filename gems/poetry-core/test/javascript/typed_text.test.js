import { afterEach, beforeEach, describe, expect, it } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { installTypedText, isFocusMoving, isOwnField, typedInto } from "@poetry/controllers/helpers/typed_text"
import { morphChildren } from "./support/morph"

// Typed text stays with its own field where a morph pairs the elements by
// their place, as the one here does: every field below but the last two
// kinds is given no id. The browser gate proves the same with real morphs
// (rake test:morph_state in poetry-ui).

const settled = () => new Promise((resolve) => setTimeout(resolve, 0))
const field = (name, value = "") => `<div><input name="${name}" value="${value}"></div>`
const row = (value, id = "") => `<div ${id && `id="${id}"`}><input name="rows[][note]" value="${value}"></div>`
const all = () => [...document.querySelectorAll("input, textarea")]
const says = () => all().map((control) => `${control.name}=${control.value}`).join(" ")
const named = (name) => document.querySelector(`[name="${name}"]`)
const type = (control, text) => {
  control.focus()
  control.value = text
  control.setSelectionRange?.(1, 1)
}

describe("typed text through a morph", () => {
  let application
  let heard

  const start = async (html) => {
    document.body.innerHTML = `<main>${html}</main>`
    await settled()
    heard = []
  }
  const hear = (event) => heard?.push(event.type)
  const serve = (html) => morphChildren(document.body, `<main>${html}</main>`)

  beforeEach(() => {
    application = Application.start()
    registerPoetryControllers(application)
    for (const name of ["input", "change"]) document.addEventListener(name, hear)
  })
  afterEach(async () => {
    for (const name of ["input", "change"]) document.removeEventListener(name, hear)
    document.body.replaceChildren()
    await settled()
    application.stop()
  })

  it("is installed once by registerPoetryControllers", () => {
    expect(installTypedText(document)).toBe(false)
  })

  it("goes with its field, the focus and the caret too, and tells no one", async () => {
    await start(field("a") + field("b") + "<textarea name='c'></textarea>")
    type(named("a"), "mine")
    await serve(field("n") + field("a") + "<textarea name='c'></textarea>" + field("b"))

    expect(says()).toBe("n= a=mine c= b=")
    expect(document.activeElement).toBe(named("a"))
    expect(document.activeElement.selectionStart).toBe(1)
    expect(heard).toEqual([])
    expect(isFocusMoving()).toBe(false)
  })

  it("goes to every field at once when all of them move", async () => {
    await start(field("a") + field("b") + field("c"))
    for (const name of ["a", "b", "c"]) type(named(name), name.toUpperCase())
    await serve(field("c") + field("a") + field("b"))

    expect(says()).toBe("c=C a=A b=B")
    expect(document.activeElement).toBe(named("c"))
  })

  it("goes with a focus where nothing is typed yet", async () => {
    await start(field("a", "1") + field("b", "2"))
    named("a").focus()
    await serve(field("b", "2") + field("a", "1"))

    expect(says()).toBe("b=2 a=1")
    expect(document.activeElement).toBe(named("a"))
  })

  it("is gone with its field, and the focus does not stay in another", async () => {
    await start(field("a") + field("b"))
    type(named("a"), "mine")
    await serve(field("b"))

    expect(says()).toBe("b=")
    expect(document.activeElement).toBe(document.body)
  })

  it("stays in a field that does not move, whatever the server says of it", async () => {
    await start(field("a", "1") + field("b"))
    type(named("a"), "mine")
    await serve(field("a", "2") + field("b"))

    expect(says()).toBe("a=mine b=")
    expect(document.activeElement).toBe(named("a"))
  })

  it("is given back as the server's last by a reset", async () => {
    await start(`<form id="form">${field("a", "1")}${field("b", "2")}</form>`)
    type(named("a"), "mine")
    await serve(`<form id="form">${field("b", "3")}${field("a", "4")}</form>`)
    expect(says()).toBe("b=3 a=mine")

    document.getElementById("form").reset()
    expect(says()).toBe("b=3 a=4")
  })

  it("goes by the form's action where two forms ask the same", async () => {
    const form = (action) => `<form action="${action}">${field("body")}</form>`

    await start(form("/1") + form("/2"))
    type(all()[0], "mine")
    await serve(form("/2") + form("/1"))
    expect(says()).toBe("body= body=mine")

    await serve(form("/2") + form("/3"))
    expect(says()).toBe("body= body=")
  })

  it("goes by the nearest id around it, and never to a row with another", async () => {
    await start(row("", "row_1"))
    type(all()[0], "mine")
    // Turbo replaces a row whose id is gone, where the morph here pairs by place.
    document.body.dispatchEvent(new CustomEvent("turbo:before-morph-element", {
      bubbles: true, cancelable: true, detail: { currentElement: document.body, newElement: document.createElement("body") }
    }))
    document.getElementById("row_1").outerHTML = row("", "row_2")
    await settled()

    expect(says()).toBe("rows[][note]=")
  })

  it("takes an id made up for the render for none", async () => {
    const made = (name, hex) =>
      `<p data-slot="field" id="poetry-field-${hex.repeat(16)}"><input data-slot="input" id="poetry-input-${hex.repeat(16)}" name="${name}"></p>`

    await start(made("a", "1") + made("b", "2"))
    type(named("a"), "mine")
    await serve(made("b", "3") + made("a", "4"))

    expect(says()).toBe("b= a=mine")
  })

  it("leaves a field with an id of its own to the morph", async () => {
    await start('<input id="x" name="rows[1][note]">')
    type(all()[0], "mine")
    await serve('<input id="x" name="rows[0][note]">')

    expect(says()).toBe("rows[0][note]=mine")
  })

  describe("in fields nothing tells apart", () => {
    it("stays while the server says of each place what it said", async () => {
      await start(row("x") + row("y"))
      type(all()[1], "mine")
      await serve(row("x") + row("y"))
      expect(says()).toBe("rows[][note]=x rows[][note]=mine")
    })

    it("is let go when one more or fewer comes, or another value, and the focus stays", async () => {
      for (const page of [row("n") + row("x") + row("y"), row("x"), row("y") + row("x")]) {
        await start(row("x") + row("y"))
        type(all()[0], "mine")
        await serve(page)

        expect(says()).not.toContain("mine")
        expect(document.activeElement).toBe(all()[0])
      }
    })

    it("is let go in a name that counts places when the server says another value", async () => {
      const counted = (...values) => values.map((value, index) => field(`rows[${index}][note]`, value)).join("")

      await start(counted("x", "y"))
      type(all()[0], "mine")
      await serve(counted("x", "y"))
      expect(says()).toBe("rows[0][note]=mine rows[1][note]=y")

      await serve(counted("n", "x", "y"))
      expect(says()).toBe("rows[0][note]=n rows[1][note]=x rows[2][note]=y")
    })
  })

  it("leaves no undo of it in a masked field that is another one now", async () => {
    const masked = (name) => `<input name="${name}" data-controller="poetry--core--mask" data-poetry--core--mask-mask-value="99-99">`
    const press = (key, props = {}) =>
      document.activeElement.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true, ...props }))

    await start(masked("a") + masked("b"))
    named("a").focus()
    press("1")
    await serve(masked("n") + masked("b"))
    named("n").focus()
    press("z", { metaKey: true })

    expect(all().map((control) => control.dataset.raw)).toEqual(["", ""])
  })

  it("is not kept in a field of another kind under the same name", async () => {
    await start('<input name="a" type="text">')
    type(named("a"), "12")
    await serve('<input name="a" type="number">')
    expect(says()).toBe("a=")
  })

  it("stays under a password shown and hidden", async () => {
    await start('<input name="a" type="password">')
    type(named("a"), "mine")
    named("a").type = "text"
    await serve('<input name="a" type="password">')
    expect(says()).toBe("a=mine")
  })

  it("goes with its field in a frame and in a stream, whose new children come with no event", async () => {
    const made = (name, hex) => `<p data-slot="field" id="poetry-field-${hex.repeat(16)}"><input name="${name}"></p>`
    // As Turbo morphs what has no pair: the new put in first, the old taken out after.
    const swap = () => {
      const old = [...document.querySelector("main").children]

      old[0].insertAdjacentHTML("beforebegin", made("b", "3") + made("a", "4"))
      for (const element of old) {
        element.dispatchEvent(new CustomEvent("turbo:before-morph-element", { bubbles: true, cancelable: true, detail: { currentElement: element } }))
        element.remove()
      }
    }
    const frame = () => {
      document.body.dispatchEvent(new CustomEvent("turbo:before-frame-morph", { bubbles: true }))
      swap()
    }
    const stream = () => {
      const element = document.createElement("turbo-stream")
      const detail = { render: swap }

      element.setAttribute("method", "morph")
      document.documentElement.append(element)
      element.dispatchEvent(new CustomEvent("turbo:before-stream-render", { bubbles: true, detail }))
      detail.render(element)
      element.remove()
    }

    for (const morph of [frame, stream]) {
      await start(made("a", "1") + made("b", "2"))
      type(named("a"), "mine")
      morph()
      await settled()
      expect(says()).toBe("b= a=mine")
      expect(document.activeElement).toBe(named("a"))
    }
  })

  it("leaves a stream that does not morph alone", () => {
    const render = () => {}
    const detail = { render }
    const element = document.body.appendChild(document.createElement("turbo-stream"))

    element.dispatchEvent(new CustomEvent("turbo:before-stream-render", { bubbles: true, detail }))
    expect(detail.render).toBe(render)
  })

  it("answers for no field outside a morph", async () => {
    await start(field("a") + field("b"))
    expect(isOwnField(named("a"), named("b"))).toBe(true)
    expect(typedInto(named("a"))).toBeUndefined()
  })
})
