import { Controller } from "@hotwired/stimulus"
import { useMorphChoice } from "@poetry/controllers/behaviors/morph_choice"
import { teardown } from "@poetry/controllers/helpers/scope"
import { markState, setState } from "@poetry/controllers/helpers/state"

const TRIGGER_SELECTOR = '[data-slot="tabs-trigger"]'
const PANEL_SELECTOR = '[data-slot="tabs-content"]'

// The component-facing event namespace (the poetry:<component> rule).
const EVENT_PREFIX = "poetry:tabs"

/**
 * The Tabs activation machine: this controller owns ONLY the
 * active-value state + attribute writes; the shared poetry--core--roving-focus
 * on the tablist owns the keyboard (default tabindex-managing mode - one Tab
 * stop). Triggers are DUMB buttons (click -> tabs#activate; with automatic
 * activation - the APG default for tabs - focusin activates too, so arrow
 * keys both move focus AND switch panels).
 *
 * The state vocabulary: the active trigger carries data-active
 * (the styled token) + aria-selected; inactive panels carry the hidden
 * property + data-hidden. data-activation-direction is deliberately NOT
 * emitted - no shipped class consumes it (add it with the animated
 * indicator, when something does).
 *
 * Under a Turbo morph the tab shown is one choice: the one a person went
 * to stays until the server renders another tab active than it did last,
 * and then the server's is shown. Triggers and panels agree either way.
 *
 * Panels are scoped to THIS root (a nested Tabs inside a panel owns its own
 * triggers/panels - the DOM is the registry, same rule as roving-focus).
 */
export default class TabsController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry:tabs:change"]

  static values = {
    // false = manual activation (arrows only move focus; Enter/Space - the
    // native button click - activates). true is the APG-recommended default.
    activateOnFocus: { type: Boolean, default: true }
  }

  // The tab the server rendered active last.
  #served = null

  /**
   * Reconcile-on-connect: derives the full vocabulary from the
   * server-rendered data-active truth (the body comment holds the rules).
   */
  connect() {
    // Reconcile-on-connect: the server-rendered data-active trigger is the
    // truth; aria-selected/tabindex/hidden are (re)derived from it, so a
    // Turbo re-render can never leave mixed vocabularies. No data-active
    // anywhere -> the first enabled trigger becomes active.
    const value = this.#activeIn(this.element)

    if (value !== undefined) this.#apply(value, { silent: true })
    this.#served ??= value

    let shown

    useMorphChoice(this, {
      choose: (served) => {
        const next = this.#activeIn(served)

        shown = next === this.#served ? this.#activeValue() : next
        this.#served = next
        return {}
      },
      settle: () => {
        const known = this.#triggers().some((trigger) => trigger.dataset.value === shown)
        const settled = known ? shown : this.#served

        if (settled !== undefined) this.#apply(settled, { silent: true })
      }
    })
  }

  /** Unwires the morph listeners. */
  disconnect() {
    teardown(this)
  }

  /**
   * Each trigger's click action: activates the pressed trigger's value.
   *
   * @param {MouseEvent} event
   */
  activate(event) {
    const trigger = this.#triggerFrom(event)

    if (!trigger || this.#disabled(trigger)) return

    this.#apply(trigger.dataset.value)
  }

  /**
   * The tablist's roving-focus entry action - automatic activation
   * follows the roving focus via the roving controller's entry event
   * (deterministic: never depends on the platform firing focusin for a
   * programmatic .focus()). A raw focusin routes here too, so hand-wired
   * hosts get the same behavior.
   *
   * @param {CustomEvent | FocusEvent} event
   */
  focusActivate(event) {
    if (!this.activateOnFocusValue) return

    const trigger = (event.detail && event.detail.item) || this.#triggerFrom(event)

    if (!trigger || this.#disabled(trigger)) return
    if (trigger.hasAttribute("data-active")) return // already there - no re-fire

    this.#apply(trigger.dataset.value)
  }

  /**
   * The programmatic controllable-state surface: setValue("account").
   * Unknown values are ignored (the contract's guard). Returns the
   * resulting state - what an agent tool reports back - so a no-op is
   * visible as changed: false.
   *
   * @param {string} value - a trigger's data-value (stringified)
   * @returns {{ value: string, changed: boolean }} the active value after the call
   */
  setValue(value) {
    const next = String(value)
    const known = this.#triggers().some((trigger) => trigger.dataset.value === next)
    const before = this.#activeValue()

    if (known) this.#apply(next)

    return { value: known ? next : before, changed: known && next !== before }
  }

  /**
   * The value of the tab an element's markup has active, or of the first
   * enabled one where none is.
   *
   * @param {Element} root - this tabs' element, or the one the server
   *   rendered for it
   * @returns {string | undefined}
   */
  #activeIn(root) {
    const triggers = this.#triggers(root)
    const active = triggers.find((trigger) => trigger.hasAttribute("data-active"))

    return (active ?? triggers.find((trigger) => !this.#disabled(trigger)))?.dataset.value
  }

  #activeValue() {
    return this.#triggers().find((trigger) => trigger.getAttribute("aria-selected") === "true")?.dataset.value ?? ""
  }

  #apply(value, { silent = false } = {}) {
    for (const trigger of this.#triggers()) {
      const active = trigger.dataset.value === value

      if (silent) markState(trigger, active ? "active" : "inactive")
      else setState(trigger, active ? "active" : "inactive")
      trigger.setAttribute("aria-selected", active ? "true" : "false")
      // The active tab is the roving tab stop (re-entering the tablist
      // lands on the selection) - the stamp roving-focus adopts.
      trigger.setAttribute("tabindex", active ? "0" : "-1")
    }

    for (const panel of this.#panels()) {
      const active = panel.dataset.value === value

      panel.hidden = !active
      if (active) panel.removeAttribute("data-hidden")
      else panel.setAttribute("data-hidden", "")
    }

    if (!silent) this.dispatch("change", { prefix: EVENT_PREFIX, detail: { value } })
  }

  #triggerFrom(event) {
    const origin = event.target instanceof Element ? event.target : null

    return origin?.closest(TRIGGER_SELECTOR) ?? null
  }

  #disabled(trigger) {
    return trigger.hasAttribute("disabled") || trigger.hasAttribute("data-disabled")
  }

  #triggers(root = this.element) {
    return [...root.querySelectorAll(TRIGGER_SELECTOR)].filter((el) => this.#owns(el, root))
  }

  #panels() {
    return [...this.element.querySelectorAll(PANEL_SELECTOR)].filter((el) => this.#owns(el))
  }

  #owns(el, root = this.element) {
    return el.closest(`[data-controller~="${this.identifier}"]`) === root
  }
}
