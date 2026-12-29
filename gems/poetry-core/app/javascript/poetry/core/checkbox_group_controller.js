import { Controller } from "@hotwired/stimulus"
import { useListen } from "@poetry/controllers/behaviors/listen"
import { ownsAttribute } from "@poetry/controllers/helpers/morph_guard"
import { teardown } from "@poetry/controllers/helpers/scope"
import { stateOf } from "@poetry/controllers/helpers/state"
import { typedInto } from "@poetry/controllers/helpers/typed_text"

const EVENT_PREFIX = "poetry:checkbox-group"
const INPUT_ID = "data-poetry--core--checked-input-id-value"

/**
 * The select-all recipe (a parent checkbox running the APG
 * mixed-state pattern) over the checked family. Wrap the parent and its
 * rows, route the bubbling per-checkbox observe event at #changed, and
 * mark the parent (target: all) plus each row (target: item):
 *
 *   <div data-controller="poetry--core--checkbox-group"
 *        data-action="poetry:checkbox:change->poetry--core--checkbox-group#changed">
 *
 * A parent toggle fans its new state out to every enabled row; a row
 * toggle re-derives the parent (all -> checked, none -> unchecked, some ->
 * indeterminate, re-entered via the checked controller's set() - the only
 * path back to mixed). Every state write goes THROUGH each box's checked
 * controller (input first, real change event, aria-checked + the checked
 * triple together) - this controller never touches attributes itself.
 * Disabled rows are skipped by fan-out and excluded from the derivation
 * (the DataTable disabledBehavior 'selection' doctrine;
 * table_selection_controller runs this same recipe over the DataTable's
 * row boxes, adding Shift ranges, the row click and the announcements).
 *
 * After a Turbo morph that left any box to the person, the parent is
 * derived again, with no event: its rows are then part the person's and
 * part the server's, which the server's parent knows nothing of. A morph
 * that found every box untouched leaves the parent as rendered.
 */
export default class CheckboxGroupController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry:checkbox-group:change"]

  static targets = ["all", "item"]

  #applying = false
  #morphing = false

  /** Hears a morph reach anything in the group. */
  connect() {
    if (this.#isBrought()) this.#reflectOnceConnected()
    useListen(this, this.element, "turbo:before-morph-element", () => {
      if (this.#morphing) return

      this.#morphing = true
      // A morph is synchronous: a microtask runs once it has passed.
      queueMicrotask(() => {
        this.#morphing = false
        if (this.#isBrought()) this.#reflectOnceConnected()
        else if (this.hasAllTarget && this.#boxes().some((box) => ownsAttribute(box, "aria-checked"))) {
          this.#reflectParent({ silent: true })
        }
      })
    })
  }

  /** Unwires the morph listener. */
  disconnect() {
    teardown(this)
  }

  /**
   * The wrapper's data-action route for every bubbling checkbox change: a
   * parent toggle fans out, a row toggle re-derives the parent, and the
   * group's own change event reports the enabled count/total. The
   * applying flag mutes the echoes our own set() calls dispatch (a
   * fan-out must not re-derive per row; a parent reflection must not fan
   * out).
   *
   * @param {CustomEvent} event - the per-checkbox change
   */
  changed(event) {
    if (this.#applying) return

    const fromParent = this.hasAllTarget && event.target === this.allTarget

    if (!fromParent && !this.itemTargets.includes(event.target)) return
    if (fromParent) this.#fanOut(event.detail.checked)

    // After a fan-out too: rows that refused (all disabled) snap the
    // parent back to what the roster actually holds.
    this.#reflectParent()

    const enabled = this.#enabled()

    this.dispatch("change", {
      prefix: EVENT_PREFIX,
      detail: { count: this.#checked(enabled).length, total: enabled.length }
    })
  }

  /**
   * The parent and its rows.
   *
   * @returns {Element[]}
   */
  #boxes() {
    return this.hasAllTarget ? [this.allTarget, ...this.itemTargets] : this.itemTargets
  }

  /**
   * Whether a morph brought a person's tick to a box from another element.
   *
   * @returns {boolean}
   */
  #isBrought() {
    return this.#boxes().some((box) => {
      const input = document.getElementById(box.getAttribute(INPUT_ID))

      return input !== null && typedInto(input) !== undefined
    })
  }

  /**
   * Derives the parent again once the boxes a morph put in have their
   * controllers, which Stimulus gives them in a microtask queued before
   * this one.
   */
  #reflectOnceConnected() {
    queueMicrotask(() => this.#reflectParent({ silent: true }))
  }

  #fanOut(checked) {
    this.#applying = true
    for (const item of this.#enabled()) this.#checkedController(item)?.set(checked)
    this.#applying = false
  }

  #reflectParent({ silent = false } = {}) {
    if (!this.hasAllTarget) return

    const enabled = this.#enabled()
    const checked = this.#checked(enabled).length
    const state = checked === 0 ? "unchecked" : (checked === enabled.length ? "checked" : "indeterminate")

    // Dedupe: a row toggle that leaves the parent where it was (one of
    // several rows unchecked) must not re-dispatch the parent's change.
    if (stateOf(this.allTarget) === state) return

    this.#applying = true
    this.#checkedController(this.allTarget)?.set(state === "indeterminate" ? state : state === "checked", { silent })
    this.#applying = false
  }

  #checked(items) {
    return items.filter((item) => stateOf(item) === "checked")
  }

  #enabled() {
    return this.itemTargets.filter(
      (item) => !item.hasAttribute("disabled") && item.getAttribute("aria-disabled") !== "true"
    )
  }

  #checkedController(element) {
    return this.application.getControllerForElementAndIdentifier(element, "poetry--core--checked")
  }
}
