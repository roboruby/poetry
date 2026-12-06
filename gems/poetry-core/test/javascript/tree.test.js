import { beforeEach, describe, expect, it } from "vitest"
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
