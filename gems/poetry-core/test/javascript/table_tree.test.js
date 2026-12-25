import { beforeEach, describe, expect, it } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"

// Rows that open, on the Data Table: every row is a sibling of the
// others and says its depth, a parent holds a chevron button, and the
// controller shows or hides the rows under a parent as its chevron is
// pressed. Held here: what a press writes (the chevron, its row, the
// rows under it), what it tells the host, what a closed parent does to
// rows several levels down, what comes back when it opens again, and
// what the controller puts back after a morph.

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))

const IDENTIFIER = "poetry--core--table-tree"

const el = (id) => document.getElementById(id)

// One body row as the Data Table renders it: its depth, its identity, and
// in its first cell a chevron (a parent) or nothing (a leaf).
const row = (id, level, { open = null, hidden = false, labels = true, cell = "" } = {}) => `
  <tr id="${id}" data-value="${id}-value" data-level="${level}" ${open ? "data-expanded" : ""} ${hidden ? "hidden" : ""}>
    <td>
      ${open === null ? "" : `
        <button type="button" id="${id}-toggle" data-slot="data-table-toggle" aria-expanded="${open}"
                aria-label="${open ? "Collapse" : "Expand"}"
                ${labels ? `data-expand-label="Expand" data-collapse-label="Collapse"` : ""}
                data-action="click->${IDENTIFIER}#toggle"></button>`}
      <div id="${id}-label">${id}</div>
      ${cell}
    </td>
  </tr>`

const table = (id, rows) => `
  <div id="${id}" data-controller="${IDENTIFIER}" data-action="turbo:morph-element->${IDENTIFIER}#refresh">
    <table><tbody id="${id}-body">${rows.join("\n")}</tbody></table>
  </div>`

// docs (closed) holds plans (open, holding q1) and budget; photos
// (closed) holds harbour; readme stands alone.
const FILES = [
  row("docs", 1, { open: false }),
  row("plans", 2, { open: true, hidden: true }),
  row("q1", 3, { hidden: true }),
  row("budget", 2, { hidden: true }),
  row("photos", 1, { open: false }),
  row("harbour", 2, { hidden: true }),
  row("readme", 1)
]

const press = (id) => el(`${id}-toggle`).click()

// Which rows show, top to bottom.
const showing = (root = "files") =>
  Array.from(el(root).querySelectorAll(`#${root}-body > tr`)).filter((tr) => !tr.hidden).map((tr) => tr.id)

// What a parent says of itself: its chevron's state and name, and the row's mark.
const says = (id) => [
  el(`${id}-toggle`).getAttribute("aria-expanded"),
  el(`${id}-toggle`).getAttribute("aria-label"),
  el(id).hasAttribute("data-expanded")
]

describe("poetry--core--table-tree", () => {
  let application
  let raised

  beforeEach(async () => {
    document.body.innerHTML = `<div id="host"></div>`
    application = Application.start()
    registerPoetryControllers(application)
    raised = []
    application.handleError = (error) => raised.push(error)
    await nextFrame()
    return async () => {
      el("host")?.replaceChildren()
      await nextFrame()
      application.stop()
    }
  })

  async function mount(rows = FILES, extra = "") {
    el("host").innerHTML = `<div id="wrapper">${table("files", rows)}${extra}</div>`
    await nextFrame()
  }

  // Every toggle event the wrapper hears: where it came from and what it said.
  function heard() {
    const events = []

    el("wrapper").addEventListener("poetry:data-table:toggle", (event) => events.push([event.target.id, event.detail]))
    return events
  }

  it("leaves the rows as the server rendered them until a chevron is pressed", async () => {
    await mount()

    expect(showing()).toEqual(["docs", "photos", "readme"])
    expect(says("docs")).toEqual(["false", "Expand", false])
    expect(says("plans")).toEqual(["true", "Collapse", true])
    expect(raised).toEqual([])
  })

  it("a press on a closed parent opens it: the chevron says so, the row is marked, and the rows under it show", async () => {
    await mount()

    press("photos")

    expect(says("photos")).toEqual(["true", "Collapse", true])
    expect(showing()).toEqual(["docs", "photos", "harbour", "readme"])
    expect(says("docs")).toEqual(["false", "Expand", false]) // the other parent is left alone
    expect(raised).toEqual([])
  })

  it("an opened parent shows the rows of its open children and keeps those of its closed children hidden", async () => {
    await mount()

    press("docs") // plans was rendered open under it, so q1 shows too

    expect(showing()).toEqual(["docs", "plans", "q1", "budget", "photos", "readme"])

    press("plans")

    expect(says("plans")).toEqual(["false", "Expand", false])
    expect(showing()).toEqual(["docs", "plans", "budget", "photos", "readme"])

    press("docs")
    press("docs") // closed and opened again: plans is still closed, q1 still hidden

    expect(showing()).toEqual(["docs", "plans", "budget", "photos", "readme"])
    expect(raised).toEqual([])
  })

  it("a press on an open parent closes it and hides every row under it, however deep", async () => {
    await mount()

    press("docs")
    press("photos")
    press("docs")

    expect(says("docs")).toEqual(["false", "Expand", false])
    expect(showing()).toEqual(["docs", "photos", "harbour", "readme"])
    expect(says("plans")).toEqual(["true", "Collapse", true]) // it remembers it was open
    expect(el("q1").hidden).toBe(true)
    expect(raised).toEqual([])
  })

  it("a press writes only the rows it changes: a row already hidden, or already showing, is left as the server wrote it", async () => {
    await mount()
    // As the server writes a boolean attribute: its own name for its value.
    for (const id of ["plans", "q1", "budget", "harbour"]) el(id).setAttribute("hidden", "hidden")

    const written = []
    const observer = new MutationObserver((records) => written.push(...records.map((record) => record.target.id)))

    observer.observe(el("files"), { attributes: true, subtree: true, attributeFilter: ["hidden"] })
    press("photos")
    await nextFrame()
    observer.disconnect()

    expect(written).toEqual(["harbour"])
    expect(el("budget").getAttribute("hidden")).toBe("hidden")
  })

  it("a closed parent covers only deeper rows: the next row at its own depth, and every row after, are untouched", async () => {
    await mount([
      row("a", 1, { open: true }),
      row("b", 2, { open: true }),
      row("c", 3),
      row("d", 2),
      row("e", 1)
    ])

    press("b")

    expect(showing()).toEqual(["a", "b", "d", "e"])

    press("a")

    expect(showing()).toEqual(["a", "e"])
    expect(raised).toEqual([])
  })

  it("tells the host from the row: its id and value, whether it is open now, and every open row's value", async () => {
    await mount()

    const events = heard()

    press("photos")
    press("docs")
    press("photos")

    expect(events).toEqual([
      ["photos", { id: "photos", value: "photos-value", expanded: true, values: ["plans-value", "photos-value"] }],
      ["docs", { id: "docs", value: "docs-value", expanded: true, values: ["docs-value", "plans-value", "photos-value"] }],
      ["photos", { id: "photos", value: "photos-value", expanded: false, values: ["docs-value", "plans-value"] }]
    ])
    expect(raised).toEqual([])
  })

  it("the event bubbles to the page and is heard once a press", async () => {
    await mount()

    let count = 0
    const counting = () => { count += 1 }

    document.addEventListener("poetry:data-table:toggle", counting)
    press("docs")
    document.removeEventListener("poetry:data-table:toggle", counting)

    expect(count).toBe(1)
  })

  it("a row with no value is named by an empty string among the open rows", async () => {
    await mount([row("a", 1, { open: false }), row("b", 2, { hidden: true })])
    el("a").removeAttribute("data-value")

    const events = heard()

    press("a")

    expect(events).toEqual([["a", { id: "a", value: null, expanded: true, values: [""] }]])
  })

  it("a chevron given no words keeps the name it was rendered with", async () => {
    await mount([row("a", 1, { open: false, labels: false }), row("b", 2, { hidden: true })])

    press("a")

    expect(says("a")).toEqual(["true", "Expand", true])
    expect(showing()).toEqual(["a", "b"])
    expect(raised).toEqual([])
  })

  it("a press reaches only the rows of its own table: a table inside a cell keeps its rows and its chevrons", async () => {
    const inner = table("inner", [row("in-a", 1, { open: false }), row("in-b", 2, { hidden: true })])

    await mount([
      row("a", 1, { open: false }),
      row("b", 2, { hidden: true, cell: inner }),
      row("c", 1)
    ])

    const events = heard()

    press("a")

    expect(showing()).toEqual(["a", "b", "c"])
    expect(el("in-b").hidden).toBe(true) // the outer walk left the inner table's rows alone
    expect(events.at(-1)).toEqual(["a", { id: "a", value: "a-value", expanded: true, values: ["a-value"] }])

    press("in-a")

    expect(el("in-b").hidden).toBe(false)
    expect(says("in-a")).toEqual(["true", "Collapse", true])
    expect(showing()).toEqual(["a", "b", "c"]) // and the inner press left the outer rows alone
    expect(events.at(-1)).toEqual(["in-a", { id: "in-a", value: "in-a-value", expanded: true, values: ["in-a-value"] }])
    expect(raised).toEqual([])
  })

  it("a row's own chevron is the one read: a chevron of a table inside its cell does not open it", async () => {
    const inner = table("inner", [row("in-a", 1, { open: true }), row("in-b", 2)])

    await mount([
      row("a", 1, { cell: inner }), // a leaf whose cell holds a table with an open parent
      row("b", 1, { open: false }),
      row("c", 2, { hidden: true })
    ])

    const events = heard()

    press("b")

    // a is no parent of the outer table, so it is not among its open rows.
    expect(events.at(-1)[1].values).toEqual(["b-value"])
    expect(showing()).toEqual(["a", "b", "c"])
  })

  it("a chevron outside any row does nothing", async () => {
    await mount(FILES, `<button type="button" id="stray-toggle" data-slot="data-table-toggle" aria-expanded="false"
      data-controller="${IDENTIFIER}" data-action="click->${IDENTIFIER}#toggle"></button>`)

    const events = heard()

    press("stray")

    expect(el("stray-toggle").getAttribute("aria-expanded")).toBe("false")
    expect(events).toEqual([])
    expect(raised).toEqual([])
  })

  describe("after a morph", () => {
    // What a morph does to state the server did not render: the row's mark
    // and the chevron's name go back to the server's, while the morph guard
    // keeps aria-expanded and hidden where a person changed them.
    const morph = async (...ids) => {
      for (const id of ids) el(id).dispatchEvent(new CustomEvent("turbo:morph-element", { bubbles: true }))
      await nextFrame()
    }

    it("marks each parent again from its chevron and shows the rows under the open ones", async () => {
      await mount()
      press("docs")

      el("docs").removeAttribute("data-expanded")
      el("docs-toggle").setAttribute("aria-label", "Expand")
      el("plans").hidden = true
      el("budget").hidden = true

      await morph("files")

      expect(says("docs")).toEqual(["true", "Collapse", true])
      expect(showing()).toEqual(["docs", "plans", "q1", "budget", "photos", "readme"])
      expect(raised).toEqual([])
    })

    it("takes the mark off a parent whose chevron says closed, and hides what the server showed under it", async () => {
      await mount([row("a", 1, { open: true }), row("b", 2), row("c", 1)])
      press("a")

      el("a").setAttribute("data-expanded", "")
      el("a-toggle").setAttribute("aria-label", "Collapse")
      el("b").hidden = false

      await morph("files")

      expect(says("a")).toEqual(["false", "Expand", false])
      expect(showing()).toEqual(["a", "c"])
    })

    it("shows a row the server added under an open parent, and hides one it added under a closed parent", async () => {
      await mount()
      press("docs")

      el("budget").insertAdjacentHTML("afterend", row("notes", 2, { hidden: true }))
      el("harbour").insertAdjacentHTML("afterend", row("pier", 2))

      await morph("files")

      expect(showing()).toEqual(["docs", "plans", "q1", "budget", "notes", "photos", "readme"])
      expect(el("pier").hidden).toBe(true)
    })

    it("answers a burst of morphed elements once, after the last of them", async () => {
      await mount()
      press("docs")

      const named = []
      const observer = new MutationObserver((records) => named.push(...records.map((record) => record.target.id)))

      observer.observe(el("files"), { attributes: true, subtree: true, attributeFilter: ["aria-label"] })
      el("docs").removeAttribute("data-expanded")
      await morph("docs", "plans", "q1", "files")
      observer.disconnect()

      // Each chevron was named once: one reading for the burst, not one for each element morphed.
      expect(named).toEqual(["docs-toggle", "plans-toggle", "photos-toggle"])
      expect(says("docs")).toEqual(["true", "Collapse", true])
    })

    it("reads the rows again at the next morph too", async () => {
      await mount()
      press("docs")
      await morph("files")

      el("docs").removeAttribute("data-expanded")
      await morph("files")

      expect(el("docs").hasAttribute("data-expanded")).toBe(true)
      expect(raised).toEqual([])
    })

    it("tells the host nothing: a morph is not a press", async () => {
      await mount()

      const events = heard()

      await morph("files")

      expect(events).toEqual([])
    })
  })
})
