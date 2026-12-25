import { beforeEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"

// The Tree engine (the flat-treegrid contract): visibility is
// every-ancestor-expanded (nested collapsed state survives an ancestor's
// collapse/expand cycle), arrows walk VISIBLE rows, ArrowLeft walks to
// the parent from a leaf, Enter follows a link row's link and toggles any
// other expandable row, the chevron
// never steals focus, and expansion state round-trips through
// aria-expanded + the cancelable-free toggle event.

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))

const IDENTIFIER = "poetry--core--tree"

const el = (id) => document.getElementById(id)

// docs > guides > (intro, advanced), src (leaf), README (leaf)
const treeMarkup = ({ guidesExpanded = "true", docsExpanded = "true" } = {}) => `
  <div id="tree" role="treegrid" aria-label="Files"
       data-controller="${IDENTIFIER}"
       data-action="keydown->${IDENTIFIER}#keydown click->${IDENTIFIER}#press">
    <div id="docs" role="row" data-slot="tree-item" aria-level="1" aria-posinset="1"
         aria-setsize="3" aria-expanded="${docsExpanded}"
         ${docsExpanded === "true" ? 'data-expanded=""' : ""} tabindex="0" data-value="docs">
      <span role="gridcell">docs
        <button id="docs-chevron" tabindex="-1" aria-label="Collapse"
                data-action="pointerdown->${IDENTIFIER}#pressStart click->${IDENTIFIER}#toggle"></button>
      </span>
    </div>
    <div id="guides" role="row" data-slot="tree-item" aria-level="2" aria-posinset="1"
         aria-setsize="1" aria-expanded="${guidesExpanded}"
         ${guidesExpanded === "true" ? 'data-expanded=""' : ""} tabindex="-1" data-value="guides">
      <span role="gridcell">guides</span>
    </div>
    <div id="intro" role="row" data-slot="tree-item" aria-level="3" aria-posinset="1"
         aria-setsize="2" tabindex="-1" data-value="intro">
      <span role="gridcell">intro</span>
    </div>
    <div id="advanced" role="row" data-slot="tree-item" aria-level="3" aria-posinset="2"
         aria-setsize="2" tabindex="-1" data-value="advanced">
      <span role="gridcell">advanced</span>
    </div>
    <div id="src" role="row" data-slot="tree-item" aria-level="1" aria-posinset="2"
         aria-setsize="3" tabindex="-1" data-value="src">
      <span role="gridcell">src</span>
    </div>
    <div id="readme" role="row" data-slot="tree-item" aria-level="1" aria-posinset="3"
         aria-setsize="3" tabindex="-1" data-value="readme">
      <span role="gridcell">README</span>
    </div>
  </div>`

const press = (element, key) =>
  element.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }))

describe("poetry--core--tree", () => {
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

  async function mount(options = {}) {
    el("host").innerHTML = treeMarkup(options)
    await nextFrame()
  }

  it("arrows walk VISIBLE rows only; Home/End jump", async () => {
    await mount()

    el("docs").focus()
    press(el("docs"), "ArrowDown")
    expect(document.activeElement).toBe(el("guides"))

    press(el("guides"), "End")
    expect(document.activeElement).toBe(el("readme"))

    press(el("readme"), "Home")
    expect(document.activeElement).toBe(el("docs"))
  })

  it("collapsing hides the whole subtree; arrows skip hidden rows", async () => {
    await mount()

    el("docs").focus()
    press(el("docs"), "ArrowLeft") // collapse docs

    expect(el("docs").getAttribute("aria-expanded")).toBe("false")
    expect(el("guides").hidden).toBe(true)
    expect(el("intro").hidden).toBe(true)

    press(el("docs"), "ArrowDown")
    expect(document.activeElement).toBe(el("src"))
  })

  it("nested collapsed state SURVIVES an ancestor collapse/expand cycle", async () => {
    await mount({ guidesExpanded: "false" })

    expect(el("intro").hidden).toBe(true) // guides collapsed from the server

    el("docs").focus()
    press(el("docs"), "ArrowLeft") // collapse docs
    press(el("docs"), "ArrowRight") // expand docs again

    expect(el("guides").hidden).toBe(false)
    expect(el("intro").hidden).toBe(true) // guides stayed collapsed
  })

  it("ArrowRight expands a collapsed parent; on a leaf it does nothing", async () => {
    await mount({ docsExpanded: "false" })

    el("docs").focus()
    press(el("docs"), "ArrowRight")

    expect(el("docs").getAttribute("aria-expanded")).toBe("true")
    expect(el("guides").hidden).toBe(false)

    el("readme").focus()
    press(el("readme"), "ArrowRight") // leaf: no-op

    expect(document.activeElement).toBe(el("readme"))
  })

  it("ArrowLeft on a leaf focuses the PARENT row", async () => {
    await mount()

    el("intro").focus()
    press(el("intro"), "ArrowLeft")
    expect(document.activeElement).toBe(el("guides"))

    press(el("guides"), "ArrowLeft") // guides is expanded: collapses instead
    expect(el("guides").getAttribute("aria-expanded")).toBe("false")

    press(el("guides"), "ArrowLeft") // now collapsed: walks to docs
    expect(document.activeElement).toBe(el("docs"))
  })

  it("Enter toggles an expandable row and fires the toggle event", async () => {
    await mount()

    const toggles = []

    el("tree").addEventListener("poetry:tree:toggle", (event) => toggles.push(event.detail))

    el("docs").focus()
    press(el("docs"), "Enter")

    expect(el("docs").getAttribute("aria-expanded")).toBe("false")
    expect(toggles).toEqual([{ id: "docs", value: "docs", expanded: false }])
  })

  // A link row's label is an <a tabindex="-1">: the row is the tab stop,
  // so Enter on the row is the only way a keyboard follows the link.
  const linkRows = `
    <div id="tree" role="treegrid" aria-label="Docs"
         data-controller="${IDENTIFIER}"
         data-action="keydown->${IDENTIFIER}#keydown click->${IDENTIFIER}#press">
      <div id="start" role="row" data-slot="tree-item" aria-level="1" aria-expanded="true" data-expanded=""
           tabindex="0" data-value="start">
        <span role="gridcell"><a id="start-link" href="#start" data-slot="tree-item-label" tabindex="-1">Start</a></span>
      </div>
      <div id="install" role="row" data-slot="tree-item" aria-level="2" tabindex="-1" data-value="install">
        <span role="gridcell"><a id="install-link" href="#install" data-slot="tree-item-label" tabindex="-1">Install</a></span>
      </div>
      <div id="soon" role="row" data-slot="tree-item" aria-level="2" tabindex="-1" data-value="soon"
           aria-disabled="true" data-disabled="">
        <span role="gridcell"><a id="soon-link" href="#soon" data-slot="tree-item-label" tabindex="-1">Soon</a></span>
      </div>
    </div>`

  async function mountLinks() {
    el("host").innerHTML = linkRows

    const followed = []

    el("tree").addEventListener("click", (event) => {
      const link = event.target.closest("a")

      if (link) followed.push(link.getAttribute("href"))
      event.preventDefault()
    })
    await nextFrame()
    return followed
  }

  it("Enter on a link row follows its link", async () => {
    const followed = await mountLinks()
    const enter = new KeyboardEvent("keydown", { key: "Enter", bubbles: true, cancelable: true })

    el("install").focus()
    el("install").dispatchEvent(enter)

    expect(followed).toEqual(["#install"])
    expect(enter.defaultPrevented).toBe(true)
    expect(document.activeElement).toBe(el("install"))
  })

  it("Enter on a parent that is a link follows the link and leaves it open (the arrows fold it)", async () => {
    const followed = await mountLinks()

    el("start").focus()
    press(el("start"), "Enter")

    expect(followed).toEqual(["#start"])
    expect(el("start").getAttribute("aria-expanded")).toBe("true")

    press(el("start"), "ArrowLeft")

    expect(el("start").getAttribute("aria-expanded")).toBe("false")
  })

  it("Enter on a disabled row follows nothing", async () => {
    const followed = await mountLinks()

    el("soon").focus()
    press(el("soon"), "Enter")

    expect(followed).toEqual([])
  })

  it("the chevron toggles without stealing focus (pointerdown prevented, row refocused)", async () => {
    await mount()

    el("docs").focus()

    const down = new MouseEvent("pointerdown", { bubbles: true, cancelable: true })

    el("docs-chevron").dispatchEvent(down)
    expect(down.defaultPrevented).toBe(true)

    el("docs-chevron").dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))

    expect(el("docs").getAttribute("aria-expanded")).toBe("false")
    expect(document.activeElement).toBe(el("docs"))
  })

  // The server's naming: the row is named by its label alone, the chevron
  // by its own word and that label. A toggle flips only the word, so the
  // chevron reads "Expand Documents" after a collapse and the row's name
  // never takes the chevron in.
  const namedRows = `
    <div id="tree" role="treegrid" aria-label="Files"
         data-controller="${IDENTIFIER}"
         data-action="keydown->${IDENTIFIER}#keydown click->${IDENTIFIER}#press">
      <div id="documents" role="row" data-slot="tree-item" aria-labelledby="documents-label" aria-level="1"
           aria-expanded="true" data-expanded="" tabindex="0" data-value="documents">
        <span role="gridcell">
          <button id="documents-toggle" type="button" tabindex="-1" data-slot="tree-item-toggle"
                  aria-label="Collapse" aria-labelledby="documents-toggle documents-label"
                  data-expand-label="Expand" data-collapse-label="Collapse"
                  data-action="pointerdown->${IDENTIFIER}#pressStart click->${IDENTIFIER}#toggle"></button>
          <span id="documents-label" data-slot="tree-item-label">Documents</span>
        </span>
      </div>
      <div id="notes" role="row" data-slot="tree-item" aria-labelledby="notes-label" aria-level="2"
           tabindex="-1" data-value="notes">
        <span role="gridcell"><span id="notes-label" data-slot="tree-item-label">notes.txt</span></span>
      </div>
    </div>`

  // The name aria-labelledby gives: each referenced element's aria-label
  // when it names itself, else its text.
  const labelledName = (element) =>
    element.getAttribute("aria-labelledby").split(" ").map((id) => {
      const target = el(id)

      return target === element ? target.getAttribute("aria-label") : target.textContent.trim()
    }).join(" ")

  it("a toggle flips the chevron's word and leaves both names pointing at the row's label", async () => {
    el("host").innerHTML = namedRows
    await nextFrame()

    expect([labelledName(el("documents-toggle")), labelledName(el("documents"))])
      .toEqual(["Collapse Documents", "Documents"])

    el("documents-toggle").dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))

    expect(el("documents").getAttribute("aria-expanded")).toBe("false")
    expect([labelledName(el("documents-toggle")), labelledName(el("documents"))])
      .toEqual(["Expand Documents", "Documents"])

    el("documents").focus()
    press(el("documents"), "ArrowRight")

    expect(labelledName(el("documents-toggle"))).toBe("Collapse Documents")
  })

  it("clicking an expandable row toggles it (the no-action press default)", async () => {
    await mount()

    el("src").dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))
    expect(el("src").hasAttribute("aria-expanded")).toBe(false) // leaf: untouched

    el("docs").dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))
    expect(el("docs").getAttribute("aria-expanded")).toBe("false")
  })

  it("typeahead focuses by visible text", async () => {
    await mount()

    el("docs").focus()
    press(el("docs"), "s")

    expect(document.activeElement).toBe(el("src"))
  })

  it("exactly one visible row keeps tabindex 0 after visibility changes", async () => {
    await mount()

    el("guides").focus()
    press(el("guides"), "ArrowLeft") // collapse guides (focus stays)

    const stops = Array.from(document.querySelectorAll("[data-slot='tree-item']"))
      .filter((row) => row.getAttribute("tabindex") === "0")

    expect(stops.length).toBe(1)
  })
})

// Selection: a tree whose root says data-selection-mode holds a Poetry
// Checkbox in each row (a button[role=checkbox] run by its own checked
// controller, its native input the form value). A press on a row, Space
// and Enter press the row's box; single mode keeps one row; multiple mode
// ranges with Shift off an anchor and selects all with Ctrl or Cmd + A;
// the rows mirror their boxes and mark the runs they form.

const CHECKED = "poetry--core--checked"

// One row as the component renders it in a selecting tree: the box and its
// input first, then a parent's chevron, then the label.
const selectRow = (id, { level = 1, selected = false, disabled = false, expanded = null, hidden = false, href = null } = {}) => `
  <div id="${id}" role="row" data-slot="tree-item" data-value="${id}" aria-level="${level}" tabindex="-1"
       ${disabled ? 'data-disabled="" aria-disabled="true"' : ""}
       ${selected ? 'data-selected=""' : ""} ${selected || !disabled ? `aria-selected="${selected}"` : ""}
       ${expanded === null ? "" : `aria-expanded="${expanded}" ${expanded ? 'data-expanded=""' : ""}`}
       ${hidden ? "hidden" : ""}>
    <span role="gridcell">
      <button type="button" role="checkbox" id="${id}-box" tabindex="-1" aria-checked="${selected}"
              ${selected ? "data-checked" : "data-unchecked"} data-component="checkbox"
              data-slot="tree-item-checkbox" data-controller="${CHECKED}"
              data-${CHECKED}-input-id-value="${id}-box-input"
              data-action="pointerdown->${IDENTIFIER}#selectStart click->${CHECKED}#toggle" ${disabled ? "disabled" : ""}>
        <span data-slot="checkbox-indicator" ${selected ? "data-checked" : "data-unchecked"} aria-hidden="true"></span>
      </button>
      <input type="checkbox" id="${id}-box-input" name="files[]" value="${id}" data-slot="checkbox-input"
             aria-hidden="true" tabindex="-1" ${selected ? "checked" : ""} ${disabled ? "disabled" : ""}>
      ${expanded === null ? "" : `<button id="${id}-chevron" type="button" tabindex="-1" data-slot="tree-item-toggle"
          data-action="pointerdown->${IDENTIFIER}#pressStart click->${IDENTIFIER}#toggle"></button>`}
      ${href
        ? `<a id="${id}-label" href="${href}" data-slot="tree-item-label" tabindex="-1">${id}</a>`
        : `<span id="${id}-label" data-slot="tree-item-label">${id}</span>`}
    </span>
  </div>`

const selectingTree = (mode, rows) => `
  <form id="form">
    <div id="tree" role="treegrid" aria-label="Files" data-slot="tree"
         ${mode ? `data-selection-mode="${mode}"` : ""} ${mode === "multiple" ? 'aria-multiselectable="true"' : ""}
         data-controller="${IDENTIFIER}"
         data-action="keydown->${IDENTIFIER}#keydown click->${IDENTIFIER}#press poetry:checkbox:change->${IDENTIFIER}#selected turbo:morph-element->${IDENTIFIER}#refresh">
      ${rows.join("\n")}
    </div>
  </form>`

// a, b, c, d, e: five leaves.
const leaves = (options = {}) => ["a", "b", "c", "d", "e"].map((id) => selectRow(id, options[id]))

// docs (open) > intro, guide; src (closed) > main; notes
const folders = (options = {}) => [
  selectRow("docs", { expanded: true, ...options.docs }),
  selectRow("intro", { level: 2, ...options.intro }),
  selectRow("guide", { level: 2, ...options.guide }),
  selectRow("src", { expanded: false, ...options.src }),
  selectRow("main", { level: 2, hidden: true, ...options.main }),
  selectRow("notes", options.notes)
]

describe("poetry--core--tree selection", () => {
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

  async function mount(mode, rows) {
    el("host").innerHTML = selectingTree(mode, rows)
    await nextFrame()

    const changes = []

    el("tree").addEventListener("poetry:tree:selection-change", (event) => changes.push(event.detail))
    return changes
  }

  const click = (id, options = {}) =>
    el(id).dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, ...options }))

  const key = (id, name, options = {}) => {
    const event = new KeyboardEvent("keydown", { key: name, bubbles: true, cancelable: true, ...options })

    el(id).dispatchEvent(event)
    return event
  }

  // The values of the rows that say they are selected, top to bottom.
  const selectedRows = () =>
    Array.from(document.querySelectorAll("[data-slot='tree-item'][data-selected]")).map((row) => row.id)

  // What the form would post.
  const posted = () => new FormData(el("form")).getAll("files[]")

  // Each row's run marks as "above", "below", "above below" or "".
  const marks = () => Object.fromEntries(
    Array.from(document.querySelectorAll("[data-slot='tree-item']")).map((row) => [
      row.id,
      ["above", "below"].filter((side) => row.hasAttribute(`data-selected-${side}`)).join(" ")
    ])
  )

  const polite = () => document.querySelector('[data-poetry-announce-region="polite"]')?.textContent ?? ""

  it("a press on a row selects it: the row mirrors its box, the form takes the value and one event carries the selection", async () => {
    const changes = await mount("multiple", leaves())
    const nativeChanges = []

    el("form").addEventListener("change", (event) => nativeChanges.push(event.target.id))

    click("b-label")

    expect(el("b-box").getAttribute("aria-checked")).toBe("true")
    expect([el("b").getAttribute("aria-selected"), el("b").hasAttribute("data-selected")]).toEqual(["true", true])
    expect(posted()).toEqual(["b"])
    expect(nativeChanges).toEqual(["b-box-input"])
    expect(changes).toEqual([{ values: ["b"], count: 1 }])
    expect([document.activeElement, el("b").getAttribute("tabindex")]).toEqual([el("b"), "0"])

    click("d")
    click("b")

    expect(selectedRows()).toEqual(["d"])
    expect(el("b").getAttribute("aria-selected")).toBe("false")
    expect(posted()).toEqual(["d"])
    expect(changes.at(-1)).toEqual({ values: ["d"], count: 1 })
  })

  it("a press on a parent row selects it and leaves it as open or closed as it was", async () => {
    const toggles = []

    await mount("multiple", folders())
    el("tree").addEventListener("poetry:tree:toggle", (event) => toggles.push(event.detail))

    click("docs-label")
    click("src")

    expect(selectedRows()).toEqual(["docs", "src"])
    expect([el("docs").getAttribute("aria-expanded"), el("src").getAttribute("aria-expanded")]).toEqual(["true", "false"])
    expect(toggles).toEqual([])
  })

  it("the chevron and the arrow keys still open and close, and select nothing", async () => {
    const changes = await mount("multiple", folders())

    click("src-chevron")

    expect([el("src").getAttribute("aria-expanded"), el("main").hidden]).toEqual(["true", false])

    el("docs").focus()
    key("docs", "ArrowLeft")

    expect([el("docs").getAttribute("aria-expanded"), el("intro").hidden]).toEqual(["false", true])
    expect([selectedRows(), changes]).toEqual([[], []])
  })

  it("a press on the box selects its row, and the row takes focus in its place", async () => {
    await mount("multiple", leaves())
    el("a").focus()

    const down = new MouseEvent("pointerdown", { bubbles: true, cancelable: true })

    el("c-box").dispatchEvent(down)

    expect(down.defaultPrevented).toBe(true)
    expect([document.activeElement, el("c").getAttribute("tabindex"), el("a").getAttribute("tabindex")])
      .toEqual([el("c"), "0", "-1"])

    el("c-box").click()
    el("c-box").click()
    el("c-box").click()

    expect(selectedRows()).toEqual(["c"])
  })

  it("single mode keeps one row: a second pick drops the first, and the picked row can be dropped", async () => {
    const changes = await mount("single", leaves({ b: { selected: true } }))

    expect(el("tree").hasAttribute("aria-multiselectable")).toBe(false)

    click("d")

    expect([selectedRows(), posted()]).toEqual([["d"], ["d"]])
    expect(el("b-box").getAttribute("aria-checked")).toBe("false")
    expect(changes).toEqual([{ values: ["d"], count: 1 }])

    click("d")

    expect([selectedRows(), posted()]).toEqual([[], []])
    expect(changes.at(-1)).toEqual({ values: [], count: 0 })
  })

  it("single mode ignores Shift and Ctrl + A", async () => {
    await mount("single", leaves())

    click("a")
    click("d", { shiftKey: true })

    expect(selectedRows()).toEqual(["d"])

    el("d").focus()
    key("d", "ArrowDown", { shiftKey: true })

    expect([document.activeElement, selectedRows()]).toEqual([el("e"), ["d"]])
    expect(key("e", "a", { ctrlKey: true }).defaultPrevented).toBe(false)
    expect(selectedRows()).toEqual(["d"])
  })

  it("Shift with a press selects the run from the anchor, and the next one from the same anchor replaces it", async () => {
    const changes = await mount("multiple", leaves())
    const nativeChanges = []

    el("form").addEventListener("change", (event) => nativeChanges.push(event.target.value))

    click("b")
    click("e", { shiftKey: true })

    expect(selectedRows()).toEqual(["b", "c", "d", "e"])
    expect(changes.at(-1)).toEqual({ values: ["b", "c", "d", "e"], count: 4 })

    nativeChanges.length = 0
    click("c", { shiftKey: true })

    expect(selectedRows()).toEqual(["b", "c"])
    // c is pressed off and put back; d and e are given up; b never changes.
    expect(nativeChanges).toEqual(["c", "d", "e", "c"])
    expect(changes.length).toBe(3)

    click("a", { shiftKey: true })

    expect(selectedRows()).toEqual(["a", "b"])
    expect(posted()).toEqual(["a", "b"])
  })

  it("a run keeps what was selected outside it, and the row pressed last without Shift is the anchor", async () => {
    await mount("multiple", leaves())

    click("a")
    click("d")
    click("e", { shiftKey: true })

    expect(selectedRows()).toEqual(["a", "d", "e"])

    click("d")
    click("c", { shiftKey: true })

    expect(selectedRows()).toEqual(["a", "c", "d", "e"])
  })

  it("Shift with a press on the box ranges as a press on the row does", async () => {
    await mount("multiple", leaves())

    click("a")
    el("c-box").dispatchEvent(new MouseEvent("pointerdown", { bubbles: true, cancelable: true, shiftKey: true }))
    el("c-box").click()

    expect(selectedRows()).toEqual(["a", "b", "c"])

    // Shift is remembered for that one change: the next is a plain one.
    application.getControllerForElementAndIdentifier(el("e-box"), CHECKED).check()

    expect(selectedRows()).toEqual(["a", "b", "c", "e"])
  })

  it("Shift with no anchor selects the row pressed, which becomes the anchor", async () => {
    await mount("multiple", leaves({ c: { selected: true } }))

    click("c", { shiftKey: true })

    expect(selectedRows()).toEqual(["c"])

    click("e", { shiftKey: true })

    expect(selectedRows()).toEqual(["c", "d", "e"])
  })

  it("a run passes over a disabled row and over the rows a closed parent hides", async () => {
    await mount("multiple", folders({ guide: { disabled: true } }))

    click("docs")
    click("notes", { shiftKey: true })

    expect(selectedRows()).toEqual(["docs", "intro", "src", "notes"])
    expect(el("guide").hasAttribute("aria-selected")).toBe(false)
  })

  it("an anchor a closed parent has since hidden is no anchor", async () => {
    await mount("multiple", folders())

    click("intro")
    el("docs").focus()
    key("docs", "ArrowLeft")
    click("notes", { shiftKey: true })

    expect(selectedRows()).toEqual(["intro", "notes"])

    click("src", { shiftKey: true })

    expect(selectedRows()).toEqual(["intro", "src", "notes"])
  })

  it("a new anchor forgets the row the last run reached", async () => {
    await mount("multiple", folders())

    click("intro")
    click("docs", { shiftKey: true })
    el("docs").focus()
    key("docs", "ArrowLeft")

    // The anchor, intro, is hidden now; docs, which the run reached, shows.
    el("src").focus()
    key("src", "ArrowDown", { shiftKey: true })

    expect(selectedRows()).toEqual(["docs", "intro", "src", "notes"])
  })

  it("Space selects the focused row and Shift + Space ranges to it", async () => {
    await mount("multiple", leaves())

    el("b").focus()

    const space = key("b", " ")

    expect([space.defaultPrevented, selectedRows()]).toEqual([true, ["b"]])

    el("d").focus()
    key("d", " ", { shiftKey: true })

    expect(selectedRows()).toEqual(["b", "c", "d"])

    key("d", " ")

    expect(selectedRows()).toEqual(["b", "c"])
  })

  it("Space while a search is under way is a character of the search", async () => {
    await mount("multiple", leaves())

    el("a").focus()
    key("a", "d")

    expect(document.activeElement).toBe(el("d"))

    key("d", " ")

    expect(selectedRows()).toEqual([])
  })

  it("Enter selects a row that is no link, parents included, and follows a link row's link", async () => {
    const followed = []

    await mount("multiple", [
      selectRow("docs", { expanded: true }), selectRow("guide", { level: 2, href: "#guide" }), selectRow("notes")
    ])
    el("tree").addEventListener("click", (event) => {
      if (event.target.closest("a")) followed.push(event.target.closest("a").getAttribute("href"))
      event.preventDefault()
    })

    el("docs").focus()

    const enter = key("docs", "Enter")

    expect([enter.defaultPrevented, selectedRows(), el("docs").getAttribute("aria-expanded")])
      .toEqual([true, ["docs"], "true"])

    el("guide").focus()
    key("guide", "Enter")

    expect([followed, selectedRows()]).toEqual([["#guide"], ["docs"]])

    key("guide", " ")
    click("guide-label")

    expect([followed, selectedRows()]).toEqual([["#guide", "#guide"], ["docs", "guide"]])
  })

  it("Shift with Down or Up moves focus and extends the selection, and gives rows back on the way home", async () => {
    const changes = await mount("multiple", leaves())

    click("b")
    key("b", "ArrowDown", { shiftKey: true })
    key("c", "ArrowDown", { shiftKey: true })

    expect([document.activeElement, selectedRows()]).toEqual([el("d"), ["b", "c", "d"]])
    expect(changes.at(-1)).toEqual({ values: ["b", "c", "d"], count: 3 })

    key("d", "ArrowUp", { shiftKey: true })

    expect([document.activeElement, selectedRows()]).toEqual([el("c"), ["b", "c"]])

    key("c", "ArrowUp", { shiftKey: true })
    key("b", "ArrowUp", { shiftKey: true })

    expect([document.activeElement, selectedRows()]).toEqual([el("a"), ["a", "b"]])
  })

  it("Shift with an arrow and no anchor starts the run at the row focus leaves", async () => {
    await mount("multiple", leaves())

    el("b").focus()
    key("b", "ArrowDown", { shiftKey: true })

    expect(selectedRows()).toEqual(["b", "c"])

    key("c", "ArrowDown")
    key("d", "ArrowDown", { shiftKey: true })

    expect(selectedRows()).toEqual(["b", "c", "d", "e"])
  })

  it("Shift with an arrow at the last row selects nothing more and sends no event", async () => {
    const changes = await mount("multiple", leaves())

    el("e").focus()
    key("e", "ArrowDown", { shiftKey: true })

    expect([selectedRows(), changes]).toEqual([[], []])
  })

  it("an arrow without Shift moves focus and leaves the selection alone", async () => {
    const changes = await mount("multiple", leaves({ b: { selected: true } }))

    el("b").focus()
    key("b", "ArrowDown")

    expect([document.activeElement, selectedRows(), changes]).toEqual([el("c"), ["b"], []])
  })

  it("Ctrl or Cmd + A selects every row that is not disabled, hidden ones included", async () => {
    const changes = await mount("multiple", folders({ guide: { disabled: true } }))

    el("docs").focus()

    const all = key("docs", "a", { ctrlKey: true })

    expect(all.defaultPrevented).toBe(true)
    expect(selectedRows()).toEqual(["docs", "intro", "src", "main", "notes"])
    expect(changes).toEqual([{ values: ["docs", "intro", "src", "main", "notes"], count: 5 }])
    expect(posted()).toEqual(["docs", "intro", "src", "main", "notes"])

    click("intro")

    expect(key("docs", "A", { metaKey: true }).defaultPrevented).toBe(true)
    expect(selectedRows()).toEqual(["docs", "intro", "src", "main", "notes"])
  })

  it("selecting every row forgets the anchor and the run made from it", async () => {
    await mount("multiple", leaves())

    click("b")
    click("d", { shiftKey: true })
    key("d", "a", { ctrlKey: true })
    click("a", { shiftKey: true })

    // From the old anchor the run b to d would have been given up.
    expect(selectedRows()).toEqual(["a", "b", "c", "d", "e"])
  })

  it("the letter alone, or with Alt, is a search and selects nothing", async () => {
    await mount("multiple", leaves())

    el("c").focus()
    key("c", "a")

    expect([document.activeElement, selectedRows()]).toEqual([el("a"), []])
    expect(key("a", "a", { ctrlKey: true, altKey: true }).defaultPrevented).toBe(false)
    expect(selectedRows()).toEqual([])
  })

  it("a disabled row cannot be toggled, and one rendered selected stays selected and posts nothing", async () => {
    const changes = await mount("multiple", leaves({ b: { selected: true, disabled: true }, c: { disabled: true } }))

    click("b-label")
    click("c-label")
    el("c").focus()

    const space = key("c", " ")

    key("c", "Enter")

    expect([space.defaultPrevented, selectedRows(), changes]).toEqual([true, ["b"], []])

    key("c", "a", { metaKey: true })

    expect(selectedRows()).toEqual(["a", "b", "d", "e"])
    expect(posted()).toEqual(["a", "d", "e"])
    expect([el("b").getAttribute("aria-selected"), el("c").hasAttribute("aria-selected")]).toEqual(["true", false])
    expect(changes.at(-1)).toEqual({ values: ["a", "b", "d", "e"], count: 4 })
  })

  it("a selected row is marked when the row showing above or below it is selected too", async () => {
    await mount("multiple", folders({ docs: { selected: true }, src: { selected: true }, main: { selected: true } }))

    // intro and guide show between docs and src: no run yet.
    expect(marks()).toEqual({ docs: "", intro: "", guide: "", src: "", main: "", notes: "" })

    click("notes")

    expect(marks()).toEqual({ docs: "", intro: "", guide: "", src: "below", main: "", notes: "above" })

    // Closing docs hides the two rows between it and src.
    el("docs").focus()
    key("docs", "ArrowLeft")

    expect(marks()).toEqual({ docs: "below", intro: "", guide: "", src: "above below", main: "", notes: "above" })

    // Opening src shows main, itself selected, between src and notes.
    click("src-chevron")

    expect(marks()).toEqual({ docs: "below", intro: "", guide: "", src: "above below", main: "above below", notes: "above" })

    click("main")

    expect(marks()).toEqual({ docs: "below", intro: "", guide: "", src: "above", main: "", notes: "" })
  })

  it("anything showing between two selected rows that is no row ends the run", async () => {
    await mount("multiple", leaves({ a: { selected: true }, b: { selected: true }, c: { selected: true } }))

    el("b").insertAdjacentHTML("afterend", `<div id="heading" data-slot="tree-section">More</div>`)
    click("e")

    expect(marks()).toEqual({ a: "below", b: "above", c: "", d: "", e: "" })

    el("heading").hidden = true
    click("e")

    expect(marks()).toEqual({ a: "below", b: "above below", c: "above", d: "", e: "" })
  })

  it("after a morph the rows are read again from the boxes, once for the whole burst", async () => {
    const changes = await mount("multiple", leaves({ a: { selected: true }, b: { selected: true } }))

    click("c")

    // A morph put back what the server rendered on the rows it kept.
    for (const id of ["a", "b", "c"]) {
      el(id).removeAttribute("data-selected-above")
      el(id).removeAttribute("data-selected-below")
    }
    el("c").removeAttribute("data-selected")
    el("c").setAttribute("aria-selected", "false")

    let mutations = 0
    const observer = new MutationObserver((records) => { mutations += records.length })
    const queued = vi.spyOn(globalThis, "queueMicrotask")

    observer.observe(el("tree"), { attributes: true, subtree: true })
    for (const id of ["a", "b", "c", "tree"]) {
      el(id).dispatchEvent(new CustomEvent("turbo:morph-element", { bubbles: true }))
    }

    expect([marks().b, queued.mock.calls.length]).toEqual(["", 1])
    queued.mockRestore()

    await nextFrame()
    observer.disconnect()

    expect(marks()).toEqual({ a: "below", b: "above below", c: "above", d: "", e: "" })
    expect([el("c").getAttribute("aria-selected"), selectedRows()]).toEqual(["true", ["a", "b", "c"]])
    // data-selected and aria-selected on c, two marks on b, one on a and on c.
    expect(mutations).toBe(6)
    expect(changes.length).toBe(1)

    // The next morph is answered too.
    el("b").removeAttribute("data-selected-above")
    el("b").dispatchEvent(new CustomEvent("turbo:morph-element", { bubbles: true }))
    await nextFrame()

    expect(marks().b).toBe("above below")
  })

  it("the count is announced in a tree that takes several rows, in the server's words", async () => {
    await mount("multiple", leaves())
    el("tree").setAttribute(`data-${IDENTIFIER}-selected-label-value`, "%{count} chosen")

    click("a")
    click("c")

    await vi.waitFor(() => expect(polite()).toContain("2 chosen"), { timeout: 2000 })
  })

  it("a tree that takes one row announces no count", async () => {
    // The region speaks for a tree that takes several rows...
    await mount("multiple", leaves())
    click("a")
    await vi.waitFor(() => expect(polite()).toContain("1 selected"), { timeout: 2000 })

    // ...and stays as it was for one that takes one.
    el("host").innerHTML = selectingTree("single", leaves())
    await nextFrame()
    el("tree").setAttribute(`data-${IDENTIFIER}-selected-label-value`, "%{count} picked")
    click("b")

    expect(selectedRows()).toEqual(["b"])
    await new Promise((resolve) => setTimeout(resolve, 400))
    expect(polite()).not.toContain("picked")
  })

  it("a change the host makes through a box is mirrored, sends the event and leaves focus where it was", async () => {
    const changes = await mount("multiple", leaves())

    el("a").focus()
    application.getControllerForElementAndIdentifier(el("d-box"), CHECKED).check()

    expect([selectedRows(), changes, document.activeElement]).toEqual([["d"], [{ values: ["d"], count: 1 }], el("a")])
  })

  it("only a row's own box selects: another checkbox in a row is left to itself", async () => {
    const changes = await mount("multiple", leaves())

    el("b").querySelector("[role='gridcell']").insertAdjacentHTML("beforeend", `
      <button type="button" role="checkbox" id="star" aria-checked="false" data-unchecked data-component="checkbox"
              data-slot="checkbox" data-controller="${CHECKED}" data-action="click->${CHECKED}#toggle"></button>`)
    await nextFrame()

    el("star").click()

    expect([el("star").getAttribute("aria-checked"), selectedRows(), changes]).toEqual(["true", [], []])
  })

  it("a box whose controller has not connected keeps its state", async () => {
    await mount("multiple", leaves())

    el("c-box").removeAttribute("data-controller")
    await nextFrame()

    el("a").focus()
    key("a", "a", { ctrlKey: true })

    expect(selectedRows()).toEqual(["a", "b", "d", "e"])
  })

  it("a tree with no selection mode selects nothing and marks nothing", async () => {
    const changes = await mount(null, folders({ docs: { selected: true }, intro: { selected: true } }))

    expect(marks()).toEqual({ docs: "", intro: "", guide: "", src: "", main: "", notes: "" })

    click("notes")
    el("notes").focus()

    const space = key("notes", " ")
    const all = key("notes", "a", { ctrlKey: true })

    key("notes", "Enter")
    click("src")

    expect([space.defaultPrevented, all.defaultPrevented, changes]).toEqual([false, false, []])
    expect([selectedRows(), el("src").getAttribute("aria-expanded")]).toEqual([["docs", "intro"], "true"])
  })
})

// Groups: a tree may hold its rows in groups, each a role=rowgroup wrapper
// around a heading row and the group's rows, with rows outside any group
// beside them. The controller reads rows wherever they sit under the
// root, so the tree stays one tab stop and every key crosses from one
// group into the next; a heading row is no row of the tree's: it takes no
// focus, no key and no press. A selected run's marks stop at a group's
// edge, where the corners of two rows no longer meet.

// One group: its heading row, then its rows.
const group = (id, rows) => `
  <div id="${id}" role="rowgroup" data-slot="tree-group" aria-labelledby="${id}-heading">
    <div id="${id}-heading-row" role="row" data-slot="tree-group-heading">
      <span role="rowheader" id="${id}-heading">${id}</span>
    </div>
    ${rows.join("\n")}
  </div>`

// favourites: inbox, drafts (closed) > old; folders: work (open) > reports,
// travel; then trash, outside any group.
const grouped = (options = {}) => [
  group("favourites", [
    selectRow("inbox", options.inbox),
    selectRow("drafts", { expanded: false, ...options.drafts }),
    selectRow("old", { level: 2, hidden: true, ...options.old })
  ]),
  group("folders", [
    selectRow("work", { expanded: true, ...options.work }),
    selectRow("reports", { level: 2, ...options.reports }),
    selectRow("travel", options.travel)
  ]),
  selectRow("trash", options.trash)
]

describe("poetry--core--tree groups", () => {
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

  async function mount(mode, options = {}) {
    el("host").innerHTML = selectingTree(mode, grouped(options))
    await nextFrame()

    const events = []

    for (const name of ["toggle", "selection-change"]) {
      el("tree").addEventListener(`poetry:tree:${name}`, (event) => events.push([name, event.detail]))
    }
    return events
  }

  const click = (id, options = {}) =>
    el(id).dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, ...options }))

  const key = (id, name, options = {}) => {
    const event = new KeyboardEvent("keydown", { key: name, bubbles: true, cancelable: true, ...options })

    el(id).dispatchEvent(event)
    return event
  }

  const rows = () => Array.from(document.querySelectorAll("[data-slot='tree-item']"))

  const showing = () => rows().filter((row) => !row.hidden).map((row) => row.id)

  const stops = () => Array.from(document.querySelectorAll("#tree [tabindex='0']")).map((node) => node.id)

  const selectedRows = () => rows().filter((row) => row.hasAttribute("data-selected")).map((row) => row.id)

  const marks = () => Object.fromEntries(rows().map((row) => [
    row.id,
    ["above", "below"].filter((side) => row.hasAttribute(`data-selected-${side}`)).join(" ")
  ]))

  it("the whole tree is one tab stop, on a row, however many groups hold its rows", async () => {
    await mount(null)

    expect(stops()).toEqual(["inbox"])

    el("inbox").focus()
    key("inbox", "End")

    expect(stops()).toEqual(["trash"])
    expect(el("folders-heading-row").hasAttribute("tabindex")).toBe(false)
  })

  it("Down and Up cross from one group into the next, past the heading row and the rows a closed parent hides", async () => {
    await mount(null)

    el("drafts").focus()
    key("drafts", "ArrowDown")
    expect(document.activeElement).toBe(el("work"))

    key("work", "ArrowUp")
    expect(document.activeElement).toBe(el("drafts"))

    el("travel").focus()
    key("travel", "ArrowDown")
    expect(document.activeElement).toBe(el("trash"))

    key("trash", "ArrowUp")
    expect(document.activeElement).toBe(el("travel"))
    expect(raised).toEqual([])
  })

  it("Home and End reach the tree's two ends from inside any group", async () => {
    await mount(null)

    el("reports").focus()
    key("reports", "Home")
    expect(document.activeElement).toBe(el("inbox"))

    el("reports").focus()
    key("reports", "End")
    expect(document.activeElement).toBe(el("trash"))
  })

  it("typing finds a row in another group", async () => {
    await mount(null)

    el("inbox").focus()
    key("inbox", "w")
    expect(document.activeElement).toBe(el("work"))
  })

  it("a closed parent hides its own rows and none of the group after it", async () => {
    await mount(null)

    expect(showing()).toEqual(["inbox", "drafts", "work", "reports", "travel", "trash"])

    el("work").focus()
    key("work", "ArrowLeft")
    expect(showing()).toEqual(["inbox", "drafts", "work", "travel", "trash"])

    el("drafts").focus()
    key("drafts", "ArrowRight")
    expect(showing()).toEqual(["inbox", "drafts", "old", "work", "travel", "trash"])
  })

  it("the key that walks to a parent stays inside the group: a group's top row has no parent", async () => {
    await mount(null)

    el("reports").focus()
    key("reports", "ArrowLeft")
    expect(document.activeElement).toBe(el("work"))

    key("work", "ArrowLeft") // closes work
    key("work", "ArrowLeft") // closed, and no row above it is its parent
    expect(document.activeElement).toBe(el("work"))

    el("travel").focus()
    key("travel", "ArrowLeft")
    expect(document.activeElement).toBe(el("travel"))
  })

  it("a heading row takes no press and no key, in a tree that selects and in one that does not", async () => {
    for (const mode of [null, "multiple"]) {
      const events = await mount(mode)

      el("drafts").focus()
      click("favourites-heading-row")
      click("folders-heading")

      const pressed = ["ArrowDown", "Enter", " ", "Home"].map((name) => key("folders-heading-row", name).defaultPrevented)

      expect(pressed).toEqual([false, false, false, false])
      expect([events, raised, selectedRows(), stops()]).toEqual([[], [], [], ["inbox"]])
      expect(document.activeElement).toBe(el("drafts"))
    }
  })

  it("a Shift run crosses a heading row: the rows showing on both sides are selected, and the marks stop at each group's edge", async () => {
    const events = await mount("multiple")

    click("drafts")
    click("reports", { shiftKey: true })

    expect(selectedRows()).toEqual(["drafts", "work", "reports"])
    expect(marks()).toEqual({ inbox: "", drafts: "", old: "", work: "below", reports: "above", travel: "", trash: "" })

    key("reports", "ArrowDown", { shiftKey: true })
    key("travel", "ArrowDown", { shiftKey: true })

    expect(document.activeElement).toBe(el("trash"))
    expect(selectedRows()).toEqual(["drafts", "work", "reports", "travel", "trash"])
    expect(marks()).toEqual({
      inbox: "", drafts: "", old: "", work: "below", reports: "above below", travel: "above", trash: ""
    })
    expect(events.at(-1)).toEqual(["selection-change", { values: ["drafts", "work", "reports", "travel", "trash"], count: 5 }])

    // The run gives rows back on the way home, across the heading row too.
    key("trash", "ArrowUp", { shiftKey: true })
    key("travel", "ArrowUp", { shiftKey: true })
    key("reports", "ArrowUp", { shiftKey: true })
    key("work", "ArrowUp", { shiftKey: true })

    expect(selectedRows()).toEqual(["drafts"])
    expect(raised).toEqual([])
  })

  it("two selected rows on either side of a heading row are no run, as the server renders them", async () => {
    await mount("multiple", { inbox: { selected: true }, drafts: { selected: true }, work: { selected: true }, travel: { selected: true }, trash: { selected: true } })

    click("reports")

    expect(marks()).toEqual({
      inbox: "below", drafts: "above", old: "", work: "below", reports: "above below", travel: "above", trash: ""
    })
  })

  it("Ctrl + A selects the rows of every group, and a tree that takes one row keeps one across groups", async () => {
    await mount("multiple")

    el("inbox").focus()
    key("inbox", "a", { ctrlKey: true })
    expect(selectedRows()).toEqual(["inbox", "drafts", "old", "work", "reports", "travel", "trash"])

    await mount("single")

    click("inbox")
    click("travel")
    expect(selectedRows()).toEqual(["travel"])
    expect(new FormData(el("form")).getAll("files[]")).toEqual(["travel"])
  })
})

// A disabled row is no stop: the arrow keys, Home, End and typing pass
// over it, the walk to a parent goes past a disabled one, and the tab
// stop never rests on one while another row can take it.

const plainRow = (id, { level = 1, disabled = false, expanded = null, tabindex = "-1" } = {}) => `
  <div id="${id}" role="row" data-slot="tree-item" data-value="${id}" aria-level="${level}" tabindex="${tabindex}"
       ${disabled ? 'data-disabled="" aria-disabled="true"' : ""}
       ${expanded === null ? "" : `aria-expanded="${expanded}" ${expanded ? 'data-expanded=""' : ""}`}>
    <span role="gridcell"><span data-slot="tree-item-label">${id}</span></span>
  </div>`

const plainTree = (rows) => `
  <div id="tree" role="treegrid" aria-label="Files" data-slot="tree" data-controller="${IDENTIFIER}"
       data-action="keydown->${IDENTIFIER}#keydown click->${IDENTIFIER}#press">${rows.join("")}</div>`

describe("poetry--core--tree disabled rows", () => {
  let application
  let errors

  beforeEach(async () => {
    document.body.innerHTML = `<div id="host"></div>`
    application = Application.start()
    registerPoetryControllers(application)
    errors = []
    application.handleError = (error) => errors.push(error)
    await nextFrame()
    return async () => {
      el("host")?.replaceChildren()
      await nextFrame()
      application.stop()
    }
  })

  async function mount(html) {
    el("host").innerHTML = html
    await nextFrame()
  }

  const key = (id, name, options = {}) => {
    const event = new KeyboardEvent("keydown", { key: name, bubbles: true, cancelable: true, ...options })

    el(id).dispatchEvent(event)
    return event
  }

  const stops = () =>
    Array.from(document.querySelectorAll("[data-slot='tree-item']"))
      .filter((row) => row.getAttribute("tabindex") === "0").map((row) => row.id)

  it("Down and Up pass over a disabled row, and over two in a row", async () => {
    await mount(plainTree([
      plainRow("a", { tabindex: "0" }), plainRow("b", { disabled: true }), plainRow("c", { disabled: true }),
      plainRow("d")
    ]))

    el("a").focus()
    key("a", "ArrowDown")
    expect(document.activeElement).toBe(el("d"))
    expect(stops()).toEqual(["d"])

    key("d", "ArrowUp")
    expect(document.activeElement).toBe(el("a"))
    expect(errors).toEqual([])
  })

  it("Down at the last row that is not disabled, and Up at the first, stay where they are", async () => {
    await mount(plainTree([
      plainRow("x", { disabled: true }), plainRow("a", { tabindex: "0" }), plainRow("b"),
      plainRow("y", { disabled: true })
    ]))

    el("b").focus()
    key("b", "ArrowDown")
    expect(document.activeElement).toBe(el("b"))

    el("a").focus()
    key("a", "ArrowUp")
    expect(document.activeElement).toBe(el("a"))
    expect(errors).toEqual([])
  })

  it("Home and End land on the first and the last row that is not disabled", async () => {
    await mount(plainTree([
      plainRow("x", { disabled: true }), plainRow("a", { tabindex: "0" }), plainRow("b"), plainRow("c"),
      plainRow("y", { disabled: true })
    ]))

    el("b").focus()
    key("b", "End")
    expect(document.activeElement).toBe(el("c"))

    key("c", "Home")
    expect(document.activeElement).toBe(el("a"))
  })

  it("typing passes over a disabled row whose label matches", async () => {
    await mount(plainTree([
      plainRow("a", { tabindex: "0" }), plainRow("sx", { disabled: true }), plainRow("sy")
    ]))

    el("a").focus()
    key("a", "s")
    expect(document.activeElement).toBe(el("sy"))
  })

  it("the key that walks to a parent goes past a disabled one to the nearest row above that is not", async () => {
    await mount(plainTree([
      plainRow("top", { expanded: true, tabindex: "0" }),
      plainRow("mid", { level: 2, expanded: true, disabled: true }),
      plainRow("leaf", { level: 3 })
    ]))

    el("leaf").focus()
    const left = key("leaf", "ArrowLeft")

    expect(document.activeElement).toBe(el("top"))
    expect(left.defaultPrevented).toBe(true)
    expect(el("mid").getAttribute("aria-expanded"), "the disabled parent is left open").toBe("true")
  })

  it("under a disabled top row that key stays where it is", async () => {
    await mount(plainTree([
      plainRow("lone", { expanded: true, disabled: true }), plainRow("kid", { level: 2, tabindex: "0" })
    ]))

    el("kid").focus()
    const left = key("kid", "ArrowLeft")

    expect(document.activeElement).toBe(el("kid"))
    expect(left.defaultPrevented).toBe(false)
    expect(errors).toEqual([])
  })

  it("moves the tab stop off a disabled row to the first row that is not, as it connects", async () => {
    await mount(plainTree([
      plainRow("x", { disabled: true, tabindex: "0" }), plainRow("a"), plainRow("b")
    ]))

    expect(stops()).toEqual(["a"])
  })

  it("gives a tree with no tab stop one on its first row that is not disabled", async () => {
    await mount(plainTree([plainRow("x", { disabled: true }), plainRow("a"), plainRow("b")]))

    expect(stops()).toEqual(["a"])
  })

  it("leaves the tab stop on the row that has it when that row is not disabled", async () => {
    await mount(plainTree([plainRow("a"), plainRow("b", { tabindex: "0" }), plainRow("x", { disabled: true })]))

    expect(stops()).toEqual(["b"])
  })

  it("keeps a tab stop on a tree whose rows are all disabled: the row that has it, or the first", async () => {
    await mount(plainTree([plainRow("x", { disabled: true }), plainRow("y", { disabled: true, tabindex: "0" })]))
    expect(stops()).toEqual(["y"])

    await mount(plainTree([plainRow("x", { disabled: true }), plainRow("y", { disabled: true })]))
    expect(stops()).toEqual(["x"])
  })

  it("moves the tab stop to a row that is not disabled when a close hides the row that had it", async () => {
    await mount(plainTree([
      plainRow("x", { disabled: true }), plainRow("folder", { expanded: true }),
      plainRow("inside", { level: 2, tabindex: "0" }), plainRow("after")
    ]))

    el("folder").dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))

    expect(el("inside").hidden).toBe(true)
    expect(stops()).toEqual(["folder"])
  })

  it("Shift with Down in a tree that takes several rows reaches the row beyond a disabled one, which stays as it was", async () => {
    el("host").innerHTML = selectingTree("multiple", leaves({ c: { disabled: true } }))
    await nextFrame()

    el("b").dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))
    key("b", "ArrowDown", { shiftKey: true })

    expect(document.activeElement).toBe(el("d"))
    expect(Array.from(document.querySelectorAll("[data-slot='tree-item'][data-selected]")).map((row) => row.id))
      .toEqual(["b", "d"])
    expect(el("c").hasAttribute("aria-selected")).toBe(false)
    expect(errors).toEqual([])
  })
})
