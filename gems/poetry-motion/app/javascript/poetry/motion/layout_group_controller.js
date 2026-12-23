import { Controller } from "@hotwired/stimulus"
import { teardown, scopeOf } from "@poetry/controllers/helpers/scope"
import { useBeforeCache } from "@poetry/controllers/behaviors/before_cache"
import { useMeasure } from "@poetry/controllers/behaviors/measure"
import { transitionFor } from "@poetry/motion/behaviors/animate"
import { loadEngine } from "@poetry/motion/load_engine"
import { prefersReducedMotion, track, release } from "@poetry/motion/policy"

// The corners, clockwise from the top left, as the style names them.
const CORNERS = ["borderTopLeftRadius", "borderTopRightRadius", "borderBottomRightRadius", "borderBottomLeftRadius"]
// What a move writes on the moving element, and gives back when it lands.
const WRITTEN = ["transformOrigin", "translate", "scale", ...CORNERS]
// A move counts to a thousand: a spring stops within half a unit of its
// target, which on a count to one is half the way.
const WHOLE = 1000

/**
 * Layout group: elements that share a data-layout-id are one thing in
 * different places, an active-tab indicator or a selected-item highlight.
 * When the visible one changes (a class, an attribute or a child changes
 * inside the group), the new one moves from where the old one was to
 * where it is, by translate and scale, and ends at its own style. Its
 * corners keep their shape on the way: a scaled box would stretch them,
 * so each frame gives them the radius that draws right at that scale. A
 * change in the middle of a move starts from where the moving one is. The
 * group remembers each id's last box relative to itself, so scrolling
 * between changes does not throw the move off.
 */
export default class LayoutGroupController extends Controller {
  static values = {
    // Milliseconds for each move.
    duration: { type: Number, default: 300 },
    // The spring each move follows in place of the duration: a token, or "stiffness damping mass".
    spring: String
  }

  /**
   * Records the visible boxes and starts watching the group.
   *
   * @returns {void}
   */
  connect() {
    this.moves = new Map()
    this.boxes = new Map()
    this.#record()
    useMeasure(this, this.element, () => this.#record())
    useBeforeCache(this, () => { for (const move of [...this.moves.values()]) move.stop() })
    const observer = new MutationObserver(() => this.#moved())
    observer.observe(this.element, { subtree: true, childList: true, attributes: true,
      attributeFilter: ["class", "hidden", "aria-checked", "aria-selected", "aria-pressed", "aria-current",
        "data-state", "data-active", "data-layout-id"] })
    scopeOf(this).defer(() => observer.disconnect())
  }

  /**
   * Stops watching and returns the moving elements to their own style.
   *
   * @returns {void}
   */
  disconnect() {
    teardown(this)
  }

  /**
   * The visible element for each layout id, with its resting box relative
   * to the group and its corners. A moving element is measured without its
   * move.
   *
   * @returns {Map<string, Object>}
   */
  #visible() {
    const origin = this.element.getBoundingClientRect()
    const found = new Map()
    for (const element of this.element.querySelectorAll("[data-layout-id]")) {
      const rect = element.getBoundingClientRect()
      if (rect.width === 0 && rect.height === 0) continue
      const id = element.dataset.layoutId
      const box = { left: rect.left - origin.left, top: rect.top - origin.top, width: rect.width, height: rect.height }
      const move = this.moves.get(id)
      const moving = move?.element === element && move.now
      found.set(id, { element, ...(moving ? resting(box, move) : { ...box, corners: cornersOf(element, rect) }) })
    }
    return found
  }

  /**
   * Remembers where each id is now.
   *
   * @returns {void}
   */
  #record() {
    this.boxes = this.#visible()
  }

  /**
   * Moves each id whose visible element changed: from where the last one
   * is right now when it is still on its way, else from its old box.
   *
   * @returns {void}
   */
  #moved() {
    const now = this.#visible()
    for (const [id, box] of now) {
      const before = this.boxes.get(id)
      if (!before || before.element === box.element) continue
      const from = this.moves.get(id)?.now ?? before
      this.moves.get(id)?.stop()
      if (!prefersReducedMotion()) this.#move(id, from, box)
    }
    this.boxes = now
  }

  /**
   * Moves the shown element from one box to its own. It is drawn at the
   * first box at once, before the engine arrives on a page's first move,
   * so it never shows at its place and then jumps back.
   *
   * @param {string} id the layout id
   * @param {Object} from the box and corners it starts at
   * @param {Object} to its own box and corners, with its element
   * @returns {Promise<void>}
   */
  async #move(id, from, to) {
    const { style } = to.element
    // Its own inline values, a radius the page set among them.
    const own = Object.fromEntries(WRITTEN.map((name) => [name, style[name]]))
    let animation = null
    let stopped = false
    const move = { element: to.element, to, now: null }
    // Lands it: at the end, at a new change, at teardown and before the Turbo cache.
    const land = () => {
      if (stopped) return
      stopped = true
      if (animation) release(animation)
      Object.assign(style, own)
      if (this.moves.get(id) === move) this.moves.delete(id)
    }
    move.stop = scopeOf(this).defer(land)
    this.moves.set(id, move)
    const write = (count) => {
      if (stopped) return
      move.now = between(from, to, count / WHOLE)
      Object.assign(style, drawnAt(move.now, to))
    }
    write(0)

    let engine
    try {
      engine = await loadEngine()
    } catch (error) {
      console.warn("poetry--motion--layout-group: the engine did not load, so the element moves at once", error)
      return move.stop()
    }
    if (stopped) return
    const transition = transitionFor(this.springValue ? { spring: this.springValue } : { duration: this.durationValue })
    animation = track(engine.animate(0, WHOLE, { ...transition, onUpdate: write }), { finish: land })
    await animation.finished
    move.stop()
  }
}

/**
 * An element's corners as drawn, clockwise from the top left, each its
 * horizontal and vertical radius in pixels: percentages resolved, and all
 * of them shrunk together where two would overlap, as the browser does
 * (a pill's huge radius is half its height).
 *
 * @param {HTMLElement} element
 * @param {{ width: number, height: number }} box
 * @returns {number[][]}
 */
function cornersOf(element, { width, height }) {
  const style = getComputedStyle(element)
  const corners = CORNERS.map((name) => {
    const [x, y = x] = (style[name] || "0px").split(" ")
    const along = (value, length) => (value.endsWith("%") ? (parseFloat(value) / 100) * length : parseFloat(value) || 0)
    return [along(x, width), along(y, height)]
  })
  const [topLeft, topRight, bottomRight, bottomLeft] = corners
  const fit = Math.min(1,
    width / (topLeft[0] + topRight[0] || 1), width / (bottomLeft[0] + bottomRight[0] || 1),
    height / (topLeft[1] + bottomLeft[1] || 1), height / (topRight[1] + bottomRight[1] || 1))
  return corners.map(([x, y]) => [x * fit, y * fit])
}

/**
 * The box and corners part of the way from one to the other. A spring can
 * pass its target, so a size or a radius stops at nothing.
 *
 * @param {Object} from
 * @param {Object} to
 * @param {number} progress 0 to 1, past it when a spring overshoots
 * @returns {Object}
 */
function between(from, to, progress) {
  const mix = (start, end) => start + (end - start) * progress
  const size = (start, end) => Math.max(0, mix(start, end))
  return {
    left: mix(from.left, to.left), top: mix(from.top, to.top),
    width: size(from.width, to.width), height: size(from.height, to.height),
    corners: to.corners.map(([x, y], index) => [size(from.corners[index][0], x), size(from.corners[index][1], y)])
  }
}

/**
 * The style that draws an element at another box: a translate and a scale
 * from its own top left corner, and radii divided by the scale.
 *
 * @param {Object} now the box and corners to draw
 * @param {Object} own the element's own box
 * @returns {Object<string, string>}
 */
function drawnAt(now, own) {
  const x = own.width ? now.width / own.width : 1
  const y = own.height ? now.height / own.height : 1
  const style = {
    transformOrigin: "0 0", translate: `${now.left - own.left}px ${now.top - own.top}px`, scale: `${x} ${y}`
  }
  now.corners.forEach(([across, down], index) => {
    style[CORNERS[index]] = `${x ? across / x : 0}px ${y ? down / y : 0}px`
  })
  return style
}

/**
 * A moving element's resting box, from the box it is drawn at.
 *
 * @param {Object} drawn
 * @param {{ now: Object, to: Object }} move
 * @returns {Object}
 */
function resting(drawn, { now, to }) {
  return {
    left: drawn.left - (now.left - to.left), top: drawn.top - (now.top - to.top),
    width: now.width ? drawn.width * (to.width / now.width) : to.width,
    height: now.height ? drawn.height * (to.height / now.height) : to.height,
    corners: to.corners
  }
}
