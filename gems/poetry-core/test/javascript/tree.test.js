import { beforeEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { hasScope } from "@poetry/controllers/helpers/scope"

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

  it("ArrowRight on an open parent goes to its first child, one level at a time, and folds nothing", async () => {
    await mount()

    el("docs").focus()
    expect(press(el("docs"), "ArrowRight"), "the key is taken").toBe(false)
    expect(document.activeElement).toBe(el("guides"))

    press(el("guides"), "ArrowRight")
    expect(document.activeElement).toBe(el("intro"))

    expect(press(el("intro"), "ArrowRight"), "a leaf leaves the key alone").toBe(true)
    expect(document.activeElement).toBe(el("intro"))
    expect(el("docs").getAttribute("aria-expanded")).toBe("true")
    expect(el("guides").getAttribute("aria-expanded")).toBe("true")
    expect(el("intro").getAttribute("tabindex")).toBe("0")
  })

  it("on a closed parent it opens first and goes in with the next press", async () => {
    await mount({ docsExpanded: "false" })

    el("docs").focus()
    press(el("docs"), "ArrowRight")
    expect(document.activeElement).toBe(el("docs"))

    press(el("docs"), "ArrowRight")
    expect(document.activeElement).toBe(el("guides"))
  })

  it("where text runs right to left ArrowLeft goes in, and ArrowRight folds", async () => {
    await mount()
    el("tree").setAttribute("dir", "rtl")

    el("docs").focus()
    press(el("docs"), "ArrowLeft")
    expect(document.activeElement).toBe(el("guides"))
    expect(el("docs").getAttribute("aria-expanded")).toBe("true")

    press(el("guides"), "ArrowRight")
    expect(document.activeElement).toBe(el("guides"))
    expect(el("guides").getAttribute("aria-expanded")).toBe("false")
  })

  it("goes past a disabled first child to the next of the same parent, and nowhere when each is disabled", async () => {
    await mount()

    el("intro").setAttribute("data-disabled", "")
    el("guides").focus()
    press(el("guides"), "ArrowRight")
    expect(document.activeElement).toBe(el("advanced"))

    // docs holds guides alone; the rows inside guides are not its children.
    el("guides").setAttribute("data-disabled", "")
    el("docs").focus()
    expect(press(el("docs"), "ArrowRight"), "nothing to go to leaves the key alone").toBe(true)
    expect(document.activeElement).toBe(el("docs"))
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

  it("leaves an arrow alone with Alt, Ctrl or Meta held: no focus moves, nothing opens or closes, and the browser keeps the key", async () => {
    await mount({ guidesExpanded: "false" })
    const chord = (id, key, held) => {
      const event = new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true, ...held })
      el(id).dispatchEvent(event)
      return event
    }
    const state = () => [document.activeElement?.id, el("docs").getAttribute("aria-expanded"), el("guides").getAttribute("aria-expanded")]
    // What each arrow does alone, from the row named: the page before it and after it.
    const arrows = [
      ["docs", "ArrowDown", ["guides", "true", "false"]],
      ["guides", "ArrowUp", ["docs", "true", "false"]],
      ["guides", "ArrowLeft", ["docs", "true", "false"]],
      ["guides", "ArrowRight", ["guides", "true", "true"]],
      ["docs", "ArrowLeft", ["docs", "false", "true"]]
    ]
    const chords = [
      { altKey: true }, { ctrlKey: true }, { metaKey: true }, { altKey: true, shiftKey: true },
      { ctrlKey: true, shiftKey: true }, { metaKey: true, shiftKey: true }, { altKey: true, ctrlKey: true }
    ]

    for (const held of chords) {
      for (const [id, key] of arrows) {
        el(id).focus()
        const event = chord(id, key, held)
        expect(event.defaultPrevented, `${key} with ${Object.keys(held)}`).toBe(false)
        expect(state(), `${key} with ${Object.keys(held)}`).toEqual([id, "true", "false"])
      }
    }

    for (const [id, key, after] of arrows) {
      el(id).focus()
      const event = chord(id, key, {})
      expect(event.defaultPrevented, `${key} alone`).toBe(true)
      expect(state(), `${key} alone`).toEqual(after)
    }
  })

  it("Home and End go to the first and the last row with a modifier held, as they do alone", async () => {
    await mount()

    el("src").focus()
    for (const held of [{ ctrlKey: true }, { altKey: true }, { metaKey: true }]) {
      el("src").dispatchEvent(new KeyboardEvent("keydown", { key: "Home", bubbles: true, cancelable: true, ...held }))
      expect(document.activeElement, `Home with ${Object.keys(held)}`).toBe(el("docs"))
      el("docs").dispatchEvent(new KeyboardEvent("keydown", { key: "End", bubbles: true, cancelable: true, ...held }))
      expect(document.activeElement, `End with ${Object.keys(held)}`).toBe(el("readme"))
      el("src").focus()
    }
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

  // What a morph does to one row it keeps: says it has reached it, asks
  // about each attribute that differs, and syncs those no one kept.
  const morphRow = (row, change) => {
    const rendered = row.cloneNode(true)
    change(rendered)
    row.dispatchEvent(new CustomEvent("turbo:before-morph-element", {
      bubbles: true, cancelable: true, detail: { currentElement: row, newElement: rendered }
    }))
    for (const name of ["aria-expanded", "data-expanded"]) {
      if (row.getAttribute(name) === rendered.getAttribute(name)) continue

      const event = new CustomEvent("turbo:before-morph-attribute", {
        bubbles: true, cancelable: true, detail: { attributeName: name }
      })
      row.dispatchEvent(event)
      if (event.defaultPrevented) continue
      if (rendered.hasAttribute(name)) row.setAttribute(name, rendered.getAttribute(name))
      else row.removeAttribute(name)
    }
  }
  const leaf = (row) => {
    row.removeAttribute("aria-expanded")
    row.removeAttribute("data-expanded")
  }
  const folder = (row) => {
    row.setAttribute("aria-expanded", "true")
    row.setAttribute("data-expanded", "")
  }

  it.each([
    ["closed", ["ArrowLeft"]],
    ["closed and opened again", ["ArrowLeft", "ArrowRight"]]
  ])("a parent a person %s is a leaf once the server renders it with nothing under it", async (_which, keys) => {
    await mount()
    el("guides").focus()
    for (const key of keys) press(el("guides"), key)
    await nextFrame()

    morphRow(el("guides"), leaf)
    await nextFrame()

    expect(el("guides").hasAttribute("aria-expanded")).toBe(false)
    expect(el("guides").hasAttribute("data-expanded")).toBe(false)

    // A row under it again: a parent as the server renders it.
    morphRow(el("guides"), folder)
    await nextFrame()

    expect(el("guides").getAttribute("aria-expanded")).toBe("true")
  })

  it("a parent a person closed stays closed through a morph that leaves rows under it", async () => {
    await mount()
    el("guides").focus()
    press(el("guides"), "ArrowLeft")
    await nextFrame()

    morphRow(el("guides"), folder)
    await nextFrame()

    expect(el("guides").getAttribute("aria-expanded")).toBe("false")
  })

  it("after a morph a folder is drawn as it says it is: its open mark and its chevron's word follow aria-expanded", async () => {
    await mount()
    const chevron = `<button data-slot="tree-item-toggle" aria-label="Collapse"
                             data-expand-label="Expand" data-collapse-label="Collapse"></button>`
    for (const id of ["docs", "guides"]) el(id).firstElementChild.innerHTML = chevron
    el("guides").focus()
    press(el("guides"), "ArrowLeft")
    await nextFrame()

    morphRow(el("guides"), folder)
    el("guides").querySelector("button").setAttribute("aria-label", "Collapse")
    expect(el("guides").hasAttribute("data-expanded"), "the morph put the mark back").toBe(true)
    el("guides").dispatchEvent(new CustomEvent("turbo:morph-element", { bubbles: true }))
    await nextFrame()

    const drawn = (id) => [el(id).getAttribute("aria-expanded"), el(id).hasAttribute("data-expanded"),
      el(id).querySelector("button").getAttribute("aria-label")]
    expect(drawn("guides")).toEqual(["false", false, "Expand"])
    expect(drawn("docs")).toEqual(["true", true, "Collapse"])
    expect(el("intro").hasAttribute("data-expanded"), "a leaf has no such mark").toBe(false)
  })

  it("after a morph the rows the server added show as the folder above them says, and one row takes Tab", async () => {
    await mount()
    el("guides").focus()
    press(el("guides"), "ArrowLeft")
    await nextFrame()

    // The server's page: guides open with a third row under it, src the
    // current row, and the row that had the tab stop as it was rendered.
    el("advanced").insertAdjacentHTML("afterend", `<div id="third" role="row" data-slot="tree-item" aria-level="3"
      tabindex="-1" data-value="third"></div>`)
    el("src").setAttribute("tabindex", "0")
    morphRow(el("guides"), folder)
    for (const id of ["guides", "src", "tree"]) el(id).dispatchEvent(new CustomEvent("turbo:morph-element", { bubbles: true }))
    await nextFrame()

    const rows = Array.from(document.querySelectorAll("[data-slot='tree-item']"))
    expect(rows.filter((row) => row.hidden).map((row) => row.id)).toEqual(["intro", "advanced", "third"])
    expect(rows.filter((row) => row.tabIndex === 0)).toHaveLength(1)
  })

  it("a morph that changed nothing writes nothing", async () => {
    await mount({ guidesExpanded: "false" })
    const observer = new MutationObserver(() => {})
    observer.observe(el("tree"), { attributes: true, subtree: true })
    el("tree").dispatchEvent(new CustomEvent("turbo:morph-element", { bubbles: true }))
    await Promise.resolve()

    expect(observer.takeRecords()).toEqual([])
    observer.disconnect()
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

  it("Shift with Down or Up and Alt, Ctrl or Meta held too is no run: focus and the selection stay", async () => {
    await mount("multiple", leaves())

    click("b")
    for (const held of [{ altKey: true }, { ctrlKey: true }, { metaKey: true }]) {
      const down = key("b", "ArrowDown", { shiftKey: true, ...held })
      const up = key("b", "ArrowUp", { shiftKey: true, ...held })

      expect([down.defaultPrevented, up.defaultPrevented], Object.keys(held).join()).toEqual([false, false])
      expect([document.activeElement, selectedRows()], Object.keys(held).join()).toEqual([el("b"), ["b"]])
    }

    key("b", "ArrowDown", { shiftKey: true })
    expect([document.activeElement, selectedRows()], "Shift alone still extends").toEqual([el("c"), ["b", "c"]])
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

// What a morph does, by the ids of the elements it keeps: says it has
// reached each, asks about every attribute that differs, syncs those no
// one kept and the state of a box, goes on to the children, and says it
// has passed. An element with no id, or a new one, is the server's.
const morph = (live, rendered) => {
  const ask = (name, detail) => live.dispatchEvent(new CustomEvent(name, { bubbles: true, cancelable: true, detail }))

  ask("turbo:before-morph-element", { currentElement: live, newElement: rendered })
  for (const name of new Set([...rendered.getAttributeNames(), ...live.getAttributeNames()])) {
    if (live.getAttribute(name) === rendered.getAttribute(name)) continue
    if (!ask("turbo:before-morph-attribute", { attributeName: name })) continue
    if (rendered.hasAttribute(name)) live.setAttribute(name, rendered.getAttribute(name))
    else live.removeAttribute(name)
  }
  if (live.checked !== rendered.checked && ask("turbo:before-morph-attribute", { attributeName: "checked" })) {
    live.checked = rendered.checked
  }
  const children = [...rendered.childNodes].map((child) => {
    const kept = child.id && [...live.children].find((each) => each.id === child.id)
    if (kept) morph(kept, child)
    return kept || child.cloneNode(true)
  })
  if (children.length) live.replaceChildren(...children)
  ask("turbo:morph-element", { currentElement: live, newElement: rendered })
}

// A tree as the component renders one that is not reorderable: a row's
// id is its place in the tree, and its value names it. Each row is
// [value, level, options]; rows under a closed one are hidden.
const placedTree = (rows) => {
  let closed = Infinity
  const row = ([value, level = 1, { expanded = null, disabled = false, tabindex = -1 } = {}], index) => {
    const hidden = level > closed
    if (!hidden) closed = expanded === false ? level : Infinity

    return `
      <div id="row-${index}" role="row" data-slot="tree-item" data-value="${value}" aria-level="${level}"
           tabindex="${tabindex}" ${hidden ? "hidden" : ""} ${disabled ? 'data-disabled="" aria-disabled="true"' : ""}
           ${expanded === null ? "" : `aria-expanded="${expanded}"`} ${expanded ? 'data-expanded=""' : ""}>${value}</div>`
  }

  return `
    <div id="tree" role="treegrid" aria-label="Files" data-controller="${IDENTIFIER}"
         data-action="keydown->${IDENTIFIER}#keydown click->${IDENTIFIER}#press">${rows.map(row).join("")}</div>`
}

describe("poetry--core--tree after a morph", () => {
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

  const mount = async (rows) => {
    el("host").innerHTML = placedTree(rows)
    await nextFrame()
  }

  const serverRenders = async (rows) => {
    const page = document.createElement("div")
    page.innerHTML = placedTree(rows)
    morph(el("tree"), page.firstElementChild)
    await nextFrame()
  }

  const rowsNow = () => [...document.querySelectorAll("[data-slot='tree-item']")]
  const row = (value, nth = 0) => rowsNow().filter((each) => each.dataset.value === value)[nth]
  const showing = () => rowsNow().filter((each) => !each.hidden).map((each) => each.dataset.value)
  // The folders, each with whether it says it is open.
  const folders = () => rowsNow().filter((each) => each.hasAttribute("aria-expanded"))
    .map((each) => [each.dataset.value, each.getAttribute("aria-expanded")])
  const press = async (element) => {
    element.click()
    await nextFrame()
  }

  const open = { expanded: true }
  const shut = { expanded: false }
  const files = [["docs", 1, open], ["report", 2], ["photos", 1, open], ["beach", 2], ["old", 1, shut], ["2024", 2]]

  it("a folder a person closed or opened stays so when a row the server adds above it takes its element", async () => {
    await mount(files)
    await press(row("photos"))
    await press(row("old"))

    await serverRenders([["new"], ...files])

    expect(folders()).toEqual([["docs", "true"], ["photos", "false"], ["old", "true"]])
    expect(showing()).toEqual(["new", "docs", "report", "photos", "old", "2024"])

    // It is theirs in the next morph too, back in its first place.
    await serverRenders(files)

    expect(folders()).toEqual([["docs", "true"], ["photos", "false"], ["old", "true"]])
    expect(showing()).toEqual(["docs", "report", "photos", "old", "2024"])
  })

  it("a folder no one touched follows the server, on an element where a person closed another", async () => {
    await mount(files)
    await press(row("docs"))

    await serverRenders([["old", 1, open], ["2024", 2]])

    expect(folders()).toEqual([["old", "true"]])
    expect(showing()).toEqual(["old", "2024"])
  })

  // The values of the rows Tab lands on, and of the row with focus.
  const stops = () => rowsNow().filter((each) => each.tabIndex === 0).map((each) => each.dataset.value)
  const focused = () => document.activeElement.dataset.value
  const placed = (at, rows = files) => rows.map(([value, level, options]) =>
    [value, level, { ...options, tabindex: value === at ? 0 : -1 }])

  it("Tab still lands on the row a person left it on when the server names another, or adds a row above", async () => {
    await mount(placed("docs"))
    row("docs").focus()
    row("docs").dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true, cancelable: true }))
    document.activeElement.blur()
    await nextFrame()

    await serverRenders(placed("old"))
    expect(stops()).toEqual(["report"])

    await serverRenders([["new", 1, { tabindex: 0 }], ...files])
    expect([stops(), document.activeElement]).toEqual([["report"], document.body])
  })

  it("Tab goes where the server says in a tree no one has moved in, and when the row it was left on cannot take it", async () => {
    await mount(placed("docs"))
    await serverRenders(placed("old"))
    expect(stops()).toEqual(["old"])

    row("photos").focus()
    row("photos").dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true, cancelable: true }))
    document.activeElement.blur()
    await nextFrame()
    await serverRenders(placed("old", files.map(([value, level, options]) =>
      [value, level, value === "beach" ? { disabled: true } : options])))

    expect(stops()).toEqual(["old"])
  })

  it("focus stays with its row, and Tab with it, when a row above takes its element", async () => {
    await mount(placed("docs"))
    row("photos").focus()

    await serverRenders([["new"], ...placed("docs")])

    expect([focused(), stops()]).toEqual(["photos", ["photos"]])
  })

  it("focus that is on a row the server took away, or outside the tree, is not moved", async () => {
    el("host").insertAdjacentHTML("afterend", `<button id="outside"></button>`)
    await mount(placed("docs"))
    row("2024").hidden = false
    row("2024").focus()
    await serverRenders(placed("docs", files.slice(0, 5)))
    expect(document.activeElement).toBe(document.body)

    el("outside").focus()
    await serverRenders([["new"], ...placed("docs")])
    expect(document.activeElement).toBe(el("outside"))
  })

  it("of two folders with one name the one a person closed stays closed", async () => {
    const twins = [["ruby", 1, open], ["src", 2, open], ["a", 3], ["js", 1, open], ["src", 2, open], ["b", 3]]
    await mount(twins)
    await press(row("src", 1))

    await serverRenders([["new"], ...twins])

    expect(showing()).toEqual(["new", "ruby", "src", "a", "js", "src"])
  })

  // --- a selecting tree ---

  // The selecting tree of these rows, [value, options], each row's id its
  // place in the tree.
  const pickTree = (mode, rows) => selectingTree(mode, rows.map(([value, options], index) =>
    selectRow(`pick-${index}`, options)
      .replace(`data-value="pick-${index}"`, `data-value="${value}"`)
      .replace(`name="files[]" value="pick-${index}"`, `name="files[]" value="${value}"`)))

  const mountPicks = async (mode, ...rows) => {
    el("host").innerHTML = pickTree(mode, rows)
    await nextFrame()
    const heard = []
    for (const name of ["change", "poetry:tree:selection-change"]) {
      el("form").addEventListener(name, (event) => heard.push(event.type))
    }
    return heard
  }

  const serverPicks = async (mode, ...rows) => {
    const page = document.createElement("div")
    page.innerHTML = pickTree(mode, rows)
    morph(el("tree"), page.querySelector("#tree"))
    await nextFrame()
  }

  // What the page says of its selection in each place it says it: the
  // rows drawn selected, the rows that say so, the boxes drawn checked,
  // their pictures, and what the form posts.
  const picked = () => {
    const rowsWhere = (test) => rowsNow().filter(test).map((each) => each.dataset.value)
    const box = (each) => each.querySelector("[role='checkbox']")
    const said = [
      rowsWhere((each) => each.hasAttribute("data-selected")),
      rowsWhere((each) => each.getAttribute("aria-selected") === "true"),
      rowsWhere((each) => box(each).getAttribute("aria-checked") === "true"),
      rowsWhere((each) => box(each).hasAttribute("data-checked") && !box(each).hasAttribute("data-unchecked")),
      rowsWhere((each) => box(each).firstElementChild.hasAttribute("data-checked"))
    ]
    const posts = new FormData(el("form")).getAll("files[]")
    for (const one of said) expect(one).toEqual(said[0])
    return { shown: said[0], posts }
  }
  const both = (...values) => ({ shown: values, posts: values })

  it("a row a person selected stays selected, and is the one the form posts, when a row above takes its element", async () => {
    const heard = await mountPicks("multiple", ["a"], ["b"], ["c"])
    await press(row("b"))
    expect(heard).toEqual(["change", "poetry:tree:selection-change"])

    await serverPicks("multiple", ["new"], ["a"], ["b"], ["c"])
    expect(picked()).toEqual(both("b"))

    await serverPicks("multiple", ["a"], ["b"], ["c"])
    expect(picked()).toEqual(both("b"))
    expect(heard, "a morph is no press").toHaveLength(2)
  })

  it("a selection the server changed is shown and posted, on rows no one has touched", async () => {
    await mountPicks("multiple", ["a", { selected: true }], ["b"], ["c"])

    await serverPicks("multiple", ["a"], ["b"], ["c", { selected: true }])
    expect(picked()).toEqual(both("c"))
  })

  it("a row a person let go stays let go where the server still selects it", async () => {
    await mountPicks("multiple", ["a", { selected: true }], ["b"])
    await press(row("a"))

    await serverPicks("multiple", ["new"], ["a", { selected: true }], ["b"])
    expect(picked()).toEqual(both())
  })

  it("a tree that takes one row keeps the person's when the server selects another, and takes the server's once theirs is gone", async () => {
    await mountPicks("single", ["a", { selected: true }], ["b"], ["c"])
    await press(row("b"))

    await serverPicks("single", ["a"], ["b"], ["c", { selected: true }])
    expect(picked()).toEqual(both("b"))

    await serverPicks("single", ["a"], ["c", { selected: true }])
    expect(picked()).toEqual(both("c"))
  })

  it("a selected row the server disables is as the server has it", async () => {
    await mountPicks("multiple", ["a"], ["b"])
    await press(row("a"))
    await press(row("b"))

    await serverPicks("multiple", ["a", { disabled: true }], ["b"])
    expect(picked()).toEqual(both("b"))
  })

  it("a Shift press after a morph runs from the row pressed last, wherever it stands now", async () => {
    await mountPicks("multiple", ["a"], ["b"], ["c"], ["d"])
    await press(row("b"))
    row("d").dispatchEvent(new MouseEvent("click", { bubbles: true, shiftKey: true }))
    await nextFrame()

    await serverPicks("multiple", ["new"], ["a"], ["b"], ["c"], ["d"])
    row("c").dispatchEvent(new MouseEvent("click", { bubbles: true, shiftKey: true }))
    expect(picked()).toEqual(both("b", "c"))

    await serverPicks("multiple", ["a"], ["c"], ["d"])
    row("d").dispatchEvent(new MouseEvent("click", { bubbles: true, shiftKey: true }))
    expect(picked(), "the row pressed last is gone").toEqual(both("c", "d"))
  })
})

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

// Moving rows: a tree whose root says data-reorderable holds, in each
// row, a grip and forms with an Up, a Down, an Outdent and an Indent
// button. What this block proves: Alt with Up or Down, and Alt and Shift
// with the expand or the collapse arrow, press the row's own buttons and
// move no focus; a press on a button keeps focus on the row; a drag by
// the grip moves no row, draws a line in the gap under the pointer at the
// level its sideways travel chooses, or marks the row it would go under,
// and sends one move through the row's form: a position naming a sibling
// under the new parent, and that parent; where the row already stands,
// and among the rows under it, sends nothing; one move at a time; the
// server's answer decides what the page shows and a refused move is said
// on the status row; and the row keeps focus through its own move.

const MESSAGES = {
  before: "{label} moved before {other}.", after: "{label} moved after {other}.",
  first: "{label} moved to the top.", last: "{label} moved to the bottom.",
  into: "{label} moved into {parent}.",
  unmoved: "{label} was not moved.", failed: "{label} could not be moved."
}
const ROW_HEIGHT = 30
const TREE_TOP = 100
const INDENT = 20
const GRIP_START = 8

const moveButton = (name, id, value, on) => `
  <button type="${on ? "submit" : "button"}" ${on ? `name="position" value='${value}'` : "disabled"} data-move="${name}"
          id="${name}-${id}" tabindex="-1" data-action="pointerdown->${IDENTIFIER}#pressStart">${name}</button>`

// A level move: a form of its own, with the parent it names, when the
// move can be made; a bare button that is off when it cannot.
const levelMove = (name, id, value, parent) => parent === null ? moveButton(name, id, "", false) : `
  <form data-slot="tree-item-form" id="${name}-form-${id}" action="/nodes/${id}" method="post">
    <input type="hidden" name="parent_id" value="${parent}" data-slot="tree-item-parent">
    ${moveButton(name, id, value, true)}
  </form>`

// One row of a reorderable tree as the component renders it: the grip,
// the label, then its moves. up and down name the sibling each button
// moves the row beside; under is the parent it stands under, over that
// parent's own parent (null at the top level, where Outdent is off), and
// indent the sibling above it, which Indent puts it under.
const moveRow = (id, { level = 1, expanded = null, hidden = false, up = null, down = null, under = "", over = null, indent = up, tabindex = "-1" } = {}) => `
  <div id="row-${id}" role="row" data-slot="tree-item" data-value="${id}" aria-level="${level}" tabindex="${tabindex}"
       ${expanded === null ? "" : `aria-expanded="${expanded}" ${expanded ? 'data-expanded=""' : ""}`}
       ${hidden ? "hidden" : ""}>
    <span role="gridcell">
      <span data-slot="tree-item-grip" id="grip-${id}" aria-hidden="true"
            data-action="pointerdown->${IDENTIFIER}#grab pointermove->${IDENTIFIER}#drag pointerup->${IDENTIFIER}#drop pointercancel->${IDENTIFIER}#cancel"></span>
      <span data-slot="tree-item-label">${id[0].toUpperCase()}${id.slice(1)}</span>
      <span data-slot="tree-item-moves">
        <form data-slot="tree-item-form" id="form-${id}" action="/nodes/${id}" method="post">
          <input type="hidden" name="position" disabled data-slot="tree-item-field">
          <input type="hidden" name="parent_id" value="${under}" data-slot="tree-item-parent" id="parent-${id}">
          ${moveButton("up", id, JSON.stringify({ before: up }), up !== null)}
          ${moveButton("down", id, JSON.stringify({ after: down }), down !== null)}
        </form>
        ${levelMove("outdent", id, JSON.stringify({ after: under }), over)}
        ${levelMove("indent", id, "last", indent)}
      </span>
    </span>
  </div>`

const statusRow = `
  <div role="row" data-slot="tree-status"><span role="gridcell" id="status" data-${IDENTIFIER}-target="status"></span></div>`

const movingTree = (rows, { reorderable = true, id = "tree", dir = null } = {}) => `
  <div id="${id}" role="treegrid" aria-label="Files" data-slot="tree" ${reorderable ? 'data-reorderable=""' : ""}
       ${dir ? `dir="${dir}"` : ""} data-controller="${IDENTIFIER}"
       data-${IDENTIFIER}-messages-value='${JSON.stringify(MESSAGES)}'
       data-action="keydown->${IDENTIFIER}#keydown click->${IDENTIFIER}#press submit->${IDENTIFIER}#submit turbo:submit-end->${IDENTIFIER}#submitEnd">
    ${rows.join("")}${statusRow}
  </div>`

// alpha; bravo (open) > one, two (open) > deep; charlie; delta (closed) > kept
const nodes = (options = {}) => [
  moveRow("alpha", { down: "bravo", tabindex: "0", ...options.alpha }),
  moveRow("bravo", { expanded: true, up: "alpha", down: "charlie", ...options.bravo }),
  moveRow("one", { level: 2, down: "two", under: "bravo", over: "", ...options.one }),
  moveRow("two", { level: 2, expanded: true, up: "one", under: "bravo", over: "", ...options.two }),
  moveRow("deep", { level: 3, under: "two", over: "bravo", ...options.deep }),
  moveRow("charlie", { up: "bravo", down: "delta", ...options.charlie }),
  moveRow("delta", { expanded: false, up: "charlie", ...options.delta }),
  moveRow("kept", { level: 2, hidden: true, under: "delta", over: "", ...options.kept })
]

describe("poetry--core--tree moving rows", () => {
  let application
  let errors
  let sent
  let refused

  // Turbo's place: a submit that reaches the document is recorded and
  // not sent, unless the tree refused it first.
  const turbo = (event) => {
    if (event.defaultPrevented) {
      refused.push(event.target.id)
      return
    }
    event.preventDefault()
    const data = new FormData(event.target, event.submitter)

    sent.push({ form: event.target.id, position: data.get("position"), parent: data.get("parent_id") })
  }

  beforeEach(async () => {
    document.body.innerHTML = `<div id="host"></div>`
    sent = []
    refused = []
    errors = []
    Element.prototype.setPointerCapture ||= () => {}
    Element.prototype.releasePointerCapture ||= () => {}
    document.addEventListener("submit", turbo)
    application = Application.start()
    registerPoetryControllers(application)
    application.handleError = (error) => errors.push(error)
    await nextFrame()
    return async () => {
      // An action that threw would pass every check that nothing happened.
      expect(errors).toEqual([])
      // The moves are kept beside the controllers: one a test answered
      // and never drew is settled here, or the next test's tree, with the
      // same ids, would arrive as its answer.
      document.dispatchEvent(new Event("turbo:render"))
      await new Promise((resolve) => setTimeout(resolve, 40))
      document.removeEventListener("submit", turbo)
      document.body.innerHTML = ""
      await nextFrame()
      application.stop()
    }
  })

  const levelOf = (row) => Number(row.getAttribute("aria-level"))

  // jsdom has no layout: each row that shows is ROW_HEIGHT tall, one under
  // the other from TREE_TOP, in the order of the document, and its grip
  // starts an INDENT further in for each level: further right, or
  // further left where text runs right to left.
  const lay = () => {
    for (const row of document.querySelectorAll("[data-slot='tree-item']")) {
      row.getBoundingClientRect = () => {
        const showing = [...document.querySelectorAll("[data-slot='tree-item']")].filter((each) => !each.hidden)
        const top = TREE_TOP + showing.indexOf(row) * ROW_HEIGHT

        return { top, bottom: top + ROW_HEIGHT, left: 0, right: 300 }
      }
      const grip = row.querySelector("[data-slot='tree-item-grip']")

      // A hidden row has no box: its grip starts nowhere, as in a browser.
      if (grip) {
        grip.getBoundingClientRect = () => {
          const inset = GRIP_START + (levelOf(row) - 1) * INDENT
          const left = row.closest("[dir=rtl]") ? 300 - inset : inset

          return { left: row.hidden ? 0 : left, right: 300 }
        }
      }
    }
  }

  async function mount(html = movingTree(nodes())) {
    el("host").innerHTML = html
    lay()
    await nextFrame()
  }

  // The showing rows, top to bottom: alpha 0, bravo 1, one 2, two 3,
  // deep 4, charlie 5, delta 6. A row's top and bottom quarters are its
  // edges; the half between them is the row itself.
  const topOf = (id) => el(`row-${id}`).getBoundingClientRect().top
  const middleOf = (id) => topOf(id) + ROW_HEIGHT / 2
  const topEdge = (id) => topOf(id) + 2
  const bottomEdge = (id) => topOf(id) + ROW_HEIGHT - 2
  const gripOf = (id) => GRIP_START + (levelOf(el(`row-${id}`)) - 1) * INDENT

  // A pointer event on a row's grip. With no x the pointer is where the
  // grip is, so it has not travelled sideways; `levels` moves it that
  // many indents toward the indent (deeper) or away from it.
  const pointer = (type, id, y, { pointerId = 1, button = 0, levels = 0, toward = 1 } = {}) => {
    const event = new MouseEvent(type, {
      bubbles: true, cancelable: true, clientX: gripOf(id) + levels * INDENT * toward, clientY: y, button
    })

    Object.defineProperty(event, "pointerId", { value: pointerId })
    Object.defineProperty(event, "pointerType", { value: "mouse" })
    el(`grip-${id}`).dispatchEvent(event)
    return event
  }

  // One whole drag of a row to a height, at a sideways travel.
  const dragTo = (id, y, options = {}) => {
    pointer("pointerdown", id, middleOf(id))
    pointer("pointermove", id, y, options)
  }

  const key = (id, name, options = {}) => {
    const event = new KeyboardEvent("keydown", { key: name, bubbles: true, cancelable: true, ...options })

    el(`row-${id}`).dispatchEvent(event)
    return event
  }

  const submitEnd = (form, detail) =>
    el(form).dispatchEvent(new CustomEvent("turbo:submit-end", { bubbles: true, detail }))

  const order = () => [...document.querySelectorAll("[data-slot='tree-item']")].map((row) => row.dataset.value)
  const marks = () => Object.fromEntries(
    [...document.querySelectorAll("[data-drop-position]")].map((row) => [row.dataset.value, row.dataset.dropPosition])
  )
  const lineDepth = () => el("tree").style.getPropertyValue("--poetry-tree-drop-level")
  const refreshes = () => document.querySelectorAll('turbo-stream[action="refresh"]').length
  const polite = () => document.querySelector("[aria-live=polite]")?.textContent ?? ""
  const announced = (text) => vi.waitFor(() => expect(polite()).toContain(text), { timeout: 2000 })
  const ok = { success: true, fetchResponse: { redirected: false, contentType: "" } }
  const EVERY = ["alpha", "bravo", "one", "two", "deep", "charlie", "delta", "kept"]

  // Puts a row, with the rows under it, where the server would render
  // it, at the depth it has there.
  const serverMoves = (id, place, other, level = levelOf(el(`row-${id}`))) => {
    const moved = [el(`row-${id}`)]
    const from = levelOf(moved[0])

    for (let each = moved[0].nextElementSibling; each?.matches("[data-slot='tree-item']") && levelOf(each) > from; each = each.nextElementSibling) {
      moved.push(each)
    }
    for (const row of moved) row.setAttribute("aria-level", String(levelOf(row) - from + level))
    el(`row-${other}`)[place](...moved)
    lay()
  }

  // -- the buttons and the keys ---------------------------------------------------------

  it("Alt with Down presses the row's Down button: one move naming the sibling and the parent it stays under, and focus stays on the row", async () => {
    await mount()

    el("row-alpha").focus()
    const down = key("alpha", "ArrowDown", { altKey: true })

    expect(sent).toEqual([{ form: "form-alpha", position: '{"after":"bravo"}', parent: "" }])
    expect(down.defaultPrevented).toBe(true)
    expect(document.activeElement).toBe(el("row-alpha"))
    expect(el("tree").getAttribute("aria-busy")).toBe("true")
    expect(order(), "no row moves until the server answers").toEqual(EVERY)
  })

  it("Alt with Up presses the row's Up button, on a row inside a folder too", async () => {
    await mount()

    el("row-two").focus()
    key("two", "ArrowUp", { altKey: true })

    expect(sent).toEqual([{ form: "form-two", position: '{"before":"one"}', parent: "bravo" }])
    expect(document.activeElement).toBe(el("row-two"))
  })

  it("Alt and Shift with Right press Indent: the row goes under the sibling above it, as its last", async () => {
    await mount()

    el("row-two").focus()
    const right = key("two", "ArrowRight", { altKey: true, shiftKey: true })

    expect(sent).toEqual([{ form: "indent-form-two", position: "last", parent: "one" }])
    expect(right.defaultPrevented).toBe(true)
    expect(document.activeElement).toBe(el("row-two"))
    expect(el("row-two").getAttribute("aria-expanded"), "the key opens and closes nothing").toBe("true")
  })

  it("Alt and Shift with Left press Outdent: the row goes after its parent, under that row's parent", async () => {
    await mount()

    el("row-deep").focus()
    key("deep", "ArrowLeft", { altKey: true, shiftKey: true })
    expect(sent).toEqual([{ form: "outdent-form-deep", position: '{"after":"two"}', parent: "bravo" }])

    submitEnd("outdent-form-deep", ok)
    serverMoves("deep", "after", "two", 2)
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Deep moved after Two.")

    el("row-one").focus()
    key("one", "ArrowLeft", { altKey: true, shiftKey: true })
    expect(sent.at(-1), "out of a top-level folder the parent is empty").toEqual({ form: "outdent-form-one", position: '{"after":"bravo"}', parent: "" })
  })

  it("where text runs right to left the two arrows change places", async () => {
    await mount(movingTree(nodes(), { dir: "rtl" }))

    el("row-two").focus()
    key("two", "ArrowLeft", { altKey: true, shiftKey: true })
    expect(sent).toEqual([{ form: "indent-form-two", position: "last", parent: "one" }])

    submitEnd("indent-form-two", { success: false, fetchResponse: {} })
    document.dispatchEvent(new Event("turbo:render"))
    await announced("Two could not be moved.")

    key("two", "ArrowRight", { altKey: true, shiftKey: true })
    expect(sent.at(-1)).toEqual({ form: "outdent-form-two", position: '{"after":"bravo"}', parent: "" })
  })

  it("a move a row cannot make sends nothing and moves no focus: Up at the top, Indent with no sibling above, Outdent at the top level", async () => {
    await mount()

    el("row-alpha").focus()
    const presses = [
      key("alpha", "ArrowUp", { altKey: true }),
      key("alpha", "ArrowRight", { altKey: true, shiftKey: true }),
      key("alpha", "ArrowLeft", { altKey: true, shiftKey: true })
    ]

    expect(sent).toEqual([])
    expect(presses.map((press) => press.defaultPrevented)).toEqual([true, true, true])
    expect(document.activeElement).toBe(el("row-alpha"))
    expect(el("tree").hasAttribute("aria-busy")).toBe(false)
  })

  it("an arrow without Alt moves focus as in any tree, and sends nothing", async () => {
    await mount()

    el("row-alpha").focus()
    key("alpha", "ArrowDown")
    expect(document.activeElement).toBe(el("row-bravo"))
    key("bravo", "ArrowUp")
    expect(document.activeElement).toBe(el("row-alpha"))
    expect(sent).toEqual([])
  })

  it("Alt with an arrow on the row an empty tree shows does nothing", async () => {
    await mount(movingTree([
      `<div id="row-none" role="row" data-slot="tree-item" data-value aria-level="1" tabindex="0">
         <span role="gridcell"><span data-slot="tree-item-label">No items</span></span></div>`
    ]))

    el("row-none").focus()
    const down = key("none", "ArrowDown", { altKey: true })

    expect(down.defaultPrevented).toBe(true)
    expect(sent).toEqual([])
  })

  it("leaves the chords alone when Ctrl or Meta is held with them, Up and Down with Shift, and Left and Right without it", async () => {
    await mount()

    // The row two is open, with the row deep under it.
    el("row-two").focus()
    const left = []
    for (const held of [{ ctrlKey: true }, { metaKey: true }]) {
      left.push(key("two", "ArrowDown", { altKey: true, ...held }))
      left.push(key("two", "ArrowRight", { altKey: true, shiftKey: true, ...held }))
      left.push(key("two", "ArrowDown", held))
    }
    left.push(key("two", "ArrowUp", { altKey: true, shiftKey: true }))
    left.push(key("two", "ArrowLeft", { altKey: true }))
    left.push(key("two", "ArrowRight", { altKey: true }))

    expect(left.map((event) => event.defaultPrevented), "the browser keeps every one").toEqual(left.map(() => false))
    expect(document.activeElement, "no focus moved").toBe(el("row-two"))
    expect(el("row-two").getAttribute("aria-expanded"), "and nothing closed").toBe("true")
    expect(sent).toEqual([])

    key("two", "Home", { altKey: true })
    key("alpha", "ArrowRight", { shiftKey: true })
    expect(sent, "Home with Alt and an arrow with Shift alone send nothing either").toEqual([])
  })

  it("in a tree that is not reorderable Alt with an arrow presses nothing and moves no focus, and a grip takes nothing up", async () => {
    await mount(movingTree(nodes(), { reorderable: false }))

    el("row-alpha").focus()
    const down = key("alpha", "ArrowDown", { altKey: true })
    expect(down.defaultPrevented).toBe(false)
    expect(document.activeElement).toBe(el("row-alpha"))
    expect(sent).toEqual([])
    key("alpha", "ArrowDown")
    expect(document.activeElement, "the arrow alone still moves").toBe(el("row-bravo"))

    dragTo("alpha", middleOf("charlie"))
    pointer("pointerup", "alpha", middleOf("charlie"))
    expect(el("tree").hasAttribute("data-dragging")).toBe(false)

    el("down-charlie").click()
    expect(sent, "the form is the page's own business").toEqual([{ form: "form-charlie", position: '{"after":"delta"}', parent: "" }])
    expect(el("tree").hasAttribute("aria-busy")).toBe(false)
  })

  it("a press on a move button sends its move and leaves focus on the row, which becomes the tab stop", async () => {
    await mount()

    const down = new MouseEvent("pointerdown", { bubbles: true, cancelable: true })
    el("down-charlie").dispatchEvent(down)
    expect(down.defaultPrevented, "the button takes no focus").toBe(true)

    el("down-charlie").click()

    expect(sent).toEqual([{ form: "form-charlie", position: '{"after":"delta"}', parent: "" }])
    expect(document.activeElement).toBe(el("row-charlie"))
    expect(el("row-charlie").getAttribute("tabindex")).toBe("0")
    expect(el("row-alpha").getAttribute("tabindex")).toBe("-1")
    expect(el("row-delta").getAttribute("aria-expanded"), "a press on a button opens and closes nothing").toBe("false")
  })

  it("takes one move at a time: a second button, a second key and a drag wait for the answer", async () => {
    await mount()

    el("down-alpha").click()
    el("indent-charlie").click()
    el("row-two").focus()
    key("two", "ArrowUp", { altKey: true })
    pointer("pointerdown", "charlie", middleOf("charlie"))

    expect(sent).toHaveLength(1)
    expect(refused).toEqual(["indent-form-charlie", "form-two"])
    expect(el("tree").hasAttribute("data-dragging"), "no drag while busy").toBe(false)
  })

  // -- the drag: a line in a gap -----------------------------------------------------------

  it("a morph in the middle of a drag leaves the row and the tree marked", async () => {
    await mount()
    pointer("pointerdown", "alpha", middleOf("alpha"))
    el("row-alpha").removeAttribute("data-dragging")
    el("tree").removeAttribute("data-dragging")
    el("tree").dispatchEvent(new CustomEvent("turbo:morph-element", { bubbles: true }))
    await Promise.resolve()

    expect([el("row-alpha"), el("tree")].map((held) => held.hasAttribute("data-dragging"))).toEqual([true, true])
  })

  it("a held row is marked, with the tree, and nothing moves on the page", async () => {
    await mount()

    const down = pointer("pointerdown", "alpha", middleOf("alpha"))

    expect(down.defaultPrevented).toBe(true)
    expect(el("row-alpha").hasAttribute("data-dragging")).toBe(true)
    expect(el("tree").hasAttribute("data-dragging")).toBe(true)

    pointer("pointermove", "alpha", bottomEdge("charlie"))

    expect(order()).toEqual(EVERY)
    expect(el("row-alpha").style.transform).toBe("")
  })

  it("at a row's top edge the line stands above it, and the row is sent before it under its parent", async () => {
    await mount()

    dragTo("charlie", topEdge("alpha"))
    expect(marks()).toEqual({ alpha: "before" })
    expect(lineDepth()).toBe("1")
    pointer("pointerup", "charlie", topEdge("alpha"))

    expect(sent).toEqual([{ form: "form-charlie", position: '{"before":"alpha"}', parent: "" }])
    expect(marks()).toEqual({})
    expect(lineDepth()).toBe("")
    expect([el("row-charlie").hasAttribute("data-dragging"), el("tree").hasAttribute("data-dragging")]).toEqual([false, false])
    expect(el("tree").getAttribute("aria-busy")).toBe("true")
  })

  it("at a row's bottom edge the line stands under it, and the row is sent after it, into the folder that row is in", async () => {
    await mount()

    dragTo("charlie", bottomEdge("one"))
    expect(marks()).toEqual({ one: "after" })
    expect(lineDepth(), "between two rows of a folder there is one level to land at").toBe("2")
    pointer("pointerup", "charlie", bottomEdge("one"))

    expect(sent).toEqual([{ form: "form-charlie", position: '{"after":"one"}', parent: "bravo" }])
    expect(el("form-charlie").querySelector("[data-slot='tree-item-field']").disabled, "the field is off again").toBe(true)
    expect(el("parent-charlie").value, "and the parent field says where the row stands again").toBe("")
    expect(el("parent-charlie").defaultValue).toBe("")
  })

  it("under an open row's own bottom edge the row lands as the first under it, before the row that was first", async () => {
    await mount()

    dragTo("alpha", bottomEdge("bravo"))
    expect(marks()).toEqual({ bravo: "after" })
    expect(lineDepth()).toBe("2")
    pointer("pointerup", "alpha", bottomEdge("bravo"))

    expect(sent).toEqual([{ form: "form-alpha", position: '{"before":"one"}', parent: "bravo" }])
  })

  it("above the first row under an open row is the same gap", async () => {
    await mount()

    dragTo("charlie", topEdge("one"))
    expect(marks()).toEqual({ one: "before" })
    pointer("pointerup", "charlie", topEdge("one"))

    expect(sent).toEqual([{ form: "form-charlie", position: '{"before":"one"}', parent: "bravo" }])
  })

  it("where a folder ends the pointer's sideways travel chooses the level: each indent toward the start is a level out", async () => {
    await mount()

    // Under deep the line can stand at three levels: after deep (under
    // two), after two (under bravo), after bravo (at the top).
    dragTo("alpha", bottomEdge("deep"), { levels: 2 })
    expect([marks(), lineDepth()]).toEqual([{ deep: "after" }, "3"])
    pointer("pointermove", "alpha", bottomEdge("deep"), { levels: 1 })
    expect([marks(), lineDepth()]).toEqual([{ deep: "after" }, "2"])
    pointer("pointermove", "alpha", bottomEdge("deep"))
    expect(lineDepth(), "with no travel, the held row's own level").toBe("1")
    pointer("pointermove", "alpha", bottomEdge("deep"), { levels: 5 })
    expect(lineDepth(), "no deeper than the row above").toBe("3")
    pointer("pointermove", "alpha", bottomEdge("deep"), { levels: 1 })
    pointer("pointerup", "alpha", bottomEdge("deep"), { levels: 1 })

    expect(sent).toEqual([{ form: "form-alpha", position: '{"after":"two"}', parent: "bravo" }])
  })

  it("sends a row to each of those levels: after the row above, or after the row above it at that level", async () => {
    await mount()

    dragTo("alpha", bottomEdge("deep"), { levels: 2 })
    pointer("pointerup", "alpha", bottomEdge("deep"), { levels: 2 })
    expect(sent).toEqual([{ form: "form-alpha", position: '{"after":"deep"}', parent: "two" }])

    submitEnd("form-alpha", ok)
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Alpha was not moved.")

    dragTo("alpha", bottomEdge("deep"))
    pointer("pointerup", "alpha", bottomEdge("deep"))
    expect(sent.at(-1)).toEqual({ form: "form-alpha", position: '{"after":"bravo"}', parent: "" })
  })

  it("travel toward the indent cannot take a row deeper than the gap goes, nor away from it shallower than the row below", async () => {
    await mount()

    dragTo("charlie", bottomEdge("one"), { levels: 4 })
    expect(lineDepth(), "one has nothing under it and is not open").toBe("2")
    pointer("pointermove", "charlie", bottomEdge("one"), { levels: -4 })
    expect(lineDepth(), "two, the row below, is at level 2").toBe("2")
    pointer("pointercancel", "charlie", bottomEdge("one"))
  })

  it("where text runs right to left the indent is toward the left", async () => {
    await mount(movingTree(nodes(), { dir: "rtl" }))

    dragTo("alpha", bottomEdge("deep"), { levels: 2, toward: -1 })
    expect(lineDepth()).toBe("3")
    pointer("pointermove", "alpha", bottomEdge("deep"), { levels: 2 })
    expect(lineDepth(), "travel to the right is travel out").toBe("1")
    pointer("pointercancel", "alpha", bottomEdge("deep"))
  })

  it("a closed row's bottom edge is a gap at its own level: its hidden rows are no part of it", async () => {
    await mount()

    dragTo("alpha", bottomEdge("delta"), { levels: 3 })
    expect([marks(), lineDepth()]).toEqual([{ delta: "after" }, "1"])
    pointer("pointerup", "alpha", bottomEdge("delta"), { levels: 3 })

    expect(sent).toEqual([{ form: "form-alpha", position: '{"after":"delta"}', parent: "" }])
  })

  it("past the tree's ends the row lands at the end it passed", async () => {
    await mount()

    dragTo("charlie", topOf("alpha") - 200)
    expect(marks()).toEqual({ alpha: "before" })
    pointer("pointermove", "charlie", topOf("delta") + 400)
    expect(marks()).toEqual({ delta: "after" })
    pointer("pointerup", "charlie", topOf("delta") + 400)

    expect(sent).toEqual([{ form: "form-charlie", position: '{"after":"delta"}', parent: "" }])
  })

  // -- the drag: onto a row -------------------------------------------------------------------

  it("over the middle of a row the row itself is marked, and the held row is sent under it, as its last", async () => {
    await mount()

    dragTo("charlie", middleOf("alpha"))
    expect(marks()).toEqual({ alpha: "on" })
    expect(lineDepth(), "no line is drawn").toBe("")
    pointer("pointerup", "charlie", middleOf("alpha"))

    expect(sent).toEqual([{ form: "form-charlie", position: "last", parent: "alpha" }])
    expect(el("parent-charlie").value).toBe("")
  })

  it("a row goes under a closed row too, and the line's depth is taken away when the pointer leaves a gap for a row", async () => {
    await mount()

    dragTo("alpha", bottomEdge("deep"), { levels: 2 })
    expect(lineDepth()).toBe("3")
    pointer("pointermove", "alpha", middleOf("delta"))
    expect([marks(), lineDepth()]).toEqual([{ delta: "on" }, ""])
    pointer("pointerup", "alpha", middleOf("delta"))

    expect(sent).toEqual([{ form: "form-alpha", position: "last", parent: "delta" }])
  })

  it("the middle of a row runs from its first quarter to its last", async () => {
    await mount()

    dragTo("charlie", topOf("alpha") + ROW_HEIGHT * 0.25 - 1)
    expect(marks()).toEqual({ alpha: "before" })
    pointer("pointermove", "charlie", topOf("alpha") + ROW_HEIGHT * 0.25)
    expect(marks()).toEqual({ alpha: "on" })
    pointer("pointermove", "charlie", topOf("alpha") + ROW_HEIGHT * 0.75 - 1)
    expect(marks()).toEqual({ alpha: "on" })
    pointer("pointermove", "charlie", topOf("alpha") + ROW_HEIGHT * 0.75)
    expect(marks()).toEqual({ alpha: "after" })
    pointer("pointercancel", "charlie", middleOf("alpha"))
  })

  it("a disabled row takes no row under it: its upper half is the gap above it and its lower half the gap below", async () => {
    await mount()
    el("row-alpha").setAttribute("data-disabled", "")

    dragTo("charlie", middleOf("alpha") - 1)
    expect(marks()).toEqual({ alpha: "before" })
    pointer("pointermove", "charlie", middleOf("alpha"))
    expect(marks()).toEqual({ alpha: "after" })
    pointer("pointerup", "charlie", middleOf("alpha"))

    expect(sent).toEqual([{ form: "form-charlie", position: '{"after":"alpha"}', parent: "" }])
  })

  // -- where a row cannot land -------------------------------------------------------------------

  it("sends nothing where the row already stands: the gap above it, the gap below it, and its own row", async () => {
    await mount()

    dragTo("charlie", topEdge("alpha"))
    expect(marks(), "a real gap first, so the next ones are seen to clear it").toEqual({ alpha: "before" })
    for (const y of [bottomEdge("deep"), middleOf("charlie"), topEdge("delta")]) {
      pointer("pointermove", "charlie", y)
      expect(marks()).toEqual({})
    }
    pointer("pointerup", "charlie", topEdge("delta"))

    expect(sent).toEqual([])
    expect(el("tree").hasAttribute("aria-busy")).toBe(false)
  })

  it("sends nothing for a row put under the parent it is already the last of, and moves one that is not the last", async () => {
    await mount()

    dragTo("deep", middleOf("two"))
    expect(marks()).toEqual({})
    pointer("pointerup", "deep", middleOf("two"))
    expect(sent).toEqual([])

    dragTo("one", middleOf("bravo"))
    expect(marks()).toEqual({ bravo: "on" })
    pointer("pointerup", "one", middleOf("bravo"))
    expect(sent).toEqual([{ form: "form-one", position: "last", parent: "bravo" }])
  })

  it("a row cannot land among the rows under it: over them it is aimed at the gap it stands in", async () => {
    await mount()

    dragTo("bravo", middleOf("one"))
    expect(marks()).toEqual({})
    pointer("pointermove", "bravo", bottomEdge("deep"), { levels: 2 })
    expect(marks(), "alpha above the gap has nothing under it: one level").toEqual({})
    pointer("pointerup", "bravo", bottomEdge("deep"), { levels: 2 })

    expect(sent).toEqual([])
  })

  it("over its own rows a row still moves out a level: the line stands under its block", async () => {
    await mount()

    dragTo("two", middleOf("deep"), { levels: -1 })
    expect([marks(), lineDepth()]).toEqual([{ deep: "after" }, "1"])
    pointer("pointerup", "two", middleOf("deep"), { levels: -1 })
    expect(sent).toEqual([{ form: "form-two", position: '{"after":"bravo"}', parent: "" }])

    submitEnd("form-two", ok)
    serverMoves("two", "before", "charlie", 1)
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Two moved after Bravo.")

    dragTo("deep", middleOf("deep"), { levels: -1 })
    expect([marks(), lineDepth()], "an only child: out a level is after its parent").toEqual([{ deep: "after" }, "1"])
    pointer("pointerup", "deep", middleOf("deep"), { levels: -1 })
    expect(sent.at(-1)).toEqual({ form: "form-deep", position: '{"after":"two"}', parent: "" })
  })

  it("the only row under an open row stands as its first: with no travel nothing is sent", async () => {
    await mount()

    dragTo("deep", middleOf("deep"))
    expect(marks()).toEqual({})
    pointer("pointermove", "deep", middleOf("deep"), { levels: 3 })
    expect(marks(), "nor any deeper").toEqual({})
    pointer("pointerup", "deep", middleOf("deep"))

    expect(sent).toEqual([])
  })

  it("a tree of one row has nowhere to send it", async () => {
    await mount(movingTree([moveRow("alpha", { tabindex: "0" })]))

    dragTo("alpha", middleOf("alpha") + 200)
    pointer("pointerup", "alpha", middleOf("alpha") + 200)

    expect(marks()).toEqual({})
    expect(sent).toEqual([])
  })

  it("where every row is of one depth there is one level to land at, however the pointer travels", async () => {
    await mount(movingTree([
      moveRow("alpha", { down: "bravo", tabindex: "0" }), moveRow("bravo", { up: "alpha", down: "charlie" }),
      moveRow("charlie", { up: "bravo" })
    ]))

    dragTo("alpha", bottomEdge("charlie"))
    expect([marks(), lineDepth()]).toEqual([{ charlie: "after" }, "1"])
    pointer("pointermove", "alpha", bottomEdge("charlie"), { levels: 3 })
    expect([marks(), lineDepth()]).toEqual([{ charlie: "after" }, "1"])
    pointer("pointermove", "alpha", bottomEdge("charlie"), { levels: -3 })
    expect(lineDepth()).toBe("1")
    pointer("pointerup", "alpha", bottomEdge("charlie"))

    expect(sent).toEqual([{ form: "form-alpha", position: '{"after":"charlie"}', parent: "" }])
  })

  it("measures one level's indent between two rows however many levels apart they are", async () => {
    await mount()

    // deep is at level 3, and the first row of another depth is alpha, two levels out.
    dragTo("deep", middleOf("deep"), { levels: -1 })
    expect([marks(), lineDepth()], "one indent of travel is one level, not half of one").toEqual([{ deep: "after" }, "2"])
    pointer("pointermove", "deep", middleOf("deep"), { levels: -2 })
    expect(lineDepth()).toBe("1")
    pointer("pointercancel", "deep", middleOf("deep"))
  })

  it("measures the indent between rows that show: a hidden row has no place to measure from", async () => {
    // The first row of another depth, top to bottom, is hidden under a closed alpha.
    await mount(movingTree([
      moveRow("alpha", { expanded: false, down: "bravo", tabindex: "0" }),
      moveRow("hid", { level: 2, hidden: true, under: "alpha", over: "" }),
      ...nodes().slice(1)
    ]))

    dragTo("charlie", bottomEdge("deep"), { levels: 1 })
    expect(lineDepth(), "one indent of travel is one level").toBe("2")
    pointer("pointercancel", "charlie", bottomEdge("deep"))
  })

  it("takes the mark away when the pointer comes back to where the row stands, and keeps one mark at a time", async () => {
    await mount()

    dragTo("charlie", topEdge("alpha"))
    expect(marks()).toEqual({ alpha: "before" })
    pointer("pointermove", "charlie", middleOf("charlie"))
    expect(marks()).toEqual({})
    expect(lineDepth()).toBe("")
    pointer("pointermove", "charlie", bottomEdge("delta"))
    pointer("pointermove", "charlie", middleOf("alpha"))
    expect(marks(), "one mark at a time").toEqual({ alpha: "on" })
    pointer("pointercancel", "charlie", middleOf("alpha"))
  })

  it("ends a drag on Escape and on pointercancel with nothing sent", async () => {
    await mount()

    dragTo("alpha", bottomEdge("delta"))
    const escape = new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true })
    document.dispatchEvent(escape)

    expect(escape.defaultPrevented).toBe(true)
    expect(marks()).toEqual({})
    expect([el("row-alpha").hasAttribute("data-dragging"), el("tree").hasAttribute("data-dragging")]).toEqual([false, false])
    pointer("pointerup", "alpha", bottomEdge("delta"))
    expect(sent).toEqual([])

    const other = new KeyboardEvent("keydown", { key: "Enter", bubbles: true, cancelable: true })
    pointer("pointerdown", "alpha", middleOf("alpha"))
    document.dispatchEvent(other)
    expect(other.defaultPrevented, "only Escape ends a drag").toBe(false)
    expect(el("tree").hasAttribute("data-dragging")).toBe(true)

    pointer("pointermove", "alpha", bottomEdge("delta"))
    pointer("pointercancel", "alpha", bottomEdge("delta"))
    expect(marks()).toEqual({})
    expect(el("tree").hasAttribute("data-dragging")).toBe(false)
    expect(sent).toEqual([])

    const later = new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true })
    document.dispatchEvent(later)
    expect(later.defaultPrevented, "with no drag Escape is the page's").toBe(false)
  })

  it("ignores another pointer, a button other than the main one, and a second press while a row is held", async () => {
    await mount()

    pointer("pointerdown", "alpha", middleOf("alpha"), { button: 2 })
    expect(el("tree").hasAttribute("data-dragging")).toBe(false)

    pointer("pointerdown", "alpha", middleOf("alpha"))
    pointer("pointerdown", "charlie", middleOf("charlie"), { pointerId: 2 })
    expect(el("row-charlie").hasAttribute("data-dragging")).toBe(false)

    pointer("pointermove", "alpha", bottomEdge("delta"), { pointerId: 2 })
    expect(marks(), "a second finger aims nothing").toEqual({})
    pointer("pointerup", "alpha", bottomEdge("delta"), { pointerId: 2 })
    pointer("pointercancel", "alpha", bottomEdge("delta"), { pointerId: 2 })
    expect(el("tree").hasAttribute("data-dragging"), "and ends nothing").toBe(true)

    pointer("pointermove", "alpha", bottomEdge("delta"))
    pointer("pointerup", "alpha", bottomEdge("delta"))
    expect(sent).toEqual([{ form: "form-alpha", position: '{"after":"delta"}', parent: "" }])
  })

  it("a click on a grip, which is how a browser ends a drag by it, opens and closes nothing", async () => {
    await mount()

    el("grip-bravo").dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))
    expect(el("row-bravo").getAttribute("aria-expanded")).toBe("true")
    expect(el("row-one").hidden).toBe(false)

    el("row-bravo").querySelector("[data-slot='tree-item-label']").dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))
    expect(el("row-bravo").getAttribute("aria-expanded"), "a click on the row itself still does").toBe("false")
  })

  it("a click on a grip selects nothing in a tree that selects", async () => {
    el("host").innerHTML = selectingTree("multiple", leaves())
    el("b").querySelector("[role=gridcell]").insertAdjacentHTML("afterbegin", '<span data-slot="tree-item-grip" id="grip-b"></span>')
    await nextFrame()

    el("grip-b").dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))
    expect(el("b").hasAttribute("data-selected")).toBe(false)

    el("b-label").dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))
    expect(el("b").hasAttribute("data-selected"), "a click on the row itself still does").toBe(true)
  })

  it("does not take up a disabled row", async () => {
    await mount()
    el("row-alpha").setAttribute("data-disabled", "")

    pointer("pointerdown", "alpha", middleOf("alpha"))

    expect(el("tree").hasAttribute("data-dragging")).toBe(false)
  })

  // -- the server's answer ------------------------------------------------------------------------

  it("asks for a refresh after a 204, and once the page is rendered says where the row went", async () => {
    await mount()

    dragTo("alpha", bottomEdge("deep"))
    pointer("pointerup", "alpha", bottomEdge("deep"))
    submitEnd("form-alpha", ok)
    expect(refreshes()).toBe(1)

    serverMoves("alpha", "before", "charlie")
    document.dispatchEvent(new Event("turbo:morph"))

    await announced("Alpha moved after Bravo.")
    expect(el("tree").hasAttribute("aria-busy")).toBe(false)
    expect(el("status").textContent).toBe("")
  })

  it("reads a move before a sibling from the rows the server rendered, past the rows under the moved row", async () => {
    await mount()

    el("row-bravo").focus()
    key("bravo", "ArrowUp", { altKey: true })
    submitEnd("form-bravo", ok)
    serverMoves("bravo", "before", "alpha")
    document.dispatchEvent(new Event("turbo:morph"))

    await announced("Bravo moved before Alpha.")
  })

  it("says a row moved into its new parent when it went under it as the first or the last, naming the parent", async () => {
    await mount()

    el("indent-two").click()
    submitEnd("indent-form-two", ok)
    serverMoves("two", "after", "one", 3)
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Two moved into One.")

    dragTo("alpha", middleOf("delta"))
    pointer("pointerup", "alpha", middleOf("delta"))
    submitEnd("form-alpha", ok)
    serverMoves("alpha", "after", "kept", 2)
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Alpha moved into Delta.")
  })

  it("says a row was not moved when the server put it under the parent asked for but not in the place asked for", async () => {
    await mount()

    el("indent-charlie").click()
    expect(sent).toEqual([{ form: "indent-form-charlie", position: "last", parent: "bravo" }])
    submitEnd("indent-form-charlie", ok)
    serverMoves("charlie", "before", "one", 2)
    document.dispatchEvent(new Event("turbo:morph"))

    await announced("Charlie was not moved.")
  })

  it("says a row was not moved when the server left it under another parent, though beside the sibling named", async () => {
    await mount()

    // The move asks for a place after two under bravo; a tree where two
    // has since left bravo shows charlie after two, under no parent.
    dragTo("charlie", bottomEdge("deep"), { levels: 1 })
    pointer("pointerup", "charlie", bottomEdge("deep"), { levels: 1 })
    expect(sent).toEqual([{ form: "form-charlie", position: '{"after":"two"}', parent: "bravo" }])
    submitEnd("form-charlie", ok)
    serverMoves("two", "before", "charlie", 1)
    document.dispatchEvent(new Event("turbo:morph"))

    await announced("Charlie was not moved.")
    expect(el("status").textContent).toBe("")
  })

  it("says a row was not moved when the server's rows do not show the move, or no longer hold the row", async () => {
    await mount()

    el("down-alpha").click()
    submitEnd("form-alpha", ok)
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Alpha was not moved.")

    el("down-charlie").click()
    submitEnd("form-charlie", ok)
    el("row-charlie").remove()
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Charlie was not moved.")
  })

  it("says a refused move where it can be seen, leaves the row where it was and asks for the server's order", async () => {
    await mount()

    dragTo("bravo", middleOf("charlie"))
    pointer("pointerup", "bravo", middleOf("charlie"))
    submitEnd("form-bravo", { success: false, fetchResponse: { redirected: false, contentType: "" } })

    expect(refreshes()).toBe(1)
    expect(order()).toEqual(EVERY)

    document.dispatchEvent(new Event("turbo:render"))
    await announced("Bravo could not be moved.")
    expect(el("status").textContent).toBe("Bravo could not be moved.")
    expect(el("tree").hasAttribute("aria-busy")).toBe(false)

    el("down-charlie").click()
    submitEnd("form-charlie", ok)
    serverMoves("charlie", "after", "kept")
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Charlie moved after Delta.")
    expect(el("status").textContent, "the next move clears the line").toBe("")
  })

  it("leaves a redirect to Turbo and reads a stream as the answer", async () => {
    await mount()

    el("down-alpha").click()
    submitEnd("form-alpha", { success: true, fetchResponse: { redirected: true, contentType: "text/html" } })
    await nextFrame()
    expect(refreshes(), "a redirect is Turbo's visit").toBe(0)
    submitEnd("form-alpha", { success: true, fetchResponse: { redirected: false, contentType: "text/vnd.turbo-stream.html", responseText: Promise.resolve('<turbo-stream action="update" target="rows"><template></template></turbo-stream>') } })
    await nextFrame()

    expect(refreshes(), "a stream is the answer").toBe(0)
  })

  it("asks for a refresh after a move the server took and answered 200 with nothing in it, and says where the row went", async () => {
    await mount()

    el("down-charlie").click()
    submitEnd("form-charlie", { success: true, fetchResponse: {
      redirected: false, contentType: "text/vnd.turbo-stream.html; charset=utf-8", responseText: Promise.resolve("")
    } })
    await nextFrame()
    expect(refreshes(), "as after a 204").toBe(1)
    expect(el("tree").getAttribute("aria-busy"), "busy until the server's rows are drawn").toBe("true")

    serverMoves("charlie", "after", "kept")
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Charlie moved after Delta.")
    expect(el("tree").hasAttribute("aria-busy")).toBe(false)
    expect(el("status").textContent, "nothing is said to have failed").toBe("")
  })

  it("puts the rows' showing and the tab stop right again once the server's rows are on the page", async () => {
    await mount()

    el("down-charlie").click()
    submitEnd("form-charlie", ok)
    // What a morph can leave behind: a row the server rendered showing
    // under a folder the person had closed, and a second tab stop.
    serverMoves("charlie", "after", "kept")
    el("row-kept").hidden = false
    el("row-alpha").setAttribute("tabindex", "0")
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Charlie moved after Delta.")

    expect(el("row-kept").hidden).toBe(true)
    expect([...document.querySelectorAll("[data-slot='tree-item'][tabindex='0']")]).toHaveLength(1)
  })

  it("opens the closed rows above a row that a button or a key sent under them, so the row still shows, and says they opened", async () => {
    await mount(movingTree(nodes({ delta: { down: "echo" } }).concat(moveRow("echo", { up: "delta" }))))
    const toggles = []

    el("tree").addEventListener("poetry:tree:toggle", (event) => toggles.push([event.detail.value, event.detail.expanded]))
    el("row-echo").focus()
    key("echo", "ArrowRight", { altKey: true, shiftKey: true })
    expect(sent).toEqual([{ form: "indent-form-echo", position: "last", parent: "delta" }])

    submitEnd("indent-form-echo", ok)
    serverMoves("echo", "after", "kept", 2)
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Echo moved into Delta.")

    expect(el("row-delta").getAttribute("aria-expanded")).toBe("true")
    expect([el("row-echo").hidden, el("row-kept").hidden]).toEqual([false, false])
    expect(toggles).toEqual([["delta", true]])
    expect(document.activeElement).toBe(el("row-echo"))
  })

  it("opens only the closed rows above a row sent under them: an open row above stays open", async () => {
    // bravo (open) > two (closed) > deep (hidden), three; charlie
    await mount(movingTree([
      moveRow("alpha", { down: "bravo", tabindex: "0" }),
      moveRow("bravo", { expanded: true, up: "alpha", down: "charlie" }),
      moveRow("two", { level: 2, expanded: false, down: "three", under: "bravo", over: "" }),
      moveRow("deep", { level: 3, hidden: true, under: "two", over: "bravo" }),
      moveRow("three", { level: 2, up: "two", under: "bravo", over: "" }),
      moveRow("charlie", { up: "bravo" })
    ]))

    el("row-three").focus()
    key("three", "ArrowRight", { altKey: true, shiftKey: true })
    expect(sent).toEqual([{ form: "indent-form-three", position: "last", parent: "two" }])
    submitEnd("indent-form-three", ok)
    serverMoves("three", "after", "deep", 3)
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Three moved into Two.")

    expect([el("row-two").getAttribute("aria-expanded"), el("row-bravo").getAttribute("aria-expanded")]).toEqual(["true", "true"])
    expect([el("row-three").hidden, el("row-deep").hidden]).toEqual([false, false])
  })

  it("fills a message that names the parent with the row a line's landing is under", async () => {
    const worded = movingTree(nodes()).replace(
      JSON.stringify(MESSAGES), JSON.stringify({ ...MESSAGES, after: "{label} moved after {other}, in {parent}." })
    )
    await mount(worded)

    dragTo("charlie", bottomEdge("one"))
    pointer("pointerup", "charlie", bottomEdge("one"))
    submitEnd("form-charlie", ok)
    serverMoves("charlie", "after", "one", 2)
    document.dispatchEvent(new Event("turbo:morph"))

    await announced("Charlie moved after One, in Bravo.")
  })

  it("leaves a closed row closed when a drag put a row under it, and one a refused move never reached", async () => {
    await mount()

    dragTo("alpha", middleOf("delta"))
    pointer("pointerup", "alpha", middleOf("delta"))
    submitEnd("form-alpha", ok)
    serverMoves("alpha", "after", "kept", 2)
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Alpha moved into Delta.")

    expect(el("row-delta").getAttribute("aria-expanded")).toBe("false")
    expect(el("row-alpha").hidden).toBe(true)

    el("row-charlie").focus()
    key("charlie", "ArrowRight", { altKey: true, shiftKey: true })
    submitEnd("indent-form-charlie", { success: false, fetchResponse: {} })
    el("row-charlie").hidden = true
    document.dispatchEvent(new Event("turbo:render"))
    await announced("Charlie could not be moved.")
    expect(el("row-bravo").getAttribute("aria-expanded")).toBe("true")
    expect(el("row-charlie").hidden, "the rows' showing is put right").toBe(false)
  })

  it("gives focus back to the row when the server's answer is a new tree and focus fell to the page", async () => {
    await mount()

    el("row-charlie").focus()
    key("charlie", "ArrowDown", { altKey: true })
    submitEnd("form-charlie", { success: true, fetchResponse: { redirected: false, contentType: "text/vnd.turbo-stream.html", responseText: Promise.resolve('<turbo-stream action="update" target="rows"><template></template></turbo-stream>') } })

    const fresh = document.createElement("div")
    fresh.innerHTML = movingTree([
      moveRow("alpha", { down: "bravo", tabindex: "0" }), moveRow("bravo", { up: "alpha", down: "delta" }),
      moveRow("delta", { up: "bravo", down: "charlie" }), moveRow("charlie", { up: "delta" })
    ])
    el("tree").replaceWith(fresh.firstElementChild)
    lay()
    expect(document.activeElement, "the replaced row took focus with it").toBe(document.body)

    await announced("Charlie moved after Delta.")
    expect(document.activeElement).toBe(el("row-charlie"))
    expect(el("row-charlie").getAttribute("tabindex")).toBe("0")
    expect(el("row-alpha").getAttribute("tabindex")).toBe("-1")
  })

  it("a dragged row asks for no focus", async () => {
    await mount()

    dragTo("charlie", topEdge("alpha"))
    pointer("pointerup", "charlie", topEdge("alpha"))
    submitEnd("form-charlie", ok)
    serverMoves("charlie", "before", "alpha")
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Charlie moved before Alpha.")

    expect(document.activeElement).toBe(document.body)
  })

  // -- groups, scrolling, nesting, leaving ------------------------------------------------------

  // Two groups of one tree, with a row outside any group before them
  // and one after them.
  const grouped = () => movingTree([
    moveRow("zero"),
    `<div role="rowgroup" data-slot="tree-group">
       <div role="row" data-slot="tree-group-heading"><span role="rowheader">One</span></div>
       ${moveRow("alpha", { down: "bravo", tabindex: "0" })}${moveRow("bravo", { up: "alpha" })}
     </div>`,
    `<div role="rowgroup" data-slot="tree-group">
       <div role="row" data-slot="tree-group-heading"><span role="rowheader">Two</span></div>
       ${moveRow("charlie", { down: "delta" })}${moveRow("delta", { up: "charlie" })}
     </div>`,
    moveRow("echo")
  ])

  it("a row stays in its group: the rows of another group, and a row outside any, are no place to land", async () => {
    await mount(grouped())

    dragTo("alpha", middleOf("echo"))
    expect(marks(), "past its group's end: the last row of its own group").toEqual({ bravo: "after" })
    pointer("pointerup", "alpha", middleOf("echo"))
    expect(sent).toEqual([{ form: "form-alpha", position: '{"after":"bravo"}', parent: "" }])

    submitEnd("form-alpha", ok)
    el("row-bravo").after(el("row-alpha"))
    lay()
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Alpha moved after Bravo.")

    dragTo("echo", middleOf("charlie"))
    pointer("pointermove", "echo", topEdge("zero"))
    expect(marks(), "a row alone in its run has nowhere to go: the row before the groups is in another").toEqual({})
    pointer("pointerup", "echo", topEdge("zero"))
    dragTo("zero", bottomEdge("echo"))
    expect(marks(), "nor has the row before them").toEqual({})
    pointer("pointerup", "zero", bottomEdge("echo"))
    expect(sent).toHaveLength(1)

    dragTo("delta", topOf("bravo") - 100)
    expect(marks(), "the first row of its own group").toEqual({ charlie: "before" })
    pointer("pointermove", "delta", middleOf("charlie"))
    expect(marks(), "and it goes under a row of its group").toEqual({ charlie: "on" })
    pointer("pointercancel", "delta", middleOf("charlie"))
  })

  it("scrolls the box around the tree while the pointer is near its edge", async () => {
    await mount(`<div id="box" style="overflow-y: auto">${movingTree(nodes())}</div>`)
    const box = el("box")
    let scrollTop = 0

    Object.defineProperty(box, "scrollHeight", { configurable: true, get: () => 1000 })
    Object.defineProperty(box, "clientHeight", { configurable: true, get: () => 200 })
    Object.defineProperty(box, "scrollTop", { configurable: true, get: () => scrollTop, set: (value) => { scrollTop = Math.max(0, Math.min(800, value)) } })
    box.getBoundingClientRect = () => ({ top: 0, bottom: 200, left: 0, right: 300 })
    // The rows move up under a pointer that rests as the box scrolls.
    for (const row of document.querySelectorAll("[data-slot='tree-item']")) {
      const laid = row.getBoundingClientRect

      row.getBoundingClientRect = () => {
        const { top, bottom } = laid()

        return { top: top - scrollTop, bottom: bottom - scrollTop, left: 0, right: 300 }
      }
    }

    dragTo("alpha", 195)
    expect(marks(), "at two's top edge as the pointer arrives").toEqual({ two: "before" })

    await vi.waitFor(() => expect(scrollTop, "scrolled down at the bottom edge").toBeGreaterThan(120), { timeout: 2000 })
    expect(marks(), "and the drop is read again under the pointer, which now rests past delta").toEqual({ delta: "after" })

    pointer("pointerup", "alpha", 195)
    expect(sent).toEqual([{ form: "form-alpha", position: '{"after":"delta"}', parent: "" }])
  })

  it("stops scrolling the page when the row is set down", async () => {
    await mount()
    let page = 0
    const root = document.scrollingElement ?? document.documentElement
    const kept = Object.getOwnPropertyDescriptor(window, "innerHeight")

    Object.defineProperty(root, "scrollTop", { configurable: true, get: () => page, set: (value) => { page = Math.max(0, value) } })
    Object.defineProperty(root, "scrollHeight", { configurable: true, get: () => 5000 })
    Object.defineProperty(root, "clientHeight", { configurable: true, get: () => 600 })
    Object.defineProperty(window, "innerHeight", { configurable: true, value: 600 })

    try {
      dragTo("alpha", 590)
      await vi.waitFor(() => expect(page, "the page scrolls at its bottom edge").toBeGreaterThan(0), { timeout: 2000 })

      pointer("pointercancel", "alpha", 590)
      const stopped = page
      await new Promise((resolve) => setTimeout(resolve, 80))
      expect(page, "the drag's end is the scrolling's end").toBe(stopped)
    } finally {
      delete root.scrollTop
      delete root.scrollHeight
      delete root.clientHeight
      if (kept) Object.defineProperty(window, "innerHeight", kept)
    }
  })

  it("leaves a tree nested in a row to itself", async () => {
    const inner = movingTree([moveRow("xray", { down: "yankee", tabindex: "0" }), moveRow("yankee", { up: "xray" })], { id: "inner" })
      .replaceAll('id="status"', 'id="inner-status"')
    await mount(movingTree([moveRow("alpha", { tabindex: "0" })]).replace("<span data-slot=\"tree-item-label\">Alpha</span>", `<div>${inner}</div>`))

    el("down-xray").click()

    expect(el("inner").getAttribute("aria-busy")).toBe("true")
    expect(el("tree").hasAttribute("aria-busy"), "the outer tree is not busy").toBe(false)
  })

  it("leaves nothing behind when it disconnects with a row held", async () => {
    await mount()
    const controller = application.getControllerForElementAndIdentifier(el("tree"), IDENTIFIER)

    pointer("pointerdown", "alpha", middleOf("alpha"))
    el("tree").remove()
    await nextFrame()

    const escape = new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true })
    document.dispatchEvent(escape)
    expect(escape.defaultPrevented, "the drag's key listener went with it").toBe(false)
    expect(hasScope(controller)).toBe(false)
  })

  it("holds no row when it comes back to the page after leaving it with one held", async () => {
    await mount()
    const tree = el("tree")

    dragTo("alpha", bottomEdge("delta"))
    tree.remove()
    await nextFrame()
    el("host").append(tree)
    await nextFrame()

    expect([tree.hasAttribute("data-dragging"), el("row-alpha").hasAttribute("data-dragging")]).toEqual([false, false])
    expect(marks()).toEqual({})

    pointer("pointerdown", "charlie", middleOf("charlie"))
    expect(el("row-charlie").hasAttribute("data-dragging"), "another row can be taken up").toBe(true)
    pointer("pointercancel", "charlie", middleOf("charlie"))
  })
})
