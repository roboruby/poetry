import { Controller } from "@hotwired/stimulus"
import { teardown, scopeOf } from "@poetry/controllers/helpers/scope"
import { useBeforeCache } from "@poetry/controllers/behaviors/before_cache"
import { useMorphStyle } from "@poetry/controllers/behaviors/morph_settle"
import { useCanvasThroughMorphs } from "@poetry/motion/behaviors/canvas"
import { loadConfetti } from "@poetry/motion/load_engine"
import { prefersReducedMotion, entranceAllowed } from "@poetry/motion/policy"

/**
 * Confetti: a burst over the page from the server-rendered, full-viewport
 * canvas - on a click inside the effect (from where the click landed), or
 * once when it connects (trigger "load": a success message a Turbo Stream
 * rendered; moved about the page, it does not burst again). The
 * canvas-confetti kernel loads on the first burst. Reduced motion, a cache
 * preview and a restore visit burst nothing; teardown and the Turbo cache
 * clear the canvas.
 */
export default class ConfettiController extends Controller {
  static targets = ["canvas"]

  static values = {
    // When it bursts: "click" or "load".
    trigger: { type: String, default: "click" },
    // How many pieces per burst.
    count: { type: Number, default: 120 },
    // The burst's spread, in degrees.
    spread: { type: Number, default: 70 },
    // The direction it bursts in, in degrees: 90 is up, 0 is right.
    angle: { type: Number, default: 90 },
    // How large the pieces are, 1 the kernel's own size.
    scalar: { type: Number, default: 1 },
    // The pieces' colors, as hex; the kernel's own when empty.
    colors: Array,
    // The pieces' shapes, "square", "circle" or "star"; the kernel's own when empty.
    shapes: Array,
    // Where it starts: "center" of what it wraps, or "x y" as fractions of the canvas; the click or the page when blank.
    origin: String,
    // The canvas's z-index; the stylesheet's when 0.
    zIndex: Number
  }

  // Whether a burst on load has had its turn: an element that is moved
  // connects again.
  #loaded = false

  /**
   * Arms the burst.
   *
   * @returns {void}
   */
  connect() {
    if (!this.hasCanvasTarget) return

    const scope = scopeOf(this)
    let cannon = null
    let stopped = false
    const clear = () => {
      cannon?.reset()
      this.canvasTarget.style.removeProperty("z-index")
    }
    scope.defer(() => {
      stopped = true
      clear()
    })
    useBeforeCache(this, clear)
    useCanvasThroughMorphs(this, this.canvasTarget)
    useMorphStyle(this, this.canvasTarget, ["z-index"])

    const burst = async (origin) => {
      if (prefersReducedMotion()) return
      const { create } = await loadConfetti()
      if (stopped) return
      this.#loaded = true
      if (this.zIndexValue) this.canvasTarget.style.zIndex = String(this.zIndexValue)
      cannon ??= create(this.canvasTarget, { resize: true, useWorker: false, disableForReducedMotion: true })
      cannon({ ...this.#pieces(), origin })
    }

    if (this.triggerValue === "load") {
      if (prefersReducedMotion() || !entranceAllowed()) this.#loaded = true
      if (!this.#loaded) burst(this.#origin() ?? { x: 0.5, y: 0.6 })
      return
    }
    scope.listen(this.element, "click", (event) => {
      const fromKeyboard = event.detail === 0
      const pointer = fromKeyboard ? this.#center() : this.#onCanvas(event.clientX, event.clientY)
      burst(this.#origin() ?? pointer)
    })
  }

  /**
   * Disarms and clears the canvas.
   *
   * @returns {void}
   */
  disconnect() {
    teardown(this)
  }

  /**
   * What each burst throws, in the kernel's own names.
   *
   * @returns {Object}
   */
  #pieces() {
    const pieces = {
      particleCount: this.countValue, spread: this.spreadValue, angle: this.angleValue, scalar: this.scalarValue
    }
    if (this.colorsValue.length > 0) pieces.colors = this.colorsValue
    if (this.shapesValue.length > 0) pieces.shapes = this.shapesValue
    return pieces
  }

  /**
   * The origin the markup asks for, or null for the trigger's own.
   *
   * @returns {{ x: number, y: number }|null}
   */
  #origin() {
    if (this.originValue === "") return null
    if (this.originValue === "center") return this.#center()

    const [x, y] = this.originValue.split(" ").map(Number)
    return { x, y }
  }

  /**
   * The middle of what the effect wraps.
   *
   * @returns {{ x: number, y: number }}
   */
  #center() {
    const rect = this.element.getBoundingClientRect()
    return this.#onCanvas(rect.left + rect.width / 2, rect.top + rect.height / 2)
  }

  /**
   * A point of the viewport as fractions of the canvas, which covers the
   * viewport unless a stylesheet keeps it to a box.
   *
   * @param {number} x
   * @param {number} y
   * @returns {{ x: number, y: number }}
   */
  #onCanvas(x, y) {
    const { left, top, width, height } = this.canvasTarget.getBoundingClientRect()
    return { x: (x - left) / (width || window.innerWidth), y: (y - top) / (height || window.innerHeight) }
  }
}
