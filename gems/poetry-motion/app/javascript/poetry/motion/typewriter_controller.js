import { Controller } from "@hotwired/stimulus"
import { teardown, scopeOf } from "@poetry/controllers/helpers/scope"
import { useInterval, useTimeout } from "@poetry/controllers/behaviors/interval"
import { useInView } from "@poetry/controllers/behaviors/in_view"
import { useBeforeCache } from "@poetry/controllers/behaviors/before_cache"
import { useServedText } from "@poetry/motion/served_text"
import { prefersReducedMotion, entranceAllowed } from "@poetry/motion/policy"

/**
 * Typewriter: the server renders the whole line, and a screen reader reads
 * it once; the aria-hidden display types it out a character at a time
 * when it comes into view. The full line comes back when it is done, at
 * teardown and before Turbo caches the page. A line the server changes
 * later, by a Turbo morph, is typed in its place, and one it only repeats
 * leaves the typing where it is. A line is typed once: an element that is
 * moved about the page, by a morph or a script, goes on with the typing
 * from where it was, and does not start it again. No engine loads.
 * Reduced motion, a cache preview and a restore visit show the line at once.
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

  // The line typed last, or shown at once, and how much of it: they outlive
  // a disconnect, since an element that is moved connects again.
  #typed = null
  #shown = 0

  /**
   * Types the line when the trigger fires, or goes on typing it.
   *
   * @returns {void}
   */
  connect() {
    if (!this.animateValue || !this.hasDisplayTarget) return

    const display = this.displayTarget
    if (prefersReducedMotion() || !entranceAllowed()) return this.#showAtOnce(display.textContent)

    // Ends the typing under way; null when none is.
    let stop = null
    // A morph writes the whole line, over the part typed so far.
    const line = useServedText(this, display, (changed) => {
      if (!changed && stop) return show()

      if (stop) restore()
      if (!changed || this.#typed === null) return
      if (prefersReducedMotion()) this.#showAtOnce(line.text)
      else type()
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
      display.textContent = line.text.slice(0, this.#shown)
      this.element.dataset.typing = ""
    }
    const goOn = () => {
      show()
      stop = useInterval(this, () => {
        this.#shown += 1
        show()
        if (this.#shown >= line.text.length) restore()
      }, this.speedValue)
    }
    const type = () => {
      this.#typed = line.text
      this.#shown = 0
      goOn()
    }
    if (this.#typed === line.text) {
      if (this.#shown < line.text.length) goOn()
      return
    }
    // Moved by the morph that changed it.
    if (this.#typed !== null) return type()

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

  /**
   * Takes a line for typed that is shown whole.
   *
   * @param {string} text
   */
  #showAtOnce(text) {
    this.#typed = text
    this.#shown = text.length
  }
}
