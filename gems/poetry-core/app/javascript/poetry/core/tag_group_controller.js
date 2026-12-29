import { Controller } from "@hotwired/stimulus"
import { useAnnounce } from "@poetry/controllers/behaviors/announce"
import { useFormReset } from "@poetry/controllers/behaviors/form_reset"
import { useListen } from "@poetry/controllers/behaviors/listen"
import { useMorphSettle } from "@poetry/controllers/behaviors/morph_settle"
import { claimAttributes, releaseAttributes } from "@poetry/controllers/helpers/morph_guard"
import { teardown } from "@poetry/controllers/helpers/scope"
import { setState } from "@poetry/controllers/helpers/state"
import { typedInto } from "@poetry/controllers/helpers/typed_text"

const EVENT_PREFIX = "poetry:tag-group"

const ROW = "[data-slot='tag-group-tag']"
const LINK = "a[data-slot='tag-group-link'][href]"
const REMOVE = "[data-slot='tag-group-remove']"
const SELECTION_INPUT = "[data-slot='tag-group-selection-input']"
const SELECTION_MARKS = ["data-selected", "aria-selected"]

// What in a tag keeps a click to itself: the remove button, a link tag's
// link, and anything else a person operates that a tag's content holds,
// native or by role.
const TAG_CONTROLS = [
  "a[href]", "area[href]", "button", "input", "select", "textarea", "label", "summary",
  "audio[controls]", "video[controls]", "[contenteditable]:not([contenteditable='false'])",
  "[role='button']", "[role='link']", "[role='checkbox']", "[role='radio']", "[role='switch']",
  "[role='menuitem']", "[role='option']", "[role='tab']", "[role='slider']", "[role='combobox']",
  "[role='textbox']", "[tabindex]:not([tabindex='-1'])"
].join(", ")

/**
 * The TagGroup removal and selection engine (the tag-group contract):
 * navigation itself rides the roving-focus controller (the toolbar
 * precedent) - this controller owns what tags add on top:
 *
 * - Delete/Backspace on a focused tag removes it (row-origin keys only;
 *   keys from a tag's inner remove button must not drive the grid). A
 *   tag rendered with no remove button is not a person's to remove: it
 *   leaves both keys alone, to the page.
 * - Enter on a focused link tag follows its link.
 * - The remove button removes exactly its own tag.
 * - Focus recovery after removal is the reference walk: FORWARD through
 *   the pre-removal order to the first surviving enabled tag, then
 *   backward; when the last tag goes, the CONTAINER takes focus, flips
 *   role grid->group, and becomes the tab stop.
 * - The container is a live region ONLY while focus is within (polite,
 *   additions) - SRs hear tags added while working in the group without
 *   spam from elsewhere.
 *
 * Removal is CANCELABLE (poetry:tag-group:remove): a Turbo-driven host
 * preventDefault()s and re-renders; otherwise this controller removes the
 * row (and the hidden input riding it - form mode serializes name[] per
 * tag).
 *
 * Selection (the selectionMode value: single or multiple) is a toggle: a
 * click on a tag, or Space or Enter on the focused tag, selects it or
 * clears it. single keeps at most one tag selected, and pressing the
 * selected tag again leaves none; multiple toggles each tag on its own.
 * The arrow keys move focus and select nothing. The state lives on the
 * rows: the bare data-selected attribute is the truth, and aria-selected
 * and the tag's native checkbox (the form value, when the group posts its
 * selection) mirror it, re-derived on connect and read back from the
 * checkboxes after a form reset. A link tag is never selected (its click
 * and its Enter follow the link), a press on a disabled tag changes
 * nothing (in single, choosing another tag still takes the selection
 * from it), and a click on the remove button or another control inside
 * a tag keeps its own job. Each gesture fires one native change
 * from the pressed tag's checkbox, says the count through the shared live
 * region, and dispatches poetry:tag-group:selection-change with every
 * selected value in tag order and the values the gesture added and
 * dropped; removing a selected tag dispatches it too. Under a Turbo
 * morph a tag that posts and its checkbox are one: both keep what the
 * person chose while the checkbox differs from the one the server
 * rendered last, and both follow the server when it does not. In single
 * the group is one choice, kept or not as a whole.
 */
export default class TagGroupController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry:tag-group:remove", "poetry:tag-group:selection-change"]

  static values = {
    // Whether a person can select tags: none (they cannot), single (at most one, and
    // pressing it again clears it) or multiple (each tag toggles on its own).
    selectionMode: { type: String, default: "none" },
    // The selection announcement, with %{count} replaced by the number of selected
    // tags.
    selectedLabel: { type: String, default: "%{count} selected" }
  }

  #announce = null
  // The tags whose selection the morph under way leaves to the person;
  // null between morphs.
  #kept = null
  #onFocusin = () => this.element.setAttribute("aria-live", "polite")
  #onFocusout = (event) => {
    if (this.element.contains(event.relatedTarget)) return

    this.element.setAttribute("aria-live", "off")
  }

  /**
   * Wires the focus-scoped live-region toggling and reflects emptiness
   * (role, tab stop, data-empty). A group that selects also re-derives
   * each tag's aria-selected and checkbox from its data-selected, and
   * follows a reset of the form around it.
   */
  connect() {
    useListen(this, this.element, "focusin", this.#onFocusin)
    useListen(this, this.element, "focusout", this.#onFocusout)
    this.#reflectEmpty()
    useMorphSettle(this, () => this.#reflectRoot())

    if (!this.#selects()) return

    this.#announce = useAnnounce(this)
    useMorphSettle(this, () => this.#takeBrought())
    this.#reconcile()
    this.#takeBrought()
    this.#followReset()
    useListen(this, this.element, "turbo:before-morph-element", this.#morphReaches)
  }

  /** Unwires the listeners and lets go of the shared live region. */
  disconnect() {
    teardown(this)
    this.#announce = null
  }

  /**
   * The container's keydown action: Delete/Backspace on a focused tag ROW
   * removes it when the tag carries a remove button (a tag without one
   * leaves the key alone), Enter on a link tag's row follows its link,
   * and in a group that selects Space or Enter on any other tag's row
   * toggles it - row-origin keys only (keys from a tag's inner remove
   * button must not drive the grid).
   *
   * @param {KeyboardEvent} event
   */
  keydown(event) {
    const removes = event.key === "Delete" || event.key === "Backspace"

    if (!removes && event.key !== "Enter" && event.key !== " ") return

    const row = event.target.closest(ROW)

    // Row-origin only: the remove button's own keys stay its own.
    if (!row || event.target !== row) return
    if (row.hasAttribute("data-disabled")) return

    if (removes) {
      // No remove button, no removal: the key stays the page's.
      if (!row.querySelector(REMOVE)) return

      event.preventDefault()
      this.#remove(row)
    } else if (row.querySelector(LINK)) {
      if (event.key === "Enter") this.#follow(event, row)
    } else {
      this.#press(event, row)
    }
  }

  /**
   * The remove button's click action: removes exactly its own tag.
   *
   * @param {MouseEvent} event
   */
  remove(event) {
    event.preventDefault()
    const row = event.target.closest(ROW)

    if (!row || row.hasAttribute("data-disabled")) return

    this.#remove(row)
  }

  /**
   * The container's click action in a group that selects: toggles the tag
   * the click landed on. A click on a disabled tag, on a link tag, on the
   * remove button or another control inside the tag, one something else
   * already answered, or one that ends a text selection in the tag does
   * nothing here.
   *
   * @param {MouseEvent} event
   */
  select(event) {
    if (!this.#selects() || event.defaultPrevented) return

    const row = event.target instanceof Element ? event.target.closest(ROW) : null

    if (!row || !this.#selectable(row)) return // between the tags, or a link tag
    if (row.hasAttribute("data-disabled")) return
    if (this.#onControl(event.target, row) || this.#endsTextSelection(row)) return

    this.#toggle(row)
  }

  /**
   * Enter on a link tag: the link rides tabindex -1 (the tag is the stop),
   * so this is the only way a keyboard reaches it, and it goes through the
   * link's own click so whatever handles a click on it (the browser,
   * Turbo) handles this. A tag with no link keeps Enter.
   *
   * @param {KeyboardEvent} event
   * @param {HTMLElement} row
   */
  #follow(event, row) {
    const link = row.querySelector(LINK)

    if (!link) return

    event.preventDefault()
    link.click()
  }

  /**
   * Space or Enter on a tag that can be selected. The key is taken (Space
   * would scroll the page) and the tag toggles once, however long the key
   * is held. A group that does not select leaves the key alone, and so
   * does a chord with Ctrl, Alt or Meta, which belongs to the page.
   *
   * @param {KeyboardEvent} event
   * @param {HTMLElement} row
   */
  #press(event, row) {
    if (!this.#selects() || event.ctrlKey || event.altKey || event.metaKey) return

    event.preventDefault()

    if (!event.repeat) this.#toggle(row)
  }

  /**
   * One selection gesture on a tag: multiple flips that tag alone; single
   * selects it in place of whichever tag was selected, or clears it when
   * it was the selected one. The form hears one native change, from the
   * pressed tag's checkbox, and the count is said.
   *
   * @param {HTMLElement} row
   */
  #toggle(row) {
    const on = !row.hasAttribute("data-selected")
    const deselected = []

    // single: the tag takes the selection from whichever tag held it (the
    // pressed tag is not selected here, so the walk never meets it).
    if (on && this.selectionModeValue === "single") {
      for (const other of this.#selectableRows()) {
        if (!other.hasAttribute("data-selected")) continue

        this.#write(other, false)
        deselected.push(other.getAttribute("data-value"))
      }
    }

    this.#write(row, on)

    const value = row.getAttribute("data-value")
    const values = this.#selectedValues()

    row.querySelector(SELECTION_INPUT)?.dispatchEvent(new Event("change", { bubbles: true }))
    this.#announce?.(this.selectedLabelValue.replace("%{count}", String(values.length)))
    this.dispatch("selection-change", {
      prefix: EVENT_PREFIX,
      detail: { values, selected: on ? [value] : [], deselected: on ? deselected : [value] }
    })
  }

  /**
   * Writes one tag's selection: the bare data-selected attribute (only
   * when it flips, so a tag already in that state announces no state
   * change), its aria-selected twin, and the checkbox that posts it when
   * the tag has one.
   *
   * @param {HTMLElement} row
   * @param {boolean} on - whether the tag is selected
   */
  #write(row, on) {
    const input = row.querySelector(SELECTION_INPUT)

    if (row.hasAttribute("data-selected") !== on) setState(row, on ? "selected" : "unselected")

    row.setAttribute("aria-selected", String(on))

    if (input) input.checked = on
  }

  /**
   * Reconcile-on-connect: the rendered data-selected is the truth, and
   * aria-selected and the checkbox are derived from it again. single keeps
   * the first selected tag only.
   */
  #reconcile() {
    let held = false

    for (const row of this.#selectableRows()) {
      const on = row.hasAttribute("data-selected") && !(held && this.selectionModeValue === "single")

      this.#write(row, on)
      held ||= on
    }
  }

  /**
   * Shows the selection a morph has brought to the checkboxes of tags it
   * built anew. In single a tag the person selected is the only one.
   */
  #takeBrought() {
    const rows = this.#postingRows()
    const brought = rows.filter((row) => typedInto(row.querySelector(SELECTION_INPUT)) !== undefined)
    const chosen = brought.filter((row) => typedInto(row.querySelector(SELECTION_INPUT)))

    for (const row of brought) this.#write(row, chosen.includes(row))
    if (this.selectionModeValue !== "single" || chosen.length === 0) return
    for (const row of rows) if (!chosen.includes(row)) this.#write(row, false)
  }

  /**
   * A reset of the form around the group puts each checkbox back as it was
   * rendered, so the tags follow their checkboxes. A tag with no checkbox
   * has nothing to go back to and keeps its state.
   */
  #followReset() {
    useFormReset(this, this.element.closest("form"), () => {
      for (const row of this.#selectableRows()) {
        const input = row.querySelector(SELECTION_INPUT)

        if (input) this.#write(row, input.checked)
      }
    })
  }

  // Hears a morph reach a tag (turbo:before-morph-element), before it
  // writes anything there. At the first one no tag has changed yet, so
  // that is when what the person chose is read off the checkboxes; once
  // the morph has passed, each checkbox says what its tag says. A tag
  // with no checkbox is left to the morph guard.
  #morphReaches = ({ target, detail }) => {
    if (!target.matches(ROW) || !detail?.newElement || !target.querySelector(SELECTION_INPUT)) return

    if (!this.#kept) {
      const posting = this.#postingRows()
      const changed = posting.filter((row) => {
        const input = row.querySelector(SELECTION_INPUT)

        return input.checked !== input.defaultChecked
      })

      this.#kept = new Set(changed.length > 0 && this.selectionModeValue === "single" ? posting : changed)
      queueMicrotask(() => this.#settle())
    }

    const settle = this.#kept.has(target) ? claimAttributes : releaseAttributes

    settle(target, SELECTION_MARKS)
  }

  /**
   * Once a morph has passed: each checkbox says what its tag says, and in
   * single a selection the person made is the only one.
   */
  #settle() {
    const kept = this.#kept
    const whole = this.selectionModeValue === "single" && kept.size > 0

    this.#kept = null
    // A tag the morph added can come selected beside the person's.
    for (const row of this.#postingRows()) {
      this.#write(row, row.hasAttribute("data-selected") && (!whole || kept.has(row)))
    }
  }

  /**
   * The tags whose selection posts.
   *
   * @returns {HTMLElement[]}
   */
  #postingRows() {
    return this.#selectableRows().filter((row) => row.querySelector(SELECTION_INPUT))
  }

  #remove(row) {
    const value = row.getAttribute("data-value")
    const removal = this.dispatch("remove", {
      prefix: EVENT_PREFIX,
      detail: { value, id: row.id },
      cancelable: true
    })

    if (removal.defaultPrevented) return // the host re-renders instead

    const target = this.#recoveryTarget(row)
    const selected = this.#selects() && this.#selectable(row) && row.hasAttribute("data-selected")

    row.remove()
    this.#reflectEmpty()

    if (target) {
      target.setAttribute("tabindex", "0")
      target.focus()
    } else if (this.element.contains(document.activeElement) ||
               document.activeElement === document.body) {
      this.element.focus()
    }

    // A selected tag that is gone has left the selection too.
    if (selected) {
      this.dispatch("selection-change", {
        prefix: EVENT_PREFIX,
        detail: { values: this.#selectedValues(), selected: [], deselected: [value] }
      })
    }
  }

  // The reference walk, in pre-removal DOM order: forward to the first
  // surviving enabled tag, then backward.
  #recoveryTarget(row) {
    const rows = this.#rows()
    const index = rows.indexOf(row)
    const enabled = (candidate) => candidate !== row && !candidate.hasAttribute("data-disabled")

    return rows.slice(index + 1).find(enabled) ??
      rows.slice(0, index).reverse().find(enabled) ??
      null
  }

  /**
   * Says again after a morph whether the group is empty, and that it
   * speaks while focus is in it.
   */
  #reflectRoot() {
    this.#reflectEmpty()
    this.element.setAttribute("aria-live", this.element.contains(document.activeElement) ? "polite" : "off")
  }

  // An empty grid is a group, and a group takes no aria-multiselectable:
  // it comes and goes with the role.
  #reflectEmpty() {
    const empty = this.#rows().length === 0

    this.element.toggleAttribute("data-empty", empty)
    this.element.setAttribute("role", empty ? "group" : "grid")

    if (empty) this.element.setAttribute("tabindex", "0")
    else this.element.removeAttribute("tabindex")

    if (this.selectionModeValue !== "multiple") return

    if (empty) this.element.removeAttribute("aria-multiselectable")
    else this.element.setAttribute("aria-multiselectable", "true")
  }

  #rows() {
    return Array.from(this.element.querySelectorAll(ROW))
  }

  /**
   * Whether the group selects at all.
   *
   * @returns {boolean}
   */
  #selects() {
    return this.selectionModeValue === "single" || this.selectionModeValue === "multiple"
  }

  /**
   * Whether a tag takes part in the selection: every tag but a link tag,
   * whose press follows its link.
   *
   * @param {Element} row
   * @returns {boolean}
   */
  #selectable(row) {
    return row.querySelector(LINK) === null
  }

  /**
   * The tags that take part in the selection, in tag order.
   *
   * @returns {HTMLElement[]}
   */
  #selectableRows() {
    return this.#rows().filter((row) => this.#selectable(row))
  }

  /**
   * The selected tags' values, in tag order.
   *
   * @returns {string[]}
   */
  #selectedValues() {
    return this.#selectableRows()
      .filter((row) => row.hasAttribute("data-selected"))
      .map((row) => row.getAttribute("data-value"))
  }

  /**
   * Whether a click landed on a control inside the tag.
   *
   * @param {EventTarget} target - where the click landed
   * @param {Element} row - the tag it landed in
   * @returns {boolean}
   */
  #onControl(target, row) {
    const control = target instanceof Element ? target.closest(TAG_CONTROLS) : null

    return control !== null && control !== row && row.contains(control)
  }

  /**
   * Whether the click ends a drag that selected text in the tag: the
   * person was selecting words to copy, not the tag.
   *
   * @param {Element} row
   * @returns {boolean}
   */
  #endsTextSelection(row) {
    const selection = window.getSelection?.()

    return Boolean(selection && !selection.isCollapsed && row.contains(selection.anchorNode))
  }
}
