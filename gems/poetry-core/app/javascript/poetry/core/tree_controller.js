import { Controller } from "@hotwired/stimulus"
import { useEdgeScroll } from "@poetry/controllers/behaviors/edge_scroll"
import { useListen } from "@poetry/controllers/behaviors/listen"
import { useMoves } from "@poetry/controllers/behaviors/moves"
import { useTypeahead } from "@poetry/controllers/behaviors/typeahead"
import { announce } from "@poetry/controllers/helpers/announce"
import { directionOf } from "@poetry/controllers/helpers/direction"
import { teardown } from "@poetry/controllers/helpers/scope"
import { typeaheadLabel } from "@poetry/controllers/helpers/typeahead"

const EVENT_PREFIX = "poetry:tree"

// The checked family's controller: every box write goes through it.
const CHECKED = "poetry--core--checked"

// A selecting tree's box, one in each row: Poetry's Checkbox wearing the
// tree's own slot, so no other checkbox in a row is taken for it.
const BOX = "[data-slot='tree-item-checkbox']"

// A row, and in a reorderable tree its form and the hidden field a drag
// sends its move in.
const ROW = "[data-slot='tree-item']"
const FORM = "[data-slot='tree-item-form']"
const FIELD = "[data-slot='tree-item-field']"

/**
 * The Tree engine (the flat-treegrid contract): the
 * server renders a FLAT list of role=row siblings - hierarchy lives
 * entirely in aria-level/posinset/setsize (static per render) - so this
 * controller owns only what HTML cannot: roving focus over VISIBLE rows,
 * the four-branch ArrowLeft/Right expansion logic (including
 * focus-to-parent), Enter-toggles-expandable (the no-action default),
 * typeahead, and subtree show/hide that preserves nested collapsed state
 * (a row is visible iff every ancestor is expanded).
 *
 * A disabled row is no stop: the arrow keys, Home, End and typing pass
 * over it, the walk to a parent goes on to the nearest row above that is
 * not disabled, and the tab stop never rests on one while another row
 * can take it.
 *
 * Expansion state IS the DOM (aria-expanded + hidden); the host persists
 * it by listening for poetry:tree:toggle.
 *
 * A tree whose root says data-selection-mode (single or multiple) also
 * selects. Each row then holds a Poetry Checkbox, a button[role=checkbox]
 * run by its own checked controller, whose native input is the form
 * value and the store. This controller adds what a lone box cannot: a
 * press on a row, Space, or Enter on a row that is no link, presses the
 * row's box; one row at a time in single mode; in multiple mode Shift
 * with a press or an arrow selects a run of showing rows from the
 * anchor (the row last toggled), giving up the run the last Shift
 * gesture reached from it, and Ctrl or Cmd with A selects every row
 * that is not disabled. Each box is mirrored onto its row
 * (aria-selected, data-selected), a selected row that shows directly
 * above or below another is marked (data-selected-below,
 * data-selected-above), the count is announced in multiple mode and
 * poetry:tree:selection-change carries the selected values. In a
 * selecting tree a press on a row no longer opens or closes it: the
 * chevron and the arrow keys do. Every state it writes goes through the
 * box's checked controller, so the form hears a native change, and the
 * echoes of its own writes are muted while it applies them.
 *
 * A tree whose root says data-reorderable lets a person move a row among
 * the rows of its own parent, the rows under it going with it. Each row
 * holds a form whose Up and Down buttons each send one move and work
 * with no JavaScript; Alt with Up or Down presses the focused row's
 * button; and a grip drags the row to a line between its siblings. A
 * move names records, never an index: JSON {"before": value} or
 * {"after": value}, always a sibling. No row moves on the page until the
 * server answers: while a row is held it is only marked (data-dragging
 * on it and on the root), and the row the line is drawn at says
 * data-drop-position (before or after) with the line's depth in
 * --poetry-tree-drop-level on the root. The saving half is the moves
 * behavior: one move at a time (aria-busy and data-busy on the root),
 * the server's answer decides what the page shows, a refused move says
 * so on the status row, and the move is announced from the rows the
 * server rendered. A row keeps focus through its own move.
 */
export default class TreeController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry:tree:toggle", "poetry:tree:selection-change"]

  static targets = ["status"]

  static values = {
    // The selection announcement of a tree that takes several rows, with %{count}
    // replaced by the number of selected rows.
    selectedLabel: { type: String, default: "%{count} selected" },
    // The announcements of a reorderable tree, with {label} and {other}
    // filled in: before, after, first, last, unmoved and failed.
    messages: { type: Object, default: {} }
  }

  #typeahead = null
  #moves = null
  #edges = null
  #drag = null
  #anchor = null
  #reached = null
  #shiftHeld = false
  #applying = false
  #refreshing = false

  /**
   * Applies ancestor-expansion visibility and settles the single tab
   * stop. A reorderable tree also takes up the saving half of its moves
   * and the scrolling at an edge.
   */
  connect() {
    this.#typeahead = useTypeahead(this)
    if (this.element.hasAttribute("data-reorderable")) this.#takeMoves()
    this.#applyVisibility()
    this.#settleTabstop()
  }

  /**
   * Ends a drag under way, so a tree that comes back to the page holds
   * no row, then tears the scope down: the typeahead buffer and its
   * timer, and a reorderable tree's listeners and busy timer.
   */
  disconnect() {
    if (this.#drag) this.#endDrag()
    teardown(this)
  }

  /**
   * The treegrid container's keydown action (row-origin keys only):
   * arrows rove the visible rows that are not disabled, the
   * direction-aware expand/collapse pair runs the four-branch logic
   * (collapse on a leaf focuses the parent), Home/End jump to the first
   * and last of those rows, Enter follows a link row's link
   * and toggles any other expandable, and printable keys run typeahead.
   * In a selecting tree Space and Enter (on a row that is no link) press
   * the row's box, and in multiple mode Shift with Up or Down extends
   * the selection to the row moved onto and Ctrl or Cmd with A selects
   * every row that is not disabled. In a reorderable tree Alt with Up or
   * Down presses the row's own Up or Down button, and moves no focus.
   *
   * @param {KeyboardEvent} event
   */
  keydown(event) {
    const row = event.target.closest("[data-slot='tree-item']")

    // Row-origin keys only (a control inside a row keeps its own keys).
    if (!row || event.target !== row) return
    if (event.isComposing) return
    if (this.#moveKey(event, row)) return

    const [expandKey, collapseKey] =
      directionOf(row) === "rtl" ? ["ArrowLeft", "ArrowRight"] : ["ArrowRight", "ArrowLeft"]

    switch (event.key) {
      case "ArrowDown": event.preventDefault(); this.#move(row, 1, event.shiftKey); break
      case "ArrowUp": event.preventDefault(); this.#move(row, -1, event.shiftKey); break
      case "Home": event.preventDefault(); this.#focusRow(this.#stops()[0]); break
      case "End": event.preventDefault(); this.#focusRow(this.#stops().at(-1)); break
      case expandKey: this.#expandKey(event, row); break
      case collapseKey: this.#collapseKey(event, row); break
      case "Enter": this.#enterKey(event, row); break
      case " ": this.#spaceKey(event, row); break
      default: if (!this.#selectAllKey(event)) this.#maybeTypeahead(event, row)
    }
  }

  /**
   * Each row's click action: toggles when expandable (the default press
   * behavior with no action/link/selection); clicks on inner controls
   * (links, the chevron) stay their own. In a selecting tree the press
   * selects instead, Shift ranges included, and opens or closes nothing.
   * A click on a row's grip does neither: a browser ends a drag by the
   * grip with a click on it.
   *
   * @param {MouseEvent} event
   */
  press(event) {
    const row = event.target.closest("[data-slot='tree-item']")

    if (!row || row.hasAttribute("data-disabled")) return
    if (event.target.closest("a, button, input, select, textarea, [data-slot='tree-item-grip']")) return

    if (this.#selectionMode()) {
      this.#pick(row, event.shiftKey)
      return
    }
    if (!this.#expandable(row)) return

    this.#toggle(row)
  }

  /**
   * The chevron's click action (the chevron rides tabindex -1; its
   * pointerdown is preventDefault'd via pressStart so focus never leaves
   * the row): toggles, then refocuses the row.
   *
   * @param {MouseEvent} event
   */
  toggle(event) {
    event.preventDefault()
    event.stopPropagation()
    const row = event.target.closest("[data-slot='tree-item']")

    if (!row || row.hasAttribute("data-disabled")) return

    this.#toggle(row)
    this.#focusRow(row)
  }

  /**
   * The chevron's pointerdown action: never steal focus from the row.
   *
   * @param {PointerEvent} event
   */
  pressStart(event) {
    event.preventDefault()
  }

  /**
   * A row box's pointerdown action: the press never takes focus off the
   * tree (the row takes it, as it does for a press anywhere else on it),
   * and whether Shift was held is remembered for the change the click
   * makes, which carries no modifiers.
   *
   * @param {PointerEvent} event
   */
  selectStart(event) {
    event.preventDefault()
    this.#shiftHeld = event.shiftKey === true
    this.#focusRow(event.target.closest("[data-slot='tree-item']"))
  }

  /**
   * The root's poetry:checkbox:change action, answered only for a row's
   * own box. A change made with Shift held, in multiple mode, selects the
   * run from the anchor to this row (this row alone when no anchor is
   * showing); any other change makes this row the anchor, and in single
   * mode a row that became selected deselects the others.
   *
   * @param {CustomEvent} event
   */
  selected(event) {
    if (this.#applying) return

    const box = event.target

    if (!(box instanceof Element) || !box.matches(BOX)) return

    const row = box.closest("[data-slot='tree-item']")
    const ranged = this.#shiftHeld && this.#selectionMode() === "multiple"

    this.#shiftHeld = false
    if (!row) return

    if (ranged) {
      this.#extendTo(row, row)
    } else {
      if (this.#selectionMode() === "single" && this.#isChecked(box)) this.#deselectOthers(row)

      this.#anchor = row
      this.#reached = row
    }

    this.#reflect()
  }

  /**
   * The root's turbo:morph-element action in a selecting tree: a morph
   * puts the server's attributes back on the rows it keeps, so the rows'
   * selected marks are read again from the boxes once the morph has
   * passed. The burst of events a morph sends is answered once.
   */
  refresh() {
    if (this.#refreshing) return

    this.#refreshing = true
    queueMicrotask(() => {
      this.#refreshing = false
      this.#mirror()
    })
  }

  /**
   * A move button's pointerdown action is pressStart too: the press never
   * takes focus off the row. The grip's pointerdown action, in a
   * reorderable tree: takes the row up, unless a move is still waiting
   * for its answer. Nothing moves on the page; the row and the root are
   * marked as dragging.
   *
   * @param {PointerEvent} event
   */
  grab(event) {
    if (!this.#moves || this.#drag || this.#moves.busy()) return
    if (event.pointerType === "mouse" && event.button !== 0) return

    const row = event.target instanceof Element ? event.target.closest(ROW) : null
    if (!row || row.hasAttribute("data-disabled")) return

    event.preventDefault()
    const grip = event.currentTarget
    grip.setPointerCapture?.(event.pointerId)
    this.#drag = {
      pointerId: event.pointerId, row, grip, y: event.clientY, target: null, marked: null,
      stopKeys: useListen(this, document, "keydown", (keyEvent) => this.#dragKey(keyEvent))
    }
    this.#edges.hold()
    row.setAttribute("data-dragging", "")
    this.element.setAttribute("data-dragging", "")
  }

  /**
   * The grip's pointermove action: the line is drawn where the row would
   * land, and near a scrolling edge the view scrolls.
   *
   * @param {PointerEvent} event
   */
  drag(event) {
    const drag = this.#drag
    if (!drag || event.pointerId !== drag.pointerId) return

    drag.y = event.clientY
    this.#aim()
    this.#edges.at(drag.y)
  }

  /**
   * The grip's pointerup action: with a line drawn, the row's form sends
   * the move the line stands for; with none, nothing is sent.
   *
   * @param {PointerEvent} event
   */
  drop(event) {
    const drag = this.#drag
    if (!drag || event.pointerId !== drag.pointerId) return

    const { row, target } = drag
    this.#endDrag()
    if (target) this.#moves.send(row, target.move)
  }

  /**
   * The grip's pointercancel action, and Escape during a drag: the drag
   * ends and nothing is sent.
   *
   * @param {PointerEvent} [event]
   */
  cancel(event) {
    const drag = this.#drag
    if (!drag || (event?.pointerId !== undefined && event.pointerId !== drag.pointerId)) return

    this.#endDrag()
  }

  /**
   * The root's submit action in a reorderable tree, for every row's form:
   * refuses a move while another waits for its answer, and otherwise
   * records the move and marks the tree busy.
   *
   * @param {SubmitEvent} event
   */
  submit(event) {
    this.#moves?.submit(event)
  }

  /**
   * The root's turbo:submit-end action in a reorderable tree: reads the
   * server's answer. A failure asks for a refresh and is said on the
   * status row; a stream is the answer; a redirect is a visit Turbo
   * makes; anything else asks for a refresh, so the order on the page is
   * the server's.
   *
   * @param {CustomEvent} event
   */
  submitEnd(event) {
    this.#moves?.submitEnd(event)
  }

  // --- expansion ---

  #expandKey(event, row) {
    if (!this.#expandable(row)) return

    if (row.getAttribute("aria-expanded") === "false") {
      event.preventDefault()
      this.#toggle(row)
    }
    // Expanded parent / leaf: no-op v1 (focus-into-row-children deferred).
  }

  #collapseKey(event, row) {
    if (this.#expandable(row) && row.getAttribute("aria-expanded") === "true") {
      event.preventDefault()
      this.#toggle(row)
      return
    }

    // Leaf or collapsed: focus the PARENT row (the nearest preceding row
    // with a smaller level), or, past a disabled one, the nearest row
    // above it that is not disabled.
    let parent = this.#parentOf(row)

    while (parent?.hasAttribute("data-disabled")) parent = this.#parentOf(parent)

    if (parent) {
      event.preventDefault()
      this.#focusRow(parent)
    }
  }

  // Enter is the row's default action. A link row follows its link: the
  // link rides tabindex -1 (the row is the tab stop), so this is the only
  // way a keyboard reaches it, and it goes through the link's own click so
  // whatever handles a click on it (the browser, Turbo) handles this. A
  // parent that is a link still folds with the arrows. Any other row of
  // a selecting tree has its box pressed, and elsewhere any other
  // expandable row toggles.
  #enterKey(event, row) {
    if (row.hasAttribute("data-disabled")) return

    const link = row.querySelector("a[data-slot='tree-item-label'][href]")

    if (link) {
      event.preventDefault()
      link.click()
      return
    }
    if (this.#selectionMode()) {
      event.preventDefault()
      this.#pick(row, event.shiftKey)
      return
    }
    if (!this.#expandable(row)) return

    event.preventDefault()
    this.#toggle(row)
  }

  #toggle(row) {
    const expanded = row.getAttribute("aria-expanded") !== "true"

    row.setAttribute("aria-expanded", String(expanded))
    row.toggleAttribute("data-expanded", expanded)

    // The chevron's name flips with the state (Expand/Collapse; the
    // strings arrive server-localized as data attributes).
    const chevron = row.querySelector("[data-slot='tree-item-toggle']")
    const label = chevron?.getAttribute(expanded ? "data-collapse-label" : "data-expand-label")

    if (chevron && label) chevron.setAttribute("aria-label", label)

    this.#applyVisibility()

    this.dispatch("toggle", {
      prefix: EVENT_PREFIX,
      detail: { id: row.id, value: row.getAttribute("data-value"), expanded }
    })
  }

  // A row is visible iff EVERY ancestor is expanded: walk the flat list
  // tracking the shallowest collapsed level - rows deeper than it hide.
  #applyVisibility() {
    let hideBelow = Infinity

    for (const row of this.#rows()) {
      const level = this.#levelOf(row)

      if (level > hideBelow) {
        row.hidden = true
        continue
      }

      row.hidden = false
      hideBelow = this.#expandable(row) && row.getAttribute("aria-expanded") !== "true"
        ? level
        : Infinity
    }

    this.#settleTabstop()
    this.#markRuns()
  }

  // --- roving focus over visible rows ---

  /**
   * Moves focus one showing row up or down, past any disabled row. With
   * Shift held in a tree that takes several rows the selection is
   * extended to the row moved onto; with no anchor showing, the row
   * focus leaves becomes it.
   *
   * @param {Element} row - the row that has focus
   * @param {number} direction - 1 for the row below, -1 for the row above
   * @param {boolean} [extend] - whether Shift was held
   */
  #move(row, direction, extend = false) {
    const rows = this.#visibleRows()
    let index = rows.indexOf(row) + direction

    while (rows[index]?.hasAttribute("data-disabled")) index += direction

    const next = rows[index]

    this.#focusRow(next)

    if (!next || !extend || this.#selectionMode() !== "multiple") return

    this.#extendTo(next, row)
    this.#reflect()
  }

  #focusRow(row) {
    if (!row) return

    for (const candidate of this.#rows()) {
      candidate.setAttribute("tabindex", candidate === row ? "0" : "-1")
    }

    row.focus()
  }

  // Exactly one visible row keeps tabindex 0: the one that has it if it
  // is still visible and not disabled, else the first visible row that
  // is not disabled. Only when every visible row is disabled does one of
  // them keep it, so Tab still finds the tree.
  #settleTabstop() {
    const rows = this.#visibleRows()

    if (rows.length === 0) return

    const held = (row) => row.getAttribute("tabindex") === "0"
    const stops = this.#stops()
    const current = stops.find(held) ?? stops[0] ?? rows.find(held) ?? rows[0]

    for (const row of this.#rows()) {
      row.setAttribute("tabindex", row === current ? "0" : "-1")
    }
  }

  #maybeTypeahead(event, row) {
    if (event.key.length !== 1 || event.metaKey || event.ctrlKey || event.altKey) return

    event.preventDefault()
    this.#search(event.key, row)
  }

  #search(key, row) {
    const match = this.#typeahead.search(key, this.#stops(), { active: row, labelOf: typeaheadLabel })

    if (match) this.#focusRow(match)
  }

  // --- selection ---

  /**
   * Space on a row: a character of a search that is under way, else, in
   * a selecting tree, a press of the row's box (Shift ranges included).
   *
   * @param {KeyboardEvent} event
   * @param {Element} row - the row that has focus
   */
  #spaceKey(event, row) {
    if (this.#typeahead.pending()) {
      event.preventDefault()
      this.#search(" ", row)
      return
    }
    if (!this.#selectionMode()) return

    event.preventDefault()
    this.#pick(row, event.shiftKey)
  }

  /**
   * Ctrl or Cmd with A in a tree that takes several rows: selects every
   * row that is not disabled, the rows a collapsed parent hides among
   * them, and forgets the anchor.
   *
   * @param {KeyboardEvent} event
   * @returns {boolean} whether the key was this one
   */
  #selectAllKey(event) {
    if (event.key.toLowerCase() !== "a" || !(event.metaKey || event.ctrlKey) || event.altKey) return false
    if (this.#selectionMode() !== "multiple") return false

    event.preventDefault()
    for (const row of this.#rows()) this.#set(row, true)

    this.#anchor = null
    this.#reached = null
    this.#reflect()

    return true
  }

  /**
   * Presses a row's box as a person would, so its change runs the one
   * path every selection takes and the form hears a native change. The
   * row becomes the tab stop. A disabled row's box refuses the press.
   *
   * @param {Element} row
   * @param {boolean} shift - whether Shift was held
   */
  #pick(row, shift) {
    const box = this.#boxOf(row)

    if (!box) return

    this.#focusRow(row)
    this.#shiftHeld = shift === true
    box.click()
    this.#shiftHeld = false
  }

  /**
   * Makes the run of showing rows from the anchor to `row` selected. The
   * run the last range reached from the same anchor is given up first,
   * so a range shrinks as well as grows. With no anchor showing, `from`
   * becomes the anchor.
   *
   * @param {Element} row - the row the range now reaches
   * @param {Element} from - the anchor to take when none is showing
   */
  #extendTo(row, from) {
    const rows = this.#visibleRows()
    const held = rows.includes(this.#anchor)
    const anchor = held ? this.#anchor : from
    const reached = held && rows.includes(this.#reached) ? this.#reached : anchor
    const taken = this.#run(rows, anchor, row)

    for (const given of this.#run(rows, anchor, reached)) {
      if (!taken.includes(given)) this.#set(given, false)
    }
    for (const member of taken) this.#set(member, true)

    this.#anchor = anchor
    this.#reached = row
  }

  /**
   * The rows from one to another, either way round, both included.
   *
   * @param {Element[]} rows - the rows that are showing
   * @param {Element} from
   * @param {Element} to
   * @returns {Element[]}
   */
  #run(rows, from, to) {
    const ends = [rows.indexOf(from), rows.indexOf(to)]

    return rows.slice(Math.min(...ends), Math.max(...ends) + 1)
  }

  /**
   * Deselects every row but one (single mode).
   *
   * @param {Element} kept - the row that stays selected
   */
  #deselectOthers(kept) {
    for (const row of this.#rows()) {
      if (row !== kept) this.#set(row, false)
    }
  }

  /**
   * Selects or deselects one row through its box.
   *
   * @param {Element} row
   * @param {boolean} checked
   */
  #set(row, checked) {
    const box = this.#boxOf(row)

    if (box) this.#write(box, checked)
  }

  /**
   * Writes a box's state through its checked controller, muting the
   * change it echoes back; a box already in that state is left alone, a
   * disabled one refuses the write, and one whose controller has not
   * connected yet keeps its server state.
   *
   * @param {Element} box - a button[role=checkbox]
   * @param {boolean} checked
   */
  #write(box, checked) {
    if (this.#isChecked(box) === checked) return

    const controller = this.application.getControllerForElementAndIdentifier(box, CHECKED)

    if (!controller) return

    this.#applying = true
    try {
      controller.set(checked)
    } finally {
      this.#applying = false
    }
  }

  /**
   * After a change a person made: mirrors the boxes onto the rows,
   * announces the count in a tree that takes several rows, and
   * dispatches selection-change with the selected rows' values.
   */
  #reflect() {
    this.#mirror()

    const values = this.#selectedRows().map((row) => row.getAttribute("data-value") ?? "")
    const count = values.length

    if (this.#selectionMode() === "multiple") announce(this.selectedLabelValue.replace("%{count}", String(count)))

    this.dispatch("selection-change", {
      prefix: EVENT_PREFIX,
      detail: { values, count }
    })
  }

  /**
   * Mirrors each box onto its row: data-selected, and aria-selected as
   * true or false (a disabled row that is not selected says nothing: it
   * cannot be selected). Then marks the runs.
   */
  #mirror() {
    for (const row of this.#rows()) {
      const box = this.#boxOf(row)

      if (!box) continue

      const selected = this.#isChecked(box)

      row.toggleAttribute("data-selected", selected)

      if (!selected && this.#disabled(box)) row.removeAttribute("aria-selected")
      else if (row.getAttribute("aria-selected") !== String(selected)) row.setAttribute("aria-selected", String(selected))
    }

    this.#markRuns()
  }

  /**
   * Marks each selected row that shows with whether the row showing
   * directly above it, and the one directly below, is selected too
   * (data-selected-above, data-selected-below): what joins the corners
   * of a run, across the rows a collapsed parent hides between two of
   * them. A tree that does not select is left untouched.
   */
  #markRuns() {
    if (!this.#selectionMode()) return

    for (const row of this.#rows()) {
      const selected = !row.hidden && row.hasAttribute("data-selected")

      row.toggleAttribute("data-selected-above", selected && this.#selectedBeside(row, "previousElementSibling"))
      row.toggleAttribute("data-selected-below", selected && this.#selectedBeside(row, "nextElementSibling"))
    }
  }

  /**
   * Whether the element showing directly beside a row, on one side, is a
   * selected row. Anything else showing there ends the run.
   *
   * @param {Element} row
   * @param {"previousElementSibling" | "nextElementSibling"} side
   * @returns {boolean}
   */
  #selectedBeside(row, side) {
    let beside = row[side]

    while (beside?.hidden) beside = beside[side]

    return Boolean(beside?.hasAttribute("data-selected"))
  }

  /**
   * The selected rows, top to bottom, hidden ones included.
   *
   * @returns {Element[]}
   */
  #selectedRows() {
    return this.#rows().filter((row) => {
      const box = this.#boxOf(row)

      return box !== null && this.#isChecked(box)
    })
  }

  /**
   * The tree's selection mode, read from the root each time it is
   * needed.
   *
   * @returns {"single" | "multiple" | null} null for a tree that does not select
   */
  #selectionMode() {
    return this.element.getAttribute("data-selection-mode")
  }

  /**
   * A row's selection box.
   *
   * @param {Element} row
   * @returns {Element | null}
   */
  #boxOf(row) {
    return row.querySelector(BOX)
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

  // --- moving rows ---

  /**
   * Takes up the saving half of a reorderable tree's moves, and the
   * scrolling of the boxes around a held row.
   */
  #takeMoves() {
    this.#moves = useMoves(this, {
      row: ROW, form: FORM, field: FIELD,
      messages: () => this.messagesValue,
      status: () => (this.hasStatusTarget ? this.statusTarget : null),
      label: (row) => this.#labelOf(row),
      find: (key) => this.#rows().find((row) => this.#valueOf(row) === key),
      arrived: (move, row) => this.#arrived(move, row),
      sent: (row) => this.#sent(row),
      refocus: (move, row) => this.#focusRow(row),
      settled: () => this.#applyVisibility()
    })
    this.#edges = useEdgeScroll(this, { within: () => this.#drag?.row, scrolled: () => this.#aim() })
  }

  /**
   * Alt with Up or Down on a row of a reorderable tree: presses the row's
   * own Up or Down button, when it is not off. Focus does not move either
   * way.
   *
   * @param {KeyboardEvent} event
   * @param {Element} row - the row that has focus
   * @returns {boolean} whether the key was one of the two
   */
  #moveKey(event, row) {
    if (!this.#moves || !event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return false

    const name = { ArrowUp: "up", ArrowDown: "down" }[event.key]
    if (!name) return false

    event.preventDefault()
    // A button that is off takes no click, and a row with no form (the
    // row an empty tree shows) has none to press.
    row.querySelector(`[data-move="${name}"]`)?.click()

    return true
  }

  /**
   * What a button's move records as it is sent: the row takes focus (a
   * move button takes none), and asks for it back once the server's rows
   * are on the page.
   *
   * @param {Element} row - the row that moves
   * @returns {{ focus: string }}
   */
  #sent(row) {
    this.#focusRow(row)

    return { focus: "row" }
  }

  /**
   * Whether the server's rows show the move that was asked for: the row
   * stands directly before, or after, the sibling the move named.
   *
   * @param {Object} move - the move as it was sent
   * @param {Element | null} row - the row as the server rendered it
   * @returns {boolean}
   */
  #arrived(move, row) {
    if (!row) return false
    if (move.to === "before") return this.#valueOf(this.#siblingOf(row, 1)) === move.key
    if (move.to === "after") return this.#valueOf(this.#siblingOf(row, -1)) === move.key
    if (move.to === "first") return !this.#siblingOf(row, -1)
    if (move.to === "last") return !this.#siblingOf(row, 1)

    return false
  }

  /**
   * Escape during a drag ends it with nothing sent.
   *
   * @param {KeyboardEvent} event
   */
  #dragKey(event) {
    if (event.key !== "Escape") return

    event.preventDefault()
    this.cancel()
  }

  /**
   * Reads where the held row would land under the pointer, and draws the
   * line there.
   */
  #aim() {
    const drag = this.#drag
    if (!drag) return

    drag.target = this.#targetAt(drag.row, drag.y)
    this.#mark(drag.target)
  }

  /**
   * Where a held row would land with the pointer at a height: among its
   * own siblings, each taken with the rows showing under it as one block.
   * The row goes after the last sibling whose block's middle is above the
   * pointer, or before the first sibling when none is. Where it already
   * stands is no place to land.
   *
   * @param {Element} row - the held row
   * @param {number} y - the pointer's clientY
   * @returns {{ move: Object, row: Element, position: string, level: number } | null}
   *   the move, the row the line is drawn at, the side of it, and the line's depth
   */
  #targetAt(row, y) {
    const others = this.#siblings(row).filter((each) => each !== row)
    let above = null

    for (const other of others) {
      const top = other.getBoundingClientRect().top
      const bottom = this.#lastShowingIn(other).getBoundingClientRect().bottom

      if (y <= (top + bottom) / 2) break
      above = other
    }

    if (above === this.#siblingOf(row, -1)) return null

    const level = this.#levelOf(row)

    if (above) {
      const move = { to: "after", key: this.#valueOf(above), other: this.#labelOf(above) }

      return { move, row: this.#lastShowingIn(above), position: "after", level }
    }

    const [below] = others
    const move = { to: "before", key: this.#valueOf(below), other: this.#labelOf(below) }

    return { move, row: below, position: "before", level }
  }

  /**
   * Draws the line of a drag: the row it stands at says
   * data-drop-position, and the root carries the line's depth. With no
   * target the last line is taken away.
   *
   * @param {{ row: Element, position: string, level: number } | null} target
   */
  #mark(target) {
    const drag = this.#drag

    drag.marked?.removeAttribute("data-drop-position")
    drag.marked = target?.row ?? null

    if (!target) {
      this.element.style.removeProperty("--poetry-tree-drop-level")
      return
    }

    target.row.setAttribute("data-drop-position", target.position)
    this.element.style.setProperty("--poetry-tree-drop-level", String(target.level))
  }

  /** Ends a drag: the line and the marks go, and the grip lets go of the pointer. */
  #endDrag() {
    const drag = this.#drag

    this.#mark(null)
    this.#drag = null
    this.#edges.release()
    drag.stopKeys()
    drag.grip.releasePointerCapture?.(drag.pointerId)
    drag.row.removeAttribute("data-dragging")
    this.element.removeAttribute("data-dragging")
  }

  /**
   * A row's siblings, itself among them, top to bottom: the rows of its
   * depth under the same parent, in the same group or run of rows.
   *
   * @param {Element} row
   * @returns {Element[]}
   */
  #siblings(row) {
    const found = [row]

    for (let each = this.#siblingOf(row, -1); each; each = this.#siblingOf(each, -1)) found.unshift(each)
    for (let each = this.#siblingOf(row, 1); each; each = this.#siblingOf(each, 1)) found.push(each)

    return found
  }

  /**
   * The next (1) or previous (-1) sibling of a row: the nearest row of
   * its depth on that side, before any shallower row and before anything
   * that is no row (a group's edge, a heading row, the status row).
   *
   * @param {Element} row
   * @param {number} direction
   * @returns {Element | null}
   */
  #siblingOf(row, direction) {
    const side = direction > 0 ? "nextElementSibling" : "previousElementSibling"
    const level = this.#levelOf(row)

    for (let each = row[side]; each?.matches(ROW); each = each[side]) {
      const depth = this.#levelOf(each)

      if (depth < level) return null
      if (depth === level) return each
    }

    return null
  }

  /**
   * The last row showing in a row's block: the row itself, or the last
   * row under it that a closed parent does not hide.
   *
   * @param {Element} row
   * @returns {Element}
   */
  #lastShowingIn(row) {
    const level = this.#levelOf(row)
    let last = row

    for (let each = row.nextElementSibling; each?.matches(ROW) && this.#levelOf(each) > level; each = each.nextElementSibling) {
      if (!each.hidden) last = each
    }

    return last
  }

  /**
   * A row's value: what a move names it by.
   *
   * @param {Element | null | undefined} row
   * @returns {string}
   */
  #valueOf(row) {
    return row?.getAttribute("data-value") ?? ""
  }

  /**
   * A row's label: its name in what is announced.
   *
   * @param {Element | null | undefined} row
   * @returns {string}
   */
  #labelOf(row) {
    return row?.querySelector("[data-slot='tree-item-label']")?.textContent.trim() ?? ""
  }

  // --- the flat-row math ---

  #rows() {
    return Array.from(this.element.querySelectorAll("[data-slot='tree-item']"))
  }

  #visibleRows() {
    return this.#rows().filter((row) => !row.hidden)
  }

  /**
   * The rows focus can rest on: showing and not disabled.
   *
   * @returns {Element[]}
   */
  #stops() {
    return this.#visibleRows().filter((row) => !row.hasAttribute("data-disabled"))
  }

  #levelOf(row) {
    return Number(row.getAttribute("aria-level")) || 1
  }

  #expandable(row) {
    return row.hasAttribute("aria-expanded")
  }

  #parentOf(row) {
    const rows = this.#rows()
    const level = this.#levelOf(row)

    for (let index = rows.indexOf(row) - 1; index >= 0; index -= 1) {
      if (this.#levelOf(rows[index]) < level) return rows[index]
    }

    return null
  }
}
