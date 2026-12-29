import { Controller } from "@hotwired/stimulus"
import { useFormReset } from "@poetry/controllers/behaviors/form_reset"
import { morphUnderway, useMorphChoice } from "@poetry/controllers/behaviors/morph_choice"
import { teardown } from "@poetry/controllers/helpers/scope"
import { setState } from "@poetry/controllers/helpers/state"
import { typedInto } from "@poetry/controllers/helpers/typed_text"

const ITEM_SELECTOR = '[data-slot="radio-group-item"]'
const INDICATOR_SELECTOR = '[data-slot="radio-group-indicator"]'

/**
 * The RadioGroup checked-value machine (the Accordion composition shape):
 * this controller owns ONLY the value + attribute/input writes - ZERO
 * keyboard code. The shared poetry--core--roving-focus runs on the same
 * root in its DEFAULT tabindex-managing mode (one Tab stop) with the
 * orientation: "both" extension (all four arrows, APG radio), and this
 * controller consumes its cancelable entry event to implement SELECTION
 * FOLLOWS FOCUS: entry fires only on arrow/Home/End navigation - never on
 * Tab or click-focus - so checking on entry is exactly the APG contract
 * (Tab into the group never changes the value; contractual).
 *
 * The form story is the hidden-native-input rule: one <input type=radio>
 * per item, shared name (aria-hidden, tabindex=-1) - native radio
 * serialization, byte-identical to collection_radio_buttons. check() writes
 * every item's aria-checked/checked pair/indicator, sets the hidden input's
 * .checked (the native group unchecks siblings; written explicitly anyway -
 * belt and braces), moves the roving tab stop to the checked item, and
 * dispatches poetry:radio-group:change + native input/change on the newly
 * checked hidden input (Rails autosave/change-tracking listeners fire).
 *
 * Under a Turbo morph the group is one choice: the person's while it
 * differs from the one the server rendered last (the inputs' defaults)
 * and the new render still has its item, the server's otherwise. A form
 * reset gives the server's last. Neither sends an event.
 */
export default class RadioGroupController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry:radio-group:change"]

  static values = {
    // The checked item's value; empty when none is checked.
    value: { type: String, default: "" }
  }

  static targets = ["input"]

  #connected = false

  /**
   * Reconcile-on-connect: adopts the server-checked item into the Value
   * when none was given, else normalizes the DOM to the Value (the body
   * comment holds the rules).
   */
  connect() {
    // Reconcile-on-connect: the server renders the checked state (aria +
    // the checked pair + input checked + the tab stop); adopt it into the Value
    // when the Value was not given, else normalize the DOM to the Value.
    if (this.valueValue === "") {
      const checked = this.#items().find((item) => item.getAttribute("aria-checked") === "true")

      if (checked) this.valueValue = checked.dataset.value ?? ""
    } else {
      this.#write(this.valueValue)
    }

    // A group given no id is built anew by a morph, which brings the
    // person's choice to its inputs.
    const brought = typedInto(this.inputTargets[0])

    if (brought !== undefined) this.#write(this.valueValue = brought ?? "")

    this.#connected = true
    useMorphChoice(this, {
      choose: (served) => ({ [`data-${this.identifier}-value-value`]: this.#valueAfter(served) || null }),
      settle: () => this.#write(this.valueValue)
    })
    useFormReset(this, this.element.closest("form"), () => {
      this.valueValue = this.#items().find((item) => this.#inputFor(item)?.checked)?.dataset.value ?? ""
      this.#write(this.valueValue)
    })
  }

  /** Unwires the morph and form-reset listeners. */
  disconnect() {
    teardown(this)
  }

  // --- actions ---

  /**
   * Each item's click action (Space arrives here too, via native button
   * activation): checks the pressed item.
   *
   * @param {MouseEvent} event
   */
  check(event) {
    const origin = event.currentTarget instanceof Element ? event.currentTarget : event.target
    const item = origin instanceof Element ? origin.closest(ITEM_SELECTOR) : null

    if (item) this.#check(item)
  }

  /**
   * The roving-focus entry action - the entry event fires ONLY on
   * arrow/Home/End navigation (never on Tab), so this IS
   * selection-follows-focus (the APG contract).
   *
   * @param {CustomEvent} event - detail.item is the entered radio
   */
  entryCheck(event) {
    const item = event.detail?.item

    if (item instanceof Element && item.matches(ITEM_SELECTOR)) this.#check(item)
  }

  // --- the programmatic controllable-state surface ---

  /**
   * The programmatic controllable-state surface: checks the item carrying
   * `value`. Unknown values log a debug line and change nothing.
   *
   * @param {string} value - an item's data-value
   */
  setValue(value) {
    const item = this.#itemFor(value)

    if (!item) {
      console.debug(`poetry--core--radio-group: unknown value "${value}"`)
      return
    }

    this.#check(item)
  }

  /**
   * Stimulus value callback: re-writes the DOM when the Value changes
   * after connect (an Outlet or a host writing the attribute directly).
   *
   * @param {string} value
   * @param {string} previous
   */
  valueValueChanged(value, previous) {
    if (!this.#connected || value === previous || morphUnderway(this)) return

    this.#write(value)
  }

  // --- the checked-value machine ---

  #check(item) {
    if (this.#disabled(item)) return

    const value = item.dataset.value ?? ""

    if (value === this.valueValue) return // re-check no-ops (radios never uncheck)

    const previous = this.valueValue

    // Write synchronously (the Value's changed callback arrives on the
    // MutationObserver microtask - too late for the machine); the Value is
    // updated for the controllable-state surface and re-writes idempotently.
    this.valueValue = value
    this.#write(value)
    this.dispatch("change", { prefix: "poetry:radio-group", detail: { value, previous } })

    // The native mirror on the newly checked hidden input - the Rails
    // ecosystem's change/input listeners work with zero shims.
    const input = this.#inputFor(item)

    input?.dispatchEvent(new Event("input", { bubbles: true }))
    input?.dispatchEvent(new Event("change", { bubbles: true }))
  }

  /**
   * The value the group ends a morph with.
   *
   * @param {Element} served - the group the server renders now
   * @returns {string}
   */
  #valueAfter(served) {
    const last = this.#items().find((item) => this.#inputFor(item)?.defaultChecked)?.dataset.value ?? ""
    const items = [...served.querySelectorAll(ITEM_SELECTOR)]

    if (this.valueValue !== last && items.some((item) => item.dataset.value === this.valueValue)) return this.valueValue

    return items.find((item) => item.getAttribute("aria-checked") === "true")?.dataset.value ?? ""
  }

  // The one write path: aria-checked + the checked pair written together on every
  // item, indicator visibility, hidden input .checked, and the roving tab
  // stop moved to the checked item.
  #write(value) {
    const items = this.#items()
    const checkedItem = items.find((item) => (item.dataset.value ?? "") === value) ?? null

    for (const item of items) {
      const checked = item === checkedItem

      item.setAttribute("aria-checked", String(checked))
      setState(item, checked ? "checked" : "unchecked")
      item.querySelector(INDICATOR_SELECTOR)?.toggleAttribute("hidden", !checked)

      const input = this.#inputFor(item)

      if (input) input.checked = checked
    }

    this.#moveTabStop(items, checkedItem)
  }

  // One tabindex=0 - the checked item (or the first enabled when nothing is
  // checked); roving-focus adopts the stamp (its current-stop scan reads
  // tabindex="0").
  #moveTabStop(items, checkedItem) {
    const target = (checkedItem && !this.#disabled(checkedItem) ? checkedItem : null) ??
      items.find((item) => !this.#disabled(item))

    if (!target) return

    for (const item of items) item.setAttribute("tabindex", item === target ? "0" : "-1")
  }

  #items() {
    return Array.from(this.element.querySelectorAll(ITEM_SELECTOR))
  }

  #itemFor(value) {
    return this.#items().find((item) => (item.dataset.value ?? "") === value) ?? null
  }

  // The hidden native radio rides inside its item (the skeleton's shape);
  // the target scope is the fallback for hosts that render inputs elsewhere.
  #inputFor(item) {
    return item.querySelector('input[type="radio"]') ??
      this.inputTargets.find((input) => input.value === item.dataset.value) ?? null
  }

  #disabled(item) {
    return item.hasAttribute("disabled") || item.hasAttribute("data-disabled") ||
      this.element.hasAttribute("data-disabled")
  }
}
