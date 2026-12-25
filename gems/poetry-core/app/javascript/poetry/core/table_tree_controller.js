import { Controller } from "@hotwired/stimulus"

const EVENT_PREFIX = "poetry:data-table"

// A row of a table whose rows open (each says its depth), and the chevron
// button a parent row holds.
const ROW = "tr[data-level]"
const TOGGLE = "[data-slot='data-table-toggle']"

/**
 * Rows that open, on the Data Table. The server renders every row as a
 * sibling of the others, each saying its depth (data-level), with the
 * rows under a closed parent hidden. A parent row holds a chevron button,
 * and a press on it shows or hides the rows under that parent: nothing is
 * posted and nothing is fetched.
 *
 * - The button is the store: its aria-expanded says whether its row is
 *   open. The row mirrors that as data-expanded, and the button's name
 *   moves between the two words the server gave it (data-expand-label,
 *   data-collapse-label), so it reads "Collapse Documents" while open.
 * - One walk over the rows, top to bottom, hides each row that lies under
 *   a closed one and shows the rest. A parent opened again brings back
 *   the rows of its open children and leaves those of its closed
 *   children hidden.
 * - Each press sends poetry:data-table:toggle from the row, with the
 *   row's id and value, whether it is open now, and the values of every
 *   open row, for a host that keeps them and renders them open next time.
 * - A Turbo morph leaves what a person opened or closed as it is (the
 *   morph guard keeps aria-expanded and hidden once the client wrote
 *   them). The refresh action, wired on the root, then reads the rows
 *   again: the marks the morph took back are written again, and the rows
 *   the server added under an open parent are shown.
 */
export default class TableTreeController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry:data-table:toggle"]

  #refreshing = false

  /**
   * A chevron's click action: opens its row when it is closed and closes
   * it when it is open, shows or hides the rows under it, and tells the
   * host.
   *
   * @param {MouseEvent} event - a click on a parent row's chevron, or Enter or Space on it
   */
  toggle(event) {
    const button = event.currentTarget
    const row = button.closest(ROW)

    if (!row) return

    const expanded = button.getAttribute("aria-expanded") !== "true"

    button.setAttribute("aria-expanded", String(expanded))
    this.#mark(row, button)
    this.#walk()
    this.dispatch("toggle", {
      prefix: EVENT_PREFIX,
      target: row,
      detail: { id: row.id, value: row.getAttribute("data-value"), expanded, values: this.#openValues() }
    })
  }

  /**
   * The root's turbo:morph-element action: once the morph has finished,
   * every parent row is marked again from its chevron and the rows are
   * walked again. A morph answers for each element it keeps, so the
   * burst is answered once.
   */
  refresh() {
    if (this.#refreshing) return

    this.#refreshing = true
    queueMicrotask(() => {
      this.#refreshing = false
      for (const row of this.#rows()) {
        const button = this.#toggleOf(row)

        if (button) this.#mark(row, button)
      }
      this.#walk()
    })
  }

  /**
   * Writes what a chevron says onto its row and into its own name:
   * data-expanded on an open row, and the word for what a press would do
   * next.
   *
   * @param {Element} row - a parent row
   * @param {Element} button - its chevron
   */
  #mark(row, button) {
    const expanded = this.#isOpen(button)
    const label = button.getAttribute(expanded ? "data-collapse-label" : "data-expand-label")

    row.toggleAttribute("data-expanded", expanded)
    if (label) button.setAttribute("aria-label", label)
  }

  /**
   * Hides each row that lies under a closed one and shows the rest. The
   * rows are siblings in reading order, so a closed row covers every row
   * after it that is deeper than it, up to the next row that is not. A
   * row already as it should be is not written: a write to a row the
   * press did not change would be taken for the person's, and a morph
   * would then keep that row from following the server.
   */
  #walk() {
    let closed = null

    for (const row of this.#rows()) {
      const level = Number(row.getAttribute("data-level"))
      const covered = closed !== null && level > closed

      if (row.hidden !== covered) row.hidden = covered
      if (covered) continue

      const button = this.#toggleOf(row)

      closed = button && !this.#isOpen(button) ? level : null
    }
  }

  /**
   * The values of the rows whose chevrons say open, top to bottom. An
   * open row hidden under a closed parent is named too: it shows open
   * when that parent opens.
   *
   * @returns {string[]}
   */
  #openValues() {
    return this.#rows()
      .filter((row) => {
        const button = this.#toggleOf(row)

        return button !== undefined && this.#isOpen(button)
      })
      .map((row) => row.getAttribute("data-value") ?? "")
  }

  /**
   * Whether a chevron says its row is open.
   *
   * @param {Element} button
   * @returns {boolean}
   */
  #isOpen(button) {
    return button.getAttribute("aria-expanded") === "true"
  }

  /**
   * A row's own chevron: a table inside one of its cells keeps its own.
   *
   * @param {Element} row
   * @returns {Element | undefined}
   */
  #toggleOf(row) {
    return Array.from(row.querySelectorAll(TOGGLE)).find((button) => button.closest(ROW) === row)
  }

  /**
   * This table's rows, top to bottom: a table inside a cell has a
   * controller of its own, and its rows are left to it.
   *
   * @returns {Element[]}
   */
  #rows() {
    const mine = `[data-controller~="${this.identifier}"]`

    return Array.from(this.element.querySelectorAll(ROW)).filter((row) => row.closest(mine) === this.element)
  }
}
