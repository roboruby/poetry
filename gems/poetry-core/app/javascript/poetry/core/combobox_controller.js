import { Controller } from "@hotwired/stimulus"
import { collectionItems } from "@poetry/controllers/helpers/collection"
import { directionOf } from "@poetry/controllers/helpers/direction"
import { isImeKeydown } from "@poetry/controllers/helpers/escape"
import { nameListboxByLabels } from "@poetry/controllers/helpers/listbox_name"
import { useFormReset } from "@poetry/controllers/behaviors/form_reset"
import { useListen } from "@poetry/controllers/behaviors/listen"
import { morphUnderway, useMorphChoice } from "@poetry/controllers/behaviors/morph_choice"
import { useOverlay } from "@poetry/controllers/behaviors/overlay"
import { isPortaled } from "@poetry/controllers/helpers/portal"
import { teardown } from "@poetry/controllers/helpers/scope"
import { isChoiceMoving } from "@poetry/controllers/helpers/moved_choice"
import { carryPicked, servedValues, valueAfterMorph, valuesAfterMorph, valuesInOrder } from "@poetry/controllers/helpers/served_options"
import { setState } from "@poetry/controllers/helpers/state"
import { tabbableWithin } from "@poetry/controllers/helpers/tabbable"
import { describeField, typedInto } from "@poetry/controllers/helpers/typed_text"

const TRIGGER_SELECTOR = '[data-slot="combobox-trigger"]'
const NATIVE_SELECTOR = '[data-slot="combobox-native"]'
const VALUE_SELECTOR = '[data-slot="combobox-value"]'
const CONTENT_SELECTOR = '[data-slot="combobox-content"]'
const CLEAR_SELECTOR = '[data-slot="combobox-clear"]'
const CHIPS_SELECTOR = '[data-slot="combobox-chips"]'
const CHIP_SELECTOR = '[data-slot="combobox-chip"]'
const CHIP_REMOVE_SELECTOR = '[data-slot="combobox-chip-remove"]'
const COMMAND_SELECTOR = '[data-slot="combobox-command"]'
const INPUT_SELECTOR = '[data-slot="combobox-input"], [data-slot="combobox-chip-input"]'
const ITEM_SELECTOR = '[data-slot="combobox-item"]'
const ITEM_TEXT_SELECTOR = '[data-slot="combobox-item-text"]'

const EVENT_PREFIX = "poetry:combobox"
const COMMAND_IDENTIFIER = "poetry--core--command"

// NO roving-focus (the popup is Command's activedescendant session - the
// family's first popup without it).
const CONTENT_LAYER_CONTROLLERS = ["poetry--core--focus-scope", "poetry--core--dismissable"]

/**
 * The Combobox ORCHESTRATOR: Select's shell
 * x Command's engine, composed VIA THE EVENT CONTRACT ONLY - this thin
 * controller owns open/close + the commit pipeline + autofill adoption and
 * listens for the embedded engine's poetry:command:select; it contains NO
 * filter/highlight/scoring code (Command owns those) and Command gained no
 * combobox code (engine purity, fenced both directions by the conformance
 * greps). What it shares with SelectController is the SKELETON, the
 * overlay machine in behaviors/overlay.js (show and hide sequencing,
 * the late portal, the layer tokens, the vetoes); the policies (the
 * native-first 5-step pipeline, the adoption path, the three deltas
 * below) stay here. A facade over the policies was evaluated and
 * declined once, and that call stands: only the sequence is shared.
 *
 * THE THREE DELIBERATE DELTAS vs Select, each pinned by tests so neither
 * sibling's rules leak:
 * - open focuses the COMMAND INPUT for every reason (a combobox session is
 *   a TYPING session - APG editable combobox); the selected option gets the
 *   HIGHLIGHT (activedescendant, via the Command controller) + scroll, not
 *   DOM focus;
 * - Tab while open CLOSES WITHOUT COMMIT and lets focus proceed (Popover
 *   semantics, modal:false default; modal:true restores the trap) - Select
 *   is Tab-inert;
 * - a printable key on the CLOSED trigger OPENS and SEEDS the filter
 *   (typing filters, never blind-commits) - Select's closed-trigger
 *   typeahead-commit does NOT port.
 *
 * TWO MEANINGS, TWO ATTRIBUTES, ONE LIST: data-highlighted +
 * aria-activedescendant = position (Command's, never aria-selected);
 * aria-selected + data-selected + the indicator = the COMMITTED value
 * (Select's twin-write, written only here, in the pipeline).
 *
 * THE SYNC INVARIANT (Select's, inherited): native_select.value, the value
 * Value, the twin-write, and the display never diverge - every write path
 * funnels through #apply, NATIVE FIRST (serialization truth is never
 * behind the facade), with real bubbling change/input on the native so
 * Turbo auto-submit and form listeners work unmodified.
 *
 * MULTIPLE (the input-inside layout): the value is a
 * LIST (the value Value carries a JSON array over the same String seam),
 * the native is a <select multiple> posting name[], and the trigger is
 * replaced by the chips FIELD - one chip per committed value IN VALUE
 * ORDER with the filter input inline after them (data-slot=combobox-chip-input,
 * which the engine resolves too; the engine itself rides the ROOT).
 * Selection TOGGLES and the popup STAYS OPEN; chips take REAL DOM focus
 * (:focus-visible styles it - never data-highlighted) and focusing a chip
 * closes the popup; Backspace on the empty input removes the last chip;
 * Escape on the CLOSED popup clears the query and wipes the selection.
 * The input NEVER mirrors selection text; single-mode paths are
 * behavior-identical.
 *
 * Under a Turbo morph the choice is the person's while it differs from the
 * one the server rendered last, and the server's otherwise; where several
 * are taken each option is asked about on its own. A form reset gives the
 * server's last. Neither is a person's change, so neither sends an event.
 * An option the new render no longer lists is let go, except where the
 * server loads the list as one types (the engine's filter off): there the
 * page never listed it, and the person's pick stays with its option.
 */
export default class ComboboxController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = [
    "poetry:combobox:change", "poetry:combobox:closed", "poetry:combobox:open",
    "poetry:combobox:select"
  ]

  static values = {
    // Whether the popup is open.
    open: { type: Boolean, default: false },
    // Single: the committed value. multiple: a JSON array over the same
    // String seam (parsed by #listValues, serialized by #applyValues).
    value: { type: String, default: "" },
    // DEFAULT FALSE - Popover semantics (Tab-out closes, no scrim); true
    // restores the focus-scope trap for dialog-critical pickers.
    modal: { type: Boolean, default: false },
    // multiple: the value is a LIST, the trigger is the chips
    // field, selection toggles, the popup stays open on select.
    multiple: { type: Boolean, default: false }
  }

  #overlay = null
  #applied = ""
  // The list the server rendered last, in its order, which the native
  // select's defaults do not keep: what a form reset goes back to.
  #served = []
  #forget = null // stops describing the native select
  #placeholder = ""
  #dismissedEvent = null

  /**
   * Wires the content (and chips-field) listeners, captures the
   * placeholder, reconciles silently from the native select / the Value
   * (multiple parses the JSON-array seam), and catches a server-open
   * popup up (layers + the late portal).
   */
  connect() {
    this.#overlay = useOverlay(this, {
      content: () => this.#content(),
      listen: (content) => this.#listenTo(content),
      trigger: () => this.#trigger(),
      expander: () => this.#expander(),
      layers: CONTENT_LAYER_CONTROLLERS,
      eventPrefix: EVENT_PREFIX,
      modal: () => this.modalValue,
      reasons: true,
      vetoMountAutoFocus: true,
      // A press outside ends with focus on the trigger (the inline input
      // in multiple), unless it gave focus to a control.
      returnLostFocus: true,
      activateLayers: (content) => this.#activateLayers(content),
      onOpen: (content, { seed }) => this.#opened(seed),
      onHidden: () => this.#command()?.reset(),
      insideAlso: (origin) => this.multipleValue && Boolean(this.#chips()?.contains(origin)),
      onDismiss: (event) => { this.#dismissedEvent = event.detail?.originalEvent ?? null }
    })

    this.#overlay.wire()

    const chips = this.#chips()

    // The chips FIELD is a second wired keyboard surface in multiple
    // (Tab-out closes from the inline input exactly like from the popup).
    if (chips) useListen(this, chips, "keydown", this.#onKeydown)

    this.#nameListbox()

    const display = this.#display()

    this.#placeholder = display?.dataset.placeholder ??
      (this.#trigger()?.hasAttribute("data-placeholder") ? (display?.textContent ?? "").trim() : "")

    // Reconcile-on-connect (Turbo Stream re-render safe): the native select
    // is the serialization truth (Select-exact). multiple reads the value
    // Value's JSON array, falling back to the native's selectedOptions.
    const serverValue = this.multipleValue
      ? this.#reconciledValues()
      : (this.valueValue !== "" ? this.valueValue : (this.#native()?.value ?? ""))

    // Read before the server's value is written over it.
    const brought = this.#brought(serverValue)

    this.#applied = serverValue
    this.#apply(serverValue, { silent: true, force: true })

    this.#served = this.multipleValue ? this.#applied : []
    if (brought !== undefined) this.#restore(brought)

    useMorphChoice(this, {
      choose: (served) => this.#chosenAfter(served),
      settle: () => {
        this.#restore(this.#brought(this.#served) ?? this.valueValue)
        this.#describe()
      }
    })
    this.#describe()
    useFormReset(this, this.#native()?.form, () => {
      const values = this.#nativeValues()

      this.#restore(this.multipleValue ? (this.#sameMembers(values, this.#served) ? this.#served : values) : this.#native().value)
    })

    this.#overlay.connect()
  }

  /**
   * Tears the scope down: the content and chips listeners, a pending
   * exit, the layer tokens and portaled content (restored home, or
   * dropped when the home is gone - never stranded).
   */
  disconnect() {
    this.#overlay?.disconnect()
    this.#forget?.()
    teardown(this)
  }

  // --- controllable state ---

  /**
   * Stimulus value callback - controllable open state.
   *
   * @param {boolean} value
   */
  openValueChanged(value) {
    if (!this.#overlay?.connected()) return

    if (value && !this.#isOpen()) this.#show("trigger-press")
    else if (!value && this.#isOpen()) this.#hide("none")
  }

  /**
   * Stimulus value callback - controllable value (multiple parses the
   * JSON-array seam; both modes no-op on the applied echo).
   *
   * @param {string} value
   */
  valueValueChanged(value) {
    if (!this.#overlay?.connected() || morphUnderway(this)) return

    if (this.multipleValue) {
      const values = this.#listValues(value)

      if (this.#sameValues(values, this.#applied)) return

      this.#apply(values)
      return
    }

    if (value === this.#applied) return

    this.#apply(value)
  }

  // --- trigger actions ---

  /** The trigger's click action: open <-> close. */
  toggle() {
    if (this.#isOpen()) this.#hide("trigger-press")
    else this.#show("trigger-press")
  }

  /**
   * The trigger's keydown action: Enter / Space / ArrowDown / ArrowUp
   * open (reason: list-navigation). A PRINTABLE key opens AND seeds the
   * filter input with the char (reason: keyboard + the char as
   * data-open-seed, a poetry extension - the char is never lost, the
   * filter pass runs immediately). There is deliberately NO
   * closed-trigger typeahead-commit here.
   *
   * @param {KeyboardEvent} event
   */
  triggerKeydown(event) {
    if (this.#isOpen()) return

    if (event.key === "Enter" || event.key === " " || event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault()
      this.#show("list-navigation")
      return
    }

    if (event.key.length === 1 && !event.ctrlKey && !event.altKey && !event.metaKey) {
      event.preventDefault()
      this.#show("keyboard", { seed: event.key })
    }
  }

  // --- the chips field (multiple) ---

  /**
   * The chips frame's pointerdown action (multiple): a press anywhere in
   * the FRAME focuses the input and opens the popup (the whole frame IS
   * the field) - except a chip-remove press, which is a removal,
   * never a chips-area press.
   *
   * @param {PointerEvent} event
   */
  chipsPointerdown(event) {
    const input = this.#input()

    if (!input || input.disabled) return
    if (event.target instanceof Element && event.target.closest(CHIP_REMOVE_SELECTOR)) return

    // Keep the press from landing focus on the frame/chip; a press on the
    // input itself keeps native caret placement.
    if (event.target !== input) event.preventDefault()

    input.focus()

    if (!this.#isOpen()) this.#show("trigger-press")
  }

  /**
   * The inline input's OWN keyboard map (multiple; the engine's map rides
   * the same keydown): Backspace on an empty input removes the LAST chip
   * (focus stays here), the arrow toward the chips at caret 0 walks into
   * them (ArrowLeft, and ArrowRight under dir="rtl"),
   * ArrowDown/Up reopen the popup, Enter with no highlight closes, and
   * Escape on the CLOSED popup clears the query AND wipes the selection
   * to [] (contractual; readOnly blocks every mutation).
   *
   * @param {KeyboardEvent} event
   */
  inputKeydown(event) {
    if (!this.multipleValue) return

    const input = event.target

    switch (event.key) {
      case "Backspace": {
        if (input.value !== "" || input.readOnly) return
        if (this.#applied.length === 0) return

        this.#apply(this.#applied.slice(0, -1))
        return
      }
      case "ArrowLeft":
      case "ArrowRight": {
        if (event.key !== this.#backKey()) return
        if (input.selectionStart !== 0 || input.selectionEnd !== 0) return

        const chips = this.#chipElements()

        if (chips.length > 0) {
          event.preventDefault()
          this.#focusChip(chips[chips.length - 1])
        }
        return
      }
      case "ArrowDown":
      case "ArrowUp":
        if (!this.#isOpen()) this.#show("list-navigation")
        return
      case "Enter":
        if (this.#isOpen() && !this.#highlightedOption()) this.#hide("none")
        return
      case "Escape": {
        // The press that just dismissed the popup must not ALSO wipe - and
        // neither may an IME composition-cancel Escape (the user is dropping
        // a composition, not asking to clear the field).
        if (event === this.#dismissedEvent || this.#isOpen() || input.readOnly) return
        if (isImeKeydown(event)) return

        this.#command()?.reset()
        if (this.#applied.length > 0) this.#apply([])
        return
      }
      default:
        // Everything else belongs to the input or the engine's map.
    }
  }

  /**
   * A focused chip's keyboard map: Left/Right go to the chip on their side
   * (off either end -> back to the input), Backspace/Delete remove (next
   * highlight: same index, step back at the tail, the input once
   * emptied), Enter/Space are no-ops returning to the input, ArrowDown/Up
   * reopen the popup, and a printable char resumes the typing session.
   *
   * @param {KeyboardEvent} event
   */
  chipKeydown(event) {
    const origin = event.currentTarget instanceof Element ? event.currentTarget : event.target
    const chip = origin instanceof Element ? origin.closest(CHIP_SELECTOR) : null

    if (!chip) return

    const chips = this.#chipElements()
    const index = chips.indexOf(chip)

    switch (event.key) {
      case "ArrowLeft":
      case "ArrowRight": {
        event.preventDefault()

        const next = index + (event.key === this.#backKey() ? -1 : 1)

        if (next >= 0 && next < chips.length) this.#focusChip(chips[next])
        else this.#input()?.focus()
        return
      }
      case "Backspace":
      case "Delete":
        event.preventDefault()

        if (this.#input()?.readOnly) return

        this.#removeAt(index)
        return
      case "Enter":
      case " ":
        event.preventDefault()
        this.#input()?.focus()
        return
      case "ArrowDown":
      case "ArrowUp":
        event.preventDefault()
        this.#input()?.focus()
        if (!this.#isOpen()) this.#show("list-navigation")
        return
      default:
        // A printable char refocuses the input (the key lands there).
        if (event.key.length === 1 && !event.ctrlKey && !event.altKey && !event.metaKey) {
          this.#input()?.focus()
        }
    }
  }

  /**
   * The chip-remove button's click action: removes the chip's value;
   * focus returns to the input WITHOUT opening (not a chips-area press).
   *
   * @param {MouseEvent} event
   */
  removeChip(event) {
    if (this.#input()?.readOnly) return

    const origin = event.currentTarget instanceof Element ? event.currentTarget : event.target
    const chip = origin instanceof Element ? origin.closest(CHIP_SELECTOR) : null
    const index = chip ? this.#chipElements().indexOf(chip) : -1

    if (index === -1) return

    const values = [...this.#applied]

    values.splice(index, 1)
    this.#apply(values)
    this.#input()?.focus()
  }

  // --- the show_clear X (its click action) ---

  /**
   * The show_clear X's click action - the trigger-side deselection
   * surface: commits the blank value through the
   * pipeline, then hands focus to the trigger (the X hides itself once
   * the value empties, and a focused hidden button would drop focus to
   * body). Single mode only (the component raises on multiple; the guard
   * here is belt and braces).
   *
   * @returns {{value: (string|Array<string>), changed: boolean}} the value
   *   after the clear and whether it moved (multiple mode: untouched, false)
   */
  clear() {
    if (this.multipleValue) return { value: [...this.#applied], changed: false }

    const changed = this.#applied !== ""

    if (changed) this.#apply("")
    this.#trigger()?.focus()

    return { value: "", changed }
  }

  // --- programmatic API ---

  /**
   * Programmatically opens.
   *
   * @param {string | Event} [reason="trigger-press"] - a family reason
   *   string; an Event reads as trigger-press
   * @param {Object} [options]
   * @param {string} [options.seed=""] - a printable char pre-seeding the
   *   filter input
   */
  open(reason = "trigger-press", { seed = "" } = {}) {
    if (reason instanceof Event) this.#show("trigger-press")
    else this.#show(reason, { seed })
  }

  /**
   * Programmatically closes.
   *
   * @param {string | Event} [reason="none"]
   */
  close(reason = "none") {
    this.#hide(reason instanceof Event ? "none" : reason)
  }

  /**
   * The programmatic controllable-state surface (multiple accepts an
   * array). Returns the resulting state - what an agent tool reports
   * back - so an unknown value (not committed) reads as changed: false.
   *
   * @param {string | string[] | null} value
   * @returns {{ value: string | string[], changed: boolean }}
   */
  setValue(value) {
    if (this.multipleValue) {
      const values = this.#listValues(value)

      if (this.#sameValues(values, this.#applied)) return { value: [...this.#applied], changed: false }

      this.#apply(values)

      return { value: [...this.#applied], changed: true }
    }

    const next = String(value ?? "")

    if (next === this.#applied) return { value: this.#applied, changed: false }
    if (next !== "" && !this.#items().some((item) => (item.dataset.value ?? "") === next)) {
      return { value: this.#applied, changed: false }
    }

    this.#apply(next)

    return { value: this.#applied, changed: true }
  }

  // --- autofill adoption (Select's path verbatim) ---

  /**
   * The hidden native's change action: browser autofill (or any
   * programmatic write) adopts - multiple compares MEMBERSHIP, not order
   * (the body comment holds the reorder rule).
   */
  nativeChanged() {
    if (this.multipleValue) {
      const values = this.#nativeValues()

      // MEMBERSHIP comparison, not order: a <select multiple> only knows
      // DOM order, so the pipeline's own bubbling change (value order
      // preserved) must never round-trip into a reorder.
      if (this.#sameMembers(values, this.#applied)) return

      this.#apply(values, { fromNative: true })
      return
    }

    const value = this.#native()?.value ?? ""

    if (value === this.#applied) return

    this.#apply(value, { fromNative: true })
  }

  // --- open / close ---

  #show(reason, { seed = "" } = {}) {
    // Named before it shows: a morph since the last open puts the server's
    // naming back.
    this.#nameListbox()
    this.#overlay.show(reason, { seed: seed || null })
  }

  /**
   * Names the listbox by the field's label, as the combobox is named,
   * never by the trigger's text (the value or the placeholder) and never
   * by the server's generic list label. The combobox is the trigger in
   * single mode and the chips frame's inline input in multiple; a
   * caller's aria-label or aria-labelledby reaches the listbox from the
   * server (helpers/listbox_name).
   */
  #nameListbox() {
    const control = this.#trigger() ?? this.#chips()?.querySelector(INPUT_SELECTOR)

    nameListboxByLabels(control, this.#listbox())
  }

  // The open microtask: focus the input, seed the filter or highlight
  // the selected (else the first enabled) option.
  #opened(seed) {
    const input = this.#input()

    input?.focus()
    if (seed && input) {
      input.value = seed
      input.dispatchEvent(new Event("input", { bubbles: true }))
    } else {
      const items = this.#items()
      const target = items.find((item) => item.getAttribute("aria-selected") === "true") ??
        items.find((item) => !item.hasAttribute("data-disabled") && !item.closest("[hidden]"))

      if (target) this.#command()?.highlightItem(target)
    }
  }

  #hide(reason, { restoreFocus = true } = {}) {
    this.#overlay.hide(reason, { restoreFocus })
  }

  #onCommandSelect = (event) => {
    const { item, value = "", label = "" } = event.detail ?? {}

    const select = this.dispatch("select", {
      prefix: EVENT_PREFIX,
      target: item instanceof Element ? item : this.element,
      cancelable: true,
      detail: { item, value, label }
    })

    if (select.defaultPrevented) return

    if (this.multipleValue) {
      const input = this.#input()

      if (input?.readOnly) return

      const values = [...this.#applied]
      const index = values.indexOf(value)

      if (index === -1) values.push(value)
      else values.splice(index, 1)

      this.#apply(values)

      if (input && input.value !== "") {
        this.#command()?.reset()
        if (item instanceof Element) this.#command()?.highlightItem(item)
      }

      input?.focus()
      return
    }

    if (value !== this.#applied) this.#apply(value)

    this.#hide("item-press")
  }

  // THE single sync path, NATIVE FIRST (Select's 5 steps re-instantiated):
  // 1. native_select.value + real bubbling change/input; 2. aria-selected
  // + data-selected twin-flipped on every option; 3+4. display synced from
  // the option's item-text (data-text-value override) + the trigger's
  // data-placeholder; 5. poetry:combobox:change. multiple routes to the
  // set-shaped twin below.
  #apply(value, { silent = false, fromNative = false, force = false } = {}) {
    if (this.multipleValue) {
      this.#applyValues(this.#listValues(value), { silent, fromNative, force })
      return
    }

    if (!force && value === this.#applied) return

    const previous = this.#applied

    this.#applied = value
    this.valueValue = value

    const native = this.#native()

    if (native && !fromNative) {
      native.value = value

      if (!silent) {
        native.dispatchEvent(new Event("input", { bubbles: true }))
        native.dispatchEvent(new Event("change", { bubbles: true }))
      }
    }

    let selected = null

    for (const item of this.#items()) {
      const match = value !== "" && (item.dataset.value ?? "") === value

      item.setAttribute("aria-selected", String(match))
      setState(item, match ? "selected" : "unselected")

      if (match) selected = item
    }

    const display = this.#display()
    // A loaded option's item goes when the list is loaded again; the
    // native option it came with still words it.
    const known = selected !== null || (value !== "" && this.#loadsItems() && this.#nativeValues().includes(value))
    const label = known ? this.#labelForValue(value) : null

    if (display) display.textContent = label ?? this.#placeholder

    this.#trigger()?.toggleAttribute("data-placeholder", !known)
    // The show_clear X follows the VALUE (not the matched item - the async
    // recipe can commit values whose item is not rendered); the chevron
    // swap derives from this one flip in CSS.
    this.#clearButton()?.toggleAttribute("hidden", value === "")

    if (!silent) {
      this.dispatch("change", { prefix: EVENT_PREFIX, detail: { value, label, previous } })
    }
  }

  #labelOf(item) {
    return (item.dataset.textValue ??
      item.querySelector(ITEM_TEXT_SELECTOR)?.textContent ??
      item.textContent ?? "").trim()
  }

  // The multiple twin of #apply, set-shaped (the same 5 steps over a value
  // LIST): 1. the native <select multiple>'s selectedOptions + real
  // bubbling change/input; 2. aria-selected + data-selected twin-flipped
  // by ARRAY INCLUSION; 3+4. chips rebuilt IN VALUE ORDER + the frame's
  // data-placeholder / role=toolbar flips (the input NEVER mirrors
  // selection text); 5. poetry:combobox:change with array-shaped detail.
  #applyValues(values, { silent = false, fromNative = false, force = false } = {}) {
    if (!force && this.#sameValues(values, this.#applied)) return

    const previous = this.#applied

    this.#applied = values
    this.valueValue = JSON.stringify(values)

    const native = this.#native()

    if (native && !fromNative) {
      for (const option of this.#nativeOptions()) option.selected = values.includes(option.value)

      if (!silent) {
        native.dispatchEvent(new Event("input", { bubbles: true }))
        native.dispatchEvent(new Event("change", { bubbles: true }))
      }
    }

    for (const item of this.#items()) {
      const match = values.includes(item.dataset.value ?? "")

      item.setAttribute("aria-selected", String(match))
      setState(item, match ? "selected" : "unselected")
    }

    this.#renderChips(values)

    if (!silent) {
      this.dispatch("change", {
        prefix: EVENT_PREFIX,
        detail: { value: values, label: values.map((value) => this.#labelForValue(value)), previous }
      })
    }
  }

  // Chips are SERVER markup: the frame's <template> skeleton (byte-what
  // the server renders for a committed value) is cloned per value rather
  // than composing DOM of this controller's own.
  #renderChips(values) {
    const chips = this.#chips()

    if (!chips) return
    if (this.#showsChips(values)) return

    for (const chip of this.#chipElements()) chip.remove()

    const template = chips.querySelector("template")
    const input = chips.querySelector(INPUT_SELECTOR)
    const removeTemplate = chips.dataset.removeLabel ?? "Remove %{label}"

    if (template?.content?.firstElementChild) {
      for (const value of values) {
        const chip = template.content.firstElementChild.cloneNode(true)
        const label = this.#labelForValue(value)

        chip.setAttribute("data-value", value)
        chip.setAttribute("aria-label", label)
        chip.querySelector(CHIP_REMOVE_SELECTOR)
          ?.setAttribute("aria-label", removeTemplate.replace("%{label}", label))
        chip.insertBefore(document.createTextNode(label), chip.firstChild)
        chips.insertBefore(chip, input)
      }
    }

    // role=toolbar rides the frame ONLY while it holds chips;
    // an empty selection wears the data-placeholder styling hook instead.
    if (values.length > 0) chips.setAttribute("role", "toolbar")
    else chips.removeAttribute("role")
    chips.toggleAttribute("data-placeholder", values.length === 0)
  }

  /**
   * Whether the frame already holds these values' chips, in this order
   * and under these names: drawn again, a chip would lose its focus.
   *
   * @param {string[]} values
   * @returns {boolean}
   */
  #showsChips(values) {
    const chips = this.#chipElements()

    return values.length > 0 && chips.length === values.length && chips.every((chip, index) =>
      chip.dataset.value === values[index] && chip.getAttribute("aria-label") === this.#labelForValue(values[index]))
  }

  // Chip keyboard removal: next highlight lands on the SAME index, steps
  // back at the tail, and returns to the input once the list empties.
  #removeAt(index) {
    const values = [...this.#applied]

    if (index < 0 || index >= values.length) return

    values.splice(index, 1)
    this.#apply(values)

    const chips = this.#chipElements()

    if (chips.length === 0) this.#input()?.focus()
    else this.#focusChip(chips[Math.min(index, chips.length - 1)])
  }

  /**
   * The arrow key that goes back along the chips, toward the side text
   * starts from.
   *
   * @returns {"ArrowLeft" | "ArrowRight"}
   */
  #backKey() {
    return directionOf(this.element) === "rtl" ? "ArrowRight" : "ArrowLeft"
  }

  // Real DOM focus IS the chip highlight (:focus-visible/:focus-within
  // style it; chips never wear data-highlighted) - and focusing a chip
  // CLOSES the popup (the typing session is suspended). disabled blocks
  // chip focus entirely.
  #focusChip(chip) {
    if (!chip || chip.hasAttribute("data-disabled")) return

    if (this.#isOpen()) this.#hide("chip-focus", { restoreFocus: false })

    chip.focus()
  }

  #labelForValue(value) {
    const item = this.#items().find((candidate) => (candidate.dataset.value ?? "") === value)

    if (item) return this.#labelOf(item)

    const option = this.#nativeOptions().find((candidate) => candidate.value === value)

    return (option?.textContent ?? value).trim()
  }

  // --- content wiring (programmatic: portal-safe) ---

  /**
   * What the popup itself hears, wherever it stands.
   *
   * @param {Element} content - the popup, or the one a morph put in its place
   * @returns {Array<() => void>}
   */
  #listenTo(content) {
    return [
      useListen(this, content, "keydown", this.#onKeydown),
      useListen(this, content, "poetry:command:select", this.#onCommandSelect)
    ]
  }

  // Tab while open CLOSES WITHOUT COMMIT and lets focus proceed (Popover
  // semantics - THE delta vs Select's Tab-inert). modal:true leaves Tab to
  // the focus-scope trap instead. Everything else inside the popup is
  // Command's activedescendant map - no second keyboard map lives here.
  //
  // The Tab seam: a Tab originating INSIDE the portaled
  // popup would proceed from body's end, not from the combobox - close
  // (unchanged) and place focus where the un-portaled DOM would have
  // landed it: the trigger on Shift+Tab, the next tabbable after it on
  // Tab (the un-portaled tab-order rule). Multiple mode's typing surface is the
  // chips input at HOME, so its Tab-out proceeds naturally, untouched.
  #onKeydown = (event) => {
    if (event.key !== "Tab" || this.modalValue || !this.#isOpen()) return

    const content = this.#content()
    const fromPortaled = Boolean(content) && isPortaled(content) &&
      event.target instanceof Element && content.contains(event.target)

    this.#hide("focus-out", { restoreFocus: false })

    if (!fromPortaled) return

    const anchor = this.#trigger()

    if (!anchor) return

    event.preventDefault()

    if (event.shiftKey) {
      anchor.focus()
      return
    }

    const tabbables = tabbableWithin(document.body)
    const next = tabbables
      .slice(tabbables.indexOf(anchor) + 1)
      .find((element) => !content.contains(element))

    ;(next ?? anchor).focus()
  }

  // A press on the combobox's OWN trigger is the toggle's job (the popover
  // trigger-press rule: without the veto, pointerdown closes and the
  // trailing click re-opens). In multiple, a press in the chips FIELD is
  // an anchor press too - vetoing the layer keeps the popup open while
  // chips mutate under the pointer.
  // --- the layer stack (Select's proven mechanism, MINUS roving-focus) ---

  #activateLayers(content) {
    content.setAttribute("data-poetry--core--focus-scope-trapped-value", String(this.modalValue))
    // Non-modal Tab must DEPART (closing the popup - the Select delta);
    // focus-scope's edge-loop default would swallow it. modal:true keeps
    // the trap+loop pair.
    content.setAttribute("data-poetry--core--focus-scope-loop-value", String(this.modalValue))
    content.setAttribute(
      "data-poetry--core--dismissable-disable-outside-pointer-events-value", String(this.modalValue)
    )
  }


  // --- structural resolution (ids are the seams; portal/stream-safe) ---

  #trigger() {
    return this.element.querySelector(TRIGGER_SELECTOR)
  }

  // The trigger's aria-controls points at the LISTBOX (the a11y-true
  // relationship); the popup container is its closest content wrapper.
  // Multiple has no trigger - the chips frame's inline input carries the
  // same aria-controls (and sits HOME, so this read survives the portal).
  #listbox() {
    const id = this.#trigger()?.getAttribute("aria-controls") ??
      this.#chips()?.querySelector(INPUT_SELECTOR)?.getAttribute("aria-controls")

    return id ? document.getElementById(id) : null
  }

  #content() {
    return this.#listbox()?.closest(CONTENT_SELECTOR) ??
      this.element.querySelector(CONTENT_SELECTOR)
  }

  /**
   * The engine's element: multiple mounts it on the ROOT (the input sits
   * outside the popup); single keeps it on the popup's command part.
   *
   * @returns {Element | null}
   */
  #commandRoot() {
    return this.#content()?.querySelector(COMMAND_SELECTOR) ?? (this.multipleValue ? this.element : null)
  }

  /**
   * Whether the server loads the options as one types (filter: false), so
   * a page's own render does not list all there are.
   *
   * @returns {boolean}
   */
  #loadsItems() {
    return this.#commandRoot()?.getAttribute(`data-${COMMAND_IDENTIFIER}-filter-value`) === "false"
  }

  #command() {
    const root = this.#commandRoot()

    return root
      ? this.application.getControllerForElementAndIdentifier(root, COMMAND_IDENTIFIER)
      : null
  }

  #input() {
    // multiple: the ONE input lives inline in the chips frame (the
    // input-inside layout); single keeps it in the popup.
    return this.#content()?.querySelector(INPUT_SELECTOR) ??
      this.#chips()?.querySelector(INPUT_SELECTOR) ?? null
  }

  #native() {
    return this.element.querySelector(NATIVE_SELECTOR)
  }

  #display() {
    return this.element.querySelector(VALUE_SELECTOR)
  }

  // The open-state carrier: the trigger button (single) or the inline
  // input (multiple stamps aria-expanded/data-popup-open there).
  #expander() {
    return this.#trigger() ?? (this.multipleValue ? this.#input() : null)
  }

  #chips() {
    return this.element.querySelector(CHIPS_SELECTOR)
  }

  #clearButton() {
    return this.element.querySelector(CLEAR_SELECTOR)
  }

  // Live chips only - the <template> skeleton's content is inert and
  // never matches a querySelectorAll over the frame.
  #chipElements() {
    const chips = this.#chips()

    return chips ? Array.from(chips.querySelectorAll(CHIP_SELECTOR)) : []
  }

  #highlightedOption() {
    return (this.#listbox() ?? this.#content())?.querySelector("[data-highlighted]") ?? null
  }

  #reconciledValues() {
    const declared = this.#listValues(this.valueValue)

    return declared.length > 0 ? declared : this.#nativeValues()
  }

  // selectedOptions derived by hand (options + the selected property):
  // identical semantics, and it holds in every DOM this runs against.
  #nativeValues() {
    return this.#nativeOptions()
      .filter((option) => option.selected)
      .map((option) => option.value)
      .filter((value) => value !== "")
  }

  #nativeOptions() {
    return Array.from(this.#native()?.querySelectorAll("option") ?? [])
  }

  // The value Value stays a String seam in both modes; multiple carries a
  // JSON array through it (a bare scalar adopts as a one-element list).
  #listValues(raw) {
    if (Array.isArray(raw)) return raw.map(String)
    if (typeof raw !== "string" || raw === "") return []

    try {
      const parsed = JSON.parse(raw)

      return Array.isArray(parsed) ? parsed.map(String) : [String(parsed)]
    } catch {
      return [raw]
    }
  }

  // Order-sensitive on purpose: chips render IN VALUE ORDER, so a reorder
  // IS a change.
  #sameValues(values, applied) {
    return Array.isArray(applied) && values.length === applied.length &&
      values.every((value, index) => value === applied[index])
  }

  // Order-blind twin for the native adoption seam only.
  #sameMembers(values, applied) {
    return Array.isArray(applied) && values.length === applied.length &&
      values.every((value) => applied.includes(value))
  }

  // --- a live update and a form reset ---

  /**
   * The root's value attribute once a morph has passed.
   *
   * @param {Element} served - the combobox the server renders now
   * @returns {Record<string, string>}
   */
  #chosenAfter(served) {
    const name = `data-${this.identifier}-value-value`
    const raw = served.getAttribute(name) ?? ""
    const native = served.querySelector(NATIVE_SELECTOR)

    // What a person chose is brought to the select that is theirs.
    const moving = isChoiceMoving(this.#native())

    if (!moving && this.#loadsItems()) carryPicked(this.#native(), native)

    if (!this.multipleValue) {
      if (moving) return { [name]: raw || (servedValues(native).at(-1) ?? "") }
      return { [name]: valueAfterMorph(this.#native(), native, raw || (servedValues(native).at(-1) ?? "")) }
    }

    this.#served = raw ? this.#listValues(raw) : servedValues(native)

    if (moving) return { [name]: JSON.stringify(this.#served) }
    return { [name]: JSON.stringify(valuesAfterMorph(this.#native(), native, this.#applied, this.#served)) }
  }

  /**
   * What a morph has brought to the native select from the element that
   * was this field before.
   *
   * @param {string | string[]} said - what the server renders now, whose
   *   order a list follows after the person's
   * @returns {string | string[] | undefined} undefined when nothing was
   */
  #brought(said) {
    const brought = typedInto(this.#native())

    if (!brought) return undefined
    return this.multipleValue
      ? valuesInOrder(this.#nativeValues(), brought.order ?? [], said)
      : this.#native().value
  }

  /** Says of the native select what its options alone do not. */
  #describe() {
    const native = this.#native()

    this.#forget?.()
    this.#forget = native && describeField(native, {
      typed: () => (this.multipleValue ? this.#applied : undefined),
      loaded: () => (this.#loadsItems() ? this.#pickedOptions() : [])
    })
  }

  /**
   * The options a person picked since the server's last render.
   *
   * @returns {HTMLOptionElement[]}
   */
  #pickedOptions() {
    return this.#nativeOptions().filter((option) => option.selected && !option.defaultSelected)
  }

  /**
   * Shows a value the person did not just choose, everywhere, with no
   * event.
   *
   * @param {string | string[]} value
   */
  #restore(value) {
    this.#apply(value, { silent: true, force: true })
  }

  #isOpen() {
    return this.#overlay.isOpen()
  }

  #items() {
    const listbox = this.#listbox() ?? this.#content()

    return listbox ? collectionItems(listbox, ITEM_SELECTOR) : []
  }
}
