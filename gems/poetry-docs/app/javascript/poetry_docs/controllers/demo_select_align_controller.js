import { Controller } from "@hotwired/stimulus"
import { useMorphSettle } from "@poetry/controllers/behaviors/morph_settle"
import { teardown } from "@poetry/controllers/helpers/scope"

// Docs-only harness (NOT part of poetry): flips the select's
// align-item-with-trigger Stimulus value from the switch so the docs
// can demonstrate both placements live. In an app the option is
// server-rendered (align_item_with_trigger: true) and never toggled.
export default class extends Controller {
  static targets = ["select"]

  /**
   * A live update keeps the switch and writes the select's option again, or
   * makes this element anew around the switch it kept.
   * @returns {void}
   */
  connect() {
    const settle = () => this.#align(this.element.querySelector("[role=switch]").getAttribute("aria-checked") === "true")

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

  toggle(event) {
    this.#align(event.target.checked)
  }

  /**
   * Lines the chosen item up with the trigger, or the list with its edge.
   * @param {boolean} on
   * @returns {void}
   */
  #align(on) {
    this.selectTarget.setAttribute(
      "data-poetry--core--select-align-item-with-trigger-value",
      on ? "true" : "false"
    )
  }
}
