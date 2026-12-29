import { Controller } from "@hotwired/stimulus"
import { teardown, scopeOf } from "@poetry/controllers/helpers/scope"
import { useBeforeCache } from "@poetry/controllers/behaviors/before_cache"
import { useMeasure } from "@poetry/controllers/behaviors/measure"
import { useMorphStyle } from "@poetry/controllers/behaviors/morph_settle"
import { useScrollValue } from "@poetry/motion/behaviors/scroll_value"
import { useSpring } from "@poetry/motion/behaviors/spring"

// How near the scroll a sprung bar stops: a thousandth of its width, so
// the last step is a pixel or two on a wide page and not seven.
const REST = 0.001

/**
 * Scroll progress: a bar that fills as the reader scrolls the page, an
 * element that scrolls inside it (container-id), or past one element
 * (target-id): full once that element's end is in view. An id that is not
 * on the page leaves the bar empty and warns. The controller writes --scroll-progress (0 to 1); the
 * motion stylesheet scales the bar. With a spring the bar trails the
 * scroll and settles on it. It is feedback on the reader's own scrolling,
 * so it keeps following under reduced motion, exactly and with no spring.
 * The bar is decorative; the server renders it empty, and teardown and
 * the Turbo cache empty it again.
 */
export default class ScrollProgressController extends Controller {
  static values = {
    // The id of an element the page scrolls past; the page when blank.
    targetId: String,
    // The id of an element with a scroll of its own; the page when blank.
    containerId: String,
    // The spring the bar trails the scroll on: a token, or "stiffness damping mass"; blank follows it exactly.
    spring: String
  }

  /**
   * Starts following the scroll.
   *
   * @returns {void}
   */
  connect() {
    const target = this.#named(this.targetIdValue)
    const container = this.#named(this.containerIdValue)
    const write = this.springValue ? this.#sprung() : this.#exact()
    if (target === null || container === null) return

    const options = container ? { follow: true, container } : { follow: true }
    if (target) this.#past(target, write, options)
    else useScrollValue(this, write, options)
  }

  /**
   * Stops following and empties the bar.
   *
   * @returns {void}
   */
  disconnect() {
    teardown(this)
  }

  /**
   * The element with this id. A name nothing answers to is a mistake in
   * the page, so it says so and never stands for the page.
   *
   * @param {string} id
   * @returns {Element|null|undefined} undefined when no id is given, null when nothing has it
   */
  #named(id) {
    if (!id) return undefined
    const element = document.getElementById(id)
    if (!element) console.warn(`poetry--motion--scroll-progress: no element has the id "${id}", so the bar stays empty`)
    return element
  }

  /**
   * Follows the scroll past one element. The bar is full once the element's
   * end is in view; it starts as the element's start reaches the top, or,
   * for one that fits in the view, as it comes in: from the top such an
   * element would end before it starts, and the bar would run backwards.
   * Which of the two holds is asked again as either size changes.
   *
   * @param {Element} target
   * @param {(progress: number) => void} write
   * @param {{ follow: boolean, container?: Element }} options
   * @returns {void}
   */
  #past(target, write, options) {
    const view = options.container ?? document.documentElement
    let fits = null
    let stop = () => {}
    const choose = () => {
      const now = target.clientHeight <= view.clientHeight
      if (now === fits) return
      fits = now
      stop()
      stop = useScrollValue(this, write, { ...options, target, offset: [fits ? "start end" : "start start", "end end"] })
    }
    useMeasure(this, target, choose)
    if (options.container) useMeasure(this, view, choose)
    scopeOf(this).listen(window, "resize", choose)
  }

  /**
   * Writes each progress as it comes.
   *
   * @returns {(progress: number) => void}
   */
  #exact() {
    const clear = () => this.element.style.removeProperty("--scroll-progress")
    useBeforeCache(this, clear)
    useMorphStyle(this, this.element, ["--scroll-progress"])
    scopeOf(this).defer(clear)
    return (progress) => this.element.style.setProperty("--scroll-progress", String(progress))
  }

  /**
   * Springs the bar toward each progress; the spring empties it at
   * teardown and before the cache.
   *
   * @returns {(progress: number) => void}
   */
  #sprung() {
    const bar = useSpring(this, this.element, "--scroll-progress", { spring: this.springValue, from: 0, restDelta: REST })
    return (progress) => { bar.set(progress) }
  }
}
