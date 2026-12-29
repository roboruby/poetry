import { Controller } from "@hotwired/stimulus"
import { useMeasure } from "@poetry/controllers/behaviors/measure"
import { useMutation } from "@poetry/controllers/behaviors/mutation"
import { directionOf } from "@poetry/controllers/helpers/direction"
import { teardown } from "@poetry/controllers/helpers/scope"

const EVENT_PREFIX = "poetry:table"

// A column's handle, in its header cell.
const HANDLE = "[data-slot='table-resizer']"

const KEY_STEP = 10 // pixels an arrow key moves a column's edge
const DEFAULT_MIN = 48 // the narrowest a column goes when its handle names no floor
const DEFAULT_MAX = 800 // the widest, when it names no ceiling

/**
 * Columns a person sizes, on the Table. A header cell holds a handle at
 * its end edge: a focusable separator. Dragging it, or pressing the arrow
 * keys on it, widens or narrows its column, and the table grows or
 * shrinks with it, scrolling sideways in its container once it is wider
 * than the container. The next column never gives up its width.
 *
 * - Until a handle is first used, the table is laid out as the server
 *   rendered it. The first press or key reads every column's drawn width
 *   and writes it down: each header cell but the last gets its width, the
 *   table gets their sum, and the table's layout is fixed from then on.
 *   The last column is whatever the table's width leaves it, so while the
 *   table is narrower than its container (it keeps a minimum width of the
 *   container's), the last column takes the slack and no gap opens. A
 *   gesture on the last column starts from the width it is drawn at,
 *   slack and all: wider, it takes the table past its container; narrower
 *   than the container leaves it, it cannot be drawn, so nothing is
 *   written and nothing is told.
 * - Widths are written through the style object, never as a style
 *   attribute's text, which a Content Security Policy refuses.
 * - The arrow keys move the edge 10 pixels (Left and Right swap where
 *   text runs right to left), Home and End go to the column's narrowest
 *   and widest, and Enter or a double click puts back the width the
 *   server's layout gives the column. A pointer that cannot drag has the
 *   keys.
 * - A handle names its bounds in data-min-size and data-max-size (48 and
 *   800 pixels when it names none), and says its column's width in
 *   aria-valuenow and, in words, in aria-valuetext. While it is held it
 *   wears data-resizing. A column the page drew outside its bounds is
 *   not pulled in until a person moves it: it can come in, never go
 *   further out. Until it comes in, aria-valuemax (or aria-valuemin)
 *   says the width it is drawn at, since a browser tells a screen reader
 *   no number outside the two.
 * - The width a handle says is the width its column is drawn at, used
 *   or not. Each header cell that holds a handle is watched for its
 *   size, so a window that narrows, a column beside it that a person
 *   sizes, and the room the last column is left all reach the handle
 *   in the frame that draws them. Nothing is measured between two such
 *   frames, and a screen reader that reads a handle without giving it
 *   focus hears the same width as one that does.
 * - Each change sends poetry:table:resize from the header cell, with the
 *   column's name (the handle's data-column), its width, and the widths
 *   of every named column, for a host that keeps them.
 * - A Turbo morph would take the widths away with the style attributes
 *   the server never rendered. The keep action, wired on the root, has
 *   the morph leave those attributes alone once the table is sized, and
 *   the refresh action writes each handle's width again afterwards.
 */
export default class TableResizeController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry:table:resize"]

  static values = {
    // What a handle says of its column's width, with %{width} replaced by
    // the width in pixels.
    text: { type: String, default: "%{width} pixels" }
  }

  #drag = null
  #refreshing = false
  #watching = []
  // The handles those watches are of.
  #watched = []

  /**
   * Has each handle say its column's width as the page draws it: now,
   * and each time the page draws the column at another width. One a
   * stream brings later says it too.
   */
  connect() {
    this.#watch()
    useMutation(this, this.element, () => {
      const handles = this.#handles()
      if (handles.length !== this.#watched.length || handles.some((handle, index) => handle !== this.#watched[index])) this.#watch()
    })
  }

  /** Stops watching the columns. */
  disconnect() {
    teardown(this)
  }

  /**
   * A handle's pointerdown action: begins a drag of its column's edge
   * (pointer capture holds the gesture) and marks the handle held.
   *
   * @param {PointerEvent} event
   */
  dragStart(event) {
    if (event.button !== 0 && event.pointerType === "mouse") return

    const handle = event.currentTarget

    this.#freeze(handle)
    this.#drag = {
      pointerId: event.pointerId, handle,
      start: event.clientX, width: this.#widthOf(this.#cellOf(handle)),
      sign: directionOf(handle) === "rtl" ? -1 : 1
    }
    handle.setPointerCapture(event.pointerId)
    handle.setAttribute("data-resizing", "")
  }

  /**
   * The captured pointermove action: the column is as much wider or
   * narrower than it was when the drag began as the pointer has moved
   * toward the column's end or its start, within the column's bounds.
   *
   * @param {PointerEvent} event
   */
  dragMove(event) {
    const drag = this.#drag

    if (!drag || event.pointerId !== drag.pointerId) return

    this.#resize(drag.handle, drag.width + drag.sign * (event.clientX - drag.start), { stood: drag.width })
  }

  /**
   * The pointerup and pointercancel action: ends the drag and lets the
   * handle go.
   *
   * @param {PointerEvent} event
   */
  dragEnd(event) {
    const drag = this.#drag

    if (!drag || event.pointerId !== drag.pointerId) return

    drag.handle.removeAttribute("data-resizing")
    this.#drag = null
  }

  /**
   * A handle's keydown action: the arrow keys move the column's edge 10
   * pixels (toward the column's end widens it, so Left and Right swap
   * where text runs right to left), Home and End go to its narrowest and
   * widest, and Enter puts back the width the server's layout gives it. A
   * key held with Alt, Control or Command is left to the browser.
   *
   * @param {KeyboardEvent} event
   */
  keydown(event) {
    if (event.altKey || event.ctrlKey || event.metaKey) return

    const handle = event.currentTarget
    const widen = directionOf(handle) === "rtl" ? "ArrowLeft" : "ArrowRight"
    const narrow = widen === "ArrowRight" ? "ArrowLeft" : "ArrowRight"
    const moves = {
      [widen]: (width) => width + KEY_STEP,
      [narrow]: (width) => width - KEY_STEP,
      Home: () => this.#minOf(handle),
      End: () => this.#maxOf(handle)
    }
    const move = Object.hasOwn(moves, event.key) ? moves[event.key] : null

    if (!move && event.key !== "Enter") return

    event.preventDefault()
    this.#freeze(handle)
    if (move) this.#resize(handle, move(this.#widthOf(this.#cellOf(handle))))
    else this.#restore(handle)
  }

  /**
   * A handle's dblclick action: puts back the width the server's layout
   * gives its column.
   *
   * @param {MouseEvent} event
   */
  reset(event) {
    const handle = event.currentTarget

    this.#freeze(handle)
    this.#restore(handle)
  }

  /**
   * The root's turbo:before-morph-attribute action: once the table is
   * sized, its own style attribute and those of its header cells hold
   * the widths, and the server renders neither, so the morph is told to
   * leave them alone. Every other attribute, and every other element,
   * follows the server.
   *
   * @param {CustomEvent} event - cancelled for the style attribute of the table or of a cell of a row that holds a handle
   */
  keep(event) {
    if (event.detail?.attributeName !== "style" || !this.#frozen()) return

    const target = event.target

    if (target === this.element || this.#sizes(target)) event.preventDefault()
  }

  /**
   * The root's turbo:morph-element action: once the morph has finished,
   * each handle says its column's width again (the morph put the
   * server's words back), and the header cells are watched afresh (the
   * morph may have put another cell in a column's place, or added a
   * column). A morph answers for each element it keeps, so the burst is
   * answered once.
   */
  refresh() {
    if (this.#refreshing) return

    this.#refreshing = true
    queueMicrotask(() => {
      this.#refreshing = false
      this.#watch()
    })
  }

  /**
   * Sets a handle's column to a width, within its bounds unless told
   * otherwise, grows or shrinks the table by the difference, and tells
   * the host. A width the column already has, or cannot be drawn at,
   * changes nothing and sends nothing.
   *
   * @param {Element} handle
   * @param {number} wanted - the width asked for, in pixels
   * @param {{bounded?: boolean, stood?: number}} [options] - bounded: false takes the width as it is; stood is the width the column had when the gesture began (the width it has now, for a key)
   */
  #resize(handle, wanted, { bounded = true, stood = null } = {}) {
    const cell = this.#cellOf(handle)
    const current = this.#widthOf(cell)
    const asked = bounded ? this.#within(handle, wanted, stood ?? current) : wanted

    if (asked === current) return

    const width = cell === this.#cellsOf(handle).at(-1) ? this.#writeLast(handle, asked) : this.#write(cell, asked)

    if (width === current) return

    this.#say(handle, width)
    this.dispatch("resize", {
      prefix: EVENT_PREFIX,
      target: cell,
      detail: { column: handle.getAttribute("data-column"), width: Math.round(width), widths: this.#widths() }
    })
  }

  /**
   * Writes a width on a cell, and the table's with it: wider or narrower
   * by the same.
   *
   * @param {Element} cell
   * @param {number} width
   * @returns {number} the width the cell is drawn at
   */
  #write(cell, width) {
    const grown = width - this.#widthOf(cell)

    cell.style.width = `${width}px`
    this.element.style.width = `${parseFloat(this.element.style.width) + grown}px`

    return width
  }

  /**
   * Gives the last column a width through the table's, which is then the
   * other columns' widths and its own. The table is never drawn narrower
   * than its container, so the column may be drawn wider than asked: the
   * table's width then says what is drawn, and stays as it was when the
   * column did not move.
   *
   * @param {Element} handle - the last column's
   * @param {number} asked - the width asked for
   * @returns {number} the width the column is drawn at
   */
  #writeLast(handle, asked) {
    const cell = this.#cellOf(handle)
    const table = this.element.style
    const [before, stood] = [table.width, this.#widthOf(cell)]
    const others = this.#cellsOf(handle).slice(0, -1).reduce((sum, other) => sum + this.#widthOf(other), 0)

    table.width = `${others + asked}px`

    const width = this.#widthOf(cell)

    table.width = width === stood ? before : `${others + width}px`

    return width
  }

  /**
   * A width held to a handle's bounds. A column that already lies outside
   * them (drawn wider than its widest, or narrower than its narrowest) is
   * not pulled in by a gesture that has not moved it: it may come in, and
   * go back out as far as where it stood, and no further.
   *
   * @param {Element} handle
   * @param {number} wanted - the width asked for
   * @param {number} stood - the width the column had when the gesture began
   * @returns {number}
   */
  #within(handle, wanted, stood) {
    const narrowest = Math.min(this.#minOf(handle), stood)
    const widest = Math.max(this.#maxOf(handle), stood)

    return Math.min(Math.max(wanted, narrowest), widest)
  }

  /**
   * Puts back the width the server's layout gives a handle's column: the
   * widths are taken off for a moment, the column is measured as the
   * server laid it out, and the widths go back before anything is drawn.
   *
   * @param {Element} handle
   */
  #restore(handle) {
    const cells = this.#cellsOf(handle)
    const written = [this.element, ...cells].map((element) => element.style.width)

    for (const element of [this.element, ...cells]) element.style.width = ""
    this.element.style.tableLayout = ""

    const natural = this.#cellOf(handle).getBoundingClientRect().width

    this.element.style.tableLayout = "fixed"
    for (const [index, element] of [this.element, ...cells].entries()) element.style.width = written[index]

    this.#resize(handle, natural, { bounded: false })
  }

  /**
   * Writes the drawn widths down, the first time a handle is used: every
   * cell of the handle's row but the last gets its width, the table gets
   * their sum, and the table's layout is fixed. Once that is done it does
   * nothing.
   *
   * @param {Element} handle
   */
  #freeze(handle) {
    if (this.#frozen()) return

    const cells = this.#cellsOf(handle)
    const widths = cells.map((cell) => cell.getBoundingClientRect().width)

    for (const [index, cell] of cells.slice(0, -1).entries()) cell.style.width = `${widths[index]}px`
    this.element.style.width = `${widths.reduce((sum, width) => sum + width, 0)}px`
    this.element.style.tableLayout = "fixed"
  }

  /**
   * Whether the widths have been written down.
   *
   * @returns {boolean}
   */
  #frozen() {
    return this.element.style.tableLayout === "fixed"
  }

  /**
   * A column's width in pixels: the width written on its cell, or the
   * width it is drawn at when none is written (the table is not sized
   * yet, the server added the column since, or it is the last column,
   * which has what the table leaves it).
   *
   * @param {Element} cell
   * @returns {number}
   */
  #widthOf(cell) {
    return parseFloat(cell.style.width) || cell.getBoundingClientRect().width
  }

  /**
   * Writes a column's width onto its handle: the number, in whole
   * pixels, the words a screen reader says for it, and the bounds the
   * number lies between, which make room for a column drawn outside its
   * own.
   *
   * @param {Element} handle
   * @param {number} pixels - the column's width
   */
  #say(handle, pixels) {
    const width = Math.round(pixels)

    handle.setAttribute("aria-valuemin", Math.min(this.#minOf(handle), width))
    handle.setAttribute("aria-valuemax", Math.max(this.#maxOf(handle), width))
    handle.setAttribute("aria-valuenow", width)
    handle.setAttribute("aria-valuetext", this.textValue.replace("%{width}", width))
  }

  /**
   * Watches the header cell of every handle: the handle says the width
   * its cell is drawn at now, and again each time the page draws the
   * cell at another width. A watch that was running stops first, so a
   * cell a morph took away is let go.
   */
  #watch() {
    for (const stop of this.#watching) stop()

    this.#watched = this.#handles()
    this.#watching = this.#watched.map((handle) => {
      const cell = this.#cellOf(handle)

      return useMeasure(this, cell, () => this.#say(handle, cell.getBoundingClientRect().width))
    })
  }

  /**
   * The width of every column whose handle names it, by that name.
   *
   * @returns {Object<string, number>}
   */
  #widths() {
    const named = this.#handles().filter((handle) => handle.hasAttribute("data-column"))

    return Object.fromEntries(named.map((handle) => [handle.getAttribute("data-column"), Math.round(this.#widthOf(this.#cellOf(handle)))]))
  }

  /**
   * The narrowest a handle lets its column go.
   *
   * @param {Element} handle
   * @returns {number}
   */
  #minOf(handle) {
    return parseFloat(handle.getAttribute("data-min-size") ?? "") || DEFAULT_MIN
  }

  /**
   * The widest a handle lets its column go.
   *
   * @param {Element} handle
   * @returns {number}
   */
  #maxOf(handle) {
    return parseFloat(handle.getAttribute("data-max-size") ?? "") || DEFAULT_MAX
  }

  /**
   * The header cell a handle sits in.
   *
   * @param {Element} handle
   * @returns {HTMLTableCellElement}
   */
  #cellOf(handle) {
    return handle.closest("th, td")
  }

  /**
   * The cells of a handle's row, in column order.
   *
   * @param {Element} handle
   * @returns {HTMLTableCellElement[]}
   */
  #cellsOf(handle) {
    return Array.from(handle.closest("tr").cells)
  }

  /**
   * Whether an element is a cell whose style attribute holds a width: a
   * cell of a row that holds one of this table's handles.
   *
   * @param {Element} element
   * @returns {boolean}
   */
  #sizes(element) {
    return this.#handles().some((handle) => this.#cellsOf(handle).includes(element))
  }

  /**
   * This table's handles, in document order: a table inside a cell has a
   * controller of its own, and its handles are left to it.
   *
   * @returns {Element[]}
   */
  #handles() {
    return Array.from(this.element.querySelectorAll(HANDLE)).filter((handle) => this.#owns(handle))
  }

  /**
   * Whether an element belongs to this table and not to one inside it.
   *
   * @param {Element} element
   * @returns {boolean}
   */
  #owns(element) {
    return element.closest(`[data-controller~="${this.identifier}"]`) === this.element
  }
}
