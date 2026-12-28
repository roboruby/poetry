import { beforeEach, describe, expect, it } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { morphChildren } from "./support/morph"

// The table row-selection engine (the selection-manager contract,
// checkbox-flavored) over Poetry Checkboxes - each box a
// button[role=checkbox] run by its own poetry--core--checked controller,
// its native input the form value: select-all with a REAL indeterminate
// middle state over enabled rows, shift ranges off the anchor model,
// aria/data-selected mirroring, selection-change events, the
// clear-selection listener, and the opt-in row click.

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))

const IDENTIFIER = "poetry--core--table-selection"
const CHECKED = "poetry--core--checked"

const el = (id) => document.getElementById(id)

// A Poetry Checkbox as the DataTable renders it: the button wearing the
// data-table slot and the selection wiring, its native input beside it.
const box = (id, { slot, checked = false, disabled = false, name = null, value = null, wiring = "" }) => `
  <button type="button" role="checkbox" id="${id}" aria-checked="${checked}" ${checked ? "data-checked" : "data-unchecked"}
          data-component="checkbox" data-slot="${slot}" data-controller="${CHECKED}"
          ${name ? `data-${CHECKED}-input-id-value="${id}-input"` : ""}
          data-action="${wiring} click->${CHECKED}#toggle" ${disabled ? "disabled" : ""}>
    <span data-slot="checkbox-indicator" ${checked ? "data-checked" : "data-unchecked"} aria-hidden="true"></span>
  </button>
  ${name ? `<input type="checkbox" id="${id}-input" name="${name}" value="${value}" data-slot="checkbox-input"
                 aria-hidden="true" tabindex="-1" ${checked ? "checked" : ""} ${disabled ? "disabled" : ""}>` : ""}`

const rowBox = (id, options = {}) => box(id, {
  slot: "data-table-select-row", name: "selected_ids[]", value: id, ...options,
  wiring: `pointerdown->${IDENTIFIER}#press keydown->${IDENTIFIER}#press poetry:checkbox:change->${IDENTIFIER}#toggled`
})

const row = (id, options = {}) => `
  <tr id="${id}-row">
    <td>${rowBox(id, options)}</td>
    <td>${id}</td>
  </tr>`

const tableMarkup = (rows) => `
  <div id="wrapper">
    <form id="form">
      <div id="table" data-controller="${IDENTIFIER}">
        <table>
          <thead><tr><th>
            ${box("all", { slot: "data-table-select-all", wiring: `poetry:checkbox:change->${IDENTIFIER}#toggleAll` })
              .replace("data-controller", `data-${IDENTIFIER}-target="all" data-controller`)}
          </th><th>Name</th></tr></thead>
          <tbody>${rows.join("\n")}</tbody>
        </table>
      </div>
    </form>
  </div>`

// What a box says: aria-checked ("true", "false" or "mixed").
const said = (id) => el(id).getAttribute("aria-checked")
const isChecked = (id) => said(id) === "true"

// One press on a box, as a person makes it: the pointerdown the
// selection reads Shift from, then the click the box toggles on.
const toggle = (id, { shift = false } = {}) => {
  el(id).dispatchEvent(new MouseEvent("pointerdown", { bubbles: true, shiftKey: shift }))
  el(id).click()
}

describe("poetry--core--table-selection", () => {
  let application

  beforeEach(async () => {
    document.body.innerHTML = `<div id="host"></div>`
    application = Application.start()
    registerPoetryControllers(application)
    await nextFrame()
    return async () => {
      el("host")?.replaceChildren()
      await nextFrame()
      application.stop()
    }
  })

  async function mount(rows = [row("a"), row("b"), row("c"), row("d")]) {
    el("host").innerHTML = tableMarkup(rows)
    await nextFrame()
  }

  it("toggling a row's box mirrors aria-selected/data-selected, fires selection-change and checks the form value", async () => {
    await mount()

    const changes = []

    el("wrapper").addEventListener("poetry:data-table:selection-change",
      (event) => changes.push(event.detail))

    toggle("b")

    expect(isChecked("b")).toBe(true)
    expect(el("b-input").checked).toBe(true) // the native input is the form value
    expect(new FormData(el("form")).getAll("selected_ids[]")).toEqual(["b"])
    expect(el("b-row").hasAttribute("data-selected")).toBe(true)
    expect(el("b-row").getAttribute("aria-selected")).toBe("true")
    expect(changes.at(-1)).toEqual({ count: 1, values: ["b"] })
  })

  it("select-all checks every ENABLED row; over some rows it says mixed, and a press resolves it to all", async () => {
    await mount([row("a"), row("b", { disabled: true }), row("c")])

    toggle("all")

    expect(isChecked("a")).toBe(true)
    expect(isChecked("b")).toBe(false) // disabled: skipped
    expect(isChecked("c")).toBe(true)
    expect(said("all")).toBe("true")

    toggle("c") // down to a partial selection

    expect(said("all")).toBe("mixed")
    expect(el("all").hasAttribute("data-indeterminate")).toBe(true)

    toggle("all") // mixed resolves to checked: every enabled row again

    expect([isChecked("a"), isChecked("c"), said("all")]).toEqual([true, true, "true"])

    toggle("all")

    expect([isChecked("a"), isChecked("c"), said("all")]).toEqual([false, false, "false"])
    expect(new FormData(el("form")).getAll("selected_ids[]")).toEqual([])
  })

  it("the header box answers a row toggle once, without fanning back out", async () => {
    await mount([row("a"), row("b")])

    const changes = []

    el("wrapper").addEventListener("poetry:data-table:selection-change", (event) => changes.push(event.detail.count))

    toggle("a")
    toggle("b")

    expect(said("all")).toBe("true")
    expect(changes).toEqual([1, 2]) // one report per press, the header's echo muted
  })

  it("shift-click sets the whole anchor..target span to the anchor's state, skipping disabled", async () => {
    await mount([row("a"), row("b"), row("c", { disabled: true }), row("d")])

    toggle("a") // anchor, now checked
    toggle("d", { shift: true })

    expect(isChecked("a")).toBe(true)
    expect(isChecked("b")).toBe(true)
    expect(isChecked("c")).toBe(false) // disabled: never ranged
    expect(isChecked("d")).toBe(true)
    expect(new FormData(el("form")).getAll("selected_ids[]")).toEqual(["a", "b", "d"])
  })

  // A table whose rows open hides the rows under a closed parent. A range
  // is the rows a person sees between two presses, so a hidden row is no
  // part of it; with no row hidden a range is what it always was.
  describe("a Shift range in a table with hidden rows", () => {
    const checked = () => ["a", "b", "c", "d"].map((id) => isChecked(id))

    it("passes over a hidden row when it selects", async () => {
      await mount()
      el("b-row").hidden = true

      toggle("a")
      toggle("d", { shift: true })

      expect(checked()).toEqual([true, false, true, true])
      expect(new FormData(el("form")).getAll("selected_ids[]")).toEqual(["a", "c", "d"])
      expect(el("b-row").hasAttribute("data-selected")).toBe(false)
    })

    it("passes over a hidden row when it clears, and leaves that row selected", async () => {
      await mount()
      toggle("b")
      toggle("c")
      el("b-row").hidden = true

      toggle("a")
      toggle("a") // the anchor, now unchecked
      toggle("d", { shift: true })

      expect(checked()).toEqual([false, true, false, false])
      expect(new FormData(el("form")).getAll("selected_ids[]")).toEqual(["b"])
    })

    it("starts from an anchor that has since been hidden, and takes the rows that show", async () => {
      await mount()
      toggle("a")
      el("a-row").hidden = true

      toggle("c", { shift: true })

      expect(checked()).toEqual([true, true, true, false])
    })

    it("takes every enabled row between the two presses, either way round, when no row is hidden", async () => {
      await mount()

      toggle("d")
      toggle("a", { shift: true })

      expect(checked()).toEqual([true, true, true, true])

      toggle("b") // a new anchor, unchecked
      toggle("d", { shift: true })

      expect(checked()).toEqual([true, false, false, false])
    })

    it("ranges over boxes that sit in no table row", async () => {
      const loose = (id) => `<div id="${id}-row">${rowBox(id)}</div>`

      el("host").innerHTML = `<form id="form"><div id="table" data-controller="${IDENTIFIER}">
        ${loose("a")}${loose("b")}${loose("c")}</div></form>`
      await nextFrame()

      toggle("a")
      toggle("c", { shift: true })

      expect(["a", "b", "c"].map((id) => isChecked(id))).toEqual([true, true, true])
    })

    it("select-all still takes every enabled row, a hidden one too: all rows means all", async () => {
      await mount()
      el("b-row").hidden = true

      const changes = []

      el("wrapper").addEventListener("poetry:data-table:selection-change", (event) => changes.push(event.detail))
      toggle("all")

      expect(checked()).toEqual([true, true, true, true])
      expect(said("all")).toBe("true")
      expect(changes.at(-1)).toEqual({ count: 4, values: ["a", "b", "c", "d"] })
    })
  })

  describe("a row click (rowClick, wired when the host opts in)", () => {
    // A row the click selects, with a link, a button, a field and a label
    // of its own beside the plain text cell.
    const clickRow = (id, options = {}) => `
      <tr id="${id}-row" data-action="click->${IDENTIFIER}#rowClick">
        <td>${rowBox(id, options)}</td>
        <td id="${id}-text"><span id="${id}-words">${id} words</span></td>
        <td>
          <a id="${id}-link" href="#${id}"><span id="${id}-link-text">open</span></a>
          <button type="button" id="${id}-button">edit</button>
          <input type="text" id="${id}-field">
          <label id="${id}-label">note</label>
          <span id="${id}-menu" role="button" tabindex="0">more</span>
        </td>
      </tr>`

    const click = (id, options = {}) =>
      el(id).dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, ...options }))

    it("toggles the row's box, mirrors the row and announces through the same change path", async () => {
      await mount([clickRow("a"), clickRow("b")])

      const changes = []
      const nativeChanges = []

      el("wrapper").addEventListener("poetry:data-table:selection-change", (event) => changes.push(event.detail))
      el("wrapper").addEventListener("change", (event) => nativeChanges.push(event.target.id))

      click("b-words")

      expect(isChecked("b")).toBe(true)
      expect(el("b-row").getAttribute("aria-selected")).toBe("true")
      expect(changes.at(-1)).toEqual({ count: 1, values: ["b"] })
      expect(nativeChanges).toEqual(["b-input"]) // the form hears a real change, once

      click("b-text")

      expect(isChecked("b")).toBe(false)
      expect(el("b-row").hasAttribute("data-selected")).toBe(false)
    })

    it("a click on a link, button, field, label or other control in the row keeps its own job", async () => {
      await mount([clickRow("a")])

      for (const id of ["a-link-text", "a-link", "a-button", "a-field", "a-label", "a-menu"]) {
        click(id)
        expect(isChecked("a"), id).toBe(false)
      }
    })

    it("a click on the box itself toggles it once, not twice", async () => {
      await mount([clickRow("a")])

      el("a").click()

      expect(isChecked("a")).toBe(true)
      expect(el("a-row").hasAttribute("data-selected")).toBe(true)
    })

    it("Shift ranges from the anchor, as a Shift press on the box does, and disabled rows stay out", async () => {
      await mount([clickRow("a"), clickRow("b"), clickRow("c", { disabled: true }), clickRow("d")])

      click("a-words")
      click("d-words", { shiftKey: true })

      expect(["a", "b", "c", "d"].map(isChecked)).toEqual([true, true, false, true])

      click("c-words") // a disabled row's click selects nothing
      expect(isChecked("c")).toBe(false)
    })

    it("a click another handler already claimed, or one that ends a text selection, selects nothing", async () => {
      await mount([clickRow("a")])

      el("a-words").addEventListener("click", (event) => event.preventDefault(), { once: true })
      click("a-words")
      expect(isChecked("a")).toBe(false)

      const range = document.createRange()
      range.selectNodeContents(el("a-words"))
      window.getSelection().removeAllRanges()
      window.getSelection().addRange(range)

      click("a-words")
      expect(isChecked("a")).toBe(false)

      window.getSelection().removeAllRanges()
      click("a-words")
      expect(isChecked("a")).toBe(true)
    })

    it("rows without the wiring keep selecting by their box alone", async () => {
      await mount()

      el("b").closest("tr").querySelector("td:last-child")
        .dispatchEvent(new MouseEvent("click", { bubbles: true }))

      expect(isChecked("b")).toBe(false)
    })
  })

  it("clear-selection bubbling from anywhere in the wrapper empties everything", async () => {
    await mount()

    toggle("a")
    toggle("b")

    el("table").dispatchEvent(
      new CustomEvent("poetry:data-table:clear-selection", { bubbles: true })
    )

    expect(isChecked("a")).toBe(false)
    expect(isChecked("b")).toBe(false)
    expect(el("a-input").checked).toBe(false)
    expect(el("a-row").hasAttribute("data-selected")).toBe(false)
    expect(said("all")).toBe("false")
  })

  describe("under a morph", () => {
    const start = async (html) => {
      document.body.innerHTML = `<div id="host">${html}</div>`
      await nextFrame()
    }
    const morph = (rows) => morphChildren(el("host"), tableMarkup(rows))
    const rowsSaid = (attribute) => [...document.querySelectorAll("tbody tr")]
      .filter((found) => found.getAttribute(attribute) === "true").map((found) => found.id.replace("-row", ""))
    const posted = () => new FormData(el("form")).getAll("selected_ids[]")
    const checked = () => [...document.querySelectorAll("tbody [role=checkbox]")]
      .filter((found) => found.getAttribute("aria-checked") === "true").map((found) => found.id)

    it("a tick goes with its row when the rows change places, and nothing is announced as a change", async () => {
      await start(tableMarkup([row("a"), row("b"), row("c")]))
      toggle("b")
      const heard = []
      for (const type of ["poetry:checkbox:change", "poetry:data-table:selection-change", "change"]) {
        el("host").addEventListener(type, () => heard.push(type))
      }

      await morph([row("a"), row("b"), row("c")])
      expect([checked(), posted(), rowsSaid("aria-selected"), said("all")]).toEqual([["b"], ["b"], ["b"], "mixed"])
      await morph([row("b"), row("c"), row("a")])
      expect([checked(), posted(), rowsSaid("aria-selected"), said("all")]).toEqual([["b"], ["b"], ["b"], "mixed"])
      expect(heard).toEqual([])
    })

    it("a tick the person took away stays away, and the server's own ticks land", async () => {
      await start(tableMarkup([row("a", { checked: true }), row("b")]))
      toggle("a")
      await morph([row("b", { checked: true }), row("a", { checked: true })])
      expect([checked(), posted(), said("all")]).toEqual([["b"], ["b"], "mixed"])
    })

    it("a ticked row that goes is told as a change, and takes its tick with it", async () => {
      await start(tableMarkup([row("a"), row("b")]))
      toggle("a")
      const heard = []
      el("table").addEventListener("poetry:data-table:selection-change", (event) => heard.push(event.detail))

      await morph([row("c"), row("b")])
      expect([checked(), posted(), said("all")]).toEqual([[], [], "false"])
      expect(heard).toEqual([{ count: 0, values: [] }])
    })

    it("a Shift press after a morph still runs from the row pressed last", async () => {
      await start(tableMarkup([row("a"), row("b"), row("c"), row("d")]))
      toggle("a")
      await morph([row("d"), row("a"), row("b"), row("c")])
      toggle("c", { shift: true })
      expect(checked()).toEqual(["a", "b", "c"])
    })
  })
})
