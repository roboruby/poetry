import { Controller } from "@hotwired/stimulus"
import { afterMorph } from "@poetry/charts/live/after_morph"

// The keys a slider answers, as steps of the window: +1 and -1 are one
// data point, the page keys a tenth of the data, Home and End the ends.
const SLIDER_KEYS = {
  ArrowLeft: "back", ArrowDown: "back", ArrowRight: "forward", ArrowUp: "forward",
  PageDown: "pageBack", PageUp: "pageForward", Home: "first", End: "last"
}

/**
 * The window controller: brush + zoom over the live
 * renderer. One concept drives both - frame.window = [start, end]
 * (inclusive indices into the FULL data) slices the data before the
 * kernel computes. The brush drags the window (handles resize it, the
 * body shifts it); zoom drag-selects a range on the plot; double-click
 * resets. Window changes go through the live controller's setWindow
 * (instant renders - no tween mid-drag), and this controller repaints
 * the strip visuals from index fractions of the server-computed rects
 * (its Stimulus values) - no chart math.
 *
 * A drag is never the only way to move the window. The two brush handles
 * and the window between them are sliders: the arrows move one data
 * point, Page Up and Page Down a tenth of the data, Home and End the
 * ends. A press on the track outside the window brings the window there.
 * A chart that zooms carries three buttons, zoom in, zoom out and show
 * everything, which a click, Enter or Space presses. Each move made
 * without a drag is said to a screen reader.
 */
export default class ChartWindowController extends Controller {
  static values = {
    // Whether a drag on the plot zooms the window into the dragged span.
    zoom: Boolean,
    // The plot's left and right edges in SVG units, the range a drag maps onto.
    plot: Array, // [left, right, top, bottom] in viewBox units
    brush: Array, // [x, y, width, height] in viewBox units
    // How a range is worded for a slider; {from} and {to} are filled in.
    rangeText: { type: String, default: "{from} to {to}" },
    // What a screen reader hears after a move made without a drag.
    showingText: { type: String, default: "" }
  }

  /**
   * Resolves the SVG/selection nodes and paints the brush, now and after
   * a Turbo morph - a turn later than the live controller, which decides
   * what window stands.
   */
  connect() {
    this.#paint()
    this.stopMorphs = afterMorph(this.element, () => queueMicrotask(() => {
      this.#paint()
      this.#resay()
    }))
    this.onReach = (event) => this.#morphReaches(event)
    this.element.addEventListener("turbo:before-morph-element", this.onReach)
  }

  /** Finds the nodes and says of the window what the payload does. */
  #paint() {
    this.svg = this.element.querySelector('[data-slot="chart-svg"]')
    this.selection = this.element.querySelector('[data-slot="chart-zoom-selection"]')
    this.#paintBrush()
    this.#reflect()
  }

  /** Unbinds any in-flight drag listeners and the morph's. */
  disconnect() {
    this.stopMorphs?.()
    this.element.removeEventListener("turbo:before-morph-element", this.onReach)
    cancelAnimationFrame(this.saying)
    this.saying = null
    this.#unbind()
  }

  // -- the brush ------------------------------------------------------------

  /**
   * The strip's pointerdown action: begins a brush drag - a handle
   * resizes its edge, the body shifts the whole window. A press on the
   * track outside the window brings the window there first, centred on
   * the press, and a drag from it then shifts the window.
   *
   * @param {PointerEvent} event
   */
  startBrush(event) {
    if (!this.hasBrushValue) return
    event.preventDefault()
    const handle = event.target.closest("[data-edge]")
    const onTrack = !handle && Boolean(event.target.closest('[data-slot="chart-brush-track"]'))
    if (onTrack) this.#apply(this.#centredOn(this.#viewBoxX(event)), { say: true })
    this.drag = {
      mode: handle ? handle.dataset.edge : "shift",
      startX: this.#viewBoxX(event),
      window: this.#window(),
    }
    this.#bind()
  }

  /**
   * The strip's keydown action: a handle's keys move its edge, the
   * window's keys move the whole window (the keys of a slider).
   *
   * @param {KeyboardEvent} event
   */
  brushKey(event) {
    if (!this.hasBrushValue) return
    const step = SLIDER_KEYS[event.key]
    const part = event.target.closest('[data-edge], [data-slot="chart-brush-window"]')
    if (!step || !part) return

    event.preventDefault()
    this.#apply(this.#stepped(part.dataset.edge ?? "shift", step), { say: true })
  }

  // -- zoom -----------------------------------------------------------------

  /**
   * The SVG's pointerdown action (skips brush drags): begins a
   * drag-select zoom on the plot.
   *
   * @param {PointerEvent} event
   */
  startZoom(event) {
    if (!this.zoomValue || event.target.closest('[data-slot="chart-brush"], [data-slot="chart-zoom-controls"]')) return
    const x = this.#viewBoxX(event)
    const [left, right] = this.plotValue
    if (x < left || x > right) return
    this.drag = { mode: "zoom", startX: x, window: this.#window() }
    this.#bind()
  }

  /**
   * A zoom button's click action: data-zoom on the button says which -
   * in narrows the window by a quarter from each end, out widens it the
   * same way, reset shows everything. A button marked aria-disabled does
   * nothing.
   *
   * @param {Event} event
   */
  zoom(event) {
    const button = event.target.closest("[data-zoom]")
    if (!button || button.getAttribute("aria-disabled") === "true") return

    event.preventDefault()
    const [start, end] = this.#window()
    const last = this.#fullLength() - 1
    const by = Math.max(1, Math.round((end - start) / 4))
    const next = {
      in: () => (end - start <= 1 ? [start, end] : this.#narrowed(start, end, by)),
      out: () => [Math.max(0, start - by), Math.min(last, end + by)],
      reset: () => [0, last]
    }[button.dataset.zoom]
    if (next) this.#apply(next(), { say: true })
  }

  /**
   * A zoom button's keydown action: Enter and Space press it, as they
   * press any button (the buttons are drawn in the SVG, where nothing
   * does it for them).
   *
   * @param {KeyboardEvent} event
   */
  zoomKey(event) {
    if (event.key !== "Enter" && event.key !== " ") return

    this.zoom(event)
  }

  /** The SVG's dblclick action: restores the full window. */
  reset() {
    this.#apply([0, this.#fullLength() - 1])
  }

  // -- drag machinery ---------------------------------------------------------

  #bind() {
    // A second gesture before pointerup (multi-touch, programmatic events)
    // would overwrite the handler refs and strand the first pair forever.
    this.#unbind()
    this.onMove = (event) => this.#move(event)
    this.onUp = (event) => this.#up(event)
    window.addEventListener("pointermove", this.onMove)
    window.addEventListener("pointerup", this.onUp)
  }

  #unbind() {
    if (this.onMove) window.removeEventListener("pointermove", this.onMove)
    if (this.onUp) window.removeEventListener("pointerup", this.onUp)
    this.onMove = this.onUp = null
  }

  #move(event) {
    if (!this.drag) return
    if (this.drag.mode === "zoom") {
      this.#paintSelection(this.drag.startX, this.#viewBoxX(event))
      return
    }

    const length = this.#fullLength()
    const [, , brushWidth] = [this.brushValue[0], this.brushValue[1], this.brushValue[2]]
    const deltaIndex = Math.round(((this.#viewBoxX(event) - this.drag.startX) / brushWidth) * (length - 1))
    let [start, end] = this.drag.window

    if (this.drag.mode === "start") {
      start = Math.min(Math.max(0, this.drag.window[0] + deltaIndex), end)
    } else if (this.drag.mode === "end") {
      end = Math.max(Math.min(length - 1, this.drag.window[1] + deltaIndex), start)
    } else {
      const span = end - start
      start = Math.min(Math.max(0, this.drag.window[0] + deltaIndex), length - 1 - span)
      end = start + span
    }
    this.#apply([start, end])
  }

  #up(event) {
    const drag = this.drag
    this.drag = null
    this.#unbind()
    if (!drag || drag.mode !== "zoom") return

    if (this.selection) this.selection.setAttribute("display", "none")
    const from = drag.startX
    const to = this.#viewBoxX(event)
    if (Math.abs(to - from) < 3) return // a click, not a selection

    const [left, right] = this.plotValue
    const [start, end] = drag.window
    const span = end - start
    const index = (x) => start + Math.round(((Math.min(Math.max(x, left), right) - left) / (right - left)) * span)
    const i1 = index(Math.min(from, to))
    const i2 = index(Math.max(from, to))
    if (i1 === i2) return
    this.#apply([i1, i2])
  }

  // -- shared -----------------------------------------------------------------

  /**
   * Moves the chart to a window: the live controller, the strip and what
   * the sliders and buttons say of themselves.
   *
   * @param {[number, number]} window - the first and last index shown
   * @param {{ say?: boolean }} [options] - say: tell the status region, for a move made without a drag
   */
  #apply(window, { say = false } = {}) {
    this.#live()?.setWindow(window)
    this.#paintBrush(window)
    this.#reflect(window)
    if (say) this.#say()
    else this.#hush()
  }

  /**
   * The window a slider key asks for: an edge moves alone and never
   * crosses the other; the whole window keeps its span.
   *
   * @param {string} mode - which slider: start, end or the window
   * @param {number} step - data points to move by; the sign is the direction
   * @returns {[number, number]}
   */
  #stepped(mode, step) {
    const last = this.#fullLength() - 1
    const [start, end] = this.#window()
    const page = Math.max(1, Math.round((last + 1) / 10))
    const moved = (from, low, high) => {
      const to = { back: from - 1, forward: from + 1, pageBack: from - page, pageForward: from + page,
                   first: low, last: high }[step]
      return Math.min(high, Math.max(low, to))
    }

    if (mode === "start") return [moved(start, 0, end), end]
    if (mode === "end") return [start, moved(end, start, last)]

    const span = end - start
    const from = moved(start, 0, last - span)
    return [from, from + span]
  }

  /**
   * The window with its span kept, centred on a point of the track.
   *
   * @param {number} x - a viewBox x on the brush strip
   * @returns {[number, number]}
   */
  #centredOn(x) {
    const [left, , width] = this.brushValue
    const last = this.#fullLength() - 1
    const [start, end] = this.#window()
    const span = end - start
    const index = Math.round((Math.min(Math.max(x - left, 0), width) / width) * last)
    const from = Math.min(Math.max(0, index - Math.round(span / 2)), last - span)
    return [from, from + span]
  }

  /**
   * A window brought in from each end; one too small for that keeps its
   * two middle points.
   *
   * @param {number} start
   * @param {number} end
   * @param {number} by - data points to bring each end in
   * @returns {[number, number]}
   */
  #narrowed(start, end, by) {
    if (end - by > start + by) return [start + by, end - by]

    const middle = start + Math.floor((end - start - 1) / 2)
    return [middle, middle + 1]
  }

  /**
   * What the sliders and the buttons say of themselves: each slider's
   * value, bounds and words, and which buttons have nothing left to do.
   *
   * @param {[number, number]} [window] - the window to describe; the current one by default
   */
  #reflect(window = this.#window()) {
    const last = this.#fullLength() - 1
    if (last < 0) return
    const [start, end] = window
    const slider = (node, now, min, max, text) => {
      if (!node) return
      node.setAttribute("aria-valuenow", String(now))
      node.setAttribute("aria-valuemin", String(min))
      node.setAttribute("aria-valuemax", String(max))
      node.setAttribute("aria-valuetext", text)
    }

    slider(this.element.querySelector('[data-slot="chart-brush-handle"][data-edge="start"]'), start, 0, end, this.#label(start))
    slider(this.element.querySelector('[data-slot="chart-brush-handle"][data-edge="end"]'), end, start, last, this.#label(end))
    slider(this.element.querySelector('[data-slot="chart-brush-window"]'), start, 0, last - (end - start), this.#range(window))

    const full = start === 0 && end === last
    const off = { in: end - start <= 1, out: full, reset: full }
    for (const button of this.element.querySelectorAll('[data-slot="chart-zoom-button"]')) {
      button.toggleAttribute("data-disabled", off[button.dataset.zoom])
      if (off[button.dataset.zoom]) button.setAttribute("aria-disabled", "true")
      else button.removeAttribute("aria-disabled")
    }
  }

  /**
   * The words for a data point: its category, or its place in the data.
   *
   * @param {number} index
   * @returns {string}
   */
  #label(index) {
    const { data, axes } = this.#payload().spec
    const key = (axes?.x ?? axes?.y)?.dataKey
    const value = key === undefined ? undefined : data[index]?.[key]
    return value === undefined || value === null ? String(index + 1) : String(value)
  }

  /**
   * The words for a window, from the rangeText value.
   *
   * @param {[number, number]} window
   * @returns {string}
   */
  #range([start, end]) {
    return this.rangeTextValue.replace("{from}", this.#label(start)).replace("{to}", this.#label(end))
  }

  /**
   * Says the window through the chart's own status region, which the
   * server renders empty: a region born with its words is not read. The
   * text lands on a frame of its own, after a clear, so the same range
   * is said twice.
   */
  #say() {
    this.#hush()
    if (!this.#status() || this.showingTextValue === "") return

    this.saying = requestAnimationFrame(() => {
      this.saying = null
      const region = this.#status()
      if (region) region.textContent = this.#words()
    })
  }

  /** Empties the status region: what it said is of a window no longer shown. */
  #hush() {
    cancelAnimationFrame(this.saying)
    this.saying = null
    const region = this.#status()
    if (region?.textContent) region.textContent = ""
  }

  /** Once a morph has passed: a window that was said is the one shown now, or is said anew. */
  #resay() {
    const region = this.#status()
    if (!region?.textContent) return

    const words = this.#words()
    if (region.textContent !== words) region.textContent = words
  }

  /**
   * Leaves what was said standing through a morph. The server renders the
   * region empty; taken away and written back, the same words would be
   * read out again, so the server's region is given them before the morph
   * compares the two.
   *
   * @param {CustomEvent} event - turbo:before-morph-element
   */
  #morphReaches({ target, detail }) {
    const served = detail?.newElement
    if (!served || target !== this.#status() || served.textContent.trim() !== "") return

    served.textContent = target.textContent
  }

  /**
   * The chart's status region, on a chart that has one.
   *
   * @returns {HTMLElement|null}
   */
  #status() {
    return this.element.querySelector('[data-slot="chart-window-status"]')
  }

  /**
   * What the status region says of the window shown.
   *
   * @returns {string}
   */
  #words() {
    const [start, end] = this.#window()
    return this.showingTextValue.replace("{from}", this.#label(start)).replace("{to}", this.#label(end))
  }

  // The strip visuals: window + handles at index fractions of the track.
  #paintBrush(window = this.#window()) {
    if (!this.hasBrushValue) return
    const [x, , width] = this.brushValue
    const length = this.#fullLength()
    if (length < 2) return
    const px = (index) => x + (index / (length - 1)) * width

    const startX = px(window[0])
    const endX = px(window[1])
    const windowRect = this.element.querySelector('[data-slot="chart-brush-window"]')
    windowRect?.setAttribute("x", String(startX))
    windowRect?.setAttribute("width", String(Math.max(0, endX - startX)))
    this.element.querySelector('[data-slot="chart-brush-handle"][data-edge="start"]')
      ?.setAttribute("x", String(startX - 3))
    this.element.querySelector('[data-slot="chart-brush-handle"][data-edge="end"]')
      ?.setAttribute("x", String(endX - 3))
  }

  #paintSelection(fromX, toX) {
    if (!this.selection) return
    const [left, right] = this.plotValue
    const x1 = Math.min(Math.max(Math.min(fromX, toX), left), right)
    const x2 = Math.min(Math.max(Math.max(fromX, toX), left), right)
    this.selection.setAttribute("x", String(x1))
    this.selection.setAttribute("width", String(x2 - x1))
    this.selection.removeAttribute("display")
  }

  #live() {
    return this.application.getControllerForElementAndIdentifier(this.element, "poetry--charts--live")
  }

  #payload() {
    return JSON.parse(this.element.querySelector('[data-slot="chart-live-payload"]').textContent)
  }

  #fullLength() {
    return this.#payload().spec.data.length
  }

  #window() {
    return this.#payload().frame.window ?? [0, this.#fullLength() - 1]
  }

  // Pointer px -> viewBox x (the tooltip's conversion).
  #viewBoxX(event) {
    const rect = this.svg.getBoundingClientRect()
    if (!rect.width) return 0
    const parts = (this.svg.getAttribute("viewBox") ?? "0 0 1 1").split(/\s+/).map(Number)
    return ((event.clientX - rect.left) * (parts[2] || 1)) / rect.width
  }
}
