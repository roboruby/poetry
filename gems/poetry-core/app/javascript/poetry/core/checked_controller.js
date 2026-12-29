import { Controller } from "@hotwired/stimulus"
import { useFormReset } from "@poetry/controllers/behaviors/form_reset"
import { claimAttributes, releaseAttributes } from "@poetry/controllers/helpers/morph_guard"
import { scopeOf, teardown } from "@poetry/controllers/helpers/scope"
import { setState, stateOf } from "@poetry/controllers/helpers/state"
import { describeField, typedInto } from "@poetry/controllers/helpers/typed_text"

const EVENT_PREFIXES = ["poetry:checkbox", "poetry:switch", "poetry:checked"]
// What says the state, on the control and on its parts.
const MARKS = ["aria-checked", "data-checked", "data-unchecked", "data-indeterminate"]

/**
 * The toggle family's checked-state owner (Checkbox introduces it; Switch
 * reuses it VERBATIM - zero fork, CI-asserted). The architecture is the
 * STORE INVERSION: the hidden native <input type=checkbox> is the form
 * participant AND the store - the visual button[role=checkbox|switch] only
 * REFLECTS it (aria-checked incl. "mixed" + the data-checked/data-unchecked/
 * data-indeterminate attributes on the control and every part that carries
 * them: the checkbox indicator, the switch thumb). Every transition writes the input FIRST, dispatches a REAL
 * bubbling change event (no synthetic prototype-setter dance - the
 * input LEADS and the visual follows), then reflects attributes.
 *
 * The three states: checked / unchecked / indeterminate. Indeterminate is
 * server/programmatic only (aria-checked=mixed, input.indeterminate - a
 * JS-only property re-derived from the checked attributes on connect); the first user
 * toggle resolves it to CHECKED - contractual, do not loosen. A Switch
 * never renders it (the Ruby component raises), so that branch is
 * simply dormant there.
 *
 * Enter is suppressed on role=checkbox ONLY (WAI-ARIA: checkboxes activate
 * on Space alone); role=switch has no keydown
 * handler, so Enter toggles via the native button click (a deliberate
 * asymmetry, keyed off the role - no controller fork).
 *
 * Under a Turbo morph the control, its parts and the input are one: all
 * keep the person's state while it differs from the one the server
 * rendered last, and all follow the server when it does not (the morph
 * guard's rule for a form control). A state changed and changed back, or
 * one the server has come to agree with, is the server's again.
 *
 * No inputId value -> pure visual mode: state lives on the button's
 * checked attributes alone (controlled-UI cases like DataTable row selection).
 * The component-flavored prefixes the dynamic dispatch below emits under
 * (data-component on the host: checkbox / switch, with the bare fallback) -
 * the events declaration, the portal bridge, and the manifest enumerate
 * these REAL names; the identifier-default name never fires here.
 */
export default class CheckedController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = EVENT_PREFIXES.map((prefix) => `${prefix}:change`)

  static values = {
    // The id of the hidden input that carries the checked state to the form, when
    // the control has one.
    inputId: { type: String, default: "" }
  }

  #keydown = null
  // The state the server rendered last: what a form reset goes back to,
  // and what tells a person's state from the server's under a morph.
  #served = null

  /**
   * Reconcile-on-connect: derives input.checked/indeterminate from the
   * checked attributes (the server truth), arms the form-reset restore,
   * and installs the role-keyed Enter suppression.
   */
  connect() {
    const input = this.#input()

    // Reconcile-on-connect: the checked attributes are the server truth
    // (Turbo Stream re-render safe); input.indeterminate has no attribute -
    // derive it.
    if (input) {
      const state = this.#state()

      // A page restored from the cache may hold a person's state: the
      // input's default is still the server's.
      this.#served ??= state === "indeterminate" ? state : (input.defaultChecked ? "checked" : "unchecked")
      // A control given no id is built anew by a morph, which brings the
      // person's state to its input.
      this.#show(typedInto(input) ?? state)
      scopeOf(this).defer(describeField(input, {
        typed: () => (this.#state() === this.#served ? undefined : this.#state())
      }))

      // Native form reset restores the server-rendered checked attribute -
      // initial-state restore for free.
      useFormReset(this, input.form, () => {
        input.indeterminate = this.#served === "indeterminate"
        this.#reflect(input.indeterminate ? "indeterminate" : (input.checked ? "checked" : "unchecked"))
      })
    }

    this.#served ??= this.#state()
    this.element.addEventListener("turbo:before-morph-element", this.#morphReaches)

    // WAI-ARIA: a checkbox does not activate on Enter (Space only - the
    // form's Enter-to-submit is unaffected). Keyed off the role so the
    // Switch reuse keeps its native Enter-toggles behavior.
    if (this.element.getAttribute("role") === "checkbox") {
      this.#keydown = (event) => {
        if (event.key === "Enter") event.preventDefault()
      }
      this.element.addEventListener("keydown", this.#keydown)
    }
  }

  /** Unwires the keydown, morph and form-reset listeners. */
  disconnect() {
    this.element.removeEventListener("turbo:before-morph-element", this.#morphReaches)
    if (this.#keydown) this.element.removeEventListener("keydown", this.#keydown)
    teardown(this)

    this.#keydown = null
  }

  /**
   * Control activation (click / Space / label-for): indeterminate
   * resolves to checked (contractual), else flip.
   */
  toggle() {
    if (this.#disabled()) return

    const state = this.#state()
    const wasIndeterminate = state === "indeterminate"

    this.#commit(wasIndeterminate ? true : state !== "checked", { wasIndeterminate })
  }

  // --- the programmatic controllable-state surface ---

  /** Programmatically checks (see set). */
  check() {
    this.set(true)
  }

  /** Programmatically unchecks (see set). */
  uncheck() {
    this.set(false)
  }

  /**
   * The programmatic controllable-state surface: set(true | false |
   * "indeterminate") reaches all three states (the select-all recipe -
   * checkbox_group_controller - re-enters indeterminate this way).
   *
   * @param {boolean | "indeterminate"} state
   * @param {Object} [options]
   * @param {boolean} [options.silent=false] - no events: a state that
   *   follows from a render, which no one pressed for
   */
  set(state, { silent = false } = {}) {
    if (this.#disabled()) return

    if (silent) this.#show(state === "indeterminate" ? state : (state ? "checked" : "unchecked"))
    else if (state === "indeterminate") this.#commitIndeterminate()
    else this.#commit(Boolean(state), { wasIndeterminate: this.#state() === "indeterminate" })
  }

  // --- the one write path: input first, real change event, then reflect ---

  #commit(checked, { wasIndeterminate = false } = {}) {
    const input = this.#input()

    if (input) {
      input.indeterminate = false
      input.checked = checked
      input.dispatchEvent(new Event("change", { bubbles: true }))
    }

    this.#reflect(checked ? "checked" : "unchecked")

    // The component-flavored observe surface (poetry:checkbox:change /
    // poetry:switch:change) without forking the shared controller: the
    // prefix derives from the host's data-component self-id.
    this.dispatch("change", {
      prefix: `poetry:${this.element.dataset.component ?? "checked"}`,
      detail: { checked, was_indeterminate: wasIndeterminate }
    })
  }

  #commitIndeterminate() {
    const input = this.#input()

    if (input) {
      input.checked = false
      input.indeterminate = true
      input.dispatchEvent(new Event("change", { bubbles: true }))
    }

    this.#reflect("indeterminate")
    this.dispatch("change", {
      prefix: `poetry:${this.element.dataset.component ?? "checked"}`,
      detail: { checked: false, was_indeterminate: false, indeterminate: true }
    })
  }

  /**
   * Shows a state and makes the input say the same, with no event.
   *
   * @param {string} state - checked, unchecked or indeterminate
   */
  #show(state) {
    const input = this.#input()

    if (input) this.#fill(input, state)
    if (this.#state() !== state) this.#reflect(state)
  }

  /**
   * Writes a state to the input.
   *
   * @param {HTMLInputElement} input
   * @param {string} state - checked, unchecked or indeterminate
   */
  #fill(input, state) {
    input.checked = state === "checked"
    input.indeterminate = state === "indeterminate"
  }

  // Hears a morph reach the control (turbo:before-morph-element), before
  // it writes anything there. Whose state it is, is settled for the
  // control and its parts together; the input is the guard's, which knows
  // two states of the three, and may be reached before or after. So it is
  // made to say what the control says once the morph has passed: a morph
  // is synchronous, and a microtask runs after it.
  #morphReaches = ({ target, detail }) => {
    if (target !== this.element || !detail?.newElement) return

    const settle = this.#state() === this.#served ? releaseAttributes : claimAttributes

    for (const element of [this.element, ...this.#parts()]) settle(element, MARKS)
    this.#served = this.#stateIn(detail.newElement)
    queueMicrotask(() => this.#show(this.#state()))
  }

  // aria-checked (mixed mapping) and the checked attributes are written
  // TOGETHER, on the control AND every part that mirrors the checked state
  // (indicator / thumb) - recognized by wearing any of the family's pair
  // attributes (data-checked / data-unchecked / data-indeterminate).
  #reflect(state) {
    this.element.setAttribute("aria-checked", state === "indeterminate" ? "mixed" : String(state === "checked"))
    setState(this.element, state)

    for (const part of this.#parts()) setState(part, state)
  }

  /**
   * The parts that mirror the state: the indicator, the thumb.
   *
   * @returns {NodeListOf<Element>}
   */
  #parts() {
    return this.element.querySelectorAll("[data-checked], [data-unchecked], [data-indeterminate]")
  }

  #state() {
    return this.#stateIn(this.element)
  }

  /**
   * The state an element says: this control, or the one the server
   * rendered for it.
   *
   * @param {Element} element - a button[role=checkbox|switch]
   * @returns {string} checked, unchecked or indeterminate
   */
  #stateIn(element) {
    const state = stateOf(element)

    if (state) return state

    const aria = element.getAttribute("aria-checked")

    return aria === "mixed" ? "indeterminate" : (aria === "true" ? "checked" : "unchecked")
  }

  #input() {
    return this.inputIdValue ? document.getElementById(this.inputIdValue) : null
  }

  #disabled() {
    return this.element.hasAttribute("disabled") || this.element.getAttribute("aria-disabled") === "true"
  }
}
