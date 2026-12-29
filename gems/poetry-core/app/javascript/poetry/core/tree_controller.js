import { Controller } from "@hotwired/stimulus"
import { useEdgeScroll } from "@poetry/controllers/behaviors/edge_scroll"
import { useListen } from "@poetry/controllers/behaviors/listen"
import { useMoves } from "@poetry/controllers/behaviors/moves"
import { useTypeahead } from "@poetry/controllers/behaviors/typeahead"
import { announce } from "@poetry/controllers/helpers/announce"
import { directionOf } from "@poetry/controllers/helpers/direction"
import { claimAttributes, ownsAttribute, releaseAttributes } from "@poetry/controllers/helpers/morph_guard"
import { teardown } from "@poetry/controllers/helpers/scope"
import { setState } from "@poetry/controllers/helpers/state"
import { typeaheadLabel } from "@poetry/controllers/helpers/typeahead"

const EVENT_PREFIX = "poetry:tree"

// The checked family's controller: every box write goes through it.
const CHECKED = "poetry--core--checked"

// A selecting tree's box, one in each row: Poetry's Checkbox wearing the
// tree's own slot, so no other checkbox in a row is taken for it.
const BOX = "[data-slot='tree-item-checkbox']"
// The box's native input, which posts the row's value, and what a box and
// the parts in it say of being checked.
const INPUT = "input[data-slot='checkbox-input']"
const CHECKED_MARKS = ["aria-checked", "data-checked", "data-unchecked"]

// A row, and in a reorderable tree its form and the hidden field a drag
// sends its move in.
const ROW = "[data-slot='tree-item']"
const FORM = "[data-slot='tree-item-form']"
const FIELD = "[data-slot='tree-item-field']"
// The hidden field of a row's form that carries the parent a move puts
// the row under.
const PARENT = "[data-slot='tree-item-parent']"

// The keys that are left alone with Alt, Ctrl or Meta held.
const ARROWS = new Set(["ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight"])

// The share of a row's height, at its top and at its bottom, where a
// held row lands beside it; between the two it lands under it.
const EDGE_BAND = 0.25

/**
 * The Tree engine (the flat-treegrid contract): the
 * server renders a FLAT list of role=row siblings - hierarchy lives
 * entirely in aria-level/posinset/setsize (static per render) - so this
 * controller owns only what HTML cannot: roving focus over VISIBLE rows,
 * the ArrowLeft/Right expansion logic (open, then on to the first row
 * inside; close, then out to the parent), Enter-toggles-expandable (the no-action default),
 * typeahead, and subtree show/hide that preserves nested collapsed state
 * (a row is visible iff every ancestor is expanded).
 *
 * A disabled row is no stop: the arrow keys, Home, End and typing pass
 * over it, the walk to a parent goes on to the nearest row above that is
 * not disabled, and the tab stop never rests on one while another row
 * can take it.
 *
 * A chord is not the bare key: with Alt, Ctrl or Meta held an arrow
 * moves no focus and opens or closes nothing, and is left to the
 * browser, since the chord belongs to the platform and to assistive
 * technology (Alt with ArrowLeft is a browser's Back). The four chords
 * of a reorderable tree are the one exception.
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
 * A tree whose root says data-reorderable lets a person move a row,
 * the rows under it going with it: among its siblings, and to another
 * parent. Each row holds forms whose buttons each send one move and
 * work with no JavaScript: Up and Down for its place among its
 * siblings, Outdent and Indent for its level. Alt with Up or Down, and
 * Alt and Shift with the arrow that points out of or into the tree's
 * indent, press the focused row's buttons. A grip drags the row to a
 * line between two rows, at the level the pointer's sideways travel
 * chooses where the line could stand at several, or onto a row, to go
 * under it. A move names records, never an index: the position is
 * "first", "last", or JSON {"before": value} / {"after": value}, always
 * a sibling under the new parent, and a second field names that parent
 * (empty at the top level). No row moves on the page until the server
 * answers: while a row is held it is only marked (data-dragging on it
 * and on the root), and the row the drop is drawn at says
 * data-drop-position (before or after for the line, with its depth in
 * --poetry-tree-drop-level on the root; on for the row it would go
 * under). A row cannot land under itself, and stays in its group. The
 * saving half is the moves behavior: one move at a time (aria-busy and
 * data-busy on the root), the server's answer decides what the page
 * shows, a refused move says so on the status row, and the move is
 * announced from the rows the server rendered. A row keeps focus
 * through its own move, and a closed row it went under by a button or
 * a key is opened so the row still shows.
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
    // The announcements of a reorderable tree, with {label}, {other} and
    // {parent} filled in: before, after, first, last, into, unmoved and
    // failed.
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
  // What the person had done when a morph under way reached the tree.
  #left = null

  /**
   * Applies ancestor-expansion visibility, settles the single tab stop
   * and listens for a morph: for its start, when what the person did is
   * noted, and for its end, when the rows are read again. A reorderable
   * tree also takes up the saving half of its moves and the scrolling at
   * an edge.
   */
  connect() {
    this.#typeahead = useTypeahead(this)
    if (this.element.hasAttribute("data-reorderable")) this.#takeMoves()
    useListen(this, this.element, "turbo:before-morph-element", this.#morphReaches)
    useListen(this, this.element, "turbo:morph-element", () => this.refresh())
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
   * direction-aware expand/collapse pair opens a closed parent and moves
   * to the first row inside an open one, and closes an open parent and
   * moves from any other row to its parent, Home/End jump to the first
   * and last of those rows, Enter follows a link row's link
   * and toggles any other expandable, and printable keys run typeahead.
   * In a selecting tree Space and Enter (on a row that is no link) press
   * the row's box, and in multiple mode Shift with Up or Down extends
   * the selection to the row moved onto and Ctrl or Cmd with A selects
   * every row that is not disabled. In a reorderable tree Alt with Up or
   * Down presses the row's own Up or Down button, Alt and Shift with the
   * expand or the collapse arrow its Indent or its Outdent, and none of
   * the four moves focus. Any other arrow with Alt, Ctrl or Meta held is
   * left alone, in every tree.
   *
   * @param {KeyboardEvent} event
   */
  keydown(event) {
    const row = event.target.closest("[data-slot='tree-item']")

    // Row-origin keys only (a control inside a row keeps its own keys).
    if (!row || event.target !== row) return
    if (event.isComposing) return
    if (this.#moveKey(event, row)) return
    // A chord on an arrow is the platform's, never the arrow.
    if (ARROWS.has(event.key) && (event.altKey || event.ctrlKey || event.metaKey)) return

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
   * Reads the rows again once a morph has passed, in every tree (a
   * selecting one's root names it as its turbo:morph-element action
   * too). A morph puts the server's attributes back on the rows it keeps
   * but for those the morph guard holds. What the person did is given back
   * to the rows they did it to, and what is drawn from it is written
   * again: a folder's open mark and its chevron's word from
   * aria-expanded, which rows show from the folders above them, and a
   * row's selected marks from its box. The burst of events a morph sends
   * is answered once.
   */
  refresh() {
    if (this.#refreshing) return

    this.#refreshing = true
    queueMicrotask(() => {
      this.#refreshing = false
      if (this.#left) this.#putBack(this.#left)
      else this.#applyVisibility()
      this.#left = null
      this.#markDragged()
      for (const row of this.#rows()) {
        if (this.#expandable(row)) this.#markFolder(row)
      }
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
      pointerId: event.pointerId, row, grip, x: event.clientX, from: event.clientX, y: event.clientY,
      target: null, marked: null,
      stopKeys: useListen(this, document, "keydown", (keyEvent) => this.#dragKey(keyEvent))
    }
    this.#edges.hold()
    this.#markDragged()
  }

  /** Marks the row held and the tree as dragging. */
  #markDragged() {
    this.#drag?.row.setAttribute("data-dragging", "")
    if (this.#drag) this.element.setAttribute("data-dragging", "")
  }

  /**
   * The grip's pointermove action: the line is drawn where the row would
   * land, or the row it would go under is marked, and near a scrolling
   * edge the view scrolls.
   *
   * @param {PointerEvent} event
   */
  drag(event) {
    const drag = this.#drag
    if (!drag || event.pointerId !== drag.pointerId) return

    drag.x = event.clientX
    drag.y = event.clientY
    this.#aim()
    this.#edges.at(drag.y)
  }

  /**
   * The grip's pointerup action: with a drop drawn, the row's form sends
   * the move it stands for, the parent in the form's own parent field
   * for the time of the sending; with none, nothing is sent.
   *
   * @param {PointerEvent} event
   */
  drop(event) {
    const drag = this.#drag
    if (!drag || event.pointerId !== drag.pointerId) return

    const { row, target } = drag
    this.#endDrag()
    if (!target) return

    const field = row.querySelector(PARENT)
    const stands = field.value

    field.value = target.parent
    this.#moves.send(row, target.move, { parent: target.parent, tokens: { parent: target.under } })
    field.value = stands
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
   * server's answer. A failure is said on the status row; a stream is
   * the answer, to a move made and to one refused; a redirect is a
   * visit Turbo makes; anything else (a 204, a 200 or a 422 with
   * nothing in it) asks for a refresh, so the order on the page is the
   * server's.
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
      return
    }

    // Already open: on to the first row directly under it that is not
    // disabled.
    const child = this.#blockOf(row).find((each) =>
      this.#levelOf(each) === this.#levelOf(row) + 1 && !each.hasAttribute("data-disabled"))

    if (child) {
      event.preventDefault()
      this.#focusRow(child)
    }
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

  // Hears a morph reach an element of the tree (turbo:before-morph-element).
  // The first of a burst is heard before anything has changed: what the
  // person did is noted then, by row, and given back once the morph has
  // passed (#putBack). A morph keeps an element for whatever row the
  // server renders with its id, and a row's id counts its place in every
  // tree but a reorderable one: with a row added above, the element is
  // another row's. So the server has each row's own attributes first,
  // whoever wrote them last.
  #morphReaches = ({ target }) => {
    this.#left ??= this.#asLeft()
    this.refresh()

    if (target.matches(ROW)) releaseAttributes(target, ["aria-expanded", "tabindex"])
    else if (target.closest(BOX)) releaseAttributes(target, CHECKED_MARKS)
    // A box a person changed keeps its value and its state from a morph.
    else if (target.matches(INPUT)) target.checked = target.defaultChecked
  }

  /**
   * What a person has done to the tree's rows, by the rows' keys: the
   * folders they opened or closed, the rows they selected or let go, the
   * two ends of their last run, the row they left the tab stop on, and the
   * row that has focus.
   *
   * @returns {{ folders: Map<string, string>, picks: Map<string, boolean>, anchor: string | null,
   *   reached: string | null, stop: string | null, focus: string | null }}
   */
  #asLeft() {
    const left = { folders: new Map(), picks: new Map(), anchor: null, reached: null, stop: null, focus: null }

    for (const [key, row] of this.#keyed()) {
      if (this.#expandable(row) && ownsAttribute(row, "aria-expanded")) {
        left.folders.set(key, row.getAttribute("aria-expanded"))
      }
      if (row.getAttribute("tabindex") === "0" && ownsAttribute(row, "tabindex")) left.stop = key
      if (row === document.activeElement) left.focus = key
      if (row === this.#anchor) left.anchor = key
      if (row === this.#reached) left.reached = key

      const box = this.#boxOf(row)
      if (box && ownsAttribute(box, "aria-checked")) left.picks.set(key, this.#isChecked(box))
    }

    return left
  }

  /**
   * Gives back what a person had done before a morph, each thing to the
   * row it was done to, wherever that row stands now, and claims it, so
   * the next morph finds it theirs. A row with nothing under it any more
   * has nothing to be open or closed; when rows go under it again it is
   * a folder as the server renders it. The rows are then shown and hidden
   * by their folders, and Tab lands on the row that has focus, or the one
   * the person left it on, when focus can rest there.
   *
   * @param {{ folders: Map<string, string>, picks: Map<string, boolean>, anchor: string | null,
   *   reached: string | null, stop: string | null, focus: string | null }} left - what #asLeft noted
   */
  #putBack({ folders, picks, anchor, reached, stop, focus }) {
    const rows = this.#keyed()

    this.#putBackPicks(rows, picks)
    this.#anchor = rows.get(anchor) ?? null
    this.#reached = rows.get(reached) ?? null

    for (const [key, row] of rows) {
      if (!folders.has(key) || !this.#expandable(row)) continue

      row.setAttribute("aria-expanded", folders.get(key))
      claimAttributes(row, ["aria-expanded"])
    }

    const focused = rows.get(focus)
    const wanted = focused ?? rows.get(stop)

    this.#applyVisibility(wanted)
    if (wanted?.getAttribute("tabindex") !== "0") return

    claimAttributes(wanted, ["tabindex"])
    if (wanted === focused) this.#keepFocus(focused)
  }

  /**
   * Gives back what a person selected and let go, and otherwise leaves the
   * server's selection, each box and its input saying the same. A tree
   * that takes one row keeps the person's, when it is still there, and
   * lets the server's go. A disabled row is as the server renders it: no
   * one could let it go. Nothing is sent, as no one pressed anything.
   *
   * @param {Map<string, Element>} rows - the rows by their keys
   * @param {Map<string, boolean>} picks - whether each row they changed was selected
   */
  #putBackPicks(rows, picks) {
    const boxes = [...rows].map(([key, row]) => [key, this.#boxOf(row)]).filter(([, box]) => box)
    const own = (key, box) => picks.has(key) && !this.#disabled(box)
    const kept = this.#selectionMode() === "single" && boxes.some(([key, box]) => own(key, box) && picks.get(key))

    for (const [key, box] of boxes) {
      if (own(key, box)) {
        this.#show(box, picks.get(key))
        claimAttributes(box, ["aria-checked"])
      } else {
        this.#show(box, !kept && this.#isChecked(box))
      }
    }
  }

  /**
   * Writes a box's state and its input's with no event: what the page
   * shows and posts after a morph, which no one pressed for.
   *
   * @param {Element} box - a button[role=checkbox]
   * @param {boolean} checked
   */
  #show(box, checked) {
    const input = box.closest(ROW).querySelector(INPUT)

    if (input) input.checked = checked
    if (this.#isChecked(box) === checked) return

    box.setAttribute("aria-checked", String(checked))
    for (const part of [box, ...box.querySelectorAll("[data-checked], [data-unchecked]")]) {
      setState(part, checked ? "checked" : "unchecked")
    }
  }

  /**
   * Puts focus back on the row that had it before a morph, where the
   * morph left it on another row's element or dropped it to the page.
   * Focus that has gone anywhere else is left there.
   *
   * @param {Element} row
   */
  #keepFocus(row) {
    const active = document.activeElement

    if (active !== row && (active === document.body || active.matches(ROW))) row.focus({ preventScroll: true })
  }

  #toggle(row) {
    const expanded = row.getAttribute("aria-expanded") !== "true"

    row.setAttribute("aria-expanded", String(expanded))
    this.#markFolder(row)
    this.#applyVisibility()

    this.dispatch("toggle", {
      prefix: EVENT_PREFIX,
      detail: { id: row.id, value: row.getAttribute("data-value"), expanded }
    })
  }

  /**
   * Writes what a folder's aria-expanded says where it is drawn:
   * data-expanded on an open row, and the chevron's word for what a press
   * does next (Expand or Collapse; the strings arrive server-localized as
   * data attributes).
   *
   * @param {Element} row - a row with rows under it
   */
  #markFolder(row) {
    const expanded = row.getAttribute("aria-expanded") === "true"
    const chevron = row.querySelector("[data-slot='tree-item-toggle']")
    const label = chevron?.getAttribute(expanded ? "data-collapse-label" : "data-expand-label")

    row.toggleAttribute("data-expanded", expanded)
    if (label && chevron.getAttribute("aria-label") !== label) chevron.setAttribute("aria-label", label)
  }

  // A row is visible iff EVERY ancestor is expanded: walk the flat list
  // tracking the shallowest collapsed level - rows deeper than it hide.
  // A row already as it should be is not written. The tab stop is settled
  // after, on the row wanted for it when one is given.
  #applyVisibility(wanted) {
    let hideBelow = Infinity

    for (const row of this.#rows()) {
      const level = this.#levelOf(row)
      const covered = level > hideBelow

      if (row.hidden !== covered) row.hidden = covered
      if (covered) continue

      hideBelow = this.#expandable(row) && row.getAttribute("aria-expanded") !== "true"
        ? level
        : Infinity
    }

    this.#settleTabstop(wanted)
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

  // Exactly one visible row keeps tabindex 0: the one wanted for it, or
  // the one that has it, if it is visible and not disabled, else the
  // first visible row that is not disabled. Only when every visible row
  // is disabled does one of them keep it, so Tab still finds the tree.
  #settleTabstop(wanted) {
    const rows = this.#visibleRows()

    if (rows.length === 0) return

    const held = (row) => row.getAttribute("tabindex") === "0"
    const stops = this.#stops()
    const current = stops.find((row) => row === wanted) ?? stops.find(held) ?? stops[0] ?? rows.find(held) ?? rows[0]

    for (const row of this.#rows()) {
      const tabindex = row === current ? "0" : "-1"

      if (row.getAttribute("tabindex") !== tabindex) row.setAttribute("tabindex", tabindex)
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
      find: (key) => this.#rowOf(key),
      arrived: (move, row) => this.#arrived(move, row),
      sent: (row, button, form) => this.#sent(row, form),
      refocus: (move, row) => this.#focusRow(row),
      settled: (move, row) => this.#settled(move, row)
    })
    this.#edges = useEdgeScroll(this, { within: () => this.#drag?.row, scrolled: () => this.#aim() })
  }

  /**
   * The keys that move a row of a reorderable tree, each a press of the
   * row's own button, when it is not off: Alt with Up or Down, and Alt
   * and Shift with the arrow that expands (Indent) or the one that
   * collapses (Outdent), which swap where text runs right to left.
   * Focus does not move either way.
   *
   * @param {KeyboardEvent} event
   * @param {Element} row - the row that has focus
   * @returns {boolean} whether the key was one of the four
   */
  #moveKey(event, row) {
    if (!this.#moves || !event.altKey || event.ctrlKey || event.metaKey) return false

    const [inward, outward] = directionOf(row) === "rtl" ? ["ArrowLeft", "ArrowRight"] : ["ArrowRight", "ArrowLeft"]
    const keys = event.shiftKey ? { [inward]: "indent", [outward]: "outdent" } : { ArrowUp: "up", ArrowDown: "down" }
    const name = keys[event.key]
    if (!name) return false

    event.preventDefault()
    // A button that is off takes no click, and a row with no form (the
    // row an empty tree shows) has none to press.
    row.querySelector(`[data-move="${name}"]`)?.click()

    return true
  }

  /**
   * What a button's move records as it is sent: the row takes focus (a
   * move button takes none) and asks for it back once the server's rows
   * are on the page, and the parent the button's form names is kept,
   * with its label for what is announced.
   *
   * @param {Element} row - the row that moves
   * @param {HTMLFormElement} form - the form the pressed button sends
   * @returns {{ focus: string, parent: string, tokens: { parent: string } }}
   */
  #sent(row, form) {
    this.#focusRow(row)

    const parent = form.querySelector(PARENT).value

    return { focus: "row", parent, tokens: { parent: this.#labelOf(this.#rowOf(parent)) } }
  }

  /**
   * Whether the server's rows show the move that was asked for: the row
   * stands under the parent the move named, and there directly before
   * or after the sibling it named, or first or last. A row that went
   * first or last under a parent is said to have moved into it.
   *
   * @param {Object} move - the move as it was sent
   * @param {Element | null} row - the row as the server rendered it
   * @returns {boolean | string} true, false, or the message that says where it went
   */
  #arrived(move, row) {
    if (!row || this.#valueOf(this.#parentOf(row)) !== move.parent) return false
    if (move.to === "before") return this.#valueOf(this.#siblingOf(row, 1)) === move.key
    if (move.to === "after") return this.#valueOf(this.#siblingOf(row, -1)) === move.key

    const edge = { first: -1, last: 1 }[move.to]
    if (!edge || this.#siblingOf(row, edge)) return false

    return move.parent ? "into" : true
  }

  /**
   * Once a move has ended and the server's rows are on the page: the
   * rows' showing and the tab stop are put right, and a row that a
   * button or a key sent under a closed row is shown again by opening
   * the rows above it.
   *
   * @param {Object} move - the move as it was sent
   * @param {Element | null} row - the row as the server rendered it
   */
  #settled(move, row) {
    this.#applyVisibility()
    if (!move.focus || !row?.hidden) return

    for (let above = this.#parentOf(row); above; above = this.#parentOf(above)) {
      if (above.getAttribute("aria-expanded") === "false") this.#toggle(above)
    }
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

    drag.target = this.#targetAt(drag)
    this.#mark(drag.target)
  }

  /**
   * Where a held row would land under the pointer. Over the middle of a
   * row that is not disabled, under that row, as its last. Over a row's
   * top or bottom edge, in the gap above or below it; over the held row
   * or a row under it, in the gap the held row stands in. A row cannot
   * land among the rows under it, and stays in its run: its group, or
   * the rows it stands with outside any group.
   *
   * @param {Object} drag - the drag: its row and where the pointer is
   * @returns {Object | null} the move, the parent, and what to mark; null
   *   where the row already stands and where there is nowhere to land
   */
  #targetAt(drag) {
    const showing = this.#runOf(drag.row).filter((each) => !each.hidden)
    const held = new Set(this.#blockOf(drag.row))
    const free = showing.filter((each) => !held.has(each))
    const under = showing.find((each) => drag.y < each.getBoundingClientRect().bottom) ?? showing.at(-1)

    if (held.has(under)) {
      const at = showing.indexOf(drag.row)
      const above = showing[at - 1] ?? null
      const below = showing.slice(at).find((each) => !held.has(each)) ?? null

      return this.#between(drag, above, below, [this.#lastShowingIn(drag.row), "after"])
    }

    const { top, bottom } = under.getBoundingClientRect()
    const band = (bottom - top) * (under.hasAttribute("data-disabled") ? 0.5 : EDGE_BAND)

    if (drag.y >= top + band && drag.y < bottom - band) return this.#onto(drag.row, under)

    const at = free.indexOf(under)

    return drag.y < top + band
      ? this.#between(drag, free[at - 1] ?? null, under, [under, "before"])
      : this.#between(drag, under, free[at + 1] ?? null, [under, "after"])
  }

  /**
   * A landing under a row, as its last: nothing where the held row is
   * that row's last already.
   *
   * @param {Element} row - the held row
   * @param {Element} parent - the row it would go under
   * @returns {Object | null}
   */
  #onto(row, parent) {
    if (this.#parentOf(row) === parent && !this.#siblingOf(row, 1)) return null

    return {
      move: { to: "last" }, parent: this.#valueOf(parent), under: this.#labelOf(parent),
      row: parent, position: "on", level: null
    }
  }

  /**
   * A landing in the gap between two rows that show, one above the
   * other (either may be missing at an end of the run). The line can
   * stand as deep as the first row under the row above, when that row
   * is open, and as shallow as the row below; between the two the
   * pointer's sideways travel since the press chooses, a level for each
   * indent it has crossed.
   *
   * @param {Object} drag - the drag: its row and where the pointer is
   * @param {Element | null} above - the row above the gap
   * @param {Element | null} below - the row below the gap
   * @param {[Element, string]} mark - the row the line is drawn at, and the side of it
   * @returns {Object | null}
   */
  #between(drag, above, below, [marked, position]) {
    const deepest = above ? this.#levelOf(above) + (above.getAttribute("aria-expanded") === "true" ? 1 : 0) : 1
    const shallowest = below ? this.#levelOf(below) : 1
    const level = Math.min(Math.max(this.#levelAt(drag), shallowest), deepest)
    const place = this.#placeIn(above, below, level)

    if (!place || this.#stands(drag.row, place.move)) return null

    const { parent, move } = place

    return { move, parent: this.#valueOf(parent), under: this.#labelOf(parent), row: marked, position, level }
  }

  /**
   * The parent and the move of a landing in a gap at a level. With no
   * row above, before the row below, at the top level. Deeper than the
   * row above, under that row, before the row below, its first. No
   * deeper than the row above, after that row, or after the row above
   * it at that level, under that row's parent. An open row above with
   * no row of its own below is a row whose only rows are the held ones:
   * the held row stands there, and there is no move to make.
   *
   * @param {Element | null} above - the row above the gap
   * @param {Element | null} below - the row below the gap
   * @param {number} level - the depth the row lands at
   * @returns {{ parent: Element | null, move: Object } | null}
   */
  #placeIn(above, below, level) {
    const before = () => ({ to: "before", key: this.#valueOf(below), other: this.#labelOf(below) })

    if (!above) return { parent: null, move: before() }
    if (level > this.#levelOf(above)) {
      return below && this.#levelOf(below) === level ? { parent: above, move: before() } : null
    }

    const beside = this.#ancestorAt(above, level)
    const move = { to: "after", key: this.#valueOf(beside), other: this.#labelOf(beside) }

    return { parent: this.#parentOf(beside), move }
  }

  /**
   * Whether a row already stands where a move beside a row would put
   * it: directly before that row, or directly after it.
   *
   * @param {Element} row
   * @param {{ to: string, key: string }} move
   * @returns {boolean}
   */
  #stands(row, move) {
    return this.#valueOf(this.#siblingOf(row, move.to === "before" ? 1 : -1)) === move.key
  }

  /**
   * The level the pointer asks for: the held row's own, and one more or
   * one fewer for each indent the pointer has travelled sideways since
   * the press (toward the indent for deeper). Where no indent can be
   * measured every row showing is of one depth, and there is no other
   * level to ask for.
   *
   * @param {Object} drag
   * @returns {number}
   */
  #levelAt(drag) {
    const indent = this.#indent(drag.row)
    const toward = directionOf(drag.row) === "rtl" ? -1 : 1
    const travelled = indent ? Math.round(((drag.x - drag.from) * toward) / indent) : 0

    return this.#levelOf(drag.row) + travelled
  }

  /**
   * The indent of one level on this page (px), measured between the
   * grip of the held row and the grip of a row showing at another
   * depth; 0 where there is none.
   *
   * @param {Element} row - the held row
   * @returns {number}
   */
  #indent(row) {
    const level = this.#levelOf(row)
    const other = this.#runOf(row).find((each) => !each.hidden && this.#levelOf(each) !== level)
    const start = (each) => each.querySelector("[data-slot='tree-item-grip']").getBoundingClientRect().left

    return other ? Math.abs((start(other) - start(row)) / (this.#levelOf(other) - level)) : 0
  }

  /**
   * A row, or the row above it at a shallower depth.
   *
   * @param {Element} row
   * @param {number} level - the depth wanted, no deeper than the row's own
   * @returns {Element}
   */
  #ancestorAt(row, level) {
    let each = row

    while (this.#levelOf(each) > level) each = this.#parentOf(each)

    return each
  }

  /**
   * A row's run: the rows it stands with, itself among them, top to
   * bottom, hidden ones too - a group's rows, or the rows between two
   * groups.
   *
   * @param {Element} row
   * @returns {Element[]}
   */
  #runOf(row) {
    const run = [row]

    for (let each = row.previousElementSibling; each?.matches(ROW); each = each.previousElementSibling) run.unshift(each)
    for (let each = row.nextElementSibling; each?.matches(ROW); each = each.nextElementSibling) run.push(each)

    return run
  }

  /**
   * A row with every row under it, hidden ones too.
   *
   * @param {Element} row
   * @returns {Element[]}
   */
  #blockOf(row) {
    const level = this.#levelOf(row)
    const block = [row]

    for (let each = row.nextElementSibling; each?.matches(ROW) && this.#levelOf(each) > level; each = each.nextElementSibling) {
      block.push(each)
    }

    return block
  }

  /**
   * The row a value names.
   *
   * @param {string} value
   * @returns {Element | undefined}
   */
  #rowOf(value) {
    return this.#rows().find((row) => this.#valueOf(row) === value)
  }

  /**
   * Draws a drag's drop: the row it stands at says data-drop-position,
   * and for a line the root carries its depth. With no target, and for
   * a landing under a row, the last line's depth is taken away.
   *
   * @param {{ row: Element, position: string, level: number | null } | null} target
   */
  #mark(target) {
    const drag = this.#drag

    drag.marked?.removeAttribute("data-drop-position")
    drag.marked = target?.row ?? null
    target?.row.setAttribute("data-drop-position", target.position)

    if (target?.level) this.element.style.setProperty("--poetry-tree-drop-level", String(target.level))
    else this.element.style.removeProperty("--poetry-tree-drop-level")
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

  /**
   * The tree's rows by what names each from one render to the next: its
   * value, and where rows share one (a plain tree may repeat a name) its
   * count among them.
   *
   * @returns {Map<string, Element>}
   */
  #keyed() {
    const rows = new Map()

    for (const row of this.#rows()) {
      const value = this.#valueOf(row)
      let key = value

      for (let count = 2; rows.has(key); count += 1) key = `${value}\n${count}`
      rows.set(key, row)
    }

    return rows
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
