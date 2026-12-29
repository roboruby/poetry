import { Controller } from "@hotwired/stimulus"
import { teardown, scopeOf } from "@poetry/controllers/helpers/scope"
import { useInterval, useTimeout } from "@poetry/controllers/behaviors/interval"
import { useBeforeCache } from "@poetry/controllers/behaviors/before_cache"
import { useMorphSettle } from "@poetry/controllers/behaviors/morph_settle"
import { presenceMotionMs } from "@poetry/controllers/helpers/presence"
import { prefersReducedMotion } from "@poetry/motion/policy"

/**
 * Word rotate: the words sit stacked in one cell, the first one showing,
 * and the controller moves data-active from word to word; the motion
 * stylesheet slides them. Hover and focus pause it. It stops after its
 * rounds, back on the first word, which is also what a screen reader
 * hears and what teardown, the Turbo cache and reduced motion show.
 *
 * The word leaving carries data-ending-style, Poetry's exit state, from
 * its turn until its longest transition has run (the declared time read
 * once the state is on, so a stylesheet that slows the exit is waited
 * out), and a stylesheet can send it on its own path.
 */
export default class WordRotateController extends Controller {
  static targets = ["word"]

  static values = {
    // Milliseconds each word shows.
    interval: { type: Number, default: 2500 },
    // How many times it goes through the words; 0 keeps going.
    rounds: { type: Number, default: 1 },
    // false leaves the first word showing.
    animate: { type: Boolean, default: true }
  }

  /**
   * Starts rotating.
   *
   * @returns {void}
   */
  connect() {
    if (!this.animateValue || prefersReducedMotion() || this.wordTargets.length < 2) return

    const scope = scopeOf(this)
    const words = this.wordTargets
    let index = 0
    let steps = 0
    let paused = false
    // Ends the last word's exit now: at the next turn, and at a reset.
    let settle = () => {}
    const show = (next, { turn = true } = {}) => {
      const leaving = turn && next !== index ? words[index] : null
      settle()
      words.forEach((word, position) => {
        word.toggleAttribute("data-active", position === next)
        word.toggleAttribute("data-ending-style", word === leaving)
      })
      index = next
      if (!leaving) return

      const done = () => leaving.removeAttribute("data-ending-style")
      const cancel = useTimeout(this, done, presenceMotionMs(leaving))
      settle = () => {
        cancel()
        done()
      }
    }
    // Teardown and the Turbo cache: the first word, nothing leaving.
    const reset = () => show(0, { turn: false })
    scope.defer(reset)
    useBeforeCache(this, reset)
    // The word on its way out goes on leaving through a morph.
    useMorphSettle(this, (leaving) => leaving?.setAttribute("data-ending-style", ""), {
      note: () => words.find((word) => word.hasAttribute("data-ending-style"))
    })
    for (const type of ["pointerenter", "focusin"]) scope.listen(this.element, type, () => { paused = true })
    for (const type of ["pointerleave", "focusout"]) scope.listen(this.element, type, () => { paused = false })

    const total = this.roundsValue > 0 ? this.roundsValue * words.length : Infinity
    const stop = useInterval(this, () => {
      if (paused || prefersReducedMotion()) return
      steps += 1
      show((index + 1) % words.length)
      if (steps >= total) stop()
    }, this.intervalValue)
  }

  /**
   * Stops rotating and shows the first word.
   *
   * @returns {void}
   */
  disconnect() {
    teardown(this)
  }
}
