import { Controller } from "@hotwired/stimulus"
import { teardown, scopeOf } from "@poetry/controllers/helpers/scope"
import { useBeforeCache } from "@poetry/controllers/behaviors/before_cache"
import { useMorphSettle } from "@poetry/controllers/behaviors/morph_settle"
import { useSpring } from "@poetry/motion/behaviors/spring"
import { prefersReducedMotion } from "@poetry/motion/policy"

// The sizes a dock that reflows holds while it swells: the bar's, an item's.
const HELD = ["--dock-bar", "--dock-width", "--dock-height"]

/**
 * Dock: the items nearest a fine pointer swell, each by how close it is,
 * and settle back when the pointer leaves - the magnifying launcher. Each
 * item springs its own --dock-scale. The motion stylesheet scales it from
 * the edge the dock sits on, so the layout never reflows; or, when the
 * dock carries data-reflow, gives it that much more width and height, so
 * the row widens and the neighbours slide aside while the bar keeps its
 * thickness. An item's own data-dock-magnification wins over the dock's,
 * and a separator stays still. Touch, coarse pointers and reduced motion
 * leave the items still.
 */
export default class DockController extends Controller {
  static values = {
    // The scale of the item right under the pointer.
    magnification: { type: Number, default: 1.5 },
    // How far, in pixels, the swell reaches from the pointer.
    distance: { type: Number, default: 120 },
    // The spring the items follow: a token, or "stiffness damping mass".
    spring: { type: String, default: "snappy" }
  }

  /**
   * Starts swelling the items toward the pointer.
   *
   * @returns {void}
   */
  connect() {
    const coarse = typeof window.matchMedia === "function" && window.matchMedia("(pointer: coarse)").matches
    if (prefersReducedMotion() || coarse) return

    const scope = scopeOf(this)
    const springs = new Map()
    const vertical = this.element.dataset.orientation === "vertical"
    const reflow = this.element.hasAttribute("data-reflow")
    // Which entry or exit was last.
    let turn = 0
    if (reflow) {
      const letGo = () => this.#letGo()
      scope.defer(letGo)
      useBeforeCache(this, letGo)
      useMorphSettle(this, (held) => this.#holdAgain(held), { note: () => this.#held() })
    }
    // An item added later gets its spring the first time the pointer moves near it.
    const springOf = (item) => {
      if (!springs.has(item)) {
        springs.set(item, useSpring(this, item, "--dock-scale", { spring: this.springValue, from: 1 }))
      }
      return springs.get(item)
    }

    scope.listen(this.element, "pointermove", (event) => {
      if (event.pointerType === "touch" || prefersReducedMotion()) return
      turn += 1
      if (reflow) this.#hold(vertical)
      for (const item of this.element.children) {
        const rect = item.getBoundingClientRect()
        const center = vertical ? rect.top + rect.height / 2 : rect.left + rect.width / 2
        const away = Math.abs((vertical ? event.clientY : event.clientX) - center)
        springOf(item).set(1 + (this.#peak(item) - 1) * Math.max(0, 1 - away / this.distanceValue))
      }
    })
    scope.listen(this.element, "pointerleave", async () => {
      const leaving = ++turn
      await Promise.all([...springs.values()].map((spring) => spring.set(1)))
      // Settled with the pointer still away: the items size themselves again.
      if (reflow && leaving === turn) this.#letGo()
    })
  }

  /**
   * Stops swelling and settles every item.
   *
   * @returns {void}
   */
  disconnect() {
    teardown(this)
  }

  /**
   * The scale an item reaches right under the pointer: its own
   * data-dock-magnification, none for a separator, or the dock's.
   *
   * @param {HTMLElement} item
   * @returns {number}
   */
  #peak(item) {
    const own = parseFloat(item.dataset.dockMagnification)
    if (Number.isFinite(own)) return own

    return item.matches("[data-slot='separator']") ? 1 : this.magnificationValue
  }

  /**
   * Holds the bar's thickness and every item's resting size, which the
   * stylesheet multiplies by the item's scale. data-swelling marks what is
   * held, so a size a class gave applies until then. Computed sizes, so a fraction of a pixel is
   * kept and an ancestor's transform is not counted.
   *
   * @param {boolean} vertical
   * @returns {void}
   */
  #hold(vertical) {
    const loose = [...this.element.children].filter((item) => !item.hasAttribute("data-swelling"))
    const bar = getComputedStyle(this.element)[vertical ? "width" : "height"]
    const sizes = loose.map((item) => {
      const { width, height } = getComputedStyle(item)
      return { width, height }
    })
    if (!this.element.hasAttribute("data-swelling")) {
      this.element.style.setProperty("--dock-bar", bar)
      this.element.setAttribute("data-swelling", "")
    }
    loose.forEach((item, index) => {
      item.style.setProperty("--dock-width", sizes[index].width)
      item.style.setProperty("--dock-height", sizes[index].height)
      item.setAttribute("data-swelling", "")
    })
  }

  /**
   * Gives the bar and the items back their own sizes.
   *
   * @returns {void}
   */
  #letGo() {
    for (const held of [this.element, ...this.element.children]) {
      held.removeAttribute("data-swelling")
      for (const property of HELD) held.style.removeProperty(property)
    }
  }

  /**
   * The bar and the items held now, each with the sizes it is held at.
   *
   * @returns {[HTMLElement, string[]][]} the sizes in HELD's order, "" for one it has not
   */
  #held() {
    return [this.element, ...this.element.children].filter((held) => held.hasAttribute("data-swelling"))
      .map((held) => [held, HELD.map((property) => held.style.getPropertyValue(property))])
  }

  /**
   * Holds again what a Turbo morph let go of under the pointer.
   *
   * @param {[HTMLElement, string[]][]} held - as #held said before the morph
   * @returns {void}
   */
  #holdAgain(held) {
    for (const [element, sizes] of held) {
      element.setAttribute("data-swelling", "")
      HELD.forEach((property, index) => element.style.setProperty(property, sizes[index]))
    }
  }
}
