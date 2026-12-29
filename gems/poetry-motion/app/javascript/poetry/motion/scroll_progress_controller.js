import { Controller } from "@hotwired/stimulus"
import { teardown, scopeOf } from "@poetry/controllers/helpers/scope"
import { useBeforeCache } from "@poetry/controllers/behaviors/before_cache"
import { useMorphStyle } from "@poetry/controllers/behaviors/morph_settle"
import { useScrollValue } from "@poetry/motion/behaviors/scroll_value"
import { useSpring } from "@poetry/motion/behaviors/spring"

// How near the scroll a sprung bar stops: a thousandth of its width, so
// the last step is a pixel or two on a wide page and not seven.
const REST = 0.001

/**
 * Scroll progress: a bar that fills as the reader scrolls the page, an
 * element that scrolls inside it (container-id), or past one element
 * (target-id). The controller writes --scroll-progress (0 to 1); the
 * motion stylesheet scales the bar. With a spring the bar trails the
 * scroll and settles on it. It is feedback on the reader's own scrolling,
 * so it keeps following under reduced motion, exactly and with no spring.
 * The bar is decorative; the server renders it empty, and teardown and
 * the Turbo cache empty it again.
 */
export default class ScrollProgressController extends Controller {
  static values = {
    // The id of the element whose scroll the bar follows; the page when blank.
    targetId: String,
    // The id of the element that scrolls; the page when blank.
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
    const named = (id) => (id ? document.getElementById(id) : null)
    const target = named(this.targetIdValue)
    const container = named(this.containerIdValue)
    const options = { follow: true }
    if (container) options.container = container
    if (target) Object.assign(options, { target, offset: ["start start", "end end"] })
    useScrollValue(this, this.springValue ? this.#sprung() : this.#exact(), options)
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
