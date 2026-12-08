import { Controller } from "@hotwired/stimulus"
import { applyFit } from "@poetry/charts/live/renderer"

/**
 * The fit channel: a chart rendered with fit: true is laid out again in
 * the browser at the size its SVG measures, through the live renderer
 * and the same embedded payload, so one SVG unit is one CSS pixel and
 * tick text keeps its 12 pixels in a phone-width card. The server's
 * chart is the first paint, and what a page without JavaScript keeps.
 *
 * It lays the chart out when it connects, then whenever the SVG's box
 * changes size (a ResizeObserver reports at most once a frame), and
 * skips a report whose whole-pixel size is the one already laid out.
 * A live chart is laid out through the live controller, which cancels an
 * update in flight: a resize never tweens. Each layout says so with a
 * fitted dispatch; the tooltip re-reads its coordinates on it, and the
 * motion controller holds the entrance for the first one, so the
 * entrance runs once, at the fitted size. A Turbo page morph that
 * renders the chart again is laid out again.
 */
export default class ChartFitController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry--charts--fit:fitted"]

  static targets = ["payload"]

  #observer = null
  #onTurboMorph = null

  /**
   * Lays the chart out at its measured size and starts watching the
   * SVG's size.
   */
  connect() {
    this.#onTurboMorph = () => this.#watch({ force: true })
    document.addEventListener("turbo:morph", this.#onTurboMorph)
    this.#watch()
  }

  /** Stops watching the size. */
  disconnect() {
    document.removeEventListener("turbo:morph", this.#onTurboMorph)
    this.#observer?.disconnect()
    this.#observer = null
  }

  // -- internals -------------------------------------------------------------

  /**
   * (Re)attaches to the frame's SVG and lays it out now. A Turbo page
   * morph keeps this element but may bring a new SVG, drawn by the
   * server again: forget the size laid out.
   *
   * @param {{ force?: boolean }} [options] - force: lay out even at the same size
   */
  #watch({ force = false } = {}) {
    const svg = this.element.querySelector('[data-slot="chart-svg"]')
    if (!svg || !this.hasPayloadTarget) return
    if (force) this.size = null
    if (svg !== this.svg) {
      this.#observer?.disconnect()
      this.svg = svg
      if (typeof ResizeObserver === "function") {
        this.#observer = new ResizeObserver((entries) => this.#resized(entries))
        this.#observer.observe(svg)
      }
    }
    this.#fit(this.#measure())
  }

  /**
   * The ResizeObserver's report: the SVG's content box, in whole pixels.
   *
   * @param {ResizeObserverEntry[]} entries
   */
  #resized(entries) {
    const box = entries[entries.length - 1]?.contentRect
    if (box) this.#fit({ width: Math.round(box.width), height: Math.round(box.height) })
  }

  /**
   * The SVG's box in whole pixels, as laid out (a transform on an
   * ancestor, a dialog's opening scale, does not count).
   *
   * @returns {{ width: number, height: number }}
   */
  #measure() {
    return { width: Math.round(this.svg.clientWidth), height: Math.round(this.svg.clientHeight) }
  }

  /**
   * Lays the chart out at a size, unless it is empty or already laid out,
   * and says so.
   *
   * @param {{ width: number, height: number }} size - whole pixels
   */
  #fit(size) {
    if (!(size.width > 0 && size.height > 0)) return // not drawn (a closed tab): wait for a size
    if (this.size && this.size.width === size.width && this.size.height === size.height) return
    this.size = size

    const live = this.application.getControllerForElementAndIdentifier(this.element, "poetry--charts--live")
    if (live) live.relayout(size)
    else applyFit(this.element, JSON.parse(this.payloadTarget.textContent), size)
    this.dispatch("fitted", { detail: { ...size } })
  }
}
