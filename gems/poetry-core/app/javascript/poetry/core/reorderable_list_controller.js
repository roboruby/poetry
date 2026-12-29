import { Controller } from "@hotwired/stimulus"
import { useEdgeScroll } from "@poetry/controllers/behaviors/edge_scroll"
import { useListen } from "@poetry/controllers/behaviors/listen"
import { useMorphSettle } from "@poetry/controllers/behaviors/morph_settle"
import { useMoves } from "@poetry/controllers/behaviors/moves"
import { prefersReducedMotion } from "@poetry/controllers/helpers/motion"
import { teardown } from "@poetry/controllers/helpers/scope"

const ROW = '[data-slot="reorderable-list-item"]'
const FORM = '[data-slot="reorderable-list-form"]'
const FIELD = '[data-slot="reorderable-list-field"]'

// The slide of a row that makes way, and of the dropped row into its place.
const SLIDE = 150

const rows = (list) => [...list.children].filter((child) => child.matches(ROW))
const labelOf = (row) => row?.getAttribute("data-label") ?? ""
const keyOf = (row) => row?.getAttribute("data-key") ?? ""

/**
 * The reorderable list: rows a person moves with four buttons that work
 * without JavaScript (each a PATCH naming the move), and that this
 * controller also lets them drag by a grip. A move names records, never
 * an index: "first", "last", or JSON {"before": key} / {"after": key},
 * the values the positioning gem reads.
 *
 * One move at a time: from the submit until the server's order is back
 * the list is aria-busy, a drag does not start and a second submit is
 * refused. The server has the last word, read from its answer: a Turbo
 * Stream is the answer, a redirect is followed by Turbo, and an answer
 * with nothing to draw (a 204, or any status with no stream in it) makes
 * the list ask for a refresh (a morph under turbo-refresh-method=morph).
 * A failure also puts a dragged row back at once and says so on the
 * status line. Once the server's order is on the page the move is
 * announced from the rows the server rendered.
 *
 * The dragged row is never moved in the document while it is held - its
 * neighbours move around it - so the grip keeps the pointer it captured.
 */
export default class ReorderableListController extends Controller {
  static targets = ["list", "status"]

  static values = {
    // The announcements, with {label} and {other} filled in:
    // before, after, first, last, unmoved and failed.
    messages: { type: Object, default: {} }
  }

  // The saving half (the submit, the server's answer, the status line
  // and the announcement) and the scrolling at an edge are behaviors
  // other rows a person moves share; the drag here stands on the two.
  #drag = null
  #moves = null
  #edges = null

  /**
   * Holds the shared live regions, listens for the renders that bring the
   * server's order back, and settles a move this list answers for when it
   * arrives as a new element.
   */
  connect() {
    this.#moves = useMoves(this, {
      row: ROW, form: FORM, field: FIELD,
      messages: () => this.messagesValue,
      status: () => (this.hasStatusTarget ? this.statusTarget : null),
      label: labelOf,
      find: (key) => rows(this.listTarget).find((row) => keyOf(row) === key),
      arrived: (move, row) => this.#arrived(move, row),
      refused: (move) => this.#putBack(move)
    })
    this.#edges = useEdgeScroll(this, { within: () => this.listTarget, scrolled: () => this.#follow() })
    useMorphSettle(this, () => this.#markDragged())
  }

  /** Marks the row held and the list, and puts the row where the pointer has it. */
  #markDragged() {
    const drag = this.#drag
    if (!drag) return

    drag.row.setAttribute("data-dragging", "")
    drag.row.style.transform = drag.shift === 0 ? "" : `translateY(${drag.shift}px)`
    this.element.setAttribute("data-dragging", "")
  }

  /** Lets go of a drag, its scrolling and the busy timer, then the connect's listeners. */
  disconnect() {
    this.#drag?.stopKeys?.()
    this.#drag = null
    teardown(this)
  }

  /**
   * The grip's pointerdown action: takes the row up, unless a move is
   * still waiting for its answer.
   *
   * @param {PointerEvent} event
   */
  grab(event) {
    if (event.pointerType === "mouse" && event.button !== 0) return
    if (this.#drag || this.#moves.busy()) return

    const row = this.#rowFrom(event)
    if (!row) return

    event.preventDefault()
    const grip = event.currentTarget
    grip.setPointerCapture?.(event.pointerId)
    this.#drag = {
      pointerId: event.pointerId, row, grip, y: event.clientY, shift: 0,
      offset: event.clientY - this.#layoutTop(row),
      order: rows(this.listTarget),
      stopKeys: useListen(this, document, "keydown", (keyEvent) => this.#keydown(keyEvent))
    }
    this.#edges.hold()
    this.#markDragged()
  }

  /**
   * The grip's pointermove action: the row follows the pointer, and the
   * rows it passes make way. Near a scrolling edge the view scrolls.
   *
   * @param {PointerEvent} event
   */
  drag(event) {
    const drag = this.#drag
    if (!drag || event.pointerId !== drag.pointerId) return

    drag.y = event.clientY
    this.#follow()
    this.#edges.at(drag.y)
  }

  /**
   * The grip's pointerup action: an unchanged order sends nothing;
   * otherwise the row's form sends where it now is, after the row above
   * it or, at the top of what is shown, before the row below it.
   *
   * @param {PointerEvent} event
   */
  drop(event) {
    const drag = this.#drag
    if (!drag || event.pointerId !== drag.pointerId) return

    this.#end()
    const order = rows(this.listTarget)
    if (order.every((row, index) => row === drag.order[index])) return

    const { row } = drag
    const above = this.#sibling(row, -1)
    const below = this.#sibling(row, 1)
    const move = above ? { to: "after", key: keyOf(above), other: labelOf(above) }
      : { to: "before", key: keyOf(below), other: labelOf(below) }
    this.#send(row, move, drag.order)
  }

  /**
   * The grip's pointercancel action, and Escape during a drag: the row
   * goes back where it was taken from.
   *
   * @param {PointerEvent} [event]
   */
  cancel(event) {
    const drag = this.#drag
    if (!drag || (event?.pointerId !== undefined && event.pointerId !== drag.pointerId)) return

    this.#end()
    this.#restore(drag.order)
  }

  /**
   * The root's submit action, for every row's form: refuses a move while
   * another waits for its answer, and otherwise records the move and
   * marks the list busy. Turbo's own busy mark lands a moment later, so
   * the list sets its own at the moment of sending.
   *
   * @param {SubmitEvent} event
   */
  submit(event) {
    this.#moves.submit(event)
  }

  /**
   * The root's turbo:submit-end action: reads the server's answer. A
   * failure puts a dragged row back; a stream is the answer, to a move
   * made and to one refused; a redirect is a visit Turbo makes; anything
   * else (a 204, a 200 or a 422 with nothing in it) asks for a refresh,
   * so the order on the page is the server's.
   *
   * @param {CustomEvent} event
   */
  submitEnd(event) {
    this.#moves.submitEnd(event)
  }

  /**
   * Escape during a drag puts the row back.
   *
   * @param {KeyboardEvent} event
   */
  #keydown(event) {
    if (event.key !== "Escape") return

    event.preventDefault()
    this.cancel()
  }

  /** Draws the held row under the pointer, after the rows it passed made way. */
  #follow() {
    const drag = this.#drag
    const height = drag.row.offsetHeight
    const middle = drag.y - drag.offset + height / 2

    let below = this.#sibling(drag.row, 1)
    while (below && middle > this.#middleOf(below)) {
      this.#makeWay(below, () => drag.row.before(below))
      below = this.#sibling(drag.row, 1)
    }
    let above = this.#sibling(drag.row, -1)
    while (above && middle < this.#middleOf(above)) {
      this.#makeWay(above, () => drag.row.after(above))
      above = this.#sibling(drag.row, -1)
    }

    drag.shift = drag.y - drag.offset - this.#layoutTop(drag.row)
    drag.row.style.transform = `translateY(${drag.shift}px)`
  }

  /**
   * Moves a neighbour to the other side of the held row and slides it
   * from where it was drawn.
   *
   * @param {Element} row - the neighbour making way
   * @param {() => void} place - moves it in the document
   */
  #makeWay(row, place) {
    const before = row.offsetTop
    place()
    this.#slide(row, before - row.offsetTop)
  }

  /**
   * Slides a row from a distance back to its place, unless motion is
   * reduced: by the system's preference, or by data-motion on <html>
   * (helpers/motion.js). The row is then in its place at once.
   *
   * @param {Element} row
   * @param {number} distance - how far above (negative) or below its place it starts
   */
  #slide(row, distance) {
    if (!distance || prefersReducedMotion() || typeof row.animate !== "function") return

    row.animate([{ transform: `translateY(${distance}px)` }, { transform: "translateY(0)" }],
      { duration: SLIDE, easing: "ease-out" })
  }

  /** Ends a drag: the row is set down where it was drawn and slides into its place. */
  #end() {
    const drag = this.#drag
    this.#drag = null
    this.#edges.release()
    drag.stopKeys?.()
    drag.grip.releasePointerCapture?.(drag.pointerId)
    drag.row.removeAttribute("data-dragging")
    this.element.removeAttribute("data-dragging")
    drag.row.style.transform = ""
    this.#slide(drag.row, drag.shift)
  }

  /**
   * Puts the rows back in an order (a cancelled drag, a refused move).
   *
   * @param {Element[]} order
   */
  #restore(order) {
    const current = rows(this.listTarget)
    if (order.length === current.length && order.every((row, index) => row === current[index])) return

    this.listTarget.append(...order.filter((row) => row.parentElement === this.listTarget))
  }

  /**
   * Sends a dragged row's move through its own form, the form its buttons
   * submit; a row with no form to send it through goes back where it was.
   *
   * @param {Element} row
   * @param {{ to: string, key: string, other: string }} move
   * @param {Element[]} order - the order before the drag, put back if the move is refused
   */
  #send(row, move, order) {
    if (!this.#moves.send(row, move, { order: order.map((each) => each.id) })) this.#restore(order)
  }

  /**
   * Puts a dragged row back at once when the server refused its move.
   *
   * @param {Object} move - the move as it was sent
   */
  #putBack(move) {
    if (move.order) this.#restore(move.order.map((id) => document.getElementById(id)).filter(Boolean))
  }

  /**
   * Whether the server's order shows the move that was asked for. A row
   * sent to the top or bottom of a paged list may leave the page.
   *
   * @param {Object} move
   * @param {Element | null} row
   * @returns {boolean}
   */
  #arrived(move, row) {
    if (move.to === "first") return !row || !this.#sibling(row, -1)
    if (move.to === "last") return !row || !this.#sibling(row, 1)
    if (!row) return false
    if (move.to === "before") return keyOf(this.#sibling(row, 1)) === move.key
    if (move.to === "after") return keyOf(this.#sibling(row, -1)) === move.key
    return false
  }

  /**
   * Where a row's own place starts on screen, ignoring how it is drawn
   * (a held row's transform, a neighbour's slide).
   *
   * @param {Element} row
   * @returns {number}
   */
  #layoutTop(row) {
    return this.listTarget.getBoundingClientRect().top + this.listTarget.clientTop + row.offsetTop
  }

  /**
   * The middle of a row's own place on screen.
   *
   * @param {Element} row
   * @returns {number}
   */
  #middleOf(row) {
    return this.#layoutTop(row) + row.offsetHeight / 2
  }

  /**
   * The next (1) or previous (-1) row beside a row.
   *
   * @param {Element} row
   * @param {number} direction
   * @returns {Element | null}
   */
  #sibling(row, direction) {
    let each = direction > 0 ? row.nextElementSibling : row.previousElementSibling
    while (each && !each.matches(ROW)) each = direction > 0 ? each.nextElementSibling : each.previousElementSibling
    return each
  }

  /**
   * The row a grip belongs to, when it is one of this list's rows.
   *
   * @param {Event} event
   * @returns {Element | null}
   */
  #rowFrom(event) {
    const row = event.target instanceof Element ? event.target.closest(ROW) : null
    return row && this.hasListTarget && row.parentElement === this.listTarget ? row : null
  }
}
