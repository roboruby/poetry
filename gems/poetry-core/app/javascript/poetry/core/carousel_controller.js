import { Controller } from "@hotwired/stimulus"
import { useMorphSettle } from "@poetry/controllers/behaviors/morph_settle"
import { useMutation } from "@poetry/controllers/behaviors/mutation"
import { directionOf } from "@poetry/controllers/helpers/direction"
import { prefersReducedMotion } from "@poetry/controllers/helpers/motion"
import { teardown } from "@poetry/controllers/helpers/scope"

const SLIDE_SELECTOR = '[data-slot="carousel-item"]'

// The component-facing event namespace (the poetry:<component> rule).
const EVENT_PREFIX = "poetry:carousel"

/**
 * The Carousel engine, decided NATIVE: no carousel library - the platform's
 * scroll-snap owns the physics (touch, momentum, snapping, overscroll),
 * and this controller adds only what CSS can't: prev/next paging, button
 * state, and arrow keys. Navigation scrolls the VIEWPORT by a bounding-
 * rect delta (transform-safe, and never scrollLeft sign conventions),
 * measured from the edge the text starts at: the left, or the right
 * under dir="rtl" - not scrollIntoView, whose alignment bubbles to
 * scrollable ancestors and whose "nearest" no-ops when several slides
 * fit the viewport at once (the vertical stack). Deferred with the
 * library-grade machinery: loop (it clones slides), autoplay, and a plugin API.
 *
 * Paging asks the browser for a smooth scroll, and for none where motion
 * is reduced (helpers/motion.js: the system's preference, or data-motion
 * on <html>): the slide is then there at once, by whatever scroll
 * behaviour the viewport's own style has.
 */
export default class CarouselController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry:carousel:select"]

  static targets = ["viewport", "previous", "next"]
  static values = {
    // horizontal scrolls and arrows left and right, the arrows as the slides lie
    // (under dir="rtl" the next slide is to the left); vertical scrolls and
    // arrows up and down.
    orientation: { type: String, default: "horizontal" }
  }

  #raf = null
  // How many slides the buttons were last set for.
  #counted = 0

  /**
   * Syncs button state to the scroll position, now, after a Turbo morph,
   * and when a stream adds a slide or takes one away.
   */
  connect() {
    this.#sync()
    useMorphSettle(this, () => this.#reflect())
    useMutation(this, this.element, () => { if (this.#slides().length !== this.#counted) this.#reflect() })
  }

  /** Cancels any pending sync frame and unwires the morph listener. */
  disconnect() {
    if (this.#raf !== null) cancelAnimationFrame(this.#raf)
    teardown(this)
  }

  /**
   * The viewport's scroll action - button state follows the SCROLL
   * (finger, wheel, keyboard PageDown), not just our own paging.
   * rAF-coalesced: scroll fires in bursts.
   */
  scrolled() {
    if (this.#raf !== null) return

    this.#raf = requestAnimationFrame(() => {
      this.#raf = null
      this.#sync()
    })
  }

  /** The previous button's click action: pages one slide back. */
  previous() {
    this.#scrollTo(this.#index() - 1)
  }

  /** The next button's click action: pages one slide forward. */
  next() {
    this.#scrollTo(this.#index() + 1)
  }

  /**
   * The region root's keydown action:
   * arrows page the carousel, orientation- and direction-aware: a key
   * goes to the slide that lies on its side.
   *
   * @param {KeyboardEvent} event
   */
  keydown(event) {
    const [prevKey, nextKey] = this.#arrows()

    if (event.key === prevKey) {
      event.preventDefault()
      this.previous()
    } else if (event.key === nextKey) {
      event.preventDefault()
      this.next()
    }
  }

  /**
   * The programmatic surface: scrolls to a slide by index (clamped).
   *
   * @param {number | string} index - stringified numbers accepted
   */
  scrollTo(index) {
    this.#scrollTo(Number(index))
  }

  #scrollTo(index) {
    const slides = this.#slides()
    const target = slides[Math.max(0, Math.min(slides.length - 1, index))]
    if (!target) return

    // Rect delta start-aligns the target inside the viewport alone.
    // Subtracting scroll-margin lands on the slide's SNAP position (the
    // items carry negative scroll-margin to cancel their gutter from the
    // snap area), so the scroll and the CSS snap agree.
    const vertical = this.#vertical
    const rect = target.getBoundingClientRect()
    const viewport = this.viewportTarget.getBoundingClientRect()
    const style = getComputedStyle(target)
    const delta = this.#lead(rect, viewport) + this.#snapInset(style)

    // Smooth unless motion is reduced: then the script asks for no
    // motion of its own, and the viewport's style has the last word.
    this.viewportTarget.scrollBy?.({
      behavior: prefersReducedMotion() ? "auto" : "smooth",
      left: vertical ? 0 : delta,
      top: vertical ? delta : 0
    })
    // Button state also syncs from the scroll events the scroll emits;
    // this immediate pass covers environments without them.
    this.#sync(index)
  }

  /** @returns {boolean} whether the strip runs downward */
  get #vertical() {
    return this.orientationValue === "vertical"
  }

  /** @returns {boolean} whether the strip runs from the right: a horizontal one under dir="rtl" */
  get #fromRight() {
    return !this.#vertical && directionOf(this.viewportTarget) === "rtl"
  }

  /** @returns {[string, string]} the keys that go back and on */
  #arrows() {
    if (this.#vertical) return ["ArrowUp", "ArrowDown"]

    return this.#fromRight ? ["ArrowRight", "ArrowLeft"] : ["ArrowLeft", "ArrowRight"]
  }

  /**
   * How far a slide's start edge lies from the viewport's, as a scroll
   * distance: from the top, the left, or the right.
   *
   * @param {DOMRect} rect - the slide's
   * @param {DOMRect} viewport
   * @returns {number}
   */
  #lead(rect, viewport) {
    if (this.#vertical) return rect.top - viewport.top

    return this.#fromRight ? rect.right - viewport.right : rect.left - viewport.left
  }

  /**
   * What the scroll margin at that edge adds to the distance. It is
   * measured outward from the slide, so it runs the other way on the right.
   *
   * @param {CSSStyleDeclaration} style - the slide's computed style
   * @returns {number}
   */
  #snapInset(style) {
    if (this.#vertical) return -(parseFloat(style.scrollMarginTop) || 0)

    return this.#fromRight ? parseFloat(style.scrollMarginRight) || 0 : -(parseFloat(style.scrollMarginLeft) || 0)
  }

  // The slide nearest the viewport's start edge - bounding rects, so
  // transforms cost nothing.
  #index() {
    const viewport = this.viewportTarget.getBoundingClientRect()
    let nearest = 0
    let nearestDistance = Infinity

    this.#slides().forEach((slide, index) => {
      const distance = Math.abs(this.#lead(slide.getBoundingClientRect(), viewport))

      if (distance < nearestDistance) {
        nearest = index
        nearestDistance = distance
      }
    })

    return nearest
  }

  #sync(index = this.#index()) {
    this.#reflect(index)
    this.dispatch("select", { prefix: EVENT_PREFIX, detail: { index } })
  }

  /**
   * Disables the button with nothing left on its side.
   *
   * @param {number} [index] - the slide shown
   */
  #reflect(index = this.#index()) {
    this.#counted = this.#slides().length
    const last = this.#counted - 1

    if (this.hasPreviousTarget) this.previousTarget.disabled = index <= 0
    if (this.hasNextTarget) this.nextTarget.disabled = index >= last || this.#atEnd()
  }

  // Snap points the scroller cannot reach still exist under native
  // scroll, so next must ALSO disable at max scroll -
  // otherwise trailing slides that cannot start-align (multi-visible
  // layouts) leave a live button that does nothing. Math.abs keeps the
  // check RTL-safe (scrollLeft runs negative there).
  #atEnd() {
    const viewport = this.viewportTarget
    const vertical = this.#vertical
    const max = vertical
      ? viewport.scrollHeight - viewport.clientHeight
      : viewport.scrollWidth - viewport.clientWidth

    return max > 0 && Math.abs(vertical ? viewport.scrollTop : viewport.scrollLeft) >= max - 1
  }

  #slides() {
    return [...this.viewportTarget.querySelectorAll(SLIDE_SELECTOR)]
  }
}
