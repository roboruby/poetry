import { beforeEach, describe, expect, it } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { morphChildren } from "./support/morph"

// poetry--core--toggle-group JS-unit: the value-set machine (single {v}<->{}
// with deselect-to-empty, multiple XOR), the two-vocabulary discipline
// (single = aria-checked radios, multiple = aria-pressed toggles - never
// both), the change payload, the pressed-item tab-stop preference, and the
// roving-focus composition (one tab stop, arrows move without selecting).

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))
const el = (id) => document.getElementById(id)

const click = (element) =>
  element.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))

const press = (element, key) =>
  element.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }))

const markup = ({ type = "single", pressed = [], disabledItems = [] } = {}) => {
  const item = (value) => {
    const on = pressed.includes(value)
    const aria = type === "single"
      ? `role="radio" aria-checked="${on}"`
      : `aria-pressed="${on}"`
    return `
      <button type="button" id="item-${value}" data-slot="toggle-group-item"
              data-poetry-collection-item data-value="${value}" ${aria}
              ${on ? "data-pressed" : ""}
              ${disabledItems.includes(value) ? "disabled data-disabled" : ""}
              tabindex="${pressed.includes(value) ? 0 : -1}"
              data-action="poetry--core--toggle-group#toggle">${value}</button>`
  }
  return `
    <div id="group" data-slot="toggle-group" data-component="toggle-group"
         role="${type === "single" ? "radiogroup" : "toolbar"}"
         data-controller="poetry--core--toggle-group poetry--core--roving-focus"
         data-poetry--core--toggle-group-type-value="${type}"
         data-poetry--core--roving-focus-orientation-value="horizontal"
         data-poetry--core--roving-focus-loop-value="true"
         data-action="keydown->poetry--core--roving-focus#keydown"
         aria-label="Formatting">
      ${item("bold")}${item("italic")}${item("underline")}
    </div>`
}

const controller = (application) =>
  application.getControllerForElementAndIdentifier(el("group"), "poetry--core--toggle-group")

const states = () => ["bold", "italic", "underline"].map((v) => el(`item-${v}`).hasAttribute("data-pressed"))
const tabindexes = () => ["bold", "italic", "underline"].map((v) => el(`item-${v}`).getAttribute("tabindex"))

async function mount(options = {}) {
  document.body.innerHTML = markup(options)
  const application = Application.start()
  registerPoetryControllers(application)
  await nextFrame()
  return application
}

describe("poetry--core--toggle-group", () => {
  let application

  beforeEach(async () => {
    application = await mount()
    return async () => {
      document.body.replaceChildren()
      await nextFrame()
      application.stop()
    }
  })

  describe("type=single (radiogroup semantics)", () => {
    it("pressing an item unpresses the previous one and writes aria-checked (never aria-pressed)", () => {
      click(el("item-bold"))

      expect(states()).toEqual([true, false, false])
      expect(el("item-bold").getAttribute("aria-checked")).toBe("true")
      expect(el("item-bold").hasAttribute("aria-pressed")).toBe(false)

      click(el("item-italic"))

      expect(states()).toEqual([false, true, false])
      expect(el("item-bold").getAttribute("aria-checked")).toBe("false")
      expect(el("item-italic").getAttribute("aria-checked")).toBe("true")
    })

    it("re-pressing the pressed item deselects to EMPTY (Radix-exact)", () => {
      click(el("item-bold"))
      click(el("item-bold"))

      expect(states()).toEqual([false, false, false])
      expect(el("item-bold").getAttribute("aria-checked")).toBe("false")
    })

    it("the change payload carries value + pressed/unpressed transitions", () => {
      const seen = []
      el("group").addEventListener("poetry:toggle-group:change", (event) => seen.push(event.detail))

      click(el("item-bold"))
      click(el("item-italic"))
      click(el("item-italic"))

      expect(seen).toEqual([
        { type: "single", value: "bold", pressed: ["bold"], unpressed: [] },
        { type: "single", value: "italic", pressed: ["italic"], unpressed: ["bold"] },
        { type: "single", value: null, pressed: [], unpressed: ["italic"] }
      ])
    })

    it("the pressed item becomes the roving tab stop (active=pressed)", () => {
      click(el("item-italic"))
      expect(tabindexes()).toEqual(["-1", "0", "-1"])
    })

    it("arrows move focus WITHOUT selecting (the Radix deviation from APG radio)", () => {
      click(el("item-bold"))
      el("item-bold").focus()
      press(el("item-bold"), "ArrowRight")

      expect(document.activeElement).toBe(el("item-italic"))
      expect(states()).toEqual([true, false, false]) // focus moved, selection did not
    })
  })

  describe("type=multiple (toolbar semantics)", () => {
    beforeEach(async () => {
      application.stop()
      application = await mount({ type: "multiple" })
    })

    it("items toggle independently (XOR) and write aria-pressed (never aria-checked)", () => {
      click(el("item-bold"))
      click(el("item-underline"))

      expect(states()).toEqual([true, false, true])
      expect(el("item-bold").getAttribute("aria-pressed")).toBe("true")
      expect(el("item-bold").hasAttribute("aria-checked")).toBe(false)

      click(el("item-bold"))
      expect(states()).toEqual([false, false, true])
    })

    it("the change payload carries the values array", () => {
      const seen = []
      el("group").addEventListener("poetry:toggle-group:change", (event) => seen.push(event.detail))

      click(el("item-bold"))
      click(el("item-italic"))

      expect(seen[0]).toEqual({ type: "multiple", values: ["bold"], pressed: ["bold"], unpressed: [] })
      expect(seen[1]).toEqual({ type: "multiple", values: ["bold", "italic"], pressed: ["italic"], unpressed: [] })
    })

    it("setValue applies an array; a bare string is rejected", () => {
      controller(application).setValue(["bold", "underline"])
      expect(states()).toEqual([true, false, true])

      controller(application).setValue("italic")
      expect(states()).toEqual([true, false, true]) // rejected - type mismatch
    })
  })

  it("setValue in single mode applies one value, clears with null, ignores unknown values", () => {
    controller(application).setValue("italic")
    expect(states()).toEqual([false, true, false])

    controller(application).setValue("nope")
    expect(states()).toEqual([false, false, false]) // unknown filtered -> empty set

    controller(application).setValue("bold")
    controller(application).setValue(null)
    expect(states()).toEqual([false, false, false])
  })

  it("disabled items cannot be toggled and are skipped by the roving arrows", async () => {
    application.stop()
    application = await mount({ disabledItems: ["italic"] })

    click(el("item-italic"))
    expect(states()).toEqual([false, false, false])

    el("item-bold").focus()
    press(el("item-bold"), "ArrowRight")
    expect(document.activeElement).toBe(el("item-underline")) // italic filtered out
  })

  it("reconcile-on-connect derives the type-correct aria from server-rendered data-pressed", async () => {
    application.stop()
    document.body.innerHTML = markup({ type: "single", pressed: ["italic"] })
    // simulate a mixed-vocabulary server render: single item wearing aria-pressed
    el("item-italic").setAttribute("aria-pressed", "true")
    el("item-italic").removeAttribute("aria-checked")

    application = Application.start()
    registerPoetryControllers(application)
    await nextFrame()

    expect(el("item-italic").getAttribute("aria-checked")).toBe("true")
    expect(el("item-italic").hasAttribute("aria-pressed")).toBe(false)
    expect(tabindexes()).toEqual(["-1", "0", "-1"]) // pressed item is the stamped stop
  })

  describe("under a morph", () => {
    const remount = async (options) => {
      document.body.replaceChildren()
      await nextFrame()
      document.body.innerHTML = markup(options)
      await nextFrame()
    }
    const pressed = () => ["bold", "italic", "underline"].filter((v) => el(`item-${v}`).hasAttribute("data-pressed"))
    const checked = () => ["bold", "italic", "underline"].filter((v) => el(`item-${v}`).getAttribute("aria-checked") === "true")

    it("a group of one a person touched keeps their one item, never the server's beside it", async () => {
      await remount({ pressed: ["bold"] })
      click(el("item-italic"))
      await nextFrame()
      await morphChildren(document.body, markup({ pressed: ["underline"] }))
      expect([pressed(), checked()]).toEqual([["italic"], ["italic"]])
      expect(tabindexes()).toEqual(["-1", "0", "-1"])
    })

    it("a group a person emptied stays empty", async () => {
      await remount({ pressed: ["bold"] })
      click(el("item-bold"))
      await nextFrame()
      await morphChildren(document.body, markup({ pressed: ["underline"] }))
      expect([pressed(), checked()]).toEqual([[], []])
    })

    it("an untouched group follows the server", async () => {
      await remount({ pressed: ["bold"] })
      await morphChildren(document.body, markup({ pressed: ["underline"] }))
      expect([pressed(), checked()]).toEqual([["underline"], ["underline"]])
    })

    it("the server's lands when the person's item is gone, and the next one after it", async () => {
      await remount({ pressed: ["bold"] })
      click(el("item-italic"))
      await nextFrame()
      const without = (on) => markup({ pressed: [on] }).replace('data-value="italic"', 'data-value="other"')
      await morphChildren(document.body, without("underline"))
      expect([pressed(), checked()]).toEqual([["underline"], ["underline"]])
      await morphChildren(document.body, without("bold"))
      expect([pressed(), checked()]).toEqual([["bold"], ["bold"]])
    })

    it("in a group of several each item is still its own", async () => {
      await remount({ type: "multiple", pressed: ["bold"] })
      click(el("item-italic"))
      await nextFrame()
      await morphChildren(document.body, markup({ type: "multiple", pressed: ["underline"] }))
      expect(pressed()).toEqual(["italic", "underline"])
    })
  })
})

// A toggle group inside a toolbar (the toolbar's with_toggle_group renders it
// with roving: false): no roving focus of its own, so its items are the
// toolbar's, in its one Tab stop and its arrow order.
describe("poetry--core--toggle-group inside a toolbar", () => {
  let application

  const toolbar = () => `
    <div id="bar" role="toolbar" aria-label="Editing" data-slot="toolbar"
         data-controller="poetry--core--roving-focus"
         data-poetry--core--roving-focus-orientation-value="horizontal"
         data-poetry--core--roving-focus-loop-value="true"
         data-action="keydown->poetry--core--roving-focus#keydown">
      <button type="button" id="undo" data-poetry-collection-item>Undo</button>
      <div id="group" data-slot="toggle-group" role="radiogroup" aria-label="Alignment"
           data-controller="poetry--core--toggle-group"
           data-poetry--core--toggle-group-type-value="single">
        <button type="button" id="item-left" data-slot="toggle-group-item" data-poetry-collection-item
                data-value="left" role="radio" aria-checked="false"
                data-action="poetry--core--toggle-group#toggle">Left</button>
        <button type="button" id="item-center" data-slot="toggle-group-item" data-poetry-collection-item
                data-value="center" role="radio" aria-checked="true" data-pressed
                data-action="poetry--core--toggle-group#toggle">Center</button>
      </div>
      <button type="button" id="redo" data-poetry-collection-item>Redo</button>
    </div>`

  const stops = () => ["undo", "item-left", "item-center", "redo"].map((id) => el(id).getAttribute("tabindex"))

  beforeEach(async () => {
    document.body.innerHTML = toolbar()
    application = Application.start()
    registerPoetryControllers(application)
    await nextFrame()
    return async () => {
      document.body.replaceChildren()
      await nextFrame()
      application.stop()
    }
  })

  it("stamps no tab stop of its own: the toolbar keeps the one, on its first control", () => {
    expect(stops()).toEqual(["0", "-1", "-1", "-1"])
  })

  it("a press inside the group sets its value and moves no tab stop", () => {
    click(el("item-left"))

    expect(["item-left", "item-center"].map((id) => el(id).getAttribute("aria-checked"))).toEqual(["true", "false"])
    expect(stops()).toEqual(["0", "-1", "-1", "-1"])
  })

  it("the toolbar's arrows walk into, through and out of the group without pressing", () => {
    el("undo").focus()
    const walked = []

    for (let step = 0; step < 3; step += 1) {
      press(document.activeElement, "ArrowRight")
      walked.push(document.activeElement.id)
    }

    expect(walked).toEqual(["item-left", "item-center", "redo"])
    expect(el("item-left").getAttribute("aria-checked")).toBe("false")
    expect(stops()).toEqual(["-1", "-1", "-1", "0"])
  })
})
