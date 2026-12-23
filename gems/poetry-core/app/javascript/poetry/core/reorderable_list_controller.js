import { Controller } from "@hotwired/stimulus"
import { useAnnounce } from "@poetry/controllers/behaviors/announce"
import { useListen } from "@poetry/controllers/behaviors/listen"
import { teardown } from "@poetry/controllers/helpers/scope"

const ROW = '[data-slot="reorderable-list-item"]'
const FORM = '[data-slot="reorderable-list-form"]'
const FIELD = '[data-slot="reorderable-list-field"]'
const MOVE = "[data-move]"
const STREAM = "text/vnd.turbo-stream.html"

// How near a scrolling edge (px) the pointer starts to scroll the view,
// and the most the view scrolls in one frame at the very edge.
const EDGE = 48
const MAX_STEP = 18
// The slide of a row that makes way, and of the dropped row into its place.
const SLIDE = 150
// How long a move waits for the server's order before the list stops
// saying it is busy and reads whatever the page shows.
const SETTLE_WAIT = 8000

// Moves sent and not yet answered, by the moving row's id. The list that
// reads the answer may be a new element (a stream replaced it, or a
// refresh replaced the page's body), so the record lives beside the
// controllers and not inside one.
const pending = new Map()

const rows = (list) => [...list.children].filter((child) => child.matches(ROW))
const labelOf = (row) => row?.getAttribute("data-label") ?? ""
const keyOf = (row) => row?.getAttribute("data-key") ?? ""
const stepAt = (depth) => Math.ceil(MAX_STEP * Math.min(1, depth / EDGE))
const still = () => typeof window.matchMedia === "function" &&
  window.matchMedia("(prefers-reduced-motion: reduce)").matches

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
 * Stream is the answer, a redirect is followed by Turbo, a 204 makes the
 * list ask for a refresh (a morph under turbo-refresh-method=morph), and
 * a failure puts a dragged row back at once, says so on the status line
 * and asks for a refresh. Once the server's order is on the page the move
 * is announced from the rows the server rendered.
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

  #drag = null
  #announce = null
  #scrollFrame = 0
  #settleTimer = 0

  /**
   * Holds the shared live regions, listens for the renders that bring the
   * server's order back, and settles a move this list answers for when it
   * arrives as a new element.
   */
  connect() {
    this.#announce = useAnnounce(this)
    useListen(this, document, "turbo:render", () => this.#settleOwned())
    useListen(this, document, "turbo:morph", () => this.#settleOwned())
    useListen(this, document, "turbo:before-stream-render", (event) => this.#afterStream(event))
    // Only the moves already answered when this list arrived: a list that
    // is the answer (a stream replaced it, a refresh replaced the page).
    const arrived = [...pending].filter(([, move]) => move.answered).map(([id]) => id)
    if (arrived.length) this.#settleOwned(new Set(arrived))
  }

  /** Lets go of a drag, its scrolling and the busy timer, then the connect's listeners. */
  disconnect() {
    this.#stopScroll()
    this.#drag?.stopKeys?.()
    this.#drag = null
    clearTimeout(this.#settleTimer)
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
    if (this.#drag || this.#busy()) return

    const row = this.#rowFrom(event)
    if (!row) return

    event.preventDefault()
    const grip = event.currentTarget
    grip.setPointerCapture?.(event.pointerId)
    this.#drag = {
      pointerId: event.pointerId, row, grip, y: event.clientY, shift: 0,
      offset: event.clientY - this.#layoutTop(row),
      order: rows(this.listTarget),
      limits: new Map(this.#scrollers().map((box) => [box, box.scrollHeight - box.clientHeight])),
      stopKeys: useListen(this, document, "keydown", (keyEvent) => this.#keydown(keyEvent))
    }
    row.setAttribute("data-dragging", "")
    this.element.setAttribute("data-dragging", "")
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
    this.#scrollNearEdge()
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
    const form = event.target
    if (!(form instanceof HTMLFormElement) || !form.matches(FORM) || !this.#owns(form)) return
    if (this.#busy()) {
      event.preventDefault()
      return
    }

    const row = form.closest(ROW)
    // One move at a time: anything this list still holds is a move whose
    // answer never came (the page was left), not one to settle now.
    for (const [id, move] of pending) if (move.list === this.element.id && id !== row?.id) pending.delete(id)
    const button = event.submitter
    if (row && button?.matches(MOVE)) {
      pending.set(row.id, {
        ...this.#read(button.value), label: labelOf(row), list: this.element.id, at: Date.now(),
        focus: document.activeElement === button ? button.getAttribute("data-move") : null
      })
    }
    this.#busyOn()
  }

  /**
   * The root's turbo:submit-end action: reads the server's answer. A
   * failure puts a dragged row back and asks for a refresh; a stream is
   * the answer; a redirect is a visit Turbo makes; anything else asks for
   * a refresh, so the order on the page is the server's.
   *
   * @param {CustomEvent} event
   */
  submitEnd(event) {
    const form = event.target
    if (!(form instanceof HTMLFormElement) || !form.matches(FORM) || !this.#owns(form)) return

    const row = form.closest(ROW)
    const move = row ? pending.get(row.id) : null
    const { success, fetchResponse } = event.detail ?? {}
    if (move) move.answered = true

    if (!success) {
      if (move) {
        move.failed = true
        if (move.order) this.#restore(move.order.map((id) => document.getElementById(id)).filter(Boolean))
      }
      this.#refresh()
    } else if (fetchResponse?.redirected) {
      // Turbo visits the address; the page it renders settles the move.
    } else if (String(fetchResponse?.contentType ?? "").startsWith(STREAM)) {
      // The stream is the answer: Turbo reads its body and draws it a
      // frame later, and the list settles once it is drawn.
    } else {
      this.#refresh()
    }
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
   * reduced.
   *
   * @param {Element} row
   * @param {number} distance - how far above (negative) or below its place it starts
   */
  #slide(row, distance) {
    if (!distance || still() || typeof row.animate !== "function") return

    row.animate([{ transform: `translateY(${distance}px)` }, { transform: "translateY(0)" }],
      { duration: SLIDE, easing: "ease-out" })
  }

  /** Ends a drag: the row is set down where it was drawn and slides into its place. */
  #end() {
    const drag = this.#drag
    this.#drag = null
    this.#stopScroll()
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
   * submit: one hidden field carries the move and is switched off again
   * once Turbo has read the form.
   *
   * @param {Element} row
   * @param {{ to: string, key: string, other: string }} move
   * @param {Element[]} order - the order before the drag, put back if the move is refused
   */
  #send(row, move, order) {
    const form = row.querySelector(FORM)
    const field = form?.querySelector(FIELD)
    if (!field) {
      this.#restore(order)
      return
    }

    pending.set(row.id, {
      ...move, label: labelOf(row), list: this.element.id, at: Date.now(), order: order.map((each) => each.id)
    })
    field.disabled = false
    field.value = JSON.stringify({ [move.to]: move.key })
    form.requestSubmit()
    field.disabled = true
  }

  /**
   * A move button's value as a move: "first", "last", or JSON naming the
   * record it goes before or after (whose label is read from the list).
   *
   * @param {string} value
   * @returns {{ to: string, key?: string, other?: string }}
   */
  #read(value) {
    if (value === "first" || value === "last") return { to: value }

    try {
      const [[to, key]] = Object.entries(JSON.parse(value))
      const other = rows(this.listTarget).find((row) => keyOf(row) === String(key))
      return { to, key: String(key), other: labelOf(other) }
    } catch {
      return { to: "unknown" }
    }
  }

  /**
   * Settles once a stream is drawn: Turbo lets a listener wrap the
   * stream's render. A refresh stream only starts a visit, whose render
   * settles instead.
   *
   * @param {CustomEvent} event - turbo:before-stream-render
   */
  #afterStream(event) {
    if (!pending.size || event.target?.getAttribute?.("action") === "refresh") return

    const render = event.detail?.render
    if (typeof render !== "function") return

    event.detail.render = async (stream) => {
      await render(stream)
      this.#settleOwned()
    }
  }

  /** Asks Turbo to render the page again, a morph under turbo-refresh-method=morph. */
  #refresh() {
    document.body.insertAdjacentHTML("beforeend", '<turbo-stream action="refresh"></turbo-stream>')
  }

  /**
   * Settles, on the next frame, every answered move this list answers for.
   * A move whose answer never came (the page was left mid-request) is not
   * one to announce, and is dropped once it is older than SETTLE_WAIT.
   *
   * @param {Set<string>} [only] - settle just these moves (a list that arrived as the answer)
   */
  #settleOwned(only) {
    requestAnimationFrame(() => {
      if (!this.element.isConnected) return

      for (const [id, move] of pending) {
        if (only && !only.has(id)) continue
        if (!move.answered) {
          if (Date.now() - move.at > SETTLE_WAIT) pending.delete(id)
          continue
        }
        const row = document.getElementById(id)
        if (row ? this.#owns(row) : move.list === this.element.id) this.#settle(id, move, row)
      }
    })
  }

  /**
   * Ends a move: the list stops being busy and says what the server's
   * order shows - where the row went, that it was not moved, or that the
   * move was refused (also on the status line, where it can be seen).
   *
   * @param {string} id - the moving row's id
   * @param {Object} move - the move as it was sent
   * @param {Element | null} row - the row as the server rendered it, if it is on this page
   */
  #settle(id, move, row) {
    pending.delete(id)
    clearTimeout(this.#settleTimer)
    this.#busyOff()

    if (move.failed) {
      const text = this.#fill("failed", move)
      this.#showStatus(text)
      this.#announce?.(text)
      return
    }

    this.#showStatus("")
    this.#announce?.(this.#fill(this.#arrived(move, row) ? move.to : "unmoved", move))
    this.#refocus(move, row)
  }

  /**
   * Puts focus back on a moved row when a pressed button held it and the
   * render that brought the order back dropped it to the page: the same
   * move's button, or the row's first that is not off (Up at the top).
   *
   * @param {Object} move
   * @param {Element | null} row
   */
  #refocus(move, row) {
    if (!move.focus || !row) return
    const active = document.activeElement
    if (active && active !== document.body && active.isConnected) return

    const buttons = [...row.querySelectorAll(MOVE)].filter((button) => !button.disabled)
    const same = buttons.find((button) => button.getAttribute("data-move") === move.focus)
    ;(same ?? buttons[0])?.focus()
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
   * One of the messages with its {label} and {other} filled in.
   *
   * @param {string} name
   * @param {Object} move
   * @returns {string}
   */
  #fill(name, move) {
    const template = this.messagesValue[name] ?? ""
    const tokens = { label: move.label ?? "", other: move.other ?? "" }
    return template.replace(/\{(\w+)\}/g, (match, token) => (token in tokens ? tokens[token] : match))
  }

  /**
   * Writes the status line a refused move is shown on, and clears it.
   *
   * @param {string} text
   */
  #showStatus(text) {
    if (this.hasStatusTarget) this.statusTarget.textContent = text
  }

  /** Marks the list busy, and stops waiting after SETTLE_WAIT if no answer comes. */
  #busyOn() {
    this.element.setAttribute("aria-busy", "true")
    this.element.setAttribute("data-busy", "")
    clearTimeout(this.#settleTimer)
    this.#settleTimer = setTimeout(() => {
      for (const [id, move] of pending) if (move.list === this.element.id) this.#settle(id, move, document.getElementById(id))
      this.#busyOff()
    }, SETTLE_WAIT)
  }

  /** The list is no longer waiting. */
  #busyOff() {
    this.element.removeAttribute("aria-busy")
    this.element.removeAttribute("data-busy")
  }

  /**
   * Whether a move is waiting for its answer.
   *
   * @returns {boolean}
   */
  #busy() {
    return this.element.hasAttribute("data-busy")
  }

  /** Scrolls the nearest scrolling box while the pointer is near its top or bottom edge. */
  #scrollNearEdge() {
    if (this.#scrollFrame) return

    const step = () => {
      this.#scrollFrame = 0
      const drag = this.#drag
      if (!drag) return

      for (const box of this.#scrollers()) {
        const page = box === document.scrollingElement || box === document.documentElement
        const top = page ? 0 : box.getBoundingClientRect().top
        const bottom = page ? window.innerHeight : box.getBoundingClientRect().bottom
        let by = 0
        if (drag.y < top + EDGE) by = -stepAt(top + EDGE - drag.y)
        else if (drag.y > bottom - EDGE) by = stepAt(drag.y - (bottom - EDGE))
        if (!by) continue

        // Never past the range the box had when the row was taken up:
        // the held row's transform adds to a box's scrollable area, and
        // following it would scroll on without end.
        const before = box.scrollTop
        const limit = drag.limits.get(box) ?? 0
        const next = by > 0 ? Math.min(before + by, limit) : Math.max(before + by, 0)
        if (next === before) continue

        box.scrollTop = next
        if (box.scrollTop === before) continue

        this.#follow()
        this.#scrollFrame = requestAnimationFrame(step)
        return
      }
    }
    this.#scrollFrame = requestAnimationFrame(step)
  }

  /** Stops scrolling at an edge. */
  #stopScroll() {
    cancelAnimationFrame(this.#scrollFrame)
    this.#scrollFrame = 0
  }

  /**
   * The boxes around the list that may scroll up and down, nearest first,
   * then the page. A box whose overflow-x is auto computes overflow-y as
   * auto too and cannot scroll; the step tries the next one when a box
   * does not move.
   *
   * @returns {Element[]}
   */
  #scrollers() {
    const boxes = []
    for (let box = this.listTarget.parentElement; box && box !== document.body; box = box.parentElement) {
      if (/(auto|scroll|overlay)/.test(getComputedStyle(box).overflowY)) boxes.push(box)
    }
    return [...boxes, document.scrollingElement ?? document.documentElement]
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

  /**
   * Whether an element belongs to this list and not to one nested in it.
   *
   * @param {Element} element
   * @returns {boolean}
   */
  #owns(element) {
    return element.closest(`[data-controller~="${this.identifier}"]`) === this.element
  }
}
