import { Controller } from "@hotwired/stimulus"
import { teardown, scopeOf } from "@poetry/controllers/helpers/scope"
import { useInterval, useTimeout } from "@poetry/controllers/behaviors/interval"
import { useInView } from "@poetry/controllers/behaviors/in_view"
import { useBeforeCache } from "@poetry/controllers/behaviors/before_cache"
import { useServedText } from "@poetry/motion/served_text"
import { prefersReducedMotion, entranceAllowed } from "@poetry/motion/policy"

const GLYPHS = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789#%&*+=?"

/**
 * Scramble: the text decodes from random glyphs into itself, left to
 * right, when it comes into view. The server renders the text, a screen
 * reader reads it once, and the aria-hidden display scrambles; the text
 * comes back when it lands, at teardown and before Turbo caches the page.
 * Spaces stay spaces, so the line keeps its shape. A text the server
 * changes later, by a Turbo morph, decodes in its place, and one it only
 * repeats leaves the scramble where it is. A text decodes once: an element
 * that is moved about the page, by a morph or a script, goes on decoding,
 * and does not start again. Reduced motion, a cache preview and a restore
 * visit show the text at once.
 */
export default class ScrambleController extends Controller {
  static targets = ["display"]

  static values = {
    // Milliseconds from the first scramble to the last letter landing.
    duration: { type: Number, default: 800 },
    // Milliseconds before it starts.
    delay: { type: Number, default: 0 },
    // When it starts: "load" or "in_view".
    trigger: { type: String, default: "in_view" },
    // false shows the text with no scramble.
    animate: { type: Boolean, default: true }
  }

  // The text decoded last, or shown at once, when that began, and whether
  // it has landed: they outlive a disconnect, since an element that is
  // moved connects again.
  #decoded = null
  #started = 0
  #landed = false

  /**
   * Scrambles the text when the trigger fires, or goes on decoding it.
   *
   * @returns {void}
   */
  connect() {
    if (!this.animateValue || !this.hasDisplayTarget) return

    const display = this.displayTarget
    if (prefersReducedMotion() || !entranceAllowed()) return this.#showAtOnce(display.textContent)

    // Ends the scramble under way; null when none is.
    let stop = null
    // A morph writes the whole text, over the part decoded so far.
    const line = useServedText(this, display, (changed) => {
      if (!changed && stop) return step()

      if (stop) restore()
      if (!changed || this.#decoded === null) return
      if (prefersReducedMotion()) this.#showAtOnce(line.text)
      else run()
    })
    const restore = () => {
      stop?.()
      stop = null
      display.textContent = line.text
    }
    scopeOf(this).defer(restore)
    useBeforeCache(this, restore)

    const glyph = () => GLYPHS[Math.floor(Math.random() * GLYPHS.length)]
    const step = () => {
      const { text } = line
      const landed = Math.floor(((performance.now() - this.#started) / this.durationValue) * text.length)
      if (landed >= text.length) {
        this.#landed = true
        return restore()
      }

      display.textContent = [...text].map((char, index) => (index < landed || char === " " ? char : glyph())).join("")
    }
    const goOn = () => {
      stop = useInterval(this, step, 30)
      step()
    }
    const run = () => {
      this.#decoded = line.text
      this.#started = performance.now()
      this.#landed = false
      goOn()
    }
    if (this.#decoded === line.text) {
      if (!this.#landed) goOn()
      return
    }
    // Moved by the morph that changed it.
    if (this.#decoded !== null) return run()

    const start = () => (this.delayValue > 0 ? useTimeout(this, run, this.delayValue) : run())
    if (this.triggerValue === "load") start()
    else useInView(this, this.element, (inView) => { if (inView) start() }, { once: true })
  }

  /**
   * Stops scrambling and shows the text.
   *
   * @returns {void}
   */
  disconnect() {
    teardown(this)
  }

  /**
   * Takes a text for decoded that is shown whole.
   *
   * @param {string} text
   */
  #showAtOnce(text) {
    this.#decoded = text
    this.#landed = true
  }
}
