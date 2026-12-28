import { Controller } from "@hotwired/stimulus"
import { useListen } from "@poetry/controllers/behaviors/listen"
import { announce } from "@poetry/controllers/helpers/announce"
import { teardown } from "@poetry/controllers/helpers/scope"

const EVENT_PREFIX = "poetry:data-table"

// The checked family's controller: every box write goes through it.
const CHECKED = "poetry--core--checked"

// What in a row keeps a click to itself: links, buttons, fields, labels
// and anything else a person operates, native or by role.
const ROW_CONTROLS = [
  "a[href]", "area[href]", "button", "input", "select", "textarea", "label", "summary",
  "audio[controls]", "video[controls]", "[contenteditable]:not([contenteditable='false'])",
  "[role='button']", "[role='link']", "[role='checkbox']", "[role='radio']", "[role='switch']",
  "[role='menuitem']", "[role='option']", "[role='tab']", "[role='slider']", "[role='combobox']",
  "[role='textbox']", "[tabindex]:not([tabindex='-1'])"
].join(", ")

/**
 * The table row-selection engine (the SelectionManager
 * contract, checkbox-flavored) over Poetry Checkboxes: each box is a
 * button[role=checkbox] run by its own checked controller, whose native
 * input is the form value (selected_ids[]). This controller adds what a
 * lone checkbox cannot:
 *
 * - select-all with a real INDETERMINATE middle state, computed over
 *   ENABLED rows only (disabled rows are skipped by select-all and
 *   ranges - disabledBehavior 'selection').
 * - Shift-click range selection off the ANCHOR model: the
 *   anchor is the last plainly-toggled row; Shift sets every row in
 *   anchor..target to the ANCHOR row's state (the checkbox idiom). A
 *   row that is hidden (one under a closed parent, in a table whose
 *   rows open) is no part of a range: a person ranges over the rows
 *   they see.
 * - aria-selected + data-selected mirrored onto rows, count announcements
 *   through the announce singleton, and a bubbling selection-change event
 *   the ActionBar block feeds on.
 * - poetry:data-table:clear-selection (dispatched by the ActionBar's
 *   Escape) clears everything from anywhere inside the wrapper.
 * - A click on a row (rowClick, wired on the body rows when a host opts
 *   in) toggles that row's box as a press on it would, Shift ranges
 *   included; a click on a link, button, field or other control in the
 *   row keeps its own job, as does a click that ends a text selection.
 *   The box stays the row's keyboard and assistive-technology path.
 *
 * It hears a box through the poetry:checkbox:change its checked
 * controller dispatches, and every state it writes goes back THROUGH that
 * controller (input first, a real change event, aria-checked and the
 * checked triple together - the checkbox_group recipe); the echoes of its
 * own writes are muted while it applies them.
 *
 * Under a Turbo morph a tick belongs to its row, by the value the box
 * posts: a box has no id of its own to be followed by, so the morph puts
 * a new one in its place, or hands one row's box to another when rows
 * come, go or change places. The ticks a person changed are read before
 * the morph writes anything and given back to the rows that are still
 * there; every other box says what the server rendered. The rows' marks
 * and the select-all box are derived again. No box sends an event for it,
 * nothing is announced, and selection-change is sent only when a selected
 * row went or came with the render.
 */
export default class TableSelectionController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry:data-table:selection-change"]

  static targets = ["all"]
  static values = {
    // The selection announcement, with %{count} replaced by the number of selected
    // rows.
    label: { type: String, default: "%{count} selected" }
  }

  #anchor = null
  #shiftRange = false
  #applying = false
  // What the page says as a morph reaches it; null between morphs.
  #before = null
  #onClear = () => this.#clearAll()

  /** Wires the ActionBar's clear-selection listener and reflects silently. */
  connect() {
    this.element.addEventListener("poetry:data-table:clear-selection", this.#onClear)
    useListen(this, this.element, "turbo:before-morph-element", this.#morphReaches)
    // The ticks are given back once a morph has passed.
    if (!this.#before) this.#reflect({ announceCount: false })
  }

  /** Unwires the clear-selection and morph listeners. */
  disconnect() {
    teardown(this)
    this.element.removeEventListener("poetry:data-table:clear-selection", this.#onClear)
  }

  /**
   * Each row box's poetry:checkbox:change action. Shift ranges ride the
   * press that produced the change (the change carries no modifiers -
   * press captures the gesture): a shift-toggle sets anchor..target to
   * the ANCHOR row's state; a plain toggle re-anchors.
   *
   * @param {CustomEvent} event
   */
  toggled(event) {
    if (this.#applying) return

    const box = event.currentTarget

    if (this.#shiftRange && this.#anchor && this.#anchor !== box) {
      this.#applyRange(this.#anchor, box)
    } else {
      this.#anchor = box
    }

    this.#shiftRange = false
    this.#reflect()
  }

  /**
   * The pointerdown/keydown seam: remembers whether the NEXT change was
   * a shift-gesture (the change itself carries no modifiers).
   *
   * @param {PointerEvent | KeyboardEvent} event
   */
  press(event) {
    this.#shiftRange = event.shiftKey === true
  }

  /**
   * A body row's click action (wired when the host opts in): toggles the
   * row's box by pressing it, so its change runs the same path a press on
   * the box does (Shift ranges off the anchor) and the form hears a native
   * change. A click on a control in the row, on a row whose box is
   * disabled, or one that ends a text selection in the row does nothing
   * here.
   *
   * @param {MouseEvent} event
   */
  rowClick(event) {
    const row = event.currentTarget
    const box = row.querySelector("[data-slot='data-table-select-row']")

    if (!box || this.#disabled(box) || event.defaultPrevented) return
    if (this.#onRowControl(event.target, row) || this.#endsTextSelection(row)) return

    this.#shiftRange = event.shiftKey === true
    box.click()
  }

  /**
   * The select-all box's poetry:checkbox:change action: fans its new
   * state out to every ENABLED row and clears the anchor.
   *
   * @param {CustomEvent} event
   */
  toggleAll(event) {
    if (this.#applying) return

    const checked = event.detail?.checked === true

    for (const box of this.#rowBoxes()) {
      if (!this.#disabled(box)) this.#write(box, checked)
    }

    this.#anchor = null
    this.#reflect()
  }

  /**
   * Sets every enabled box from the anchor to the target (either way
   * round) to the anchor's state, leaving out the boxes of hidden rows.
   *
   * @param {Element} anchor - the box the range starts from
   * @param {Element} target - the box Shift was held on
   */
  #applyRange(anchor, target) {
    const boxes = this.#rowBoxes()
    const from = boxes.indexOf(anchor)
    const to = boxes.indexOf(target)

    if (from === -1 || to === -1) return

    const checked = this.#isChecked(anchor)

    for (const box of boxes.slice(Math.min(from, to), Math.max(from, to) + 1)) {
      if (!this.#disabled(box) && !this.#inHiddenRow(box)) this.#write(box, checked)
    }
  }

  // Hears a morph reach anything in the table (turbo:before-morph-element);
  // at the first no box has changed yet. The boxes the morph puts in have
  // their controllers from Stimulus, which hears of them in a microtask
  // that a change in the morph queues: one queued from the morph's end
  // runs after it.
  #morphReaches = () => {
    if (this.#before) return

    const ticks = new Map()

    for (const box of this.#rowBoxes()) {
      const input = this.#inputOf(box)

      if (input && input.checked !== input.defaultChecked) ticks.set(input.value, input.checked)
    }

    this.#before = { ticks, anchor: this.#valueOf(this.#anchor), values: this.#selectedValues() }
    queueMicrotask(() => queueMicrotask(() => this.#settle()))
  }

  /** Gives each tick back to its row once a morph has passed. */
  #settle() {
    const { ticks, anchor, values } = this.#before

    this.#before = null
    if (!this.element.isConnected) return

    this.#anchor = null
    for (const box of this.#rowBoxes()) {
      const input = this.#inputOf(box)

      if (!input) continue

      this.#write(box, ticks.get(input.value) ?? input.defaultChecked, { silent: true })
      if (anchor !== null && input.value === anchor) this.#anchor = box
    }

    const now = this.#selectedValues()

    this.#reflect({
      announceCount: false, silent: now.length === values.length && now.every((value) => values.includes(value))
    })
  }

  /**
   * The selected rows' values, top to bottom.
   *
   * @returns {string[]}
   */
  #selectedValues() {
    return this.#rowBoxes().filter((box) => this.#isChecked(box)).map((box) => this.#valueOf(box) ?? "")
  }

  /**
   * The value a box posts, or null for no box and a box with no input.
   *
   * @param {Element | null} box
   * @returns {string | null}
   */
  #valueOf(box) {
    return (box && this.#inputOf(box)?.value) ?? null
  }

  /**
   * Whether a box's row is hidden: a row under a closed parent, in a
   * table whose rows open.
   *
   * @param {Element} box
   * @returns {boolean}
   */
  #inHiddenRow(box) {
    return box.closest("tr")?.hidden === true
  }

  /** Unchecks every box and forgets the anchor (the ActionBar's Escape). */
  #clearAll() {
    for (const box of this.#rowBoxes()) this.#write(box, false)

    this.#anchor = null
    this.#reflect()
  }

  /**
   * Mirrors each box onto its row, derives the select-all box (checked
   * over every enabled row, indeterminate over some), announces the count
   * and dispatches selection-change with the selected rows' values.
   *
   * @param {{announceCount?: boolean, silent?: boolean}} [options] -
   *   silent sends no event, for a selection that is as it was
   */
  #reflect({ announceCount = true, silent = false } = {}) {
    const boxes = this.#rowBoxes()
    const enabled = boxes.filter((box) => !this.#disabled(box))
    const selected = boxes.filter((box) => this.#isChecked(box))

    for (const box of boxes) {
      const row = box.closest("tr")

      if (!row) continue

      row.toggleAttribute("data-selected", this.#isChecked(box))
      row.setAttribute("aria-selected", String(this.#isChecked(box)))
    }

    if (this.hasAllTarget) {
      const all = enabled.length > 0 && selected.length === enabled.length
      const some = selected.length > 0 && !all

      this.#write(this.allTarget, some ? "indeterminate" : all, { silent: !announceCount })
    }

    const count = selected.length

    if (silent) return
    if (announceCount) announce(this.labelValue.replace("%{count}", String(count)))

    this.dispatch("selection-change", {
      prefix: EVENT_PREFIX,
      detail: { count, values: this.#selectedValues() }
    })
  }

  /**
   * Writes a box's state through its checked controller, muting the
   * change it echoes back; a box already in that state is left alone, and
   * one whose controller has not connected yet keeps its server state.
   *
   * @param {Element} box - a button[role=checkbox]
   * @param {boolean | "indeterminate"} state
   * @param {{silent?: boolean}} [options] - silent sends no event at all
   */
  #write(box, state, { silent = false } = {}) {
    const now = box.getAttribute("aria-checked")
    const wanted = state === "indeterminate" ? "mixed" : String(state)

    if (now === wanted) return

    const controller = this.application.getControllerForElementAndIdentifier(box, CHECKED)

    if (!controller) return

    this.#applying = true
    try {
      controller.set(state, { silent })
    } finally {
      this.#applying = false
    }
  }

  /**
   * The rows' boxes, top to bottom.
   *
   * @returns {Element[]}
   */
  #rowBoxes() {
    return Array.from(this.element.querySelectorAll("[data-slot='data-table-select-row']"))
  }

  /**
   * Whether a box is checked (aria-checked, which its controller keeps in
   * step with the input).
   *
   * @param {Element} box
   * @returns {boolean}
   */
  #isChecked(box) {
    return box.getAttribute("aria-checked") === "true"
  }

  /**
   * Whether a box refuses toggles.
   *
   * @param {Element} box
   * @returns {boolean}
   */
  #disabled(box) {
    return box.hasAttribute("disabled") || box.getAttribute("aria-disabled") === "true"
  }

  /**
   * The native input a box writes, which carries the row's value to the
   * form (named by the box's checked controller value).
   *
   * @param {Element} box
   * @returns {HTMLInputElement | null}
   */
  #inputOf(box) {
    const id = box.getAttribute(`data-${CHECKED}-input-id-value`)

    return id ? document.getElementById(id) : null
  }

  /**
   * Whether a click landed on a control inside the row (the row's own
   * box among them, so the press it makes comes back here and stops).
   *
   * @param {EventTarget} target - where the click landed
   * @param {Element} row - the row that heard it
   * @returns {boolean}
   */
  #onRowControl(target, row) {
    const control = target instanceof Element ? target.closest(ROW_CONTROLS) : null

    return control !== null && control !== row && row.contains(control)
  }

  /**
   * Whether the click ends a drag that selected text in the row: the
   * person was selecting words to copy, not the row.
   *
   * @param {Element} row
   * @returns {boolean}
   */
  #endsTextSelection(row) {
    const selection = window.getSelection?.()

    return Boolean(selection && !selection.isCollapsed && row.contains(selection.anchorNode))
  }
}
