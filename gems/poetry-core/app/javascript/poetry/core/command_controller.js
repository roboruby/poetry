import { Controller } from "@hotwired/stimulus"
import { useListen, usePartListeners } from "@poetry/controllers/behaviors/listen"
import { useMorphSettle } from "@poetry/controllers/behaviors/morph_settle"
import { useMutation } from "@poetry/controllers/behaviors/mutation"
import { collectionItems } from "@poetry/controllers/helpers/collection"
import { normalize, scoreItem } from "@poetry/controllers/helpers/filter_rank"
import { teardown } from "@poetry/controllers/helpers/scope"

const INPUT_SELECTOR = '[data-slot="command-input"], [data-slot="combobox-input"], [data-slot="combobox-chip-input"]'
const LIST_SELECTOR = '[data-slot="command-list"], [data-slot="combobox-list"]'
const ITEM_SELECTOR = '[data-slot="command-item"], [data-slot="combobox-item"]'
const ITEM_TEXT_SELECTOR = '[data-slot="command-item-text"], [data-slot="combobox-item-text"]'
const GROUP_SELECTOR = '[data-slot="command-group"], [data-slot="combobox-group"]'
const SEPARATOR_SELECTOR = '[data-slot="command-separator"], [data-slot="combobox-separator"]'
const EMPTY_SELECTOR = '[data-slot="command-empty"], [data-slot="combobox-empty"]'
const STATUS_SELECTOR = '[data-slot="command-status"], [data-slot="combobox-status"]'
const CLEAR_SELECTOR = '[data-slot="command-clear"]'

const EVENT_PREFIX = "poetry:command"

// The status live region is ALWAYS debounced (keystroke bursts announce
// once) - activedescendant says WHERE you are, the count says HOW MANY
// remain (the count is the piece filter UIs usually leave silent).
const STATUS_DEBOUNCE = 100

/**
 * The Command palette engine - the suite's
 * first ACTIVEDESCENDANT component (the APG editable-combobox pattern, the
 * deliberate delta vs the menus/Select family's roving focus): real DOM
 * focus stays pinned to the input for the whole session; the highlighted
 * option carries data-highlighted + its server-stable id in the input's
 * aria-activedescendant (the twin-write, activedescendant-flavored).
 * Options never get tabindex; roving-focus is NOT attached; aria-selected
 * is NEVER written here (reserved for committed values - Combobox's
 * twin-write; a bare palette has no committed value).
 *
 * THE FILTER is the deterministic helpers/filter_rank spec (prefix 4 >
 * word-boundary 3 > substring 2 > keyword 1 > hidden 0, diacritic-folded)
 * and it is HIDE-ONLY: score-0 items get hidden + data-hidden, matches get
 * both removed, and children are NEVER reordered - DOM order is the
 * ranking authority within a band; the score's only job is seating the
 * auto-highlight. filter:false is the server-driven mode: steps 1-2
 * (hiding) are skipped entirely and only
 * highlight/activation/announcement run over whatever the server rendered
 * - the Turbo-frame async seam Combobox's recipe plugs into.
 *
 * WHEN THE HIGHLIGHT MOVES BY ITSELF is the autoHighlight value. "always"
 * seats the first enabled option at rest and the best match after every
 * pass. "typing" seats nothing at rest and the best match while the query
 * holds text. "never" seats nothing: a pass leaves the mark on its option,
 * hidden or not, and only keeps the input's aria-activedescendant true to
 * what shows. A server-rendered data-highlighted option is the caller's
 * word and is kept at connect in all three; the arrows, Enter and the
 * pointer already answer for "no option highlighted". The value is read
 * at the moment of seating and has no change callback.
 *
 * ACTIVATION IS AN EVENT, NOT AN ACTION: Enter/click dispatches cancelable
 * poetry:command:select and this controller does nothing further - no
 * navigation, no close, no value write. The listener (host data-action,
 * Combobox's commit pipeline) owns the consequences - the engine-purity
 * Combobox's composition depends on (no popper/commit/native-select code
 * lives here, fenced by the conformance greps).
 *
 * The DOM is the store, filtering included: query in the input, visibility
 * as hidden + data-hidden, highlight as data-highlighted +
 * aria-activedescendant, group visibility derived - a Turbo Stream can
 * append items mid-session and the next keystroke ranks them; a refill
 * that sweeps the highlighted item away during a live search re-seats it
 * at once (the server-side search answering after the keystroke).
 * Each part matches both families' vocabularies: Command's own names and the
 * combobox's (two names for the same parts; the engine rides both).
 */
export default class CommandController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry:command:filter", "poetry:command:highlight", "poetry:command:select"]

  static values = {
    // false = SERVER-DRIVEN mode: never hide -
    // the host re-renders the list (Turbo frame) and Command only runs
    // highlight/activation/announcement over what is rendered.
    filter: { type: Boolean, default: true },
    // Arrow-key wrap over visible enabled items.
    loop: { type: Boolean, default: false },
    // Filter-pass debounce in ms (0 = synchronous - client filtering is
    // cheap string work; the status announcement is debounced separately).
    debounce: { type: Number, default: 0 },
    // When the highlight moves by itself: "always" (the first enabled
    // option at rest, the best match after each pass), "typing" (none at
    // rest, the best match while the query holds text) or "never" (a pass
    // leaves the highlight on its option).
    autoHighlight: { type: String, default: "always" }
  }

  #passTimer = null
  #statusTimer = null
  #wireList = null

  /**
   * Reconciles (a non-empty input re-derives visibility + highlight
   * silently; an empty one just seats the highlight) and wires the portal
   * delegation on the list node (the body comments hold the rules).
   */
  connect() {
    this.#reconcile()
    // A morph writes the server's highlight and leaves the query: the
    // options are filtered by it again, and the highlight goes back to
    // the option that had it, where that one still shows.
    useMorphSettle(this, (item) => this.#settle(item), { note: () => this.#highlighted() })
    // On the document: a combobox's popup, count and all, stands outside
    // this element while it is open.
    useListen(this, document, "turbo:before-morph-element", (event) => this.#morphReaches(event))

    // Portal delegation: Stimulus scopes
    // data-actions to the controller's subtree, so the per-item
    // activate/pointerHighlight actions go DEAD when the popup portals
    // out of it (Combobox multiple mounts this engine on the ROOT while
    // the listbox moves to body). The listeners ride the LIST node - they
    // travel with the portal; in-scope items remain the actions' job
    // (#delegatedItem guards the double-fire). A morph may put another
    // list in the place of a closed popup's, which is then listened to.
    //
    // Results that land after the keystroke (a Turbo frame or stream
    // answering a server-side search) get the highlight and the count a
    // keystroke would give them (Base UI #5818).
    this.#wireList = usePartListeners(this, (list) => [
      useListen(this, list, "click", this.#onListClick),
      useListen(this, list, "pointermove", this.#onListPointermove),
      useMutation(this, list, this.#onListMutated)
    ])
    if (this.#list()) this.#wireList(this.#list())
  }

  /** Clears the timers and unwires the list delegation. */
  disconnect() {
    if (this.#passTimer !== null) window.clearTimeout(this.#passTimer)
    if (this.#statusTimer !== null) window.clearTimeout(this.#statusTimer)

    this.#passTimer = null
    this.#statusTimer = null

    teardown(this)
  }

  /**
   * Derives what the engine writes from the input's text, silently (no
   * events for state the server already declared): a non-empty input
   * re-derives visibility and highlight, an empty one just seats the
   * highlight (a server-rendered data-highlighted item wins, else the
   * first enabled, or none where autoHighlight seats nothing at rest).
   */
  #reconcile() {
    if ((this.#input()?.value ?? "") !== "") this.#pass({ silent: true })
    else this.#seat({ silent: true })

    this.#syncClear()
  }

  /**
   * Reconciles once a morph has passed, and keeps the highlight's place.
   * The count is said again only where it is another.
   *
   * @param {Element|null} item - the option highlighted before the morph
   */
  #settle(item) {
    if (this.#list()) this.#wireList(this.#list())
    this.#reconcile()
    this.#recount()
    if (!item || !this.#navigableItems().includes(item)) return

    for (const other of this.#items()) if (other !== item) other.removeAttribute("data-highlighted")
    this.#highlight(item, { silent: true, scroll: false, force: true })
  }

  // The list's children changed. A highlight that survived needs nothing;
  // one swept away by the refill is re-seated by a pass while a search is
  // live in a focused input over an open list (upstream's discard rules),
  // and otherwise its dangling activedescendant is dropped. Where a pass
  // would seat nothing for this query (autoHighlight "never", or "typing"
  // over an empty one) no highlighted option is the ordinary state, not a
  // sweep: no pass runs, or every change inside the list would run one.
  #onListMutated = () => {
    if (this.#highlighted()) return

    const input = this.#input()
    const list = this.#list()

    if (!input || !list) return

    const query = input.value ?? ""
    const live = query !== "" && this.#seats(query) && document.activeElement === input && !list.closest("[hidden]")

    if (live) this.#pass()
    else input.removeAttribute("aria-activedescendant")
  }

  #onListClick = (event) => {
    const item = this.#delegatedItem(event)

    if (item && !this.#isDisabled(item)) this.#activate(item)
  }

  #onListPointermove = (event) => {
    const item = this.#delegatedItem(event)

    if (item && !this.#isDisabled(item) && !this.#isHidden(item)) this.#highlight(item, { scroll: false })
  }

  #delegatedItem(event) {
    if (!(event.target instanceof Element)) return null
    // In-scope items are the Stimulus actions' job - delegation exists
    // only for items the portal moved OUT of this controller's subtree.
    if (this.element.contains(event.target)) return null

    return event.target.closest(ITEM_SELECTOR)
  }

  // --- the filter pass (input action) ---

  /**
   * The input's input action: runs the filter pass (debounced when
   * configured).
   */
  filterInput() {
    this.#syncClear()

    if (this.debounceValue <= 0) {
      this.#pass()
      return
    }

    if (this.#passTimer !== null) window.clearTimeout(this.#passTimer)

    this.#passTimer = window.setTimeout(() => {
      this.#passTimer = null
      this.#pass()
    }, this.debounceValue)
  }

  // --- the activedescendant keyboard map (input action) ---

  /**
   * The input's keydown action: ArrowUp/Down move the highlight
   * (Meta/Ctrl jumps first/last), Enter activates it.
   * Home/End/ArrowLeft/ArrowRight fall through to the input (CARET
   * movement - APG-correct for an editable field; a Home/End list-jump
   * is deliberately not offered). Space TYPES a space, never
   * activates (a text field - the family delta vs Select/menus). Esc/Tab
   * are NOT handled - the hosting layer owns them (Dialog dismiss /
   * Combobox close / natural tab-out).
   *
   * @param {KeyboardEvent} event
   */
  keydown(event) {
    switch (event.key) {
      case "ArrowDown":
      case "ArrowUp": {
        event.preventDefault() // the caret never moves on vertical arrows

        const items = this.#navigableItems()

        if (items.length === 0) return

        const down = event.key === "ArrowDown"

        if (event.metaKey || event.ctrlKey) {
          // Meta/Ctrl+ArrowDown/Up jump last / first.
          this.#highlight(items[down ? items.length - 1 : 0])
          return
        }

        const index = items.indexOf(this.#highlighted())
        let next

        if (index === -1) {
          next = down ? 0 : items.length - 1
        } else {
          next = index + (down ? 1 : -1)

          if (this.loopValue) next = (next + items.length) % items.length
          else next = Math.min(items.length - 1, Math.max(0, next))
        }

        this.#highlight(items[next])
        return
      }
      case "Enter": {
        event.preventDefault() // never submit a form through the palette input

        const item = this.#highlighted()

        if (item && !this.#isDisabled(item) && !this.#isHidden(item)) this.#activate(item)

        return
      }
      default:
        // Everything else - printable keys, Space, Backspace, Home/End,
        // Left/Right, Esc, Tab - belongs to the input or the host.
    }
  }

  // --- activation (item click action) ---

  /**
   * Each in-scope item's click action: dispatches the cancelable select
   * event - and nothing further (the engine-purity contract).
   *
   * @param {MouseEvent} event
   */
  activate(event) {
    const origin = event.currentTarget instanceof Element ? event.currentTarget : event.target
    const item = origin instanceof Element ? origin.closest(ITEM_SELECTOR) : null

    if (!item || this.#isDisabled(item)) return

    this.#activate(item)
  }

  // --- pointer highlight (item pointermove action) ---

  /**
   * Each in-scope item's pointermove action: hovering highlights (no
   * scroll chasing); pointerleave does NOT clear - the keyboard position
   * survives mouse exit (contractual).
   *
   * @param {PointerEvent} event
   */
  pointerHighlight(event) {
    const origin = event.currentTarget instanceof Element ? event.currentTarget : event.target
    const item = origin instanceof Element ? origin.closest(ITEM_SELECTOR) : null

    if (!item || this.#isDisabled(item) || this.#isHidden(item)) return

    this.#highlight(item, { scroll: false })
  }

  // --- the composition surface (engine-generic; Combobox calls these) ---

  /**
   * The composition surface (Combobox calls it): moves the highlight to a
   * given option (visible + enabled required).
   *
   * @param {Element} item
   * @param {Object} [options]
   * @param {boolean} [options.scroll=true] - scroll the option into view
   */
  highlightItem(item, { scroll = true } = {}) {
    if (!item || this.#isDisabled(item) || this.#isHidden(item)) return

    this.#highlight(item, { scroll })
  }

  /**
   * Clears the query and silently re-derives visibility + highlight (the
   * clean-reopen reset an overlay host runs on close).
   */
  reset() {
    const input = this.#input()

    if (!input) return

    input.value = ""
    this.#syncClear()
    this.#pass({ silent: true })
  }

  // --- the clear button (show_clear:) ---

  /**
   * The clear button's pointerdown action: keeps focus in the input (on
   * a phone, the keyboard stays up); the click that follows clears.
   *
   * @param {PointerEvent} event
   */
  holdFocus(event) {
    event.preventDefault()
    this.#input()?.focus()
  }

  /**
   * The clear button's click action: empties the input with a real input
   * event, so the filter pass and any live-search listener run as they do
   * for typing, and puts focus back in it. A no-op while the input is
   * disabled.
   *
   * @param {MouseEvent} event
   */
  clear(event) {
    event.preventDefault()

    const input = this.#input()

    if (!input || input.disabled) return

    if (input.value !== "") {
      input.value = ""
      input.dispatchEvent(new Event("input", { bubbles: true }))
    }

    this.#syncClear()
    input.focus()
  }

  /**
   * Shows the clear button while the input holds text and hides it while
   * the input is empty; a palette without one is left alone.
   */
  #syncClear() {
    const clear = this.element.querySelector(CLEAR_SELECTOR)

    if (clear) clear.hidden = (this.#input()?.value ?? "") === ""
  }

  // --- the pass ---

  // Synchronous, on every input event (and silently on connect/reset):
  // 1. score every collection item; client mode hides score-0 (unless
  //    data-always-render) via hidden + data-hidden - NEVER reorders.
  // 2. groups hide when ALL their items hide; separators hide whenever
  //    the query is non-empty. Skipped in filter:false.
  // 3. re-seat the highlight: highest score among visible ∩ enabled,
  //    first-in-DOM tiebreak; zero visible clears both twin-writes and
  //    unhides the empty part. The autoHighlight value decides whether
  //    the best match is seated at all (#reseat).
  // 4. dispatch poetry:command:filter {query, visible}; debounce the
  //    status live-region count.
  #pass({ silent = false } = {}) {
    const input = this.#input()
    const list = this.#list()

    if (!input || !list) return

    const query = input.value ?? ""
    const items = this.#items(list)
    const scores = new Map()

    for (const item of items) {
      const score = scoreItem(item, query)

      scores.set(item, score)

      if (this.filterValue) {
        const hide = score === 0 && !item.hasAttribute("data-always-render")

        item.toggleAttribute("hidden", hide)
        item.toggleAttribute("data-hidden", hide)
      }
    }

    if (this.filterValue) {
      for (const group of list.querySelectorAll(GROUP_SELECTOR)) {
        const members = this.#items(group)
        const hide = !group.hasAttribute("data-always-render") &&
          members.every((item) => item.hasAttribute("data-hidden"))

        group.toggleAttribute("hidden", hide)
      }

      for (const separator of list.querySelectorAll(SEPARATOR_SELECTOR)) {
        separator.toggleAttribute("hidden", query !== "")
      }
    }

    const visibleItems = items.filter((item) => !this.#isHidden(item))
    const visible = visibleItems.length
    // List-scoped first: in Combobox's multiple mode this engine rides the
    // ROOT while portal-on-open moves the popup (list + empty + status) to
    // body - element scoping goes blind there; the list resolves by the
    // input's aria-controls id, and the parts around it hang off it.
    const empty = list.querySelector(EMPTY_SELECTOR) ?? this.element.querySelector(EMPTY_SELECTOR)

    if (empty) empty.hidden = visible !== 0
    // The list says so too, so a theme can restyle it (the source drops
    // the list padding when only the empty message shows).
    list.toggleAttribute("data-empty", visible === 0)

    // Re-seat: highest score among visible ∩ enabled, first-in-DOM
    // tiebreak (strictly-greater replacement preserves DOM order as the
    // within-band authority).
    let best = null
    let bestScore = -1

    for (const item of visibleItems) {
      if (this.#isDisabled(item)) continue

      const score = scores.get(item) ?? 0

      if (score > bestScore) {
        best = item
        bestScore = score
      }
    }

    this.#reseat(best, query, silent)

    if (silent) return

    this.dispatch("filter", { prefix: EVENT_PREFIX, detail: { query, visible } })
    this.#announce(visible)
  }

  // Initial seat (empty query): a server-rendered data-highlighted item
  // wins (the value: option), else the first visible enabled item where
  // autoHighlight seats one at rest; the activedescendant twin is written
  // either way.
  #seat({ silent = false } = {}) {
    const seeded = this.#highlighted()

    if (seeded && !this.#isDisabled(seeded) && !this.#isHidden(seeded)) {
      this.#highlight(seeded, { silent, force: true })
      return
    }

    this.#reseat(this.#navigableItems()[0] ?? null, "", silent)
  }

  /**
   * Whether a pass over this query may put the highlight on an option by
   * itself: under "typing" only while the query holds text (spaces alone
   * are no text, as for the scorer), under "never" not at all, and
   * otherwise always.
   *
   * @param {string} query - the input's text as typed
   * @returns {boolean}
   */
  #seats(query) {
    const mode = this.autoHighlightValue

    if (mode === "never") return false
    if (mode === "typing") return normalize(query) !== ""

    return true
  }

  /**
   * Where the highlight rests after a pass or the initial seat. Where the
   * autoHighlight value seats one for this query it is the candidate, and
   * no candidate clears both twin-writes. Under "typing" an empty query
   * clears them too. Under "never" nothing is moved or cleared: the mark
   * stays where an arrow, the pointer or the caller put it, a pass that
   * keeps or clears dispatches no highlight event, and only the input is
   * kept true to what shows.
   *
   * @param {Element|null} best - the option a pass would seat
   * @param {string} query - the input's text as typed
   * @param {boolean} silent - seat without a highlight event
   */
  #reseat(best, query, silent) {
    if (this.autoHighlightValue === "never") {
      this.#followMark()
      return
    }

    if (best && this.#seats(query)) this.#highlight(best, { silent })
    else this.#clearHighlight()
  }

  /**
   * Makes the input name the highlighted option only while that option
   * is shown and enabled. An option the filter hid keeps its
   * data-highlighted, so its highlight is back the moment the query lets
   * it show again; until then the input names no option, and Enter and
   * the arrows find none highlighted.
   */
  #followMark() {
    const input = this.#input()
    const marked = this.#highlighted()

    if (!input) return

    if (marked && !this.#isHidden(marked) && !this.#isDisabled(marked)) {
      input.setAttribute("aria-activedescendant", marked.id)
    } else {
      input.removeAttribute("aria-activedescendant")
    }
  }

  // --- highlight (the twin-write: data-highlighted + activedescendant) ---

  #highlight(item, { silent = false, scroll = true, force = false } = {}) {
    const previous = this.#highlighted()

    if (previous === item && !force) return

    previous?.removeAttribute("data-highlighted")
    item.setAttribute("data-highlighted", "")
    this.#input()?.setAttribute("aria-activedescendant", item.id)
    if (scroll) item.scrollIntoView?.({ block: "nearest" })

    if (silent || previous === item) return

    this.dispatch("highlight", {
      prefix: EVENT_PREFIX,
      target: item,
      detail: { item, value: item.dataset.value ?? "" }
    })
  }

  #clearHighlight() {
    this.#highlighted()?.removeAttribute("data-highlighted")
    this.#input()?.removeAttribute("aria-activedescendant")
  }

  // --- activation ---

  // Cancelable select; NOT canceled -> Command does NOTHING FURTHER (no
  // navigation, no close, no value write) - a palette engine, not an actor.
  #activate(item) {
    this.dispatch("select", {
      prefix: EVENT_PREFIX,
      target: item,
      cancelable: true,
      detail: { item, value: item.dataset.value ?? "", label: this.#labelOf(item) }
    })
  }

  #labelOf(item) {
    return (item.querySelector(ITEM_TEXT_SELECTOR)?.textContent ?? item.textContent ?? "").trim()
  }

  // --- the status live region ---

  /**
   * Debounced result counts into the component-rendered polite region.
   *
   * @param {number} visible - how many options show
   */
  #announce(visible) {
    const status = this.#status()

    if (!status) return

    if (this.#statusTimer !== null) window.clearTimeout(this.#statusTimer)

    this.#statusTimer = window.setTimeout(() => {
      this.#statusTimer = null
      status.textContent = this.#countIn(status, visible)
    }, STATUS_DEBOUNCE)
  }

  /**
   * The count's live region. Element scope first (the bare palette), then
   * beside the resolved list - Combobox multiple portals the popup
   * (status included) out of this engine's root subtree.
   *
   * @returns {Element|null}
   */
  #status() {
    return this.element.querySelector(STATUS_SELECTOR) ??
      this.#list()?.parentElement?.querySelector(STATUS_SELECTOR) ?? null
  }

  /**
   * A count in the region's words: the localized templates ride data
   * attributes on it (data-zero / data-one / data-other with a %{count}
   * placeholder) so the engine stays i18n-free.
   *
   * @param {Element} status - the region
   * @param {number} visible
   * @returns {string}
   */
  #countIn(status, visible) {
    const template = (visible === 0 && status.dataset.zero) ||
      (visible === 1 && status.dataset.one) ||
      status.dataset.other || "%{count} results"

    return template.replace("%{count}", String(visible))
  }

  /**
   * Leaves the count standing through a morph. The server renders the
   * region empty; taken away and written back, the same count would be
   * read out again, so the server's region is given it before the morph
   * compares the two.
   *
   * @param {CustomEvent} event - turbo:before-morph-element
   */
  #morphReaches({ target, detail }) {
    const served = detail?.newElement

    if (!served || !target.matches(STATUS_SELECTOR) || target !== this.#status()) return
    if (served.textContent.trim() === "") served.textContent = target.textContent
  }

  /** Once a morph has passed: a count that was said, or is about to be, is of what shows now. */
  #recount() {
    const status = this.#status()
    const visible = this.#items().filter((item) => !this.#isHidden(item)).length

    if (!status) return
    if (this.#statusTimer !== null) this.#announce(visible)
    else if (status.textContent !== "" && status.textContent !== this.#countIn(status, visible)) {
      status.textContent = this.#countIn(status, visible)
    }
  }

  // --- structural resolution (data-slots, portal/stream-safe) ---

  #input() {
    return this.element.querySelector(INPUT_SELECTOR)
  }

  #list() {
    const id = this.#input()?.getAttribute("aria-controls")

    return (id && document.getElementById(id)) || this.element.querySelector(LIST_SELECTOR)
  }

  #items(root = this.#list()) {
    return root ? collectionItems(root, ITEM_SELECTOR) : []
  }

  #navigableItems() {
    return this.#items().filter((item) => !this.#isHidden(item) && !this.#isDisabled(item))
  }

  #highlighted() {
    return this.#list()?.querySelector("[data-highlighted]") ?? null
  }

  #isDisabled(item) {
    return item.hasAttribute("data-disabled") || item.getAttribute("aria-disabled") === "true"
  }

  // An item is hidden when itself or any ancestor UP TO THE LIST (its
  // group, a server-hidden frame) carries the hidden attribute. The walk
  // stops at the list ON PURPOSE: the close-time reset() runs after the
  // host hid the whole popup, and counting that ancestor made every item
  // "hidden" - zero visible - so the pass UNHID the empty part and every
  // reopen flashed "No results found." until the first keystroke.
  #isHidden(item) {
    const list = this.#list()

    for (let node = item; node && node !== list; node = node.parentElement) {
      if (node.hidden) return true
    }

    return false
  }
}
