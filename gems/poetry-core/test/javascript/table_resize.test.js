import { beforeEach, describe, expect, it } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"

// Columns a person sizes, on the Table: a handle in a header cell is
// dragged, or takes the arrow keys, Home, End, Enter and a double click,
// and its column widens or narrows while the table grows or shrinks with
// it. jsdom lays nothing out, so each cell here answers a measurement
// with the width written on it, or with the width the server's layout
// would give it; that the widths drawn are the widths written is proven
// in Chrome. Held here: when the widths are first written down, the
// arithmetic of a change (one column, the table, the last column), the
// bounds, the keys both ways round, what the host is told, what a morph
// may and may not take back, and that a handle says the width its column
// is drawn at each time the page draws it at another.

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))

const IDENTIFIER = "poetry--core--table-resize"

const el = (id) => document.getElementById(id)

const WIRING = [
  `pointerdown->${IDENTIFIER}#dragStart`, `pointermove->${IDENTIFIER}#dragMove`,
  `pointerup->${IDENTIFIER}#dragEnd`, `pointercancel->${IDENTIFIER}#dragEnd`,
  `keydown->${IDENTIFIER}#keydown`, `dblclick->${IDENTIFIER}#reset`
].join(" ")

// A header cell with its handle, as the server renders it: the handle
// says the floor until the controller reads the column.
const head = (id, { min = null, max = null, named = true, handle = true } = {}) => `
  <th id="${id}">${id}${handle ? `
    <div id="${id}-handle" data-slot="table-resizer" role="separator" tabindex="0" aria-orientation="vertical"
         aria-label="Resize ${id}" aria-valuenow="${min ?? 48}" aria-valuemin="${min ?? 48}" aria-valuemax="${max ?? 800}"
         ${named ? `data-column="${id}"` : ""} ${min ? `data-min-size="${min}"` : ""} ${max ? `data-max-size="${max}"` : ""}
         data-action="${WIRING}"></div>` : ""}
  </th>`

const table = (id, heads, { text = null, body = "" } = {}) => `
  <table id="${id}" data-controller="${IDENTIFIER}" ${text ? `data-${IDENTIFIER}-text-value="${text}"` : ""}
         data-action="turbo:morph-element->${IDENTIFIER}#refresh turbo:before-morph-attribute->${IDENTIFIER}#keep">
    <thead><tr id="${id}-heads">${heads.join("")}</tr></thead>
    <tbody>${body}</tbody>
  </table>`

// name (120 to 300 pixels), kind (no bounds of its own) and size, the last.
const COLUMNS = [head("name", { min: 120, max: 300 }), head("kind"), head("size")]

// The widths the server's layout gives each column, and the widths a
// test finds them at: it may draw a column another way.
const SERVED = Object.freeze({ name: 200, kind: 150, size: 100, pick: 40, extra: 80, inner: 60 })
const NATURAL = { ...SERVED }

// The width of the table's container. A table is never drawn narrower
// than it; at 0 the table is as wide as the width written on it.
let room = 0

// A cell measures as the width written on it. With none written it
// measures as the server laid it out. Under a fixed layout the last cell
// of a row measures as what the table leaves it once the other cells
// have their widths: the table's own width, or its container's when that
// is wider.
function measure(cell) {
  const table = cell.closest("table")
  const cells = Array.from(cell.parentElement.cells)

  if (parseFloat(cell.style.width)) return parseFloat(cell.style.width)
  if (table.style.tableLayout !== "fixed" || cell !== cells.at(-1)) return NATURAL[cell.id] || 0

  return Math.max(parseFloat(table.style.width), room) - cells.slice(0, -1).reduce((sum, other) => sum + measure(other), 0)
}

function layOut() {
  for (const cell of document.querySelectorAll("th, td")) cell.getBoundingClientRect = () => ({ width: measure(cell) })
}

// jsdom has no ResizeObserver. This one reports as a browser does when
// it draws a frame: each cell it watches that measures another width
// than the one it last reported for it.
class Sizes {
  static live = []

  constructor(report) {
    this.report = report
    this.seen = new Map()
    Sizes.live.push(this)
  }

  observe(element) { this.seen.set(element, null) }

  disconnect() { this.seen.clear() }
}

// The page draws a frame.
function draw() {
  for (const sizes of Sizes.live) {
    for (const [element, last] of sizes.seen) {
      const width = element.getBoundingClientRect().width

      if (width === last) continue

      sizes.seen.set(element, width)
      sizes.report([{ target: element, contentRect: { width, height: 0 } }])
    }
  }
}

// The cells being watched, by id, in the order they were first watched.
const watched = () => Sizes.live.flatMap((sizes) => Array.from(sizes.seen.keys())).map((element) => element.id)

const pointer = (type, id, { x = 0, pointerId = 1, button = 0, pointerType = "touch" } = {}) => {
  const event = new MouseEvent(type, { bubbles: true, cancelable: true, clientX: x, button })

  Object.defineProperty(event, "pointerId", { value: pointerId })
  Object.defineProperty(event, "pointerType", { value: pointerType })
  el(`${id}-handle`).dispatchEvent(event)
}

// A whole drag of a handle by so many pixels.
const drag = (id, by) => {
  pointer("pointerdown", id, { x: 500 })
  pointer("pointermove", id, { x: 500 + by })
  pointer("pointerup", id, { x: 500 + by })
}

const key = (id, name, modifiers = {}) => {
  const event = new KeyboardEvent("keydown", { key: name, bubbles: true, cancelable: true, ...modifiers })

  el(`${id}-handle`).dispatchEvent(event)
  return event
}

// What is written: each header cell's width and the table's.
const written = (root = "files") =>
  [...Array.from(el(`${root}-heads`).cells).map((cell) => cell.style.width), el(root).style.width]

// What a handle says of its column.
const says = (id) => [el(`${id}-handle`).getAttribute("aria-valuenow"), el(`${id}-handle`).getAttribute("aria-valuetext")]

// The bounds a handle says its column's width lies between.
const bounds = (id) => [el(`${id}-handle`).getAttribute("aria-valuemin"), el(`${id}-handle`).getAttribute("aria-valuemax")]

describe("poetry--core--table-resize", () => {
  let application
  let raised
  let captured

  beforeEach(async () => {
    document.body.innerHTML = `<div id="host"></div>`
    captured = []
    Sizes.live = []
    globalThis.ResizeObserver = Sizes
    Element.prototype.setPointerCapture = function (pointerId) { captured.push([this.id, pointerId]) }
    application = Application.start()
    registerPoetryControllers(application)
    raised = []
    application.handleError = (error) => raised.push(error)
    await nextFrame()
    return async () => {
      el("host")?.replaceChildren()
      await nextFrame()
      application.stop()
      delete Element.prototype.setPointerCapture
      delete globalThis.ResizeObserver
      room = 0
      Object.assign(NATURAL, SERVED)
    }
  })

  async function mount(heads = COLUMNS, { dir = null, ...options } = {}) {
    el("host").innerHTML = `<div id="wrapper" ${dir ? `dir="${dir}"` : ""}>${table("files", heads, options)}</div>`
    layOut()
    // The cells answer measurements only now: the controller that connected
    // with the markup reads them again, as it does after a morph.
    el("files").dispatchEvent(new CustomEvent("turbo:morph-element", { bubbles: true }))
    await nextFrame()
  }

  // Every resize event the wrapper hears: the cell it came from and what it said.
  function heard() {
    const events = []

    el("wrapper").addEventListener("poetry:table:resize", (event) => events.push([event.target.id, event.detail]))
    return events
  }

  describe("before a handle is used", () => {
    it("each handle says its column's drawn width, in a number and in words, and nothing is written", async () => {
      await mount()

      expect(says("name")).toEqual(["200", "200 pixels"])
      expect(says("kind")).toEqual(["150", "150 pixels"])
      expect(says("size")).toEqual(["100", "100 pixels"])
      expect(written()).toEqual(["", "", "", ""])
      expect(el("files").style.tableLayout).toBe("")
      expect(raised).toEqual([])
    })

    it("a handle a stream brings says its column's width, and the one it took the place of is let go", async () => {
      await mount()
      el("name").outerHTML = head("name", { min: 120, max: 300 })
      layOut()
      await nextFrame()
      expect(says("name")).toEqual(["200", "200 pixels"])
      expect(watched().sort()).toEqual(["kind", "name", "size"])

      NATURAL.name = 240
      draw()
      expect(says("name")).toEqual(["240", "240 pixels"])
      expect(raised).toEqual([])
    })

    it("says the width in the words it is given", async () => {
      await mount(COLUMNS, { text: "%{width} px wide" })

      expect(says("name")).toEqual(["200", "200 px wide"])
    })

    it("rounds a width drawn between two pixels", async () => {
      NATURAL.kind = 150.6
      await mount()
      NATURAL.kind = 150

      expect(says("kind")).toEqual(["151", "151 pixels"])
    })
  })

  describe("what a handle says, each time the page draws its column at another width", () => {
    it("follows the column as the window narrows, on a table no one has sized", async () => {
      await mount()
      draw()

      Object.assign(NATURAL, { name: 90, kind: 80, size: 70 })
      draw()

      expect(says("name")).toEqual(["90", "90 pixels"])
      expect(says("kind")).toEqual(["80", "80 pixels"])
      expect(says("size")).toEqual(["70", "70 pixels"])
      expect(written()).toEqual(["", "", "", ""])
    })

    it("is the width drawn for a handle no one used, once another has been", async () => {
      await mount()
      Object.assign(NATURAL, { name: 90, kind: 80, size: 70 })
      draw()

      key("name", "ArrowRight")
      draw()

      expect(written()).toEqual(["100px", "80px", "", "250px"])
      expect(says("name")).toEqual(["100", "100 pixels"])
      expect(says("kind")).toEqual(["80", "80 pixels"])
      expect(says("size")).toEqual(["70", "70 pixels"])
    })

    it("is what the container leaves the last column, when a column beside it is narrowed", async () => {
      room = 450 // the table fills its container
      await mount()

      drag("name", -40)
      draw()

      expect(written()).toEqual(["160px", "150px", "", "410px"])
      expect(says("name")).toEqual(["160", "160 pixels"])
      expect(says("size")).toEqual(["140", "140 pixels"])
    })

    it("follows the last column as the window widens and narrows, on a table that has been sized", async () => {
      await mount()
      key("name", "ArrowRight")
      draw()

      expect(says("size")).toEqual(["100", "100 pixels"])

      room = 900
      draw()

      expect(says("size")).toEqual(["540", "540 pixels"])
      expect(says("name")).toEqual(["210", "210 pixels"])
      expect(written()).toEqual(["210px", "150px", "", "460px"])

      room = 300
      draw()

      expect(says("size")).toEqual(["100", "100 pixels"])
    })

    it("lies between the bounds it says: a column drawn past one of its own is that bound until it comes in", async () => {
      await mount()

      expect(bounds("name")).toEqual(["120", "300"])

      Object.assign(NATURAL, { name: 412.4, size: 30 })
      draw()

      expect(says("name")).toEqual(["412", "412 pixels"])
      expect(bounds("name")).toEqual(["120", "412"])
      expect(says("size")).toEqual(["30", "30 pixels"])
      expect(bounds("size")).toEqual(["30", "800"])

      key("name", "End") // in to its widest
      key("size", "Home") // out to its narrowest

      expect(bounds("name")).toEqual(["120", "300"])
      expect(bounds("size")).toEqual(["48", "800"])
    })

    it("of the last column is no more than the maximum it says, as wide as the container leaves it", async () => {
      await mount()
      key("name", "ArrowRight")
      room = 1252
      draw()

      expect(says("size")).toEqual(["892", "892 pixels"])
      expect(bounds("size")).toEqual(["48", "892"])

      room = 0
      draw()

      expect(says("size")).toEqual(["100", "100 pixels"])
      expect(bounds("size")).toEqual(["48", "800"])
    })


    it("leaves a column with no handle unwatched", async () => {
      await mount([head("pick", { handle: false }), head("name"), head("size")])

      expect(watched()).toEqual(["name", "size"])
    })

    it("after a morph, watches the cell it put in a column's place and a column it added, and lets go of the cell it took away", async () => {
      await mount()
      drag("name", 40)

      const before = el("kind")

      before.outerHTML = head("kind")
      el("kind").insertAdjacentHTML("afterend", head("extra"))
      layOut()
      el("files").dispatchEvent(new CustomEvent("turbo:morph-element", { bubbles: true }))
      await nextFrame()

      expect(watched()).toEqual(["name", "kind", "extra", "size"])
      expect(Sizes.live.some((sizes) => sizes.seen.has(before))).toBe(false)

      Object.assign(NATURAL, { kind: 140, extra: 95 })
      draw()

      expect(says("kind")).toEqual(["140", "140 pixels"])
      expect(says("extra")).toEqual(["95", "95 pixels"])
      expect(says("size")).toEqual(["15", "15 pixels"]) // 490 less 240, 140 and 95
    })

    it("is watched while the table is on the page: nothing is once it is taken off, and all is again once it is put back", async () => {
      await mount()

      const files = el("files")

      expect(watched()).toEqual(["name", "kind", "size"])

      files.remove()
      await nextFrame()

      expect(watched()).toEqual([])

      el("wrapper").append(files)
      await nextFrame()

      expect(watched()).toEqual(["name", "kind", "size"])

      NATURAL.kind = 120
      draw()

      expect(says("kind")).toEqual(["120", "120 pixels"])
      expect(raised).toEqual([])
    })

    it("where a browser reports no sizes, is the width drawn when the page loaded, and the width a key or a drag wrote", async () => {
      delete globalThis.ResizeObserver
      await mount()

      expect(says("size")).toEqual(["100", "100 pixels"])

      key("name", "ArrowRight")

      expect(says("name")).toEqual(["210", "210 pixels"])
      expect(raised).toEqual([])
    })
  })

  describe("the first press", () => {
    it("writes the drawn widths down: every cell but the last, the table as their sum, and a fixed layout", async () => {
      await mount()

      pointer("pointerdown", "kind", { x: 500 })

      expect(written()).toEqual(["200px", "150px", "", "450px"])
      expect(el("files").style.tableLayout).toBe("fixed")
      expect(raised).toEqual([])
    })

    it("holds the pointer and marks the handle held until the pointer is let go", async () => {
      await mount()

      pointer("pointerdown", "kind", { x: 500, pointerId: 7 })

      expect(captured).toEqual([["kind-handle", 7]])
      expect(el("kind-handle").hasAttribute("data-resizing")).toBe(true)
      expect(el("name-handle").hasAttribute("data-resizing")).toBe(false)

      pointer("pointerup", "kind", { x: 500, pointerId: 7 })

      expect(el("kind-handle").hasAttribute("data-resizing")).toBe(false)
    })

    it("writes the widths down once: a second press keeps what a drag has written", async () => {
      await mount()
      drag("name", 40)

      NATURAL.kind = 999 // a measurement now would read this
      pointer("pointerdown", "kind", { x: 500 })
      NATURAL.kind = 150

      expect(written()).toEqual(["240px", "150px", "", "490px"])
    })

    it("reads a width it has written from where it wrote it: a key or a drag measures the last column alone, which has none written", async () => {
      await mount()
      pointer("pointerdown", "name", { x: 500 })
      pointer("pointerup", "name", { x: 500 })

      const events = heard()

      for (const id of ["name", "kind"]) {
        el(id).getBoundingClientRect = () => { throw new Error(`${id} was measured`) }
      }
      key("name", "ArrowRight")
      key("size", "ArrowRight")
      drag("kind", 5)

      expect(written()).toEqual(["210px", "155px", "", "475px"])
      expect(says("name")).toEqual(["210", "210 pixels"])
      expect(says("kind")).toEqual(["155", "155 pixels"])
      expect(events.map(([id, detail]) => [id, detail.width])).toEqual([["name", 210], ["size", 110], ["kind", 155]])
      expect(raised).toEqual([])
    })

    it("a mouse button other than the main one starts nothing", async () => {
      await mount()

      pointer("pointerdown", "kind", { x: 500, button: 2, pointerType: "mouse" })
      pointer("pointermove", "kind", { x: 560 })

      expect(written()).toEqual(["", "", "", ""])
      expect(el("kind-handle").hasAttribute("data-resizing")).toBe(false)
      expect(captured).toEqual([])
    })

    it("the main mouse button, and any button of a pen or a finger, starts a drag", async () => {
      await mount()

      pointer("pointerdown", "kind", { x: 500, button: 0, pointerType: "mouse" })
      pointer("pointerup", "kind", { x: 500 })
      pointer("pointerdown", "name", { x: 500, button: 2, pointerType: "pen", pointerId: 3 })

      expect(captured).toEqual([["kind-handle", 1], ["name-handle", 3]])
    })
  })

  describe("a drag", () => {
    it("widens the column by what the pointer moved, grows the table by the same, and leaves the other columns", async () => {
      await mount()

      const events = heard()

      pointer("pointerdown", "name", { x: 500 })
      pointer("pointermove", "name", { x: 540 })

      expect(written()).toEqual(["240px", "150px", "", "490px"])
      expect(says("name")).toEqual(["240", "240 pixels"])
      expect(says("kind")).toEqual(["150", "150 pixels"])
      expect(says("size")).toEqual(["100", "100 pixels"]) // what the table's width leaves it
      expect(events).toEqual([["name", { column: "name", width: 240, widths: { name: 240, kind: 150, size: 100 } }]])
      expect(raised).toEqual([])
    })

    it("follows the pointer from where the drag began, back as well as out", async () => {
      await mount()

      pointer("pointerdown", "name", { x: 500 })
      pointer("pointermove", "name", { x: 560 })
      pointer("pointermove", "name", { x: 470 })

      expect(written()).toEqual(["170px", "150px", "", "420px"])
    })

    it("stops at the column's narrowest and at its widest", async () => {
      await mount()

      pointer("pointerdown", "name", { x: 500 })
      pointer("pointermove", "name", { x: 0 })

      expect(written()).toEqual(["120px", "150px", "", "370px"])

      pointer("pointermove", "name", { x: 5000 })

      expect(written()).toEqual(["300px", "150px", "", "550px"])
    })

    it("a handle that names no bounds stops at 48 and at 800 pixels", async () => {
      await mount()

      pointer("pointerdown", "kind", { x: 500 })
      pointer("pointermove", "kind", { x: 0 })

      expect(written()).toEqual(["200px", "48px", "", "348px"])

      pointer("pointermove", "kind", { x: 5000 })

      expect(written()).toEqual(["200px", "800px", "", "1100px"])
    })

    it("of the last column changes the table's width alone: its own cell is given none", async () => {
      await mount()

      const events = heard()

      drag("size", 30)

      expect(written()).toEqual(["200px", "150px", "", "480px"])
      expect(events).toEqual([["size", { column: "size", width: 130, widths: { name: 200, kind: 150, size: 130 } }]])

      draw()

      expect(says("size")).toEqual(["130", "130 pixels"])

      drag("size", -500) // down to its floor
      draw()

      expect(written()).toEqual(["200px", "150px", "", "398px"])
      expect(says("size")).toEqual(["48", "48 pixels"])
    })

    it("ends when the pointer is let go: a move after that changes nothing", async () => {
      await mount()

      drag("name", 40)
      pointer("pointermove", "name", { x: 900 })

      expect(written()).toEqual(["240px", "150px", "", "490px"])
    })

    it("ends when the pointer is cancelled, too", async () => {
      await mount()

      pointer("pointerdown", "name", { x: 500 })
      pointer("pointercancel", "name", { x: 500 })
      pointer("pointermove", "name", { x: 900 })

      expect(written()).toEqual(["200px", "150px", "", "450px"])
      expect(el("name-handle").hasAttribute("data-resizing")).toBe(false)
    })

    it("follows the pointer that began it and no other", async () => {
      await mount()

      pointer("pointerdown", "name", { x: 500, pointerId: 1 })
      pointer("pointermove", "name", { x: 900, pointerId: 2 })
      pointer("pointerup", "name", { x: 900, pointerId: 2 })

      expect(written()).toEqual(["200px", "150px", "", "450px"])
      expect(el("name-handle").hasAttribute("data-resizing")).toBe(true)

      pointer("pointermove", "name", { x: 520, pointerId: 1 })

      expect(written()).toEqual(["220px", "150px", "", "470px"])
    })

    it("tells the host at each change, and nothing when the width stays as it is", async () => {
      await mount()

      const events = heard()

      pointer("pointerdown", "name", { x: 500 })
      pointer("pointermove", "name", { x: 500 }) // no further
      pointer("pointermove", "name", { x: 510 })
      pointer("pointermove", "name", { x: 520 })
      pointer("pointermove", "name", { x: 520 }) // the same place again
      pointer("pointermove", "name", { x: 9000 })
      pointer("pointermove", "name", { x: 9500 }) // already at its widest

      expect(events.map(([, detail]) => detail.width)).toEqual([210, 220, 300])
    })

    it("where text runs right to left, a move to the left widens the column", async () => {
      await mount(COLUMNS, { dir: "rtl" })

      pointer("pointerdown", "name", { x: 500 })
      pointer("pointermove", "name", { x: 460 })

      expect(written()).toEqual(["240px", "150px", "", "490px"])

      pointer("pointermove", "name", { x: 530 })

      expect(written()).toEqual(["170px", "150px", "", "420px"])
    })

    it("a move with no drag begun does nothing", async () => {
      await mount()

      pointer("pointermove", "name", { x: 900 })
      pointer("pointerup", "name", { x: 900 })

      expect(written()).toEqual(["", "", "", ""])
      expect(raised).toEqual([])
    })
  })

  // The table is written 450 wide in a container 600 wide, so the last
  // column is drawn 250 wide where the table's own width leaves it 100.
  describe("the last column, while the container leaves it more than the table's width does", () => {
    const slack = async () => {
      await mount()
      pointer("pointerdown", "name", { x: 500 })
      pointer("pointerup", "name", { x: 500 })
      room = 600
      draw()

      expect(says("size")).toEqual(["250", "250 pixels"])

      return heard()
    }

    it("is not narrowed: a key or a drag inward writes nothing and tells the host nothing", async () => {
      const events = await slack()

      for (const name of ["ArrowLeft", "Home", "Enter"]) key("size", name)
      drag("size", -40)
      draw()

      expect(written()).toEqual(["200px", "150px", "", "450px"])
      expect(says("size")).toEqual(["250", "250 pixels"])
      expect(events).toEqual([])
    })

    it("widens from the width it is drawn at, and the table with it, past the container", async () => {
      const events = await slack()

      key("size", "ArrowRight")

      expect(written()).toEqual(["200px", "150px", "", "610px"])
      expect(says("size")).toEqual(["260", "260 pixels"])

      drag("size", 30)

      expect(written()).toEqual(["200px", "150px", "", "640px"])
      expect(says("size")).toEqual(["290", "290 pixels"])

      key("size", "End")

      expect(written()).toEqual(["200px", "150px", "", "1150px"])
      expect(events.map(([, detail]) => detail.width)).toEqual([260, 290, 800])
    })

    it("comes in as far as the container lets it, and is told at the width it is drawn", async () => {
      const events = await slack()

      drag("size", 5)
      key("size", "ArrowLeft")

      expect(written()).toEqual(["200px", "150px", "", "600px"])
      expect(says("size")).toEqual(["250", "250 pixels"])

      key("size", "ArrowLeft")

      expect(events.map(([, detail]) => detail.width)).toEqual([255, 250])
    })

    it("is told at the width it is drawn when a column beside it is sized", async () => {
      const events = await slack()

      key("name", "ArrowLeft")

      expect(events).toEqual([["name", { column: "name", width: 190, widths: { name: 190, kind: 150, size: 260 } }]])
    })

    it("wider than its widest, stays as it is under End and Right", async () => {
      const events = await slack()

      room = 1242
      draw()
      key("size", "End")
      key("size", "ArrowRight")

      expect(says("size")).toEqual(["892", "892 pixels"])
      expect(written()).toEqual(["200px", "150px", "", "450px"])
      expect(events).toEqual([])
    })
  })

  // name is held between 120 and 300 pixels. A page can still draw it
  // outside them (a long value, a narrow window): a bound then stops the
  // column going further out, and never moves it by itself.
  describe("a column the page drew outside its bounds", () => {
    it("wider than its widest: a press does not pull it in, and a drag narrows it or brings it back, never further out", async () => {
      NATURAL.name = 400
      await mount()

      const events = heard()

      pointer("pointerdown", "name", { x: 500 })
      pointer("pointermove", "name", { x: 500 })

      expect(written()).toEqual(["400px", "150px", "", "650px"])

      pointer("pointermove", "name", { x: 560 }) // further out: refused

      expect(written()).toEqual(["400px", "150px", "", "650px"])

      pointer("pointermove", "name", { x: 440 })

      expect(written()).toEqual(["340px", "150px", "", "590px"])

      pointer("pointermove", "name", { x: 520 }) // back, as far as where it stood

      expect(written()).toEqual(["400px", "150px", "", "650px"])

      pointer("pointermove", "name", { x: 0 })

      expect(written()).toEqual(["120px", "150px", "", "370px"])
      expect(events.map(([, detail]) => detail.width)).toEqual([340, 400, 120])
      expect(raised).toEqual([])
    })

    it("wider than its widest: Left narrows it, Right takes it no further out, and End brings it in to its widest", async () => {
      NATURAL.name = 400
      await mount()

      key("name", "ArrowRight")

      expect(written()).toEqual(["400px", "150px", "", "650px"])

      key("name", "ArrowLeft")
      key("name", "ArrowRight") // it stood at 390 when this key came

      expect(written()).toEqual(["390px", "150px", "", "640px"])

      key("name", "End")

      expect(written()).toEqual(["300px", "150px", "", "550px"])
    })

    it("narrower than its narrowest: Right widens it, Left takes it no further in, and Home brings it up to its narrowest", async () => {
      NATURAL.name = 100
      await mount()

      key("name", "ArrowLeft")

      expect(written()).toEqual(["100px", "150px", "", "350px"])

      key("name", "ArrowRight")
      key("name", "ArrowLeft") // it stood at 110 when this key came

      expect(written()).toEqual(["110px", "150px", "", "360px"])

      key("name", "Home")

      expect(written()).toEqual(["120px", "150px", "", "370px"])
    })
  })

  describe("the keys", () => {
    it("the arrow keys move the edge 10 pixels: Right widens, Left narrows", async () => {
      await mount()

      const events = heard()
      const right = key("kind", "ArrowRight")

      expect(written()).toEqual(["200px", "160px", "", "460px"])
      expect(right.defaultPrevented).toBe(true)

      key("kind", "ArrowLeft")
      key("kind", "ArrowLeft")

      expect(written()).toEqual(["200px", "140px", "", "440px"])
      expect(says("kind")).toEqual(["140", "140 pixels"])
      expect(events.map(([id, detail]) => [id, detail.column, detail.width])).toEqual([
        ["kind", "kind", 160], ["kind", "kind", 150], ["kind", "kind", 140]
      ])
      expect(raised).toEqual([])
    })

    it("where text runs right to left the two swap: Left widens, Right narrows", async () => {
      await mount(COLUMNS, { dir: "rtl" })

      key("kind", "ArrowLeft")

      expect(written()).toEqual(["200px", "160px", "", "460px"])

      key("kind", "ArrowRight")
      key("kind", "ArrowRight")

      expect(written()).toEqual(["200px", "140px", "", "440px"])
    })

    it("Home goes to the column's narrowest and End to its widest", async () => {
      await mount()

      expect(key("name", "Home").defaultPrevented).toBe(true)
      expect(written()).toEqual(["120px", "150px", "", "370px"])

      expect(key("name", "End").defaultPrevented).toBe(true)
      expect(written()).toEqual(["300px", "150px", "", "550px"])

      key("kind", "Home")
      key("size", "End")
      draw()

      expect(written()).toEqual(["300px", "48px", "", "1148px"])
      expect(says("size")).toEqual(["800", "800 pixels"])
    })

    it("an arrow stops at the bounds and then tells the host nothing more", async () => {
      await mount([head("name", { min: 195, max: 205 }), head("kind")])

      const events = heard()

      key("name", "ArrowRight")
      key("name", "ArrowRight")
      key("name", "ArrowLeft")
      key("name", "ArrowLeft")
      key("name", "ArrowLeft")

      expect(written()).toEqual(["195px", "", "345px"])
      expect(events.map(([, detail]) => detail.width)).toEqual([205, 195])
    })

    it("any other key is the browser's, and writes nothing", async () => {
      await mount()

      for (const name of ["Tab", "a", " ", "ArrowUp", "ArrowDown", "Escape", "PageUp", "constructor"]) {
        expect(key("name", name).defaultPrevented, name).toBe(false)
      }
      expect(written()).toEqual(["", "", "", ""])
      expect(raised).toEqual([])
    })

    it("a key held with Alt, Control or Command is the browser's", async () => {
      await mount()

      for (const modifier of ["altKey", "ctrlKey", "metaKey"]) {
        expect(key("name", "ArrowRight", { [modifier]: true }).defaultPrevented, modifier).toBe(false)
        expect(key("name", "Enter", { [modifier]: true }).defaultPrevented, modifier).toBe(false)
      }
      expect(written()).toEqual(["", "", "", ""])
      expect(key("name", "ArrowRight", { shiftKey: true }).defaultPrevented).toBe(true)
    })
  })

  describe("putting a column back", () => {
    it("a double click gives the column the width the server's layout gives it, and the table follows", async () => {
      await mount()
      drag("name", 60)
      drag("kind", -50)

      const events = heard()

      el("name-handle").dispatchEvent(new MouseEvent("dblclick", { bubbles: true }))

      expect(written()).toEqual(["200px", "100px", "", "400px"])
      expect(says("name")).toEqual(["200", "200 pixels"])
      expect(el("files").style.tableLayout).toBe("fixed")
      expect(events).toEqual([["name", { column: "name", width: 200, widths: { name: 200, kind: 100, size: 100 } }]])
      expect(raised).toEqual([])
    })

    it("Enter on the handle does the same", async () => {
      await mount()
      drag("kind", 70)

      const enter = key("kind", "Enter")

      expect(enter.defaultPrevented).toBe(true)
      expect(written()).toEqual(["200px", "150px", "", "450px"])
    })

    it("puts the last column back through the table's width", async () => {
      await mount()
      drag("size", 80)
      draw()

      expect(says("size")).toEqual(["180", "180 pixels"])

      key("size", "Enter")
      draw()

      expect(written()).toEqual(["200px", "150px", "", "450px"])
      expect(says("size")).toEqual(["100", "100 pixels"])
    })

    it("takes the server's width as it is, outside the column's own bounds too", async () => {
      await mount([head("name", { min: 220, max: 300 }), head("kind")])
      drag("name", 50)

      expect(written()).toEqual(["250px", "", "400px"])

      key("name", "Enter")

      expect(written()).toEqual(["200px", "", "350px"])
    })

    it("on a table no one has sized writes the widths down and tells the host nothing", async () => {
      await mount()

      const events = heard()

      el("kind-handle").dispatchEvent(new MouseEvent("dblclick", { bubbles: true }))

      expect(written()).toEqual(["200px", "150px", "", "450px"])
      expect(events).toEqual([])
    })
  })

  describe("what the host is told", () => {
    it("whole pixels, where a width falls between two", async () => {
      NATURAL.kind = 150.6
      await mount()

      const events = heard()

      key("kind", "ArrowRight") // the drawn width is written down, then moved
      NATURAL.kind = 150

      expect(written()[1]).toBe("160.6px")
      expect(says("kind")).toEqual(["161", "161 pixels"])
      expect(events).toEqual([["kind", { column: "kind", width: 161, widths: { name: 200, kind: 161, size: 100 } }]])
    })

    it("a handle with no name of its own is told as null and left out of the widths", async () => {
      await mount([head("name"), head("kind", { named: false }), head("size")])

      const events = heard()

      key("kind", "ArrowRight")
      key("name", "ArrowRight")

      expect(events).toEqual([
        ["kind", { column: null, width: 160, widths: { name: 200, size: 100 } }],
        ["name", { column: "name", width: 210, widths: { name: 210, size: 100 } }]
      ])
    })

    it("a column with no handle keeps the width written for it and is not among the widths", async () => {
      await mount([head("pick", { handle: false }), head("name"), head("size")])

      const events = heard()

      key("name", "ArrowRight")

      expect(written()).toEqual(["40px", "210px", "", "350px"])
      expect(events).toEqual([["name", { column: "name", width: 210, widths: { name: 210, size: 100 } }]])
    })

    it("the event reaches the page", async () => {
      await mount()

      let count = 0
      const counting = () => { count += 1 }

      document.addEventListener("poetry:table:resize", counting)
      key("name", "ArrowRight")
      document.removeEventListener("poetry:table:resize", counting)

      expect(count).toBe(1)
    })
  })

  describe("a table inside a cell", () => {
    it("keeps its own handles: the outer table neither reads nor names them", async () => {
      const inner = table("inner", [head("inner"), head("extra")])

      await mount(COLUMNS, { body: `<tr><td colspan="3">${inner}</td></tr>` })
      layOut()

      const events = heard()

      key("name", "ArrowRight")

      expect(events).toEqual([["name", { column: "name", width: 210, widths: { name: 210, kind: 150, size: 100 } }]])
      expect(written("inner")).toEqual(["", "", ""])

      key("inner", "ArrowRight")

      expect(written("inner")).toEqual(["70px", "", "150px"])
      expect(written()).toEqual(["210px", "150px", "", "460px"])
      expect(events.at(-1)).toEqual(["inner", { column: "inner", width: 70, widths: { inner: 70, extra: 80 } }])
      expect(raised).toEqual([])
    })
  })

  describe("under a morph", () => {
    const before = (id, attributeName) => {
      const event = new CustomEvent("turbo:before-morph-attribute", {
        bubbles: true, cancelable: true, detail: { attributeName, mutationType: "removed" }
      })

      el(id).dispatchEvent(event)
      return event.defaultPrevented
    }

    it("keeps the style attributes that hold the widths: the table's and its header cells'", async () => {
      await mount()
      drag("name", 40)

      expect(before("files", "style")).toBe(true)
      expect(before("name", "style")).toBe(true)
      expect(before("kind", "style")).toBe(true)
      expect(before("size", "style")).toBe(true)
    })

    it("lets every other attribute follow the server", async () => {
      await mount()
      drag("name", 40)

      expect(before("files", "class")).toBe(false)
      expect(before("name", "class")).toBe(false)
      expect(before("name-handle", "aria-valuenow")).toBe(false)
    })

    it("lets the style of anything else follow the server: a handle, a row, a body cell", async () => {
      await mount(COLUMNS, { body: `<tr id="row" style="--depth: 1"><td id="cell" style="color: red">x</td></tr>` })
      drag("name", 40)

      expect(before("name-handle", "style")).toBe(false)
      expect(before("files-heads", "style")).toBe(false)
      expect(before("row", "style")).toBe(false)
      expect(before("cell", "style")).toBe(false)
    })

    it("keeps nothing of a table no one has sized", async () => {
      await mount()

      expect(before("files", "style")).toBe(false)
      expect(before("name", "style")).toBe(false)
    })

    it("leaves the cells of a table inside a cell to that table", async () => {
      const inner = table("inner", [head("inner"), head("extra")])

      await mount(COLUMNS, { body: `<tr><td id="holder" colspan="3">${inner}</td></tr>` })
      drag("name", 40)

      // The outer table is sized and the inner one is not: nothing of the inner one is kept.
      expect(before("inner", "style")).toBe(false)
      expect(before("extra", "style")).toBe(false)
      expect(before("holder", "style")).toBe(false)

      key("inner", "ArrowRight")

      expect(before("inner", "style")).toBe(true)
      expect(before("extra", "style")).toBe(true)
      expect(before("holder", "style")).toBe(false)
    })

    it("an event that names no attribute keeps nothing", async () => {
      await mount()
      drag("name", 40)

      const event = new CustomEvent("turbo:before-morph-attribute", { bubbles: true, cancelable: true })

      el("name").dispatchEvent(event)

      expect(event.defaultPrevented).toBe(false)
      expect(raised).toEqual([])
    })

    it("says each column's width again once the morph has put the server's words back", async () => {
      await mount()
      drag("name", 40)

      el("name-handle").setAttribute("aria-valuenow", "120")
      el("name-handle").removeAttribute("aria-valuetext")
      el("size-handle").setAttribute("aria-valuenow", "48")
      el("files").dispatchEvent(new CustomEvent("turbo:morph-element", { bubbles: true }))
      await nextFrame()

      expect(says("name")).toEqual(["240", "240 pixels"])
      expect(says("size")).toEqual(["100", "100 pixels"])
      expect(written()).toEqual(["240px", "150px", "", "490px"])
    })

    it("answers a burst of morphed elements once", async () => {
      await mount()

      const said = []
      const observer = new MutationObserver((records) => said.push(...records.map((record) => record.target.id)))

      observer.observe(el("files"), { attributes: true, subtree: true, attributeFilter: ["aria-valuenow"] })
      for (const id of ["name", "kind", "size", "files"]) {
        el(id).dispatchEvent(new CustomEvent("turbo:morph-element", { bubbles: true }))
      }
      await nextFrame()
      observer.disconnect()

      expect(said).toEqual(["name-handle", "kind-handle", "size-handle"])
    })

    it("answers the next morph too", async () => {
      await mount()
      el("files").dispatchEvent(new CustomEvent("turbo:morph-element", { bubbles: true }))
      await nextFrame()

      el("kind-handle").setAttribute("aria-valuenow", "48")
      el("files").dispatchEvent(new CustomEvent("turbo:morph-element", { bubbles: true }))
      await nextFrame()

      expect(says("kind")).toEqual(["150", "150 pixels"])
    })

    it("sizes a column the server added since: it starts from the width it is drawn at", async () => {
      await mount()
      drag("name", 40)

      el("kind").insertAdjacentHTML("afterend", head("extra"))
      layOut()
      el("files").dispatchEvent(new CustomEvent("turbo:morph-element", { bubbles: true }))
      await nextFrame()

      expect(says("extra")).toEqual(["80", "80 pixels"])
      expect(says("size")).toEqual(["20", "20 pixels"]) // what the table's width leaves, the new column counted

      const events = heard()

      key("extra", "ArrowRight")

      expect(written()).toEqual(["240px", "150px", "90px", "", "500px"])
      expect(events).toEqual([
        ["extra", { column: "extra", width: 90, widths: { name: 240, kind: 150, extra: 90, size: 20 } }]
      ])
      expect(raised).toEqual([])
    })
  })
})
