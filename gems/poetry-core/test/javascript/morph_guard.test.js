import { afterEach, describe, expect, it } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import {
  MORPH_GUARDED_ATTRIBUTES,
  claimAttributes,
  installMorphGuard,
  isDirtyControl,
  keepsAttribute,
  ownsAttribute,
  releaseAttributes
} from "@poetry/controllers/helpers/morph_guard"
import { morphChildren } from "./support/morph"

// The observer delivers in a microtask; a macrotask hop is past it.
const delivered = () => new Promise((resolve) => setTimeout(resolve, 0))

// What Turbo dispatches for every attribute idiomorph would sync.
const morphAttribute = (element, attributeName, mutationType = "update") => {
  const event = new CustomEvent("turbo:before-morph-attribute", {
    bubbles: true, cancelable: true, detail: { attributeName, mutationType }
  })
  element.dispatchEvent(event)
  return event.defaultPrevented
}

describe("the morph guard", () => {
  afterEach(() => {
    document.body.innerHTML = ""
  })

  it("is installed once by registerPoetryControllers", () => {
    registerPoetryControllers(Application.start())

    expect(installMorphGuard(document)).toBe(false)
  })

  it("guards the state vocabulary and the mirrors controllers write beside it", () => {
    expect(MORPH_GUARDED_ATTRIBUTES).toContain("data-open")
    expect(MORPH_GUARDED_ATTRIBUTES).toContain("data-active")
    expect(MORPH_GUARDED_ATTRIBUTES).toContain("aria-selected")
    expect(MORPH_GUARDED_ATTRIBUTES).toContain("hidden")
    expect(MORPH_GUARDED_ATTRIBUTES).toContain("open")
    expect(MORPH_GUARDED_ATTRIBUTES).not.toContain("class")
  })

  it("owns an attribute the client changed, per element, never one it re-asserted", async () => {
    document.body.innerHTML = `
      <div id="mine" data-closed tabindex="0"></div>
      <div id="theirs" data-closed></div>`
    const mine = document.getElementById("mine")
    mine.setAttribute("data-open", "")
    mine.removeAttribute("data-closed")
    mine.setAttribute("tabindex", "0")
    mine.setAttribute("class", "touched")
    await delivered()

    expect(ownsAttribute(mine, "data-open")).toBe(true)
    expect(ownsAttribute(mine, "data-closed")).toBe(true)
    expect(ownsAttribute(mine, "tabindex")).toBe(false)
    expect(ownsAttribute(mine, "class")).toBe(false)
    expect(ownsAttribute(document.getElementById("theirs"), "data-closed")).toBe(false)
  })

  it("keeps an owned attribute through a morph and lets every other one follow the server", async () => {
    document.body.innerHTML = `
      <button id="tab" aria-selected="false" tabindex="-1" data-closed></button>
      <div id="panel" hidden></div>
      <div id="untouched" data-closed></div>`
    const tab = document.getElementById("tab")
    const panel = document.getElementById("panel")
    tab.setAttribute("aria-selected", "true")
    tab.setAttribute("tabindex", "0")
    panel.hidden = false
    await delivered()

    expect(morphAttribute(tab, "aria-selected")).toBe(true)
    expect(morphAttribute(tab, "tabindex")).toBe(true)
    expect(morphAttribute(panel, "hidden", "update")).toBe(true)
    expect(morphAttribute(tab, "data-closed", "remove")).toBe(false)
    expect(morphAttribute(tab, "class")).toBe(false)
    expect(morphAttribute(document.getElementById("untouched"), "data-closed", "remove")).toBe(false)
  })

  it("drops the morph's own writes, then records the client's again", async () => {
    document.body.innerHTML = `<div id="root"><div id="inner" data-closed></div></div>`
    const inner = document.getElementById("inner")

    document.getElementById("root").dispatchEvent(new CustomEvent("turbo:before-morph-element", { bubbles: true }))
    inner.setAttribute("data-open", "")
    inner.removeAttribute("data-closed")
    await delivered()

    expect(ownsAttribute(inner, "data-open")).toBe(false)
    expect(ownsAttribute(inner, "data-closed")).toBe(false)

    inner.setAttribute("data-closed", "")
    await delivered()

    expect(ownsAttribute(inner, "data-closed")).toBe(true)
  })

  // A controller answering a server change writes inside the morph's
  // window, where the observer takes every write for the morph's.
  it("lets a controller claim what it wrote inside a morph's window, guarded names only", async () => {
    document.body.innerHTML = `<div id="root"><dialog id="inner" data-closed></dialog></div>`
    const inner = document.getElementById("inner")

    document.getElementById("root").dispatchEvent(new CustomEvent("turbo:before-morph-element", { bubbles: true }))
    inner.setAttribute("open", "")
    inner.setAttribute("data-open", "")
    inner.removeAttribute("data-closed")
    claimAttributes(inner, ["open", "data-open", "data-closed", "class"])
    await delivered()

    expect(ownsAttribute(inner, "open")).toBe(true)
    expect(ownsAttribute(inner, "data-open")).toBe(true)
    expect(ownsAttribute(inner, "data-closed")).toBe(true)
    expect(ownsAttribute(inner, "class"), "a name the guard does not hold is ignored").toBe(false)
    expect(morphAttribute(inner, "open", "remove"), "the next morph leaves it").toBe(true)
    expect(() => claimAttributes(null, ["open"])).not.toThrow()
  })

  it("lets a controller give back what the server took away, the names it says and no other", async () => {
    document.body.innerHTML = `<div id="row" aria-expanded="true" tabindex="-1"></div>`
    const row = document.getElementById("row")
    row.setAttribute("aria-expanded", "false")
    row.setAttribute("tabindex", "0")
    await delivered()

    releaseAttributes(row, ["aria-expanded"])

    expect(morphAttribute(row, "aria-expanded", "remove"), "the morph takes it").toBe(false)
    expect(morphAttribute(row, "tabindex"), "the rest stays the client's").toBe(true)

    row.setAttribute("aria-expanded", "true")
    await delivered()
    expect(ownsAttribute(row, "aria-expanded"), "a later write is the client's again").toBe(true)

    expect(() => releaseAttributes(document.body, ["aria-expanded"])).not.toThrow()
    expect(() => releaseAttributes(null, ["aria-expanded"])).not.toThrow()
  })

  it("keeps a dirty control by the browser's own rule and never a clean one", () => {
    document.body.innerHTML = `
      <input id="typed" value="server"><input id="clean" value="server"><input id="blank">
      <input id="box" type="checkbox"><input id="radio" type="radio" checked>
      <textarea id="area">server</textarea>
      <select id="pick"><option id="first" selected>one</option><option id="second">two</option></select>
      <input id="file" type="file">`
    document.getElementById("typed").value = "mine"
    document.getElementById("blank").value = "mine"
    document.getElementById("box").checked = true
    document.getElementById("radio").checked = false
    document.getElementById("area").value = "mine"
    document.getElementById("second").selected = true

    expect(keepsAttribute(document.getElementById("typed"), "value")).toBe(true)
    expect(keepsAttribute(document.getElementById("blank"), "value")).toBe(true)
    expect(keepsAttribute(document.getElementById("clean"), "value")).toBe(false)
    expect(keepsAttribute(document.getElementById("box"), "checked")).toBe(true)
    expect(keepsAttribute(document.getElementById("radio"), "checked")).toBe(true)
    expect(keepsAttribute(document.getElementById("area"), "value")).toBe(true)
    expect(keepsAttribute(document.getElementById("second"), "selected")).toBe(true)
    expect(keepsAttribute(document.getElementById("first"), "selected")).toBe(true)
    expect(isDirtyControl(document.getElementById("file"))).toBe(false)
    expect(morphAttribute(document.getElementById("typed"), "value", "remove")).toBe(true)
    expect(morphAttribute(document.getElementById("clean"), "value", "remove")).toBe(false)
  })

  // Every kind of control, each with what the server renders for a value,
  // how a person gives it one, what it shows and what a reset leaves.
  const options = (chosen) => ["a", "b", "c"].map((value) => `<option value="${value}" ${value === chosen ? "selected" : ""}>${value}</option>`).join("")
  const first = () => document.body.firstElementChild.firstElementChild
  const kinds = {
    "a checkbox": {
      values: ["", "on", ""],
      render: (value) => `<input type="checkbox" name="x" ${value ? "checked" : ""}>`,
      give: (value) => { first().checked = Boolean(value) },
    },
    "radio buttons of one name": {
      values: ["a", "b", "c"],
      render: (value) => ["a", "b", "c"].map((name) => `<input type="radio" name="x" value="${name}" ${name === value ? "checked" : ""}>`).join(""),
      give: (value) => { document.querySelector(`input[value="${value}"]`).checked = true },
    },
    "a select that takes one": {
      values: ["a", "b", "c"],
      render: (value) => `<select name="x">${options(value)}</select>`,
      give: (value) => { first().value = value },
    },
    "a text field": {
      values: ["a", "b", "c"],
      render: (value) => `<input name="x" value="${value}">`,
      give: (value) => { first().value = value },
    },
    "a textarea": {
      values: ["a", "b", "c"],
      render: (value) => `<textarea name="x">${value}</textarea>`,
      give: (value) => { first().value = value },
    }
  }
  const posted = () => new FormData(document.querySelector("form")).get("x") ?? ""

  describe.each(Object.entries(kinds))("%s", (_, { values: [one, two, three], render, give }) => {
    const serve = (value) => morphChildren(document.body, `<form>${render(value)}</form>`)
    const reset = () => {
      document.querySelector("form").reset()
      return posted()
    }

    // In both directions: what is written last is not the same control.
    it.each([[one, two], [two, one]])("a person changed and changed back follows the server (%s to %s)", async (from, to) => {
      document.body.innerHTML = `<form>${render(from)}</form>`
      give(to)
      give(from)

      await serve(to)

      expect(posted()).toBe(to)
      expect(reset()).toBe(to)
    })

    it("a person changed keeps their value, and a reset gives the server's last", async () => {
      document.body.innerHTML = `<form>${render(one)}</form>`
      give(two)

      await serve(one)
      expect(posted()).toBe(two)

      await serve(three)
      expect(posted()).toBe(two)
      expect(reset()).toBe(three)
    })

    it("the server has come to agree with follows the server again", async () => {
      document.body.innerHTML = `<form>${render(one)}</form>`
      give(two)

      await serve(two)
      expect(posted()).toBe(two)

      await serve(three)
      expect(posted()).toBe(three)
      expect(reset()).toBe(three)
    })
  })

  it("takes the server's option in a select no option of which was rendered selected", async () => {
    document.body.innerHTML = `<form><select name="x"><option disabled>-</option>${options(null)}</select></form>`

    await morphChildren(document.body, `<form><select name="x"><option disabled>-</option>${options("b")}</select></form>`)

    expect(posted()).toBe("b")
  })

  it("decides each option of a select that takes several by itself", async () => {
    const several = (...chosen) => `<form><select name="x" multiple>${["a", "b", "c"].map((value) => `<option ${chosen.includes(value) ? "selected" : ""}>${value}</option>`).join("")}</select></form>`
    const all = () => new FormData(document.querySelector("form")).getAll("x")
    document.body.innerHTML = several("a")
    document.querySelectorAll("option")[1].selected = true

    await morphChildren(document.body, several("c"))
    expect(all(), "the person's b, the server's c").toEqual(["b", "c"])

    document.querySelector("form").reset()
    expect(all()).toEqual(["c"])
  })

  it("takes the default away where the server renders no value", async () => {
    document.body.innerHTML = `<form><input name="x" value="server"></form>`
    first().value = "mine"

    await morphChildren(document.body, `<form><input name="x"></form>`)

    expect(posted()).toBe("mine")
    expect(first().hasAttribute("value")).toBe(false)
  })

  // A name in one form is not the same choice as that name in another.
  it("decides radio buttons form by form, and follows a form attribute", async () => {
    const page = (left, right) => `
      <form id="left">${["a", "b", "c"].map((value) => `<input type="radio" name="x" value="${value}" ${value === left ? "checked" : ""}>`).join("")}</form>
      <form id="right">${["a", "b"].map((value) => `<input type="radio" name="x" value="${value}" ${value === right ? "checked" : ""}>`).join("")}</form>
      <p><input type="radio" name="x" value="c" form="right" ${right === "c" ? "checked" : ""}></p>`
    const of = (id) => new FormData(document.getElementById(id)).get("x")
    document.body.innerHTML = page("a", "a")
    document.querySelector("#left [value=b]").checked = true

    await morphChildren(document.body, page("c", "c"))

    expect(of("left")).toBe("b")
    expect(of("right")).toBe("c")
  })

  // The value of these is what a tick or a pick stands for.
  it("gives a checkbox, a radio button and an option the server's value though a person ticked them", async () => {
    // Two are paired by an id. An option has none: one of another value is
    // another choice (helpers/moved_choice).
    const page = (value) => `<form>
      <input id="c" type="checkbox" value="${value}"><input id="r" type="radio" value="${value}">
      <select multiple><option>-</option><option value="${value}">x</option></select></form>`
    document.body.innerHTML = page("1")
    const ticked = [...document.querySelectorAll("input, option:last-child")]
    ticked[0].checked = ticked[1].checked = ticked[2].selected = true

    await morphChildren(document.body, page("2"))

    expect(ticked.map((control) => control.value)).toEqual(["2", "2", "2"])
    expect([ticked[0].checked, ticked[1].checked, ticked[2].selected]).toEqual([true, true, false])
  })

  it("leaves a control alone that another listener keeps the morph out of", async () => {
    document.body.innerHTML = `<form><input name="x" value="server"></form>`
    first().value = "mine"
    first().addEventListener("turbo:before-morph-element", (event) => event.preventDefault())

    await morphChildren(document.body, `<form><input name="x" value="next"></form>`)

    expect(first().defaultValue).toBe("server")
  })
})
