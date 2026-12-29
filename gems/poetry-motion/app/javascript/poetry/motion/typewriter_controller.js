import { Controller } from "@hotwired/stimulus"
import { teardown, scopeOf } from "@poetry/controllers/helpers/scope"
import { useInterval, useTimeout } from "@poetry/controllers/behaviors/interval"
import { useInView } from "@poetry/controllers/behaviors/in_view"
import { useBeforeCache } from "@poetry/controllers/behaviors/before_cache"
import { useServedText } from "@poetry/motion/behaviors/served_text"
import { prefersReducedMotion, entranceAllowed } from "@poetry/motion/policy"

/**
 * Typewriter: the server renders the whole line, and a screen reader reads
 * it once; the aria-hidden display types it out a character at a time
 * when it comes into view. The full line comes back when it is done, at
 * teardown and before Turbo caches the page. A line the server changes
 * later, by a Turbo morph, is typed in its place, and one it only repeats
 * leaves the typing where it is. No engine loads. Reduced motion, a cache
 * preview and a restore visit show the line at once.
 */
export default class TypewriterController extends Controller {
  static targets = ["display"]

  static values = {
    // Milliseconds per character.
    speed: { type: Number, default: 50 },
    // Milliseconds before typing starts.
    delay: { type: Number, default: 0 },
    // When typing starts: "load" or "in_view".
    trigger: { type: String, default: "in_view" },
    // false shows the line with no typing.
    animate: { type: Boolean, default: true }
  }

  /**
   * Types the line when the trigger fires.
   *
   * @returns {void}
   */
  connect() {
    if (!this.animateValue || prefersReducedMotion() || !entranceAllowed() || !this.hasDisplayTarget) return

    const display = this.displayTarget
    let shown = 0
    let begun = false
    // Ends the typing under way; null when none is.
    let stop = null
    // A morph writes the whole line, over the part typed so far.
    const line = useServedText(this, display, (changed) => {
      if (!changed && stop) return show()

      if (stop) restore()
      if (changed && begun && !prefersReducedMotion()) type()
    })
    const restore = () => {
      stop?.()
      stop = null
      display.textContent = line.text
      delete this.element.dataset.typing
    }
    scopeOf(this).defer(restore)
    useBeforeCache(this, restore)

    const show = () => {
      display.textContent = line.text.slice(0, shown)
      this.element.dataset.typing = ""
    }
    const type = () => {
      begun = true
      shown = 0
      show()
      stop = useInterval(this, () => {
        shown += 1
        show()
        if (shown >= line.text.length) restore()
      }, this.speedValue)
    }
    const start = () => (this.delayValue > 0 ? useTimeout(this, type, this.delayValue) : type())
    if (this.triggerValue === "load") start()
    else useInView(this, this.element, (inView) => { if (inView) start() }, { once: true })
  }

  /**
   * Stops typing and shows the whole line.
   *
   * @returns {void}
   */
  disconnect() {
    teardown(this)
  }
}
