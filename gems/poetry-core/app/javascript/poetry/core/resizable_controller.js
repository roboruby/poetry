import { Controller } from "@hotwired/stimulus"
import { directionOf } from "@poetry/controllers/helpers/direction"
import { useMorphChoice } from "@poetry/controllers/behaviors/morph_choice"
import { teardown } from "@poetry/controllers/helpers/scope"

const PANEL_SELECTOR = '[data-slot="resizable-panel"]'
const HANDLE_SELECTOR = '[data-slot="resizable-handle"]'

const KEY_STEP = 5 // percent per arrow press (the APG "larger than one pixel" step)
const DEFAULT_MIN = 10
const DEFAULT_MAX = 90
// How far from 100 even shares may add up once each is rounded (three
// panels of 33.33): percentages all the same.
const ROUNDING = 0.125

// The component-facing event namespace (the poetry:<component> rule).
const EVENT_PREFIX = "poetry:resizable"

/**
 * The Resizable engine, decided NATIVE: no panel library -
 * panels are flex children whose flex-grow IS the percentage (where the
 * sizes given add up to 100; the browser shares the room by what they add
 * up to, so sizes that do not are read as the shares they are drawn at,
 * and the first resize writes them so), and this
 * controller implements the APG window-splitter on the handles: pointer
 * drag redistributes the two adjacent panels (clamped to each panel's
 * min/max), arrows step, Home/End jump the range, and every move writes
 * aria-valuenow (the preceding panel's size). The preceding panel stands
 * on the right under dir="rtl": there an arrow and a drag to the right
 * narrow it, so the handle goes to the side it is sent to.
 *
 * Under a Turbo morph the panels' sizes are one choice: the ones a person
 * set stay until the server renders others than it did last.
 *
 * Deferred with the library's machinery: persistence (autoSaveId),
 * collapsible panels, and the imperative API.
 */
export default class ResizableController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry:resizable:resize"]

  static values = {
    // horizontal lays the panels side by side; vertical stacks them.
    orientation: { type: String, default: "horizontal" }
  }

  #drag = null
  // The sizes the server rendered last.
  #served = null

  /** Writes the aria-value* reflection onto every handle, now and after a morph. */
  connect() {
    this.#reflectAll()
    this.#served ??= this.#sizesIn(this.element)

    let kept = null

    useMorphChoice(this, {
      choose: (served) => {
        const next = this.#sizesIn(served)
        const now = this.#sizesIn(this.element)

        kept = String(next) === String(this.#served) && String(next) !== String(now) ? now : null
        this.#served = next
        return {}
      },
      settle: () => {
        if (kept) this.#panels().forEach((panel, index) => this.#write(panel, kept[index]))
        this.#reflectAll()
      }
    })
  }

  /** Unwires the morph listeners. */
  disconnect() {
    teardown(this)
  }

  /**
   * Each handle's pointerdown action: begins a drag between the two
   * adjacent panels (pointer capture holds the gesture).
   *
   * @param {PointerEvent} event
   */
  dragStart(event) {
    if (event.button !== 0 && event.pointerType === "mouse") return

    const handle = this.#handleFrom(event)
    if (!handle) return

    const [before, after] = this.#panelsAround(handle)
    if (!before || !after) return

    this.#drag = {
      pointerId: event.pointerId, handle, before, after,
      start: this.#along(event), sign: this.#towardEnd(),
      beforeSize: this.#shareOf(before), afterSize: this.#shareOf(after)
    }
    handle.setPointerCapture(event.pointerId)
  }

  /**
   * The captured pointermove action: redistributes the two panels by the
   * drag delta, clamped to both panels' min/max.
   *
   * @param {PointerEvent} event
   */
  dragMove(event) {
    const drag = this.#drag
    if (!drag || event.pointerId !== drag.pointerId) return

    const groupSize = this.#groupSize()
    const deltaPercent = drag.sign * ((this.#along(event) - drag.start) / groupSize) * 100

    this.#apply(drag.before, drag.after, drag.beforeSize + deltaPercent, drag.beforeSize + drag.afterSize)
    this.#reflect(drag.handle)
  }

  /**
   * The pointerup / pointercancel action: ends the drag.
   *
   * @param {PointerEvent} event
   */
  dragEnd(event) {
    if (!this.#drag || event.pointerId !== this.#drag.pointerId) return

    this.#drag = null
  }

  /**
   * Each handle's keydown action (the APG window splitter): arrows step
   * by 5%, the handle going to the side of the key, and Home/End jump
   * the range.
   *
   * @param {KeyboardEvent} event
   */
  keydown(event) {
    const handle = this.#handleFrom(event)
    if (!handle) return

    const [before, after] = this.#panelsAround(handle)
    if (!before || !after) return

    const [decrease, increase] = this.orientationValue === "vertical"
      ? ["ArrowUp", "ArrowDown"]
      : directionOf(this.element) === "rtl" ? ["ArrowRight", "ArrowLeft"] : ["ArrowLeft", "ArrowRight"]
    const pool = this.#shareOf(before) + this.#shareOf(after)
    let target

    if (event.key === decrease) target = this.#shareOf(before) - KEY_STEP
    else if (event.key === increase) target = this.#shareOf(before) + KEY_STEP
    else if (event.key === "Home") target = this.#minOf(before)
    else if (event.key === "End") target = pool - this.#minOf(after)
    else return

    event.preventDefault()
    this.#apply(before, after, target, pool)
    this.#reflect(handle)
  }

  // Redistribute the shared pool between two adjacent panels, honoring
  // BOTH panels' min/max.
  #apply(before, after, requestedBefore, pool) {
    const beforeSize = Math.min(
      Math.max(requestedBefore, this.#minOf(before), pool - this.#maxOf(after)),
      this.#maxOf(before), pool - this.#minOf(after)
    )

    this.#writeShares()
    this.#write(before, beforeSize)
    this.#write(after, pool - beforeSize)
    this.dispatch("resize", { prefix: EVENT_PREFIX, detail: { sizes: this.#panels().map((panel) => this.#sizeOf(panel)) } })
  }

  #write(panel, size) {
    panel.style.flexGrow = String(Math.round(size * 100) / 100)
    panel.style.flexShrink = "1"
    panel.style.flexBasis = "0px"
  }

  /** Makes every panel's size the percentage it is drawn at. */
  #writeShares() {
    const panels = this.#panels()
    const shares = panels.map((panel) => this.#shareOf(panel))

    panels.forEach((panel, index) => {
      if (shares[index] !== this.#sizeOf(panel)) this.#write(panel, shares[index])
    })
  }

  // aria-valuenow = the PRECEDING panel's size.
  #reflect(handle) {
    const [before] = this.#panelsAround(handle)
    if (!before) return

    handle.setAttribute("aria-valuenow", String(Math.round(this.#shareOf(before))))
    handle.setAttribute("aria-valuemin", String(Math.round(this.#minOf(before))))
    handle.setAttribute("aria-valuemax", String(Math.round(this.#maxOf(before))))
  }

  #reflectAll() {
    for (const handle of this.#handles()) this.#reflect(handle)
  }

  #handleFrom(event) {
    const origin = event.target instanceof Element ? event.target : null
    const handle = origin?.closest(HANDLE_SELECTOR)

    return handle && this.#owns(handle) ? handle : null
  }

  // The panels immediately around a handle, in DOM order.
  #panelsAround(handle) {
    let before = handle.previousElementSibling
    while (before && !before.matches(PANEL_SELECTOR)) before = before.previousElementSibling
    let after = handle.nextElementSibling
    while (after && !after.matches(PANEL_SELECTOR)) after = after.nextElementSibling

    return [before, after]
  }

  #sizeOf(panel) {
    return parseFloat(panel.style.flexGrow || "1") || 1
  }

  /**
   * The percentage of the group a panel is drawn at: its size, where the
   * sizes add up to 100.
   *
   * @param {HTMLElement} panel
   * @returns {number}
   */
  #shareOf(panel) {
    const total = this.#sizesIn(this.element).reduce((sum, size) => sum + size, 0)

    return Math.abs(total - 100) <= ROUNDING ? this.#sizeOf(panel) : (this.#sizeOf(panel) / total) * 100
  }

  #minOf(panel) {
    return parseFloat(panel.dataset.minSize ?? "") || DEFAULT_MIN
  }

  #maxOf(panel) {
    return parseFloat(panel.dataset.maxSize ?? "") || DEFAULT_MAX
  }

  #along(event) {
    return this.orientationValue === "vertical" ? event.clientY : event.clientX
  }

  /**
   * Which way along the pointer's axis the preceding panel grows: down or
   * to the right, and to the left where the panels run from the right.
   *
   * @returns {1 | -1}
   */
  #towardEnd() {
    return this.orientationValue !== "vertical" && directionOf(this.element) === "rtl" ? -1 : 1
  }

  #groupSize() {
    const rect = this.element.getBoundingClientRect()

    return Math.max(1, this.orientationValue === "vertical" ? rect.height : rect.width)
  }

  #panels(root = this.element) {
    return [...root.querySelectorAll(PANEL_SELECTOR)].filter((el) => this.#owns(el, root))
  }

  /**
   * The sizes of the panels in a group's markup, in their order.
   *
   * @param {Element} root - this group's element, or the one the server
   *   rendered for it
   * @returns {number[]}
   */
  #sizesIn(root) {
    return this.#panels(root).map((panel) => this.#sizeOf(panel))
  }

  #handles() {
    return [...this.element.querySelectorAll(HANDLE_SELECTOR)].filter((el) => this.#owns(el))
  }

  // Nested groups self-scope (the DOM is the registry).
  #owns(el, root = this.element) {
    return el.closest(`[data-controller~="${this.identifier}"]`) === root
  }
}
