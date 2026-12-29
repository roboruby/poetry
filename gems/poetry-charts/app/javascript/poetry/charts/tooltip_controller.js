import { Controller } from "@hotwired/stimulus"
import { afterMorph } from "@poetry/charts/live/after_morph"

// Pixels between the pointer and the box that follows it.
const POINTER_GAP = 10

/**
 * The chart tooltip engine: ZERO chart math in the
 * browser. The server embeds per-category pixel centers, per-series pixel
 * extents, and PRE-FORMATTED value strings in a JSON script; this
 * controller bisects the pointer against those numbers, swaps text into
 * the server-rendered TooltipContent chrome, positions the box, and
 * reflects data-active onto the marked cells/dots. Keyboard access is
 * the accessibility-layer floor: the SVG is focusable, arrows walk the
 * categories, Escape dismisses.
 *
 * With followPointer the box rides beside the pointer while one moves
 * over the chart, flipping to the pointer's other side at the
 * container's edge; the keyboard, focus and a synced chart still place
 * it beside the active category.
 */
export default class ChartTooltipController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry--charts--tooltip:hide", "poetry--charts--tooltip:show"]

  static targets = ["svg", "tooltip", "data"]
  static values = {
    // The sync group id; charts sharing one follow each other's active index.
    sync: String,
    // Places the box beside the pointer instead of beside the active category.
    followPointer: Boolean
  }

  /**
   * Parses the embedded coordinates payload and wires the sync listener.
   * After a Turbo morph the box a reader has open is filled and placed
   * again from the new payload.
   */
  connect() {
    this.#read()
    this.stopMorphs = afterMorph(this.element, () => this.#settle())

    // Synced charts: same-group tooltips follow each other's active
    // index over a window event.
    if (this.syncValue && !this.onSync) {
      this.onSync = (event) => this.#applySync(event)
      window.addEventListener("poetry-chart:sync", this.onSync)
    }
  }

  /** Reads the embedded coordinates payload, with nothing active. */
  #read() {
    const payload = JSON.parse(this.dataTarget.textContent)
    this.layout = payload.layout
    this.centers = (this.layout === "horizontal" ? payload.y : payload.x) ?? []
    this.categories = payload.categories
    this.values = payload.values ?? {}
    this.series = payload.series ?? {}
    // Polar charts (pie/radial): per-index anchors replace the bisect axis,
    // and per-index names/colors retint the single chrome row.
    this.anchors = payload.anchors ?? null
    this.names = payload.names ?? null
    this.colors = payload.colors ?? null
    // Band geometry (band-scale charts) for the hover cursor rect.
    this.band = payload.band ?? null
    this.activeIndex = null
  }

  /** Shows the open box again as a morph left the chart, and tells no one. */
  #settle() {
    const index = this.activeIndex
    this.#read()
    if (index == null) return

    if (index < this.count) this.#draw(index)
    else this.#clear()
  }

  /** Unwires the morph and sync listeners. */
  disconnect() {
    this.stopMorphs?.()
    if (this.onSync) {
      window.removeEventListener("poetry-chart:sync", this.onSync)
      this.onSync = null
    }
  }

  /**
   * The category (or slice) count.
   *
   * @returns {number} the count
   */
  get count() {
    return this.anchors ? this.anchors.length : this.centers.length
  }

  /**
   * The SVG's pointermove action (cartesian): converts the pointer to
   * viewBox units and shows the nearest category.
   *
   * @param {PointerEvent} event
   */
  move(event) {
    this.pointer = this.followPointerValue ? { x: event.clientX, y: event.clientY } : null
    if (this.layout === "polar") return

    const rect = this.svgTarget.getBoundingClientRect()
    if (!rect.width || !rect.height) return

    const [viewWidth, viewHeight] = this.#viewBox()
    const x = ((event.clientX - rect.left) * viewWidth) / rect.width
    const y = ((event.clientY - rect.top) * viewHeight) / rect.height
    this.show(this.#nearest(this.layout === "horizontal" ? y : x))
  }

  /**
   * The SVG's pointerover action (polar): the hovered slice carries its
   * index - no geometry at all.
   *
   * @param {PointerEvent} event
   */
  enter(event) {
    const marked = event.target.closest?.("[data-index]")
    if (marked) this.show(Number(marked.dataset.index))
  }

  /**
   * The SVG's keydown action - the accessibility floor: arrows walk the
   * categories, Home/End jump, Escape dismisses.
   *
   * @param {KeyboardEvent} event
   */
  keydown(event) {
    const max = this.count - 1
    let index = this.activeIndex ?? -1

    switch (event.key) {
      case "ArrowRight":
      case "ArrowDown":
        index = Math.min(max, index + 1)
        break
      case "ArrowLeft":
      case "ArrowUp":
        index = index < 0 ? max : Math.max(0, index - 1)
        break
      case "Home":
        index = 0
        break
      case "End":
        index = max
        break
      case "Escape":
        this.leave()
        return
      default:
        return
    }

    event.preventDefault()
    this.pointer = null
    this.show(index)
  }

  /**
   * The live-updated action: the live renderer rewrote the embedded
   * coordinates; re-read them and keep serving the active index if it
   * still exists (the tooltip follows the stream).
   */
  refresh() {
    const index = this.activeIndex
    this.#read()
    if (index != null && index < this.count) this.show(index)
    else if (index != null) this.leave()
  }

  /** The SVG's focus action: entering by keyboard shows the first category. */
  focus() {
    if (this.activeIndex != null) return
    this.pointer = null
    this.show(0)
  }

  /** The SVG's blur action: dismisses. */
  blur() {
    this.leave()
  }

  /**
   * Hides the tooltip and clears every active reflection (the
   * pointerleave action and Escape's landing).
   */
  leave() {
    this.#clear()
    this.dispatch("hide")
    this.#broadcastSync(null)
  }

  /** Hides the box and every active mark. */
  #clear() {
    this.activeIndex = null
    this.pointer = null
    this.tooltipTarget.hidden = true
    this.#reflect(null)
    this.#cursor(null)
  }

  /**
   * Shows the tooltip for a category/slice index: swaps the
   * pre-formatted strings into the server-rendered chrome, positions
   * the box, reflects data-active, and broadcasts to synced charts.
   *
   * @param {number} index
   */
  show(index) {
    if (index == null || index < 0 || index >= this.count) return

    this.#draw(index)
    this.dispatch("show", { detail: { index } })
    this.#broadcastSync(index)
  }

  /**
   * Fills and places the box for an index, and marks what is active.
   *
   * @param {number} index
   */
  #draw(index) {
    this.activeIndex = index
    const tooltip = this.tooltipTarget
    tooltip.hidden = false

    const label = tooltip.querySelector('[data-slot="chart-tooltip-label"]')
    if (label) label.textContent = String(this.categories[index])

    for (const row of tooltip.querySelectorAll('[data-slot="chart-tooltip-item"]')) {
      const value = this.values[row.dataset.key]?.[index]
      const valueElement = row.querySelector('[data-slot="chart-tooltip-value"]')
      if (valueElement) valueElement.textContent = value ?? ""
      row.style.display = value == null ? "none" : ""

      // Per-index chrome (pie/radial): the single row takes the slice's
      // name and indicator color.
      if (this.names) {
        const nameElement = row.querySelector('[data-slot="chart-tooltip-name"]')
        if (nameElement) nameElement.textContent = this.names[index] ?? ""
      }
      if (this.colors) {
        const indicator = row.querySelector('[data-slot="chart-tooltip-indicator"]')
        if (indicator) {
          indicator.style.setProperty("--color-bg", this.colors[index])
          indicator.style.setProperty("--color-border", this.colors[index])
        }
      }
    }

    this.#position(index)
    this.#reflect(index)
    this.#cursor(index)
  }

  // The hover cursor: the server pre-renders a
  // hidden band rect (bars) or vertical rule (line/area/composed); this
  // positions it at the active index from embedded geometry.
  #cursor(index) {
    const cursor = this.element.querySelector('[data-slot="chart-cursor"]')
    if (!cursor) return
    if (index == null) {
      cursor.setAttribute("display", "none")
      return
    }

    if (cursor.tagName.toLowerCase() === "rect" && this.band) {
      if (this.layout === "horizontal") {
        cursor.setAttribute("y", String(this.band.x[index]))
        cursor.setAttribute("height", String(this.band.width))
      } else {
        cursor.setAttribute("x", String(this.band.x[index]))
        cursor.setAttribute("width", String(this.band.width))
      }
    } else {
      const center = this.centers[index]
      cursor.setAttribute("x1", String(center))
      cursor.setAttribute("x2", String(center))
    }
    cursor.removeAttribute("display")
  }

  // -- synced charts --------------------------------------------------------

  #broadcastSync(index) {
    if (!this.syncValue || this.applyingSync) return
    window.dispatchEvent(new CustomEvent("poetry-chart:sync", {
      detail: { syncId: this.syncValue, index, source: this },
    }))
  }

  #applySync(event) {
    const { syncId, index, source } = event.detail
    if (source === this || syncId !== this.syncValue) return
    this.applyingSync = true
    try {
      if (index == null) this.leave()
      else this.show(index)
    } finally {
      this.applyingSync = false
    }
  }

  // Place the box near the active category: beside the column (vertical)
  // or beside the bar (horizontal), clamped inside the container and
  // flipped when it would overflow the right edge. With followPointer and
  // a pointer over the chart, beside the pointer instead.
  #position(index) {
    const rect = this.svgTarget.getBoundingClientRect()
    if (!rect.width || !rect.height) return

    const [viewWidth, viewHeight] = this.#viewBox()
    const scaleX = rect.width / viewWidth
    const scaleY = rect.height / viewHeight
    const container = this.element.closest("[data-chart]") ?? this.element
    const containerRect = container.getBoundingClientRect()
    const tooltip = this.tooltipTarget

    if (this.followPointerValue && this.pointer) {
      this.#positionAtPointer(containerRect)
      return
    }

    const tops = Object.values(this.series)
      .map((extents) => extents[index])
      .filter((value) => value != null)

    let left
    let top
    if (this.anchors) {
      // Polar: the server embedded each sector's tooltip anchor (the
      // mid-angle point at the middle radius).
      left = this.anchors[index][0] * scaleX + 12
      top = this.anchors[index][1] * scaleY
    } else if (this.layout === "horizontal") {
      left = (tops.length ? Math.max(...tops) : viewWidth / 2) * scaleX + 12
      top = this.centers[index] * scaleY
    } else {
      left = this.centers[index] * scaleX + 12
      top = (tops.length ? Math.min(...tops) : viewHeight / 2) * scaleY
    }

    left += rect.left - containerRect.left
    top += rect.top - containerRect.top

    const width = tooltip.offsetWidth
    const height = tooltip.offsetHeight
    if (left + width > containerRect.width) left = left - width - 24
    left = Math.max(0, left)
    top = Math.max(0, Math.min(top - height / 2, containerRect.height - height))

    tooltip.style.left = `${Math.round(left)}px`
    tooltip.style.top = `${Math.round(top)}px`
  }

  /**
   * Beside the pointer: below and to the right of it by POINTER_GAP,
   * flipped to its left or above it where the box would cross the
   * container's right or bottom edge, and kept inside the container.
   *
   * @param {DOMRect} containerRect the chart container's box
   */
  #positionAtPointer(containerRect) {
    const tooltip = this.tooltipTarget
    const width = tooltip.offsetWidth
    const height = tooltip.offsetHeight
    const x = this.pointer.x - containerRect.left
    const y = this.pointer.y - containerRect.top

    let left = x + POINTER_GAP
    let top = y + POINTER_GAP
    if (left + width > containerRect.width) left = x - width - POINTER_GAP
    if (top + height > containerRect.height) top = y - height - POINTER_GAP
    left = Math.max(0, Math.min(left, containerRect.width - width))
    top = Math.max(0, Math.min(top, containerRect.height - height))

    tooltip.style.left = `${Math.round(left)}px`
    tooltip.style.top = `${Math.round(top)}px`
  }

  // data-active rides every [data-index] mark (bars) and the pre-rendered
  // hidden active dots (lines/areas) - the shared presence vocabulary.
  #reflect(index) {
    for (const marked of this.element.querySelectorAll("[data-index]")) {
      if (index != null && Number(marked.dataset.index) === index) marked.setAttribute("data-active", "")
      else marked.removeAttribute("data-active")
    }
    for (const dot of this.element.querySelectorAll('[data-slot="chart-active-dot"]')) {
      const active = index != null && Number(dot.dataset.index) === index
      dot.setAttribute("display", active ? "" : "none")
    }
  }

  #nearest(position) {
    let best = 0
    let distance = Infinity
    this.centers.forEach((center, i) => {
      const d = Math.abs(center - position)
      if (d < distance) {
        distance = d
        best = i
      }
    })
    return best
  }

  // jsdom has no SVGAnimatedRect - parse the attribute, not .viewBox.
  #viewBox() {
    const parts = (this.svgTarget.getAttribute("viewBox") ?? "0 0 1 1").split(/\s+/).map(Number)
    return [parts[2] || 1, parts[3] || 1]
  }
}
