import { Controller } from "@hotwired/stimulus"
import { useMorphSettle } from "@poetry/controllers/behaviors/morph_settle"
import { teardown } from "@poetry/controllers/helpers/scope"

// Docs demo harness - NOT part of poetry. The font-weight selector's
// live readout: poetry:toggle-group:change carries value (single type);
// the <code> in the field hint follows it, and after a live update, which
// keeps the weight chosen and writes the hint again, says it again.
export default class extends Controller {
  static targets = ["readout"]

  /**
   * Names the weight chosen: once a live update is over, and here, as a
   * page refresh may make this element anew around the group it kept.
   * @returns {void}
   */
  connect() {
    const settle = () => this.#say(this.element.querySelector("[data-value][aria-checked=true]")?.dataset.value)

    settle()
    useMorphSettle(this, settle)
  }

  /**
   * Lets go of what connect listens to.
   * @returns {void}
   */
  disconnect() {
    teardown(this)
  }

  update(event) {
    this.#say(event.detail.value)
  }

  /**
   * Writes the hint, unless no weight is chosen.
   * @param {string} [value] the weight
   * @returns {void}
   */
  #say(value) {
    if (value) this.readoutTarget.textContent = `font-${value}`
  }
}
