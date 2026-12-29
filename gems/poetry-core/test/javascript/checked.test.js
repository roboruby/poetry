import { beforeEach, describe, expect, it } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { morphChildren } from "./support/morph"

// poetry--core--checked JS-unit: the toggle family's shared checked machine
// (Checkbox tri-state + Switch binary, one controller, zero fork). What
// this file proves: the store inversion (input written FIRST, a REAL
// bubbling change event), aria-checked/the checked pair written together across
// control + parts, indeterminate resolution + re-entry via set(), the
// Enter guard keyed off role=checkbox, form-reset re-sync, and the
// visual-only (no input id) mode.

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))
const nextAnimationFrame = () => new Promise((resolve) => requestAnimationFrame(() => resolve()))
const el = (id) => document.getElementById(id)

// The checked-family pair discipline: exactly ONE of the three attributes
// present at any time (setState removes the counterparts).
const checkedAttrs = (element) =>
  ["data-checked", "data-unchecked", "data-indeterminate"].filter((name) => element.hasAttribute(name))

const click = (element) =>
  element.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))

const markup = ({ state = "unchecked", role = "checkbox", inputId = "box-input", disabled = false, component = "checkbox" } = {}) => `
  <form id="form">
    <button type="button" id="box" role="${role}" data-slot="${component}" data-component="${component}"
            aria-checked="${state === "indeterminate" ? "mixed" : state === "checked"}"
            data-${state} ${disabled ? "disabled" : ""}
            data-controller="poetry--core--checked"
            ${inputId ? `data-poetry--core--checked-input-id-value="${inputId}"` : ""}
            data-action="poetry--core--checked#toggle">
      <span id="indicator" data-slot="${component}-indicator" aria-hidden="true" data-${state}></span>
    </button>
    ${inputId ? `
      <input type="hidden" name="pref" value="0">
      <input type="checkbox" id="${inputId}" name="pref" value="1"
             ${state === "checked" ? "checked" : ""} ${disabled ? "disabled" : ""}
             aria-hidden="true" tabindex="-1" class="sr-only">` : ""}
  </form>`

const controllerFor = (application, element) =>
  application.getControllerForElementAndIdentifier(element, "poetry--core--checked")

async function mount(options = {}) {
  document.body.innerHTML = markup(options)
  const application = Application.start()
  registerPoetryControllers(application)
  await nextFrame()
  return application
}

describe("poetry--core--checked", () => {
  let application

  beforeEach(async () => {
    application = await mount()
    return async () => {
      document.body.replaceChildren()
      await nextFrame()
      application.stop()
    }
  })

  it("toggle flips the input FIRST, dispatches a real bubbling change, then reflects aria + the checked pair on control and parts", async () => {
    const seen = []
    el("form").addEventListener("change", (event) => {
      // The store inversion: by the time the change event bubbles, the
      // input already holds the new state.
      seen.push({ target: event.target.id, checked: event.target.checked })
    })

    click(el("box"))

    expect(seen).toEqual([{ target: "box-input", checked: true }])
    expect(el("box-input").checked).toBe(true)
    expect(el("box").getAttribute("aria-checked")).toBe("true")
    expect(checkedAttrs(el("box"))).toEqual(["data-checked"])
    expect(checkedAttrs(el("indicator"))).toEqual(["data-checked"])

    click(el("box"))

    expect(el("box-input").checked).toBe(false)
    expect(el("box").getAttribute("aria-checked")).toBe("false")
    expect(checkedAttrs(el("box"))).toEqual(["data-unchecked"])
    expect(checkedAttrs(el("indicator"))).toEqual(["data-unchecked"])
  })

  it("dispatches the component-flavored observe event (poetry:checkbox:change)", async () => {
    const seen = []
    el("box").addEventListener("poetry:checkbox:change", (event) => seen.push(event.detail))

    click(el("box"))

    expect(seen).toEqual([{ checked: true, was_indeterminate: false }])
  })

  it("indeterminate resolves to CHECKED on the first toggle (Radix-exact)", async () => {
    application.stop()
    application = await mount({ state: "indeterminate" })

    // connect derived the JS-only property from the checked attributes
    expect(el("box-input").indeterminate).toBe(true)
    expect(el("box-input").checked).toBe(false)

    click(el("box"))

    expect(el("box-input").indeterminate).toBe(false)
    expect(el("box-input").checked).toBe(true)
    expect(el("box").getAttribute("aria-checked")).toBe("true")
    expect(checkedAttrs(el("box"))).toEqual(["data-checked"])
  })

  it("set() reaches all three states incl. back to indeterminate (the select-all recipe)", async () => {
    const controller = controllerFor(application, el("box"))

    controller.check()
    expect(checkedAttrs(el("box"))).toEqual(["data-checked"])
    expect(el("box-input").checked).toBe(true)

    controller.set("indeterminate")
    expect(el("box").getAttribute("aria-checked")).toBe("mixed")
    expect(checkedAttrs(el("box"))).toEqual(["data-indeterminate"])
    expect(checkedAttrs(el("indicator"))).toEqual(["data-indeterminate"])
    expect(el("box-input").indeterminate).toBe(true)
    expect(el("box-input").checked).toBe(false)

    controller.uncheck()
    expect(checkedAttrs(el("box"))).toEqual(["data-unchecked"])
    expect(el("box-input").indeterminate).toBe(false)
  })

  it("Enter is preventDefaulted on role=checkbox (Space-only activation)", () => {
    const enter = new KeyboardEvent("keydown", { key: "Enter", bubbles: true, cancelable: true })
    el("box").dispatchEvent(enter)

    expect(enter.defaultPrevented).toBe(true)
  })

  it("role=switch does NOT suppress Enter (the Radix-exact asymmetry, no fork)", async () => {
    application.stop()
    application = await mount({ role: "switch", component: "switch" })

    const enter = new KeyboardEvent("keydown", { key: "Enter", bubbles: true, cancelable: true })
    el("box").dispatchEvent(enter)

    expect(enter.defaultPrevented).toBe(false)

    // and the switch flavor of the observe event fires
    const seen = []
    el("box").addEventListener("poetry:switch:change", (event) => seen.push(event.detail))
    click(el("box"))
    expect(seen).toEqual([{ checked: true, was_indeterminate: false }])
    expect(checkedAttrs(el("indicator"))).toEqual(["data-checked"]) // the thumb mirrors
  })

  it("form reset re-syncs the visuals from the input (rAF-deferred)", async () => {
    click(el("box"))
    expect(checkedAttrs(el("box"))).toEqual(["data-checked"])

    el("form").reset()
    await nextAnimationFrame() // reset restore + the controller's rAF

    expect(el("box-input").checked).toBe(false)
    expect(el("box").getAttribute("aria-checked")).toBe("false")
    expect(checkedAttrs(el("box"))).toEqual(["data-unchecked"])
    expect(checkedAttrs(el("indicator"))).toEqual(["data-unchecked"])
  })

  it("form reset restores a server-rendered indeterminate initial state", async () => {
    application.stop()
    application = await mount({ state: "indeterminate" })

    click(el("box")) // resolves to checked
    el("form").reset()
    await nextAnimationFrame()

    expect(el("box-input").indeterminate).toBe(true)
    expect(el("box").getAttribute("aria-checked")).toBe("mixed")
    expect(checkedAttrs(el("box"))).toEqual(["data-indeterminate"])
  })

  it("a reset an app prevented changes nothing", async () => {
    application.stop()
    application = await mount({ state: "indeterminate" })

    click(el("box"))
    el("form").addEventListener("reset", (event) => event.preventDefault(), { once: true })
    el("form").reset()
    await nextAnimationFrame()

    expect(el("box-input").indeterminate).toBe(false)
    expect(el("box-input").checked).toBe(true)
    expect(el("box").getAttribute("aria-checked")).toBe("true")
  })

  it("disabled guard: toggle is a no-op", async () => {
    application.stop()
    application = await mount({ disabled: true })

    click(el("box"))

    expect(checkedAttrs(el("box"))).toEqual(["data-unchecked"])
    expect(el("box-input").checked).toBe(false)
  })

  it("visual-only mode (no input id): state lives on the button checked attributes alone", async () => {
    application.stop()
    application = await mount({ inputId: null })

    click(el("box"))

    expect(checkedAttrs(el("box"))).toEqual(["data-checked"])
    expect(el("box").getAttribute("aria-checked")).toBe("true")
    expect(document.querySelector("input[type=checkbox]")).toBe(null)
  })

  it("reconcile-on-connect adopts the server-rendered checked state into the input", async () => {
    application.stop()
    document.body.innerHTML = markup({ state: "checked" })
    // simulate a Turbo re-render where the checked ATTRIBUTE was not carried
    el("box-input").removeAttribute("checked")

    application = Application.start()
    registerPoetryControllers(application)
    await nextFrame()

    expect(el("box-input").checked).toBe(true) // the checked attribute pair (server truth) won
  })

  // What the server rendered and what a person did meet under a morph.
  // Everything that says the state has to say the same one: the control,
  // its aria, its indicator and the input that posts.
  const says = () => ({
    aria: el("box").getAttribute("aria-checked"),
    control: checkedAttrs(el("box")),
    part: checkedAttrs(el("indicator")),
    checked: el("box-input").checked,
    mixed: el("box-input").indeterminate,
    posts: new FormData(el("form")).getAll("pref").sort()
  })
  const saying = (state) => ({
    aria: { checked: "true", unchecked: "false", indeterminate: "mixed" }[state],
    control: [`data-${state}`],
    part: [`data-${state}`],
    checked: state === "checked",
    mixed: state === "indeterminate",
    posts: state === "checked" ? ["0", "1"] : ["0"]
  })
  // The input stands after its control, and a page may put it before.
  const pages = {
    "the input after its control": (state) => markup({ state }),
    "the input before its control": (state) => {
      const template = document.createElement("template")
      template.innerHTML = markup({ state })
      const form = template.content.firstElementChild
      form.prepend(form.querySelector("#box-input"))
      return template.innerHTML
    }
  }

  describe.each(Object.entries(pages))("under a morph, %s", (_, page) => {
    const start = async (state) => {
      application.stop()
      document.body.innerHTML = page(state)
      application = Application.start()
      registerPoetryControllers(application)
      await nextFrame()
    }
    const serve = (state) => morphChildren(document.body, page(state))
    const press = async () => {
      click(el("box"))
      await nextFrame()
    }
    const reset = async () => {
      el("form").reset()
      await nextAnimationFrame()
    }
    const states = ["checked", "unchecked", "indeterminate"]
    const changes = states.flatMap((from) => states.filter((to) => to !== from).map((to) => [from, to]))

    it.each(changes)("a box no one touched goes from %s to the server's %s, and a reset leaves it there", async (from, to) => {
      await start(from)
      const heard = []
      el("form").addEventListener("change", () => heard.push("change"))

      await serve(to)
      expect(says()).toEqual(saying(to))
      expect(heard, "no one pressed anything").toEqual([])

      await reset()
      expect(says()).toEqual(saying(to))
    })

    it.each(states)("a box a person checked stays so when the server says %s, and a reset gives the server's", async (served) => {
      await start("unchecked")
      await press()

      await serve("unchecked")
      expect(says()).toEqual(saying("checked"))

      await serve(served)
      expect(says()).toEqual(saying("checked"))

      await reset()
      expect(says()).toEqual(saying(served))
    })

    it("a mixed box a person cleared stays clear, though its input is as the server rendered it", async () => {
      await start("indeterminate")
      await press()
      await press()

      await serve("checked")
      expect(says()).toEqual(saying("unchecked"))

      await reset()
      expect(says()).toEqual(saying("checked"))
    })

    it("a box changed and changed back is the server's", async () => {
      await start("checked")
      await press()
      await press()

      await serve("unchecked")

      expect(says()).toEqual(saying("unchecked"))
    })

    it.each(["unchecked", "indeterminate"])("a box the server came to agree with is the server's, which then says %s", async (next) => {
      await start("unchecked")
      await press()

      await serve("checked")
      expect(says()).toEqual(saying("checked"))

      await serve(next)
      expect(says()).toEqual(saying(next))
    })
  })

  it("a box restored with a person's state still knows the server's", async () => {
    application.stop()
    document.body.innerHTML = markup({ state: "checked" })
    el("box-input").defaultChecked = false
    application = Application.start()
    registerPoetryControllers(application)
    await nextFrame()

    await morphChildren(document.body, markup({ state: "unchecked" }))

    expect(says()).toEqual(saying("checked"))
  })

  it("a box with no input follows the same rule", async () => {
    application.stop()
    application = await mount({ inputId: null })
    click(el("box"))
    await nextFrame()

    await morphChildren(document.body, markup({ inputId: null }))
    expect(checkedAttrs(el("box"))).toEqual(["data-checked"])

    click(el("box"))
    await nextFrame()
    await morphChildren(document.body, markup({ inputId: null, state: "checked" }))
    expect(checkedAttrs(el("box"))).toEqual(["data-checked"])
    expect(el("box").getAttribute("aria-checked")).toBe("true")

    await morphChildren(document.body, markup({ inputId: null }))
    expect(checkedAttrs(el("box")), "the server's again").toEqual(["data-unchecked"])
  })

  it("set() with silent writes the state everywhere and dispatches nothing", () => {
    const heard = []
    for (const type of ["change", "poetry:checkbox:change"]) el("form").addEventListener(type, () => heard.push(type))

    for (const [state, name] of [["indeterminate", "indeterminate"], [true, "checked"], [false, "unchecked"]]) {
      controllerFor(application, el("box")).set(state, { silent: true })
      expect(says()).toEqual(saying(name))
    }
    expect(heard).toEqual([])
  })
})
