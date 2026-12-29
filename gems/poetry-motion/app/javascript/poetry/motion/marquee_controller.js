import { Controller } from "@hotwired/stimulus"
import { useMorphChoice } from "@poetry/controllers/behaviors/morph_choice"
import { teardown } from "@poetry/controllers/helpers/scope"

/**
 * Marquee: the loop itself is CSS (the motion stylesheet), so this
 * controller never loads the engine. It owns the pause control: a toggle
 * that holds the loop still, mirrored to data-paused on the marquee and
 * aria-pressed on the button. Hover and focus inside pause it too, in CSS.
 * Under a Turbo morph a loop a person held or let go stays so until the
 * server renders it another way than it did last.
 */
export default class MarqueeController extends Controller {
  static targets = ["pause"]

  static values = {
    // Whether the loop is held still by the pause control.
    paused: { type: Boolean, default: false }
  }

  // The paused value the server rendered last; null where it rendered none.
  #served

  /**
   * Keeps the pause through morphs.
   *
   * @returns {void}
   */
  connect() {
    const name = `data-${this.identifier}-paused-value`
    if (this.#served === undefined) this.#served = this.element.getAttribute(name)

    useMorphChoice(this, {
      choose: (served) => {
        const next = served.getAttribute(name)
        const kept = next === this.#served ? this.element.getAttribute(name) : next
        this.#served = next
        return { [name]: kept }
      },
      settle: () => this.pausedValueChanged(this.pausedValue)
    })
  }

  /**
   * Lets go of the morph.
   *
   * @returns {void}
   */
  disconnect() {
    teardown(this)
  }

  /**
   * Pauses a running loop or resumes a paused one.
   *
   * @returns {void}
   */
  toggle() {
    this.pausedValue = !this.pausedValue
  }

  /**
   * Mirrors the paused state to the marquee and the control.
   *
   * @param {boolean} paused
   * @returns {void}
   */
  pausedValueChanged(paused) {
    this.element.toggleAttribute("data-paused", paused)
    if (this.hasPauseTarget) this.pauseTarget.setAttribute("aria-pressed", String(paused))
  }
}
