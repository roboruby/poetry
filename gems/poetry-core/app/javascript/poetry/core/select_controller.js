import { Controller } from "@hotwired/stimulus"
import { useFormReset } from "@poetry/controllers/behaviors/form_reset"
import { useListen } from "@poetry/controllers/behaviors/listen"
import { morphUnderway, useMorphChoice } from "@poetry/controllers/behaviors/morph_choice"
import { useOverlay } from "@poetry/controllers/behaviors/overlay"
import { useTypeahead } from "@poetry/controllers/behaviors/typeahead"
import { collectionItems } from "@poetry/controllers/helpers/collection"
import { nameListboxByLabels } from "@poetry/controllers/helpers/listbox_name"
import { teardown } from "@poetry/controllers/helpers/scope"
import { isChoiceMoving } from "@poetry/controllers/helpers/moved_choice"
import { servedValues, valueAfterMorph, valuesAfterMorph, valuesInOrder } from "@poetry/controllers/helpers/served_options"
import { setState } from "@poetry/controllers/helpers/state"
import { typeaheadLabel } from "@poetry/controllers/helpers/typeahead"
import { describeField, typedInto } from "@poetry/controllers/helpers/typed_text"

const TRIGGER_SELECTOR = '[data-slot="select-trigger"]'
const ITEM_SELECTOR = '[data-slot="select-item"]'
const ITEM_TEXT_SELECTOR = '[data-slot="select-item-text"]'
const NATIVE_SELECTOR = '[data-slot="select-native"]'
const VALUE_SELECTOR = '[data-slot="select-value"]'
const VIEWPORT_SELECTOR = '[data-slot="select-viewport"]'
const SCROLL_UP_SELECTOR = '[data-slot="select-scroll-up-button"]'
const SCROLL_DOWN_SELECTOR = '[data-slot="select-scroll-down-button"]'

const EVENT_PREFIX = "poetry:select"

const ROVING = "poetry--core--roving-focus"
const ROVING_ACTION = `keydown->${ROVING}#keydown`
const CONTENT_LAYER_CONTROLLERS = ["poetry--core--focus-scope", "poetry--core--dismissable", ROVING]
const POPPER = "poetry--core--popper"

// Aligned mode's marker on the content (popper stands down while it is
// on), and the motion it suppresses for the open and gives back for the exit.
const ALIGNED = "data-align-item-with-trigger"
const ALIGNED_MOTION = ["animation", "transition", "transform"]

const SCROLL_HOLD_STEP = 4 // px per frame while hovering a scroll button

/**
 * The Select listbox controller - the APG select-only combobox on the menus
 * MACHINERY (popper markup-owned + focus-scope/dismissable/roving-focus
 * activated as layers + the shared typeahead helper) but deliberately NOT a
 * mode of poetry--core--menu: everything menu-specific (submenus,
 * close_on_select, checkbox/radio aria-checked, edge-navigate, Tab-closes,
 * pointer-open-no-focus) is wrong for a listbox, and everything here is
 * dead weight for menus.
 *
 * THE SYNC INVARIANT (the component): native_select.value, the value Value,
 * aria-selected/data-selected on options, and the display text never diverge -
 * every write path (commit, closed-trigger typeahead, autofill adoption,
 * programmatic setValue) funnels through #apply, which writes the NATIVE
 * SELECT FIRST (serialization truth is never behind the facade), dispatches
 * real bubbling change/input on it (Turbo auto-submit and friends work
 * unmodified), flips aria-selected + data-selected TOGETHER on every option,
 * syncs the value display from the option's item-text (data-text-value
 * override), toggles trigger[data-placeholder], then fires
 * poetry:select:change.
 *
 * Three deltas vs the menu family, all deliberate and contractual:
 * - Tab while open is INERT (a value picker resolves by commit or Esc);
 * - open focuses the SELECTED option for EVERY reason, pointer included;
 * - typeahead on the CLOSED trigger COMMITS the match without opening
 *   (native <select> behavior), while open typeahead only moves focus.
 *
 * SEVERAL VALUES (the multiple Value): the value is a LIST, carried as a
 * JSON array over the same String Value, and the native control is a
 * select that takes several. A press, Enter or Space on an option adds
 * it to the list or takes it out, and the listbox STAYS OPEN: Escape, a
 * press outside or the trigger closes it. The trigger shows the chosen
 * options' labels in the list's order, joined by the separator the value
 * display carries (data-separator, the server's translation), and the
 * placeholder for an empty list. A printable key on the closed trigger
 * does nothing. The same invariant holds through #applyValues, native
 * first; a change on the native select is adopted by membership, never
 * by order, and a value no option carries is dropped from the list.
 * The change event's value, label and previous are then lists.
 *
 * Under a Turbo morph the choice is the person's while it differs from the
 * one the server rendered last, and the server's otherwise; where several
 * are taken each option is asked about on its own. A form reset gives the
 * server's last. Neither is a person's change, so neither sends an event.
 */
export default class SelectController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = [
    "poetry:select:change", "poetry:select:closed", "poetry:select:open",
    "poetry:select:select"
  ]

  static values = {
    // Whether the listbox is open.
    open: { type: Boolean, default: false },
    // The selected option's value; empty when none is selected. With
    // multiple, a JSON array of the selected values.
    value: { type: String, default: "" },
    // Whether the select takes several values: a press toggles an option and
    // the listbox stays open.
    multiple: { type: Boolean, default: false },
    // Whether the open listbox traps focus and blocks outside pointer events.
    modal: { type: Boolean, default: true },
    // Whether arrow keys wrap from the last option to the first, and back.
    loop: { type: Boolean, default: false },
    // How long, in milliseconds, typed characters accumulate into one typeahead
    // search.
    typeaheadTimeout: { type: Number, default: 1000 },
    // Whether the listbox opens with the selected option over the trigger (fine
    // pointers only).
    alignItemWithTrigger: { type: Boolean, default: false }
  }

  #overlay = null
  #claimed = new WeakSet()
  #typeahead = null
  #applied = ""
  // The list the server rendered last, in its order, which the native
  // select's defaults do not keep: what a form reset goes back to.
  #served = []
  #forget = null // stops describing the native select
  #placeholder = ""
  #scrollFrame = null
  // Whether the pointer has yet to move since the list opened or a key
  // was last pressed in it. A row that comes to stand under a pointer at
  // rest (the list opened there, or the keyboard scrolled it there) is
  // sent the events of a pointer entering it, with no movement: such a
  // row takes no highlight.
  #pointerAtRest = true

  /**
   * Captures the placeholder, reconciles silently from the native select
   * (the serialization truth) or the given Value, wires the content
   * listeners, and catches a server-open listbox up (layers + the late
   * portal).
   */
  connect() {
    this.#overlay = useOverlay(this, {
      content: () => this.#content(),
      listen: (content) => this.#listenTo(content),
      trigger: () => this.#trigger(),
      layers: CONTENT_LAYER_CONTROLLERS,
      eventPrefix: EVENT_PREFIX,
      modal: () => this.modalValue,
      reasons: true,
      vetoMountAutoFocus: true,
      // A press outside ends with focus on the trigger, unless it gave
      // focus to a control (which a modal listbox never lets it reach).
      returnLostFocus: true,
      activateLayers: (content) => this.#activateLayers(content),
      onOpen: (content) => this.#opened(content),
      // Before a hide: the typeahead buffer and the scroll hold go first.
      beforeHide: () => {
        this.#typeahead.reset()
        this.scrollHoldStop()
      },
      beforeExit: (content) => this.#releaseAlignedMotion(content),
      // The exit has played where the popup sat: aligned mode lets go.
      onHidden: (content) => this.#clearAlignment(content),
      // A server-rendered open lines up as an open on a press does.
      onPinned: (content) => {
        if (this.#alignOnOpen(content)) this.syncScrollButtons()
      }
    })
    this.#typeahead = useTypeahead(this)

    this.#overlay.wire()

    this.#nameListbox()

    // The placeholder: the value display's data-placeholder attribute when
    // given (survives a valued server render), else the empty-value display
    // text - captured so a later clear can restore it.
    const display = this.#display()

    this.#placeholder = display?.dataset.placeholder ??
      (this.#trigger()?.hasAttribute("data-placeholder") ? (display?.textContent ?? "").trim() : "")

    // Reconcile-on-connect (Turbo Stream re-render safe): the native select
    // is the serialization truth - adopt its value when the Value was not
    // given, else normalize the DOM to the Value. Both paths are silent
    // (no events for state the server already declared). Several values
    // reconcile here too, never in the Value's first callback, which runs
    // before this.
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
   * Stops the scroll hold and tears the scope down: the content
   * listeners, a pending exit, the typeahead timer, the layer tokens and
   * portaled content (restored home, or dropped when the home is gone -
   * never stranded).
   */
  disconnect() {
    this.#overlay?.disconnect()
    this.#forget?.()
    this.scrollHoldStop()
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
   * Stimulus value callback - controllable value (no-ops on the applied
   * echo; several values are read from the JSON array, and the list
   * pipeline answers its own echo with nothing).
   *
   * @param {string} value
   */
  valueValueChanged(value) {
    if (!this.#overlay?.connected() || value === this.#applied || morphUnderway(this)) return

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
   * open and focus the SELECTED option (closed arrows never step
   * the value). A printable key on the CLOSED trigger commits the
   * typeahead match WITHOUT opening (native <select> behavior - the full
   * commit pipeline minus open/close). With several values a printable
   * key does nothing: there is no one value for it to replace.
   *
   * @param {KeyboardEvent} event
   */
  triggerKeydown(event) {
    if (this.#isOpen()) return

    if (event.key === "Enter" || event.key === " " || event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault()
      this.#show("list-navigation", { seed: this.#applied.length === 0 ? "first" : "selected" })
      return
    }

    if (this.multipleValue) return

    if (event.key.length === 1 && !event.ctrlKey && !event.altKey && !event.metaKey) {
      event.preventDefault()

      const match = this.#search(event.key)

      if (match) this.#commitItem(match, { close: false })
    }
  }

  // --- programmatic API ---

  /**
   * Programmatically opens.
   *
   * @param {string | Event} [reason="trigger-press"] - a family reason
   *   string (an Event, from data-action use, reads as trigger-press)
   * @param {Object} [options]
   * @param {"first" | "selected" | null} [options.seed=null] - the
   *   initial-focus seed stamped onto the content for this open
   */
  open(reason = "trigger-press", { seed = null } = {}) {
    if (reason instanceof Event) this.#show("trigger-press")
    else this.#show(reason, { seed })
  }

  /**
   * Programmatically closes.
   *
   * @param {string | Event} [reason="none"] - a family reason string; an
   *   Event reads as "none"
   */
  close(reason = "none") {
    this.#hide(reason instanceof Event ? "none" : reason)
  }

  /**
   * The programmatic controllable-state surface: applies a value through
   * the full sync pipeline. With several values it takes the whole list.
   *
   * @param {string | string[]} value - stringified; "" clears to the
   *   placeholder. With several values, an array (or its JSON); an empty
   *   one clears
   */
  setValue(value) {
    if (this.multipleValue) {
      this.#apply(value)
      return
    }

    if (value === this.#applied) return

    this.#apply(String(value ?? ""))
  }

  // --- option activation ---

  /**
   * Each option's click action (markup-declared); the delegated content
   * click claims first, so both paths never double-commit.
   *
   * @param {MouseEvent} event
   */
  commit(event) {
    if (this.#claim(event)) return

    const origin = event.currentTarget instanceof Element ? event.currentTarget : event.target
    const item = origin instanceof Element ? origin.closest(ITEM_SELECTOR) : null

    if (!item || this.#isDisabled(item)) return

    this.#commitItem(item)
  }

  // --- content keydown (commit keys, typeahead, the Tab-inert delta) ---

  /**
   * The content's keydown route (also wired programmatically): Enter and
   * Space commit the focused option (Space defers to a live typeahead;
   * with several values they toggle it and the listbox stays open),
   * Tab is INERT while open (a value picker resolves by commit or Esc -
   * contractual), Left/Right no-op (flat listbox), and printable
   * keys move focus via typeahead - selection never follows focus.
   *
   * @param {KeyboardEvent} event
   */
  keydown(event) {
    if (this.#claim(event)) return
    if (!this.#isOpen()) return

    // A key puts the pointer at rest again: a row the keyboard scrolls
    // under it must not take the focus the key just moved.
    this.#pointerAtRest = true

    const target = event.target instanceof Element ? event.target : null
    const item = target?.closest(ITEM_SELECTOR) ?? null

    switch (event.key) {
      case "Tab":
        // THE delta vs the menu family: Tab is INERT while open - a value
        // picker resolves by commit or Esc (contractual).
        event.preventDefault()
        event.stopImmediatePropagation()
        return
      case "Enter":
      case " ":
        if (event.key === " " && this.#typeahead.pending()) break // space extends a live search

        event.preventDefault()

        if (item && !this.#isDisabled(item)) this.#commitItem(item)

        return
      case "ArrowRight":
      case "ArrowLeft":
        return // flat listbox: no submenu meaning, no edge seam - no-ops
      default:
        break
    }

    if (event.key.length === 1 && !event.ctrlKey && !event.altKey && !event.metaKey) {
      event.preventDefault()

      // Open typeahead moves focus (highlight) ONLY - selection does not
      // follow focus; commit stays explicit.
      this.#search(event.key, item)?.focus()
    }
  }

  // --- autofill adoption ---

  /**
   * The hidden native select's change action: browser autofill (or any
   * programmatic write) fires change there - the UI adopts it without
   * re-writing the native (no loop). Several values are compared by
   * membership: a native select knows only its options' order, so the
   * pipeline's own change must not come back as a reorder.
   */
  nativeChanged() {
    if (this.multipleValue) {
      const values = this.#nativeValues()

      if (!this.#sameMembers(values, this.#applied)) this.#apply(values, { fromNative: true })

      return
    }

    const value = this.#native()?.value ?? ""

    if (value === this.#applied) return

    this.#apply(value, { fromNative: true })
  }

  // --- scroll buttons ---

  /**
   * The viewport's scroll action (also run on open): shows each scroll
   * button only while scroll room remains on its side.
   */
  syncScrollButtons() {
    const content = this.#content()
    const viewport = content?.querySelector(VIEWPORT_SELECTOR)

    if (!content || !viewport) return

    const up = content.querySelector(SCROLL_UP_SELECTOR)
    const down = content.querySelector(SCROLL_DOWN_SELECTOR)

    if (up) up.hidden = viewport.scrollTop <= 0
    if (down) down.hidden = viewport.scrollTop + viewport.clientHeight >= viewport.scrollHeight
  }

  /**
   * The scroll buttons' pointerenter action: scrolls the viewport a few
   * px per frame while hovered (hold-to-scroll).
   *
   * @param {PointerEvent} event
   */
  scrollHoldStart(event) {
    const origin = event.currentTarget instanceof Element ? event.currentTarget : null
    const direction = origin?.matches(SCROLL_UP_SELECTOR) ? -1 : 1
    const viewport = this.#content()?.querySelector(VIEWPORT_SELECTOR)

    if (!viewport) return

    this.scrollHoldStop()

    const step = () => {
      viewport.scrollTop += direction * SCROLL_HOLD_STEP
      this.syncScrollButtons()
      this.#scrollFrame = window.requestAnimationFrame(step)
    }

    this.#scrollFrame = window.requestAnimationFrame(step)
  }

  /** The scroll buttons' pointerleave action: stops the held scroll. */
  scrollHoldStop() {
    if (this.#scrollFrame === null) return

    window.cancelAnimationFrame(this.#scrollFrame)
    this.#scrollFrame = null
  }

  // --- open / close ---

  #show(reason, { seed = null } = {}) {
    // Named before it shows: a morph since the last open puts the server's
    // naming back.
    this.#nameListbox()
    this.#pointerAtRest = true
    this.#overlay.show(reason, { seed })
  }

  /**
   * Names the listbox by the field's label, as the trigger is named (the
   * select-only combobox pattern), never by the trigger's text, which is
   * the value or the placeholder. A caller's aria-label or aria-labelledby
   * reaches the listbox from the server; a label[for] naming the trigger
   * is referenced here (helpers/listbox_name).
   */
  #nameListbox() {
    nameListboxByLabels(this.#trigger(), this.#content()?.querySelector(VIEWPORT_SELECTOR))
  }

  // The open microtask: drop a closed-trigger search (its live buffer
  // would swallow the first Space as "extend the search"), focus the
  // selected option, align in aligned mode, and settle the scroll buttons.
  #opened(content) {
    this.#typeahead.reset()
    this.#focusSelected(content)
    this.#alignOnOpen(content)
    this.syncScrollButtons()
  }

  /**
   * Aligned mode for this open. A placement left by an exit this open
   * interrupted goes first, so the measure reads the popup's own size;
   * when aligned mode does not take the popup again, popper places it,
   * since nothing else would move it now.
   *
   * @param {HTMLElement} content
   * @returns {boolean} whether aligned mode placed the popup
   */
  #alignOnOpen(content) {
    const stale = this.#clearAlignment(content)
    const aligned = this.#alignEligible() && this.#alignWithTrigger(content)

    if (stale && !aligned) this.#popper()?.reposition()

    return aligned
  }

  #alignEligible() {
    return this.alignItemWithTriggerValue && !window.matchMedia?.("(pointer: coarse)")?.matches
  }

  #alignWithTrigger(content) {
    const trigger = this.#trigger()

    if (!trigger) return false

    // Aligned mode has no side: kill popper's writes for this open (the
    // attribute gates popper#update) and the data-side entrance variants.
    content.setAttribute(ALIGNED, "")
    content.removeAttribute("data-side")

    const placed = this.#placeAligned(content, trigger)

    if (!placed) {
      content.removeAttribute(ALIGNED)
      this.#clearAlignedStyles(content)
    }

    return placed
  }

  /**
   * The popper controller on this select's root.
   *
   * @returns {Object | null}
   */
  #popper() {
    return this.application.getControllerForElementAndIdentifier(this.element, POPPER)
  }

  #placeAligned(content, trigger) {
    const scroller = content.querySelector(VIEWPORT_SELECTOR) ?? content
    const selected =
      content.querySelector(`${ITEM_SELECTOR}[data-selected]`) ?? content.querySelector(ITEM_SELECTOR)
    const textElement = selected?.querySelector(ITEM_TEXT_SELECTOR) ?? selected
    const valueElement = trigger.querySelector(VALUE_SELECTOR)

    if (!selected) return false

    // Aligned mode ships NO entrance animation, and
    // measuring demands it: the presence starting-style is a STATIC
    // transform (scale) that animation/transition suppression cannot
    // remove - it distorts every rect read this routine makes (caught
    // live: the correction pass measured dy~0 through a scale(.95) and
    // the popup settled 100px low). Suppress all three for the whole
    // open; the fallback path restores them for popper mode, and
    // #releaseAlignedMotion gives them back for the exit, which plays
    // where the popup sits.
    const previousAnimation = content.style.animation
    const previousTransition = content.style.transition
    const previousTransform = content.style.transform
    content.style.animation = "none"
    content.style.transition = "none"
    content.style.transform = "none"

    const styles = getComputedStyle(content)
    const marginTop = parseFloat(styles.marginTop) || 10
    const marginBottom = parseFloat(styles.marginBottom) || 10
    const minHeight = parseFloat(styles.minHeight) || 100
    const borderBottom = parseFloat(styles.borderBottomWidth) || 0
    const collisionThreshold = 20
    const paddingX = 5

    const triggerRect = trigger.getBoundingClientRect()
    const contentRect = content.getBoundingClientRect()
    const viewportHeight = document.documentElement.clientHeight - marginTop - marginBottom
    const viewportWidth = document.documentElement.clientWidth
    const availableBeneathTrigger = viewportHeight - triggerRect.bottom + triggerRect.height

    let alignedLeft = triggerRect.left
    let offsetY = 0

    if (textElement && valueElement) {
      const valueRect = valueElement.getBoundingClientRect()
      const textRect = textElement.getBoundingClientRect()

      alignedLeft = contentRect.left + (valueRect.left - textRect.left)
      const valueCenterFromTriggerTop = valueRect.top - triggerRect.top + valueRect.height / 2
      const textCenterFromContentTop = textRect.top - contentRect.top + textRect.height / 2

      offsetY = textCenterFromContentTop - valueCenterFromTriggerTop
    }

    const idealHeight = availableBeneathTrigger + offsetY + marginBottom + borderBottom
    let height = Math.min(viewportHeight, idealHeight)
    const scrollTop = idealHeight - height
    const maxScrollTop = scroller.scrollHeight - scroller.clientHeight

    const fallback =
      triggerRect.top < collisionThreshold ||
      triggerRect.bottom > viewportHeight - collisionThreshold ||
      Math.ceil(height) < Math.min(scroller.scrollHeight, minHeight)

    if (fallback) {
      content.style.animation = previousAnimation
      content.style.transition = previousTransition
      content.style.transform = previousTransform
      return false
    }

    // The dictionary's cn-select-viewport consumes these (the --radix-*
    // names are a compatibility surface for ported CSS) - aligned mode
    // is what they exist for.
    content.style.setProperty("--radix-select-trigger-height", `${triggerRect.height}px`)
    content.style.setProperty("--radix-select-trigger-width", `${triggerRect.width}px`)

    content.style.position = "fixed"
    content.style.left = `${Math.min(Math.max(alignedLeft, paddingX), viewportWidth - paddingX - contentRect.width)}px`
    content.style.maxHeight = "none"
    content.style.marginTop = `${marginTop}px`
    content.style.marginBottom = `${marginBottom}px`

    if (scrollTop >= maxScrollTop - 1) {
      // Selection deep in the list: anchor to the top edge instead and pin
      // the list at its end (the top-anchored branch).
      const topOffset = Math.max(0, viewportHeight - idealHeight)
      height = Math.min(viewportHeight, contentRect.height) - (scrollTop - maxScrollTop)
      content.style.top = `${contentRect.height >= viewportHeight - marginTop ? 0 : topOffset}px`
      content.style.bottom = ""
      content.style.height = `${Math.max(minHeight, height)}px`
      scroller.scrollTop = scroller.scrollHeight - scroller.clientHeight
    } else {
      content.style.top = ""
      content.style.bottom = "0"
      content.style.height = `${Math.max(minHeight, height)}px`
      scroller.scrollTop = scrollTop
    }

    // Second pass: the placement math assumes fixed coordinates ARE
    // viewport coordinates. poetry keeps the content in
    // place, so a transformed/filtered ancestor becomes the fixed
    // containing block and every coordinate above lands shifted by that
    // box's offset (caught live: a docs example frame put the item 112px
    // under the trigger). Measure the ACTUAL text/value deltas after
    // placement and correct both axes - containing-block-proof by
    // construction.
    if (textElement && valueElement) {
      const valueRect = valueElement.getBoundingClientRect()
      const placedText = textElement.getBoundingClientRect()
      const dy = (placedText.top + placedText.height / 2) - (valueRect.top + valueRect.height / 2)
      const dx = placedText.left - valueRect.left

      if (Math.abs(dy) > 0.5) {
        if (content.style.bottom === "0px" || content.style.bottom === "0") {
          content.style.bottom = `${parseFloat(content.style.bottom || "0") + dy}px`
        } else {
          content.style.top = `${parseFloat(content.style.top || "0") - dy}px`
        }
      }
      if (Math.abs(dx) > 0.5) {
        content.style.left = `${parseFloat(content.style.left || "0") - dx}px`
      }
    }

    this.#keepInsideViewport(content, paddingX, viewportWidth)

    return true
  }

  /**
   * Keeps the placed popup inside the viewport's side edges, measured
   * where it landed. The second pass lines the item's text up with the
   * trigger's, which for a trigger near an edge undoes the first pass's
   * clamp: a wide popup by a trigger at the right edge went back past it.
   *
   * @param {HTMLElement} content - the placed popup
   * @param {number} inset - the gap kept to either edge
   * @param {number} viewportWidth
   */
  #keepInsideViewport(content, inset, viewportWidth) {
    const { left, width } = content.getBoundingClientRect()
    const nudge = Math.min(Math.max(left, inset), viewportWidth - inset - width) - left

    content.style.left = `${parseFloat(content.style.left) + nudge}px`
  }

  #clearAlignedStyles(content) {
    for (const property of ["position", "left", "top", "bottom", "height", "max-height",
                            "margin-top", "margin-bottom", ...ALIGNED_MOTION]) {
      content.style.removeProperty(property)
    }
    content.style.removeProperty("--radix-select-trigger-height")
    content.style.removeProperty("--radix-select-trigger-width")
  }

  #hide(reason, { restoreFocus = true } = {}) {
    this.#overlay.hide(reason, { restoreFocus })
  }

  /**
   * Between the state flip and the exit: aligned mode keeps its placement
   * through the exit, and the marker that holds popper off, and gives back
   * only the motion it suppressed for the open. The exit then plays where
   * the popup sits, a fade and a zoom with no side to slide from.
   *
   * @param {HTMLElement} content
   */
  #releaseAlignedMotion(content) {
    if (!content.hasAttribute(ALIGNED)) return

    for (const property of ALIGNED_MOTION) content.style.removeProperty(property)
  }

  /**
   * Aligned mode lets go: the marker and every inline style it wrote.
   *
   * @param {HTMLElement} content
   * @returns {boolean} whether there was an aligned placement to let go of
   */
  #clearAlignment(content) {
    if (!content.hasAttribute(ALIGNED)) return false

    content.removeAttribute(ALIGNED)
    this.#clearAlignedStyles(content)

    return true
  }

  // Initial focus: the SELECTED option for EVERY reason, pointer included
  // (the listbox exists to show you where you are);
  // first enabled option when the value is empty.
  #focusSelected(content) {
    const items = this.#enabledItems(content)
    const target = items.find((item) => item.getAttribute("aria-selected") === "true") ?? items[0]

    if (!target) {
      content.focus()
      return
    }

    target.focus()
    target.scrollIntoView?.({ block: "nearest" })
  }

  // --- the commit pipeline ---

  #commitItem(item, { close = true } = {}) {
    const value = item.dataset.value ?? ""

    // Cancelable BEFORE the value commits: preventDefault vetoes the commit
    // and keeps the listbox open (the family select-event shape).
    const select = this.dispatch("select", {
      prefix: EVENT_PREFIX,
      target: item,
      cancelable: true,
      detail: { item, value, label: this.#labelOf(item) }
    })

    if (select.defaultPrevented) return

    // Several values: the press toggles the option and the listbox stays.
    if (this.multipleValue) {
      this.#apply(this.#toggled(value))
      return
    }

    if (value !== this.#applied) this.#apply(value)
    if (close) this.#hide("item-press")
  }

  // THE single sync path, native-first. silent skips events (reconcile);
  // fromNative skips step 1's write-back (the value came FROM the native).
  // Several values go through the list's twin below.
  #apply(value, { silent = false, fromNative = false, force = false } = {}) {
    if (this.multipleValue) {
      this.#applyValues(this.#listValues(value), { silent, fromNative, force })
      return
    }

    if (!force && value === this.#applied) return

    const previous = this.#applied

    this.#applied = value
    this.valueValue = value // the attribute mirror; the changed callback no-ops on #applied

    // 1. The native select FIRST - serialization truth is never behind the
    //    display - with real bubbling change/input (Turbo/analytics fire).
    const native = this.#native()

    if (native && !fromNative) {
      native.value = value

      if (!silent) {
        native.dispatchEvent(new Event("input", { bubbles: true }))
        native.dispatchEvent(new Event("change", { bubbles: true }))
      }
    }

    // 2. aria-selected + data-selected flipped TOGETHER on every option.
    let selected = null

    for (const item of this.#items()) {
      const match = value !== "" && (item.dataset.value ?? "") === value

      item.setAttribute("aria-selected", String(match))
      setState(item, match ? "selected" : "unselected")

      if (match) selected = item
    }

    // 3 + 4. The value display syncs from the option's item-text (or its
    //    data-text-value); an empty value restores the placeholder + the
    //    trigger's data-placeholder dimming.
    const display = this.#display()
    const label = selected ? this.#labelOf(selected) : null

    if (display) display.textContent = label ?? this.#placeholder

    this.#trigger()?.toggleAttribute("data-placeholder", !selected)

    // 5. The poetry change event.
    if (!silent) {
      this.dispatch("change", { prefix: EVENT_PREFIX, detail: { value, label, previous } })
    }
  }

  /**
   * #apply for a list of values, the same five steps: the native select's
   * options first, with real bubbling change and input; aria-selected and
   * data-selected together on every option, by membership; the value
   * display, the chosen labels in the list's order joined by the
   * separator, or the placeholder for an empty list; the trigger's
   * data-placeholder; then the change event, its value, label and
   * previous as lists.
   *
   * @param {string[]} values - the list to apply, in its order
   * @param {Object} [options]
   * @param {boolean} [options.silent=false] - no events (the reconcile)
   * @param {boolean} [options.fromNative=false] - the list came from the
   *   native select, which is left as it is
   * @param {boolean} [options.force=false] - apply the list it already holds
   */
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

    const chosen = new Map()

    for (const item of this.#items()) {
      const value = item.dataset.value ?? ""
      const match = values.includes(value)

      item.setAttribute("aria-selected", String(match))
      setState(item, match ? "selected" : "unselected")

      if (match) chosen.set(value, item)
    }

    const display = this.#display()
    const label = values.map((value) => this.#labelOf(chosen.get(value)))

    if (display) {
      display.textContent = label.length > 0 ? label.join(display.dataset.separator ?? ", ") : this.#placeholder
    }

    this.#trigger()?.toggleAttribute("data-placeholder", label.length === 0)

    if (!silent) {
      this.dispatch("change", { prefix: EVENT_PREFIX, detail: { value: values, label, previous } })
    }
  }

  /**
   * The list with a value added at its end, or taken out when it is there.
   *
   * @param {string} value
   * @returns {string[]}
   */
  #toggled(value) {
    return this.#applied.includes(value)
      ? this.#applied.filter((chosen) => chosen !== value)
      : [...this.#applied, value]
  }

  /**
   * A value read as a list: an array as it is, the value Value's JSON
   * array, a bare value as a list of one. Repeats are dropped, and so is
   * a value no option carries, which would show nothing and post nothing.
   *
   * @param {string | string[]} raw
   * @returns {string[]}
   */
  #listValues(raw) {
    const known = new Set(this.#items().map((item) => item.dataset.value ?? ""))

    return [...new Set(this.#parsedList(raw))].filter((value) => known.has(value))
  }

  /**
   * The list a raw value spells, before it is held to the options: a
   * list's entries as text, and any other text as one value (empty text
   * is no option's value, so it is dropped with the rest).
   *
   * @param {string | string[]} raw
   * @returns {string[]}
   */
  #parsedList(raw) {
    if (Array.isArray(raw)) return raw.map(String)
    if (typeof raw !== "string") return []

    try {
      const parsed = JSON.parse(raw)

      if (Array.isArray(parsed)) return parsed.map(String)
    } catch {
      // Not JSON: a bare value.
    }

    return [raw]
  }

  /**
   * The list at connect: the value Value's when it names an option, else
   * the native select's chosen options (the serialization truth).
   *
   * @returns {string[]}
   */
  #reconciledValues() {
    const declared = this.#listValues(this.valueValue)

    return declared.length > 0 ? declared : this.#nativeValues()
  }

  /**
   * The native select's chosen values, in its options' order.
   *
   * @returns {string[]}
   */
  #nativeValues() {
    return this.#nativeOptions().filter((option) => option.selected).map((option) => option.value)
  }

  /**
   * The native select's options.
   *
   * @returns {HTMLOptionElement[]}
   */
  #nativeOptions() {
    return Array.from(this.#native()?.querySelectorAll("option") ?? [])
  }

  /**
   * Whether two lists hold the same values in the same order. The order
   * counts: the trigger shows the labels in it.
   *
   * @param {string[]} values
   * @param {string | string[]} applied
   * @returns {boolean}
   */
  #sameValues(values, applied) {
    return Array.isArray(applied) && values.length === applied.length &&
      values.every((value, index) => value === applied[index])
  }

  /**
   * Whether two lists hold the same values in any order: the comparison
   * for what comes from the native select.
   *
   * @param {string[]} values
   * @param {string | string[]} applied
   * @returns {boolean}
   */
  #sameMembers(values, applied) {
    return Array.isArray(applied) && values.length === applied.length &&
      values.every((value) => applied.includes(value))
  }

  // --- a live update and a form reset ---

  /**
   * The root's value attribute once a morph has passed.
   *
   * @param {Element} served - the select the server renders now
   * @returns {Record<string, string>}
   */
  #chosenAfter(served) {
    const name = `data-${this.identifier}-value-value`
    const raw = served.getAttribute(name) ?? ""
    const native = served.querySelector(NATIVE_SELECTOR)

    // What a person chose is brought to the select that is theirs.
    const moving = isChoiceMoving(this.#native())

    if (!this.multipleValue) {
      if (moving) return { [name]: raw || (servedValues(native).at(-1) ?? "") }
      return { [name]: valueAfterMorph(this.#native(), native, raw || (servedValues(native).at(-1) ?? "")) }
    }

    this.#served = raw ? this.#parsedList(raw) : servedValues(native)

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
      typed: () => (this.multipleValue ? this.#applied : undefined)
    })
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

  // --- typeahead (the shared helper; anchor = focused option when open,
  //     the selected option when closed) ---

  #search(key, activeItem = null) {
    const content = this.#content()

    if (!content) return null

    const items = this.#enabledItems(content)
    const active = activeItem ??
      (this.#isOpen()
        ? (document.activeElement instanceof Element ? document.activeElement.closest(ITEM_SELECTOR) : null)
        : items.find((item) => item.getAttribute("aria-selected") === "true") ?? null)

    return this.#typeahead.search(key, items, { active, timeout: this.typeaheadTimeoutValue })
  }

  #labelOf(item) {
    return (item.dataset.textValue ??
      item.querySelector(ITEM_TEXT_SELECTOR)?.textContent ??
      typeaheadLabel(item)).trim()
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
      useListen(this, content, "keydown", (event) => this.keydown(event)),
      useListen(this, content, "click", this.#onClick),
      useListen(this, content, "scroll", () => this.syncScrollButtons()),
      useListen(this, content, "pointerover", this.#onPointerover),
      useListen(this, content, "pointerout", this.#onPointerout),
      useListen(this, content, "pointermove", this.#onPointermove)
    ]
  }

  // The first movement since the list opened, or since a key: the pointer
  // is at rest no longer, and the row it stands on takes the highlight,
  // as each row it enters does from here on.
  #onPointermove = (event) => {
    if (!this.#pointerAtRest) return

    this.#pointerAtRest = false
    this.#onPointerover(event)
  }

  // Focus follows the pointer (the menu family's hover-highlight rule):
  // themes style option highlight through focus:
  // alone, so hover highlight IS this focus move. Disabled options clear
  // it; touch pointers never hover-highlight. A pointer at rest is
  // followed nowhere: the list opens on the chosen option whatever row
  // came to stand under the pointer, and the arrow keys keep the focus
  // they moved whatever row they scrolled there.
  #onPointerover = (event) => {
    if (this.#pointerAtRest || event.pointerType === "touch") return

    const target = event.target instanceof Element ? event.target : null
    const item = target?.closest(ITEM_SELECTOR)

    if (!item) return

    if (this.#isDisabled(item)) this.#content()?.focus()
    else if (document.activeElement !== item) item.focus()
  }

  // Leaving an option for blank space hands focus back to the content so
  // the highlight clears; option-to-option travel refocuses via pointerover.
  // A pointer at rest leaves nothing: a row that moved from under it
  // keeps the focus the keyboard gave it.
  #onPointerout = (event) => {
    if (this.#pointerAtRest) return

    const target = event.target instanceof Element ? event.target : null
    const item = target?.closest(ITEM_SELECTOR)
    const related = event.relatedTarget instanceof Element ? event.relatedTarget : null

    if (item && document.activeElement === item && (!related || !related.closest(ITEM_SELECTOR))) {
      this.#content()?.focus()
    }
  }

  #onClick = (event) => {
    if (this.#claim(event)) return

    const item = event.target instanceof Element ? event.target.closest(ITEM_SELECTOR) : null

    if (!item || this.#isDisabled(item)) return

    this.#commitItem(item)
  }

  // A press on the select's OWN trigger is the toggle's job, not an
  // outside dismissal: without the veto the pointerdown closes and the
  // trailing click re-opens (the popover trigger-press rule).
  // --- the layer stack (the menu controller's proven mechanism) ---

  #activateLayers(content) {
    content.setAttribute("data-poetry--core--focus-scope-trapped-value", String(this.modalValue))
    content.setAttribute(
      "data-poetry--core--dismissable-disable-outside-pointer-events-value", String(this.modalValue)
    )
    content.setAttribute(`data-${ROVING}-orientation-value`, "vertical")
    content.setAttribute(`data-${ROVING}-manage-tabindex-value`, "true")
    content.setAttribute(`data-${ROVING}-loop-value`, String(this.loopValue))

    const action = content.getAttribute("data-action") ?? ""

    if (!action.includes(ROVING_ACTION)) {
      content.setAttribute("data-action", `${action} ${ROVING_ACTION}`.trim())
    }
  }


  // --- structural resolution (ids are the seams; portal-safe) ---

  #trigger() {
    return this.element.querySelector(TRIGGER_SELECTOR)
  }

  #content() {
    const id = this.#trigger()?.getAttribute("aria-controls")

    return id ? document.getElementById(id) : null
  }

  #native() {
    return this.element.querySelector(NATIVE_SELECTOR)
  }

  #display() {
    return this.element.querySelector(VALUE_SELECTOR)
  }

  #isOpen() {
    return this.#overlay.isOpen()
  }

  #items() {
    const content = this.#content()

    return content ? collectionItems(content, ITEM_SELECTOR) : []
  }

  #enabledItems(content = this.#content()) {
    if (!content) return []

    return collectionItems(content, ITEM_SELECTOR).filter((item) => !this.#isDisabled(item))
  }

  #isDisabled(item) {
    return item.hasAttribute("data-disabled") || item.getAttribute("aria-disabled") === "true"
  }

  #claim(event) {
    if (this.#claimed.has(event)) return true

    this.#claimed.add(event)

    return false
  }
}
