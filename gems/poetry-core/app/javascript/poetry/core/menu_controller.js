import { Controller } from "@hotwired/stimulus"
import { collectionItems } from "@poetry/controllers/helpers/collection"
import { directionOf } from "@poetry/controllers/helpers/direction"
import { useTimeout } from "@poetry/controllers/behaviors/interval"
import { useListen } from "@poetry/controllers/behaviors/listen"
import { useOverlay } from "@poetry/controllers/behaviors/overlay"
import { useTypeahead } from "@poetry/controllers/behaviors/typeahead"
import { resolvePortalContainer } from "@poetry/controllers/helpers/portal"
import { teardown } from "@poetry/controllers/helpers/scope"
import { setState } from "@poetry/controllers/helpers/state"

const menuSlot = (suffix) => `[data-slot$="menu-${suffix}"], [data-slot$="menubar-${suffix}"]`
const MENU_SELECTOR = '[role="menu"]'
const TRIGGER_SELECTOR = menuSlot("trigger")
const SUB_SELECTOR = menuSlot("sub")
const SUB_TRIGGER_SELECTOR = menuSlot("sub-trigger")
const SUB_CONTENT_SELECTOR = menuSlot("sub-content")
const CHECKBOX_ITEM_SELECTOR = menuSlot("checkbox-item")
const RADIO_ITEM_SELECTOR = menuSlot("radio-item")
const RADIO_GROUP_SELECTOR = menuSlot("radio-group")
const ITEM_SELECTOR = [
  menuSlot("item"),
  CHECKBOX_ITEM_SELECTOR,
  RADIO_ITEM_SELECTOR,
  SUB_TRIGGER_SELECTOR
].join(", ")

// The family event namespace (poetry:menu:open|closed|select|change|edge-navigate).
const EVENT_PREFIX = "poetry:menu"

const ROVING = "poetry--core--roving-focus"
const ROVING_ACTION = `keydown->${ROVING}#keydown`
const CONTENT_LAYER_CONTROLLERS = ["poetry--core--focus-scope", "poetry--core--dismissable", ROVING]
const SUB_LAYER_CONTROLLERS = ["poetry--core--dismissable", ROVING]
const POPPER_STRATEGY = "data-poetry--core--popper-strategy-value"

// Hover intent (the contract's spec): open after 100ms of rest on a
// sub-trigger; close 300ms after the pointer leaves the sub pair - entering
// the sub-content (or the trigger again) within the window cancels it, which
// is the simple-closeDelay answer to the grace-area open question.
const SUB_OPEN_DELAY = 100
const SUB_CLOSE_DELAY = 300

/**
 * The menus-family controller (the DropdownMenu contract's ANCHOR - ONE
 * menu engine behind DropdownMenu / ContextMenu / Menubar).
 * This owns ONLY what is menu-specific: open/close with the data-open-reason
 * initial-focus contract, item activation (the cancelable poetry:menu:select),
 * checkbox/radio state (poetry:menu:change), the APG typeahead buffer,
 * submenu open/close with hover intent + sibling exclusivity, and the
 * cancelable poetry:menu:edge-navigate seam a Menubar coordinator consumes.
 * Everything else is composed BY REFERENCE: focus-scope (trap + focus return
 * to the trigger), dismissable (topmost-only Esc + outside press, arriving
 * here as its "dismiss" event), roving-focus (arrows/Home/End per menu
 * level), popper (positioning - markup-owned, untouched here), presence
 * (data-open/data-closed flip -> animationend -> hidden).
 *
 * STRUCTURAL RESOLUTION, no targets: the content is found via the trigger's
 * aria-controls id (portal-safe - a Stimulus target cannot cross a portal
 * move), items via the collection helper over the family's data-slot suffix
 * selectors ([data-slot$=menu-item] etc., so dropdown-menu-*, context-menu-*
 * and menubar-* anatomies all resolve), subs via their own aria-controls
 * pairs. Content-level listeners are wired programmatically in connect for
 * the same portal-safety reason.
 *
 * The layer stack is ACTIVATED on open: the focus-scope / dismissable /
 * roving-focus identifiers are appended to the content's data-controller (a
 * statically-connected trap or dismiss layer on a hidden menu would steal
 * focus at page load and swallow topmost-Esc). Close reverses: presence exit
 * -> hidden -> tokens removed -> focus-scope's disconnect restores focus to
 * the trigger. Each open sub level adds its own dismissable layer (the
 * close-one-level-at-a-time Esc chain for free) + its own roving group; subs
 * join the ROOT focus scope (no nested traps, contractual).
 * Both family spellings resolve: dropdown-menu-* / context-menu-* share the
 * "menu-" suffix; menubar-* is its own word (menubar-item does NOT end with
 * "menu-item"), so every part selector carries the pair.
 */
export default class MenuController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = [
    "poetry:menu:change", "poetry:menu:closed", "poetry:menu:edge-navigate",
    "poetry:menu:open", "poetry:menu:select"
  ]

  static values = {
    // Whether the menu is open.
    open: { type: Boolean, default: false },
    // Whether the open menu traps focus and blocks outside pointer events.
    modal: { type: Boolean, default: true },
    // Whether arrow keys wrap from the last item to the first, and back.
    loop: { type: Boolean, default: false },
    // How long, in milliseconds, typed characters accumulate into one typeahead
    // search.
    typeaheadTimeout: { type: Number, default: 1000 },
    // Whether choosing an item closes the menu.
    closeOnSelect: { type: Boolean, default: true }
  }

  #overlay = null
  #subListeners = new Map()
  #presence = null
  #portal = null
  #layers = null
  #claimed = new WeakSet() // events already handled once (data-action + delegation both firing)
  #typeahead = null
  #subOpenTimers = new Map()
  #subCloseTimers = new Map()
  #portaledSubs = new Set()
  #lastPress = null // the pointerType of the last press inside a level, read by the next click

  /**
   * Wires the content listeners (portal-safe) and reconciles: server-open
   * content adopts the layer stack and re-portals one frame late.
   */
  connect() {
    this.#overlay = useOverlay(this, {
      content: () => this.#content(),
      trigger: () => this.#trigger(),
      layers: CONTENT_LAYER_CONTROLLERS,
      eventPrefix: EVENT_PREFIX,
      modal: () => this.modalValue,
      reasons: true,
      expandedWhenPresent: true,
      vetoMountAutoFocus: true,
      strategy: (content, strategy) => this.#setStrategy(content, strategy),
      activateLayers: (content) => this.#activateLayers(content),
      onOpen: (content, { seed, focus }) => { if (focus) this.#applyInitialFocus(content, seed) },
      beforeHide: (content) => this.#settle(content),
      onDismiss: (event) => this.#followOutsidePress(event),
      onDismissElsewhere: (target, escaped) => this.#dismissSub(target, escaped),
      // A press on an open sub's own trigger is its toggle, not an outside
      // press: without the veto pointerdown closes the sub and the click
      // reopens it.
      levelTrigger: (node) => (node.matches(SUB_CONTENT_SELECTOR) ? this.#subTriggerFor(node) : null)
    })
    // The sub levels ride the machine's behaviors, so teardown restores
    // them newest first: subs before the root.
    this.#presence = this.#overlay.presence
    this.#portal = this.#overlay.portal
    this.#layers = this.#overlay.layers
    this.#typeahead = useTypeahead(this)

    const content = this.#content()

    if (content) this.#wireContent(content)

    this.#overlay.connect({ focus: false })
  }

  /**
   * Clears the sub hover-intent timers and tears the scope down: the
   * listeners, the pending exits, the typeahead timer, the layer tokens
   * and portaled content (subs first, then the root, each restored home
   * or dropped when the home is gone - never stranded).
   */
  disconnect() {
    this.#overlay?.disconnect()

    for (const subContent of this.#portaledSubs) subContent.style.pointerEvents = ""

    this.#portaledSubs.clear()
    this.#subListeners.clear()

    for (const timer of this.#subOpenTimers.values()) window.clearTimeout(timer)
    for (const timer of this.#subCloseTimers.values()) window.clearTimeout(timer)

    this.#subOpenTimers.clear()
    this.#subCloseTimers.clear()
    teardown(this)
  }

  /**
   * Stimulus value callback - controllable state: a host (outlet / Turbo
   * Stream / URL param) may own the open value; flipping the attribute
   * drives the same machine.
   *
   * @param {boolean} value
   */
  openValueChanged(value) {
    if (!this.#overlay?.connected()) return

    if (value && !this.#isOpen()) this.#show("trigger-press")
    else if (!value && this.#isOpen()) this.#hide("none")
  }

  // --- trigger actions ---

  /** The trigger's click action: open <-> close. */
  toggle() {
    if (this.#isOpen()) this.#hide("trigger-press")
    else this.#show("trigger-press")
  }

  /**
   * The trigger's keydown action: Enter / Space / ArrowDown open + focus
   * the FIRST enabled item; ArrowUp opens + focuses the LAST (the APG
   * menu-button map). preventDefault also suppresses the button's
   * synthetic click, so toggle cannot double-fire.
   *
   * @param {KeyboardEvent} event
   */
  triggerKeydown(event) {
    if (this.#isOpen()) return

    if (event.key === "Enter" || event.key === " " || event.key === "ArrowDown") {
      event.preventDefault()
      this.#show("list-navigation", { seed: "first" })
    } else if (event.key === "ArrowUp") {
      event.preventDefault()
      this.#show("list-navigation", { seed: "last" })
    }
  }

  // --- programmatic API (the family surface Menubar's coordinator calls) ---

  /**
   * Programmatically opens (the family surface Menubar's coordinator
   * calls).
   *
   * @param {string | Event} [reason="trigger-press"] - a family reason
   *   string; an Event (data-action use) reads as trigger-press
   * @param {Object} [options]
   * @param {boolean} [options.focus=true] - false is the coordinator's
   *   pointer-toggle contract (a menubar pointer-open leaves focus on the
   *   trigger; keyboard-open focuses an item)
   * @param {"first" | "last" | null} [options.seed=null] - the
   *   initial-focus seed
   */
  open(reason = "trigger-press", { focus = true, seed = null } = {}) {
    if (reason instanceof Event) this.#show("trigger-press")
    else this.#show(reason, { focus, seed })
  }

  /**
   * Programmatically closes.
   *
   * @param {string | Event} [reason="none"]
   * @param {Object} [options]
   * @param {boolean} [options.restoreFocus=true] - false is the
   *   hover-slide/edge-navigate contract (the outgoing menu must not yank
   *   focus back mid-swap)
   */
  close(reason = "none", { restoreFocus = true } = {}) {
    if (reason instanceof Event) this.#hide("none")
    else this.#hide(reason, { restoreFocus })
  }

  // --- item activation ---

  /**
   * Item activation - click/Enter/Space unified. Kept as a public action
   * for markup-declared data-action; the delegated content listener
   * claims the event first, so both paths never double-activate.
   *
   * @param {Event} event
   */
  activate(event) {
    if (this.#claim(event)) return

    const origin = event.currentTarget instanceof Element ? event.currentTarget : event.target
    const item = origin instanceof Element ? origin.closest(ITEM_SELECTOR) : null

    if (!item || this.#isDisabled(item)) return

    if (item.matches(SUB_TRIGGER_SELECTOR)) this.#pressSubTrigger(item)
    else this.#activate(item)
  }

  // --- content keydown (Enter/Space, submenu arrows, edges, Tab, typeahead) ---

  /**
   * The content's keydown route (also wired programmatically): Tab closes
   * and lets focus move on, Enter/Space activate (Space defers to a live
   * typeahead; native link/submit items act through the element itself),
   * the direction-aware horizontal pair opens/closes submenus or fires
   * the Menubar edge seam, and printable keys run typeahead per level.
   *
   * @param {KeyboardEvent} event
   */
  keydown(event) {
    if (this.#claim(event)) return
    if (!this.#isOpen()) return

    const content = this.#content()

    if (!content) return

    const target = event.target instanceof Element ? event.target : content
    const menu = target.closest(MENU_SELECTOR) ?? content
    const item = target.closest(ITEM_SELECTOR)

    switch (event.key) {
      case "Tab":
        // Menus are at most ONE Tab stop: close and let focus move on
        // naturally. The still-attached focus trap must not see this Tab.
        event.stopImmediatePropagation()
        this.#hide("none", { restoreFocus: false })
        return
      case "Enter":
      case " ":
        if (event.key === " " && this.#typeahead.pending()) break // space extends a live search

        event.preventDefault()

        if (!item || this.#isDisabled(item)) return
        if (item.matches(SUB_TRIGGER_SELECTOR)) this.#showSub(item, { focusFirst: true })
        else if (this.#isNativeItem(item)) item.click() // link/submit items act through the element itself; the synthetic click also closes the menu
        else this.#activate(item)

        return
      case "ArrowRight":
      case "ArrowLeft":
        this.#horizontalKeydown(event, { content, menu, item })
        return
      default:
        break
    }

    if (event.key.length === 1 && !event.ctrlKey && !event.altKey && !event.metaKey) {
      event.preventDefault()
      this.#search(event.key, menu)
    }
  }

  // --- submenu actions (pointer + markup-declared) ---

  /**
   * Each sub-trigger's pointerenter action: hover intent toward opening
   * its sub level.
   *
   * @param {PointerEvent} event
   */
  subEnter(event) {
    if (event.pointerType === "touch") return // a tap toggles; touch has no hover

    const subTrigger = this.#subTriggerFrom(event)

    if (subTrigger) this.#subPointerEnter(subTrigger)
  }

  /**
   * Each sub-trigger's pointerleave action: hover intent toward closing
   * (entering the sub pair within the grace cancels it).
   *
   * @param {PointerEvent} event
   */
  subLeave(event) {
    if (event.pointerType === "touch") return // a lifted finger leaves; it did not hover away

    const subTrigger = this.#subTriggerFrom(event)
    const related = event.relatedTarget instanceof Element ? event.relatedTarget : null

    if (subTrigger) this.#subPointerLeave(subTrigger, related)
  }

  /**
   * The sub-trigger's click action: opens its sub level (the delegated
   * click claims first).
   *
   * @param {MouseEvent} event
   */
  openSub(event) {
    if (this.#claim(event)) return

    const subTrigger = this.#subTriggerFrom(event)

    if (subTrigger && !this.#isDisabled(subTrigger)) this.#showSub(subTrigger, { focusFirst: false })
  }

  /**
   * Closes a sub-trigger's whole subtree (markup-declared affordances).
   *
   * @param {Event} event
   */
  closeSub(event) {
    const subTrigger = this.#subTriggerFrom(event)

    if (subTrigger) this.#closeSubTree(subTrigger, { focusTrigger: false })
  }

  // --- open / close ---

  #show(reason, { focus = true, seed = null } = {}) {
    this.#overlay.show(reason, { seed, focus })
  }

  #hide(reason, { restoreFocus = true } = {}) {
    this.#overlay.hide(reason, { restoreFocus })
  }

  // Before a hide: every open sub level closes and the typeahead resets.
  #settle(content) {
    for (const subTrigger of this.#openSubTriggersIn(content)) {
      this.#closeSubTree(subTrigger, { focusTrigger: false })
    }

    this.#typeahead.reset()
  }

  // A dismiss from inside a sub level closes that level alone (Esc
  // returns focus to its trigger; an outside press does not).
  #dismissSub(target, escaped) {
    const subContent = target.closest(SUB_CONTENT_SELECTOR)
    const subTrigger = subContent && this.#subTriggerFor(subContent)

    if (subTrigger) this.#closeSubTree(subTrigger, { focusTrigger: escaped })
  }

  /**
   * A press outside closes the menu (the machine does that) and then
   * lands on the page: on a control, which takes focus and keeps it, or
   * on nothing focusable, where the browser leaves focus on the page
   * body. So it takes focus from the trigger a moment after a modal
   * menu's close returned it there (under the scrim every press lands on
   * nothing), and a menu that is not modal, whose close returns nothing,
   * drops the focus it held as it hides. The press is followed to its
   * end, and focus then found on nothing is given to the trigger: after
   * the release and never before, since focus moved while the button is
   * down ends a selection the press began. A finger's press moves focus
   * only once it has lifted, just ahead of its click, so the click is
   * waited for too. A new press ends the watch.
   *
   * @param {CustomEvent} event - a dismiss from the layer on the menu or on one of its sub levels
   */
  #followOutsidePress(event) {
    if (event.target !== this.#content() || event.detail?.originalEvent?.type !== "pointerdown") return

    const settle = () => useTimeout(this, () => this.#returnLostFocus(), 0)
    const stop = () => {
      for (const unlisten of watch) unlisten()
    }
    const last = () => {
      stop()
      settle()
    }
    const watch = [
      useListen(this, window, "pointerup", settle, { capture: true }),
      useListen(this, window, "pointercancel", last, { capture: true }),
      useListen(this, window, "click", last, { capture: true }),
      useListen(this, window, "pointerdown", stop, { capture: true })
    ]
  }

  /**
   * Focus on nothing, or still in the menu that closed, goes to the
   * trigger. A menu the same press opened again (a second right-click on
   * a context menu's surface) keeps the focus it took.
   */
  #returnLostFocus() {
    if (this.#isOpen()) return

    const active = document.activeElement

    if (active && active !== document.body && !this.#content()?.contains(active)) return

    this.#trigger()?.focus({ preventScroll: true })
  }

  #setStrategy(content, strategy) {
    this.element.setAttribute(POPPER_STRATEGY, strategy)

    for (const sub of content.querySelectorAll(SUB_SELECTOR)) {
      sub.setAttribute(POPPER_STRATEGY, strategy)
    }
  }

  // Initial focus per the family data-open-reason contract: trigger-press ->
  // the content itself (roving arms on the first arrow);
  // list-navigation seeds via data-open-seed: "first" / "last" -> first /
  // last enabled item. A menu with no enabled item takes focus itself:
  // left on the trigger, the keys that follow would never reach the menu.
  #applyInitialFocus(content, seed) {
    if (seed === "first") this.#focusLevel(content, this.#enabledItems(content)[0])
    else if (seed === "last") this.#focusLevel(content, this.#enabledItems(content).at(-1))
    else content.focus()
  }

  /**
   * Focus into a level: on the item, or on the level itself when it has
   * none to give.
   *
   * @param {Element} menu - the level, a menu or a submenu
   * @param {Element | undefined} item - the item to focus, when there is one
   */
  #focusLevel(menu, item) {
    (item ?? menu).focus()
  }

  // --- activation ---

  #activate(item) {
    const kind = item.matches(CHECKBOX_ITEM_SELECTOR)
      ? "checkbox"
      : item.matches(RADIO_ITEM_SELECTOR) ? "radio" : "item"
    const value = item.dataset.value ?? null

    // Checkbox/radio state commits BEFORE the select event, so a canceled
    // close still keeps the new state (the contract's activation semantics).
    if (kind === "checkbox") {
      const checked = item.getAttribute("aria-checked") !== "true"

      this.#writeChecked(item, checked)
      this.dispatch("change", {
        prefix: EVENT_PREFIX, target: item, detail: { kind, value, checked, group_value: null }
      })
    } else if (kind === "radio") {
      const group = item.closest(RADIO_GROUP_SELECTOR)
      const radios = group ? Array.from(group.querySelectorAll(RADIO_ITEM_SELECTOR)) : [item]

      for (const radio of radios) this.#writeChecked(radio, radio === item)

      group?.setAttribute("data-value", value ?? "")
      this.dispatch("change", {
        prefix: EVENT_PREFIX, target: item, detail: { kind, value, checked: true, group_value: value }
      })
    }

    // The cancelable select (veto by preventDefault):
    // a canceled select keeps the menu open.
    const select = this.dispatch("select", {
      prefix: EVENT_PREFIX,
      target: item,
      cancelable: true,
      detail: { item, value, variant: item.dataset.variant ?? "default", kind }
    })

    if (select.defaultPrevented) return
    if (!this.#closeOnSelectFor(item)) return

    this.#hide("item-press")
  }

  // A NATIVE item is an anchor (link) or a button (form submit) wearing
  // role=menuitem: click and Enter/Space act through the element itself - the
  // browser navigates / submits (Turbo-intercepted), never a JS-only activate.
  // Keyboard routes through a synthetic item.click() so the same path fires -
  // no recursion, since activate() never calls click().
  #isNativeItem(item) {
    return item.matches("a[href], button")
  }

  // aria-checked and data-checked/data-unchecked are written TOGETHER, never separately.
  #writeChecked(item, checked) {
    item.setAttribute("aria-checked", String(checked))
    setState(item, checked ? "checked" : "unchecked")
  }

  // Per-item close_on_select overrides the menu-level default (checkbox /
  // radio preference toggles commonly declare data-close-on-select="false").
  #closeOnSelectFor(item) {
    const override = item.dataset.closeOnSelect

    if (override !== undefined) return override !== "false"

    return this.closeOnSelectValue
  }

  // --- horizontal arrows: submenus + the Menubar edge seam ---

  #horizontalKeydown(event, { content, menu, item }) {
    const rtl = directionOf(menu) === "rtl"
    const openKey = rtl ? "ArrowLeft" : "ArrowRight"

    if (event.key === openKey) {
      if (item?.matches(SUB_TRIGGER_SELECTOR) && !this.#isDisabled(item)) {
        event.preventDefault()
        this.#showSub(item, { focusFirst: true })
        return
      }

      // No submenu meaning at the ROOT level only -> the Menubar seam.
      if (menu === content) this.#edgeNavigate(event)
      return
    }

    // The close arrow: inside a sub it closes one level back to its
    // sub-trigger; at the root there is nothing to close -> the edge seam.
    // NEVER fired from inside a sub (ArrowLeft there means close-sub).
    if (menu !== content) {
      event.preventDefault()

      const subTrigger = this.#subTriggerFor(menu)

      if (subTrigger) this.#closeSubTree(subTrigger, { focusTrigger: true })
    } else {
      this.#edgeNavigate(event)
    }
  }

  // Cancelable, bubbling, from the ROOT content only. direction is the
  // PHYSICAL key; the consumer (the Menubar coordinator) applies RTL
  // mapping. Unconsumed (standalone DropdownMenu) -> no-op.
  #edgeNavigate(event) {
    const direction = event.key === "ArrowRight" ? "right" : "left"
    const dispatched = this.dispatch("edge-navigate", {
      prefix: EVENT_PREFIX,
      target: this.#content(),
      cancelable: true,
      detail: { direction }
    })

    if (dispatched.defaultPrevented) event.preventDefault()
  }

  // --- typeahead (APG: 1s buffer, wrap, same-letter cycling, per level) ---
  // The algorithm lives in helpers/typeahead.js (shared with Select); the
  // menu keeps only its own wiring: enabled items per level, the focused
  // item as the search anchor, and focus as the match action.

  #search(key, menu) {
    const items = this.#enabledItems(menu)
    const active = document.activeElement instanceof Element
      ? document.activeElement.closest(ITEM_SELECTOR)
      : null
    const match = this.#typeahead.search(key, items, { active, timeout: this.typeaheadTimeoutValue })

    match?.focus()
  }

  // --- submenus ---

  #showSub(subTrigger, { focusFirst = false } = {}) {
    if (this.#isDisabled(subTrigger)) return

    const subContent = this.#subContentFor(subTrigger)

    if (!subContent) return

    if (!subTrigger.hasAttribute("data-popup-open")) {
      // Sibling exclusivity: at most ONE open sub per level - the open-sub
      // chain is a path.
      const menu = subTrigger.closest(MENU_SELECTOR)

      for (const sibling of this.#openSubTriggersIn(menu ?? this.#content(), { level: menu })) {
        if (sibling !== subTrigger) this.#closeSubTree(sibling, { focusTrigger: false })
      }

      // Portal the sub level like the root: left
      // absolute INSIDE the content it is clipped by the menu's own
      // overflow-y-auto scroller - the flyout opens invisible (every sub
      // level must escape that clip). Native events no
      // longer bubble through the root content from the container, so the
      // delegated listeners ride the portaled node too - the bridge
      // carries only poetry events home.
      this.#portal.portal(subContent, { container: resolvePortalContainer(this.element) })
      this.#portaledSubs.add(subContent)
      this.#wireSub(subContent)
      // The modal scrim is body pointer-events none + per-layer auto; the
      // sub inherited the root layer's auto while inside it - at the
      // container it must carry its own.
      subContent.style.pointerEvents = "auto"

      subContent.hidden = false
      subTrigger.setAttribute("aria-expanded", "true")
      setState(subTrigger, "popup-open")
      this.#presence.enter(subContent)

      // Each sub level = its own dismissable layer (topmost-only Esc closes
      // just the deepest level) + its own roving group; NO focus-scope (subs
      // join the root trap) and the sub's popper root is markup-owned.
      subContent.setAttribute("data-poetry--core--dismissable-disable-outside-pointer-events-value", "false")
      this.#wireRoving(subContent)
      this.#layers.activate(subContent, SUB_LAYER_CONTROLLERS)
    }

    // A sub with no enabled item takes focus itself, so the arrow that
    // closes a level and Escape act on it and not on its parent.
    if (focusFirst) this.#focusLevel(subContent, this.#enabledItems(subContent)[0])
  }

  #closeSubTree(subTrigger, { focusTrigger = false } = {}) {
    this.#cancelSubOpen(subTrigger)
    this.#cancelSubClose(subTrigger)

    if (!subTrigger.hasAttribute("data-popup-open")) return

    const subContent = this.#subContentFor(subTrigger)

    if (subContent) {
      for (const nested of this.#openSubTriggersIn(subContent)) {
        this.#closeSubTree(nested, { focusTrigger: false })
      }
    }

    subTrigger.setAttribute("aria-expanded", "false")
    setState(subTrigger, "popup-closed")

    if (subContent) {
      this.#presence.exit(subContent, {
        onRemove: () => {
          subContent.hidden = true
          // Home AFTER the exit finished and hidden landed.
          this.#portal.restore(subContent)
          subContent.style.pointerEvents = ""
          this.#portaledSubs.delete(subContent)
          this.#unwireSub(subContent)
          this.#layers.deactivate(subContent, SUB_LAYER_CONTROLLERS)
        }
      })
    }

    if (focusTrigger) {
      // One buffer serves every level: a search typed in the sub must not
      // swallow the parent's next Space as "extend the search".
      this.#typeahead.reset()
      subTrigger.focus()
    }
  }

  // --- submenu hover intent ---

  #subPointerEnter(subTrigger) {
    this.#cancelSubClose(subTrigger)

    for (const ancestor of this.#ancestorSubTriggers(subTrigger)) this.#cancelSubClose(ancestor)

    if (this.#isDisabled(subTrigger) || subTrigger.hasAttribute("data-popup-open")) return
    if (this.#subOpenTimers.has(subTrigger)) return

    this.#subOpenTimers.set(subTrigger, window.setTimeout(() => {
      this.#subOpenTimers.delete(subTrigger)
      this.#showSub(subTrigger, { focusFirst: false }) // hover-open never moves focus
    }, SUB_OPEN_DELAY))
  }

  #subPointerLeave(subTrigger, related) {
    this.#cancelSubOpen(subTrigger)

    const subContent = this.#subContentFor(subTrigger)

    if (related && (subTrigger.contains(related) || subContent?.contains(related))) return
    if (subTrigger.hasAttribute("data-popup-open")) this.#scheduleSubClose(subTrigger)
  }

  #scheduleSubClose(subTrigger) {
    this.#cancelSubClose(subTrigger)
    this.#subCloseTimers.set(subTrigger, window.setTimeout(() => {
      this.#subCloseTimers.delete(subTrigger)
      this.#closeSubTree(subTrigger, { focusTrigger: false })
    }, SUB_CLOSE_DELAY))
  }

  #cancelSubOpen(subTrigger) {
    const timer = this.#subOpenTimers.get(subTrigger)

    if (timer === undefined) return

    window.clearTimeout(timer)
    this.#subOpenTimers.delete(subTrigger)
  }

  #cancelSubClose(subTrigger) {
    const timer = this.#subCloseTimers.get(subTrigger)

    if (timer === undefined) return

    window.clearTimeout(timer)
    this.#subCloseTimers.delete(subTrigger)
  }

  // --- content wiring (programmatic: portal-safe, no data-action required) ---

  #wireContent(content) {
    useListen(this, content, "keydown", (event) => this.keydown(event))
    useListen(this, content, "pointerdown", this.#onPointerdown)
    useListen(this, content, "click", this.#onClick)
    useListen(this, content, "pointerover", this.#onPointerover)
    useListen(this, content, "pointerout", this.#onPointerout)
    this.#overlay.wire()
  }

  // The portaled sub is self-sufficient: while at the container it no
  // longer bubbles through the root content, and item data-actions are out
  // of scope - so the native delegation AND the sub's own
  // dismissable events ride the portaled node. The bridge still re-emits
  // the dismissable pair from home (the wrapper), where level resolution
  // finds no sub content and the duplicate no-ops.
  #wireSub(subContent) {
    this.#unwireSub(subContent)
    this.#subListeners.set(subContent, [
      useListen(this, subContent, "keydown", (event) => this.keydown(event)),
      useListen(this, subContent, "pointerdown", this.#onPointerdown),
      useListen(this, subContent, "click", this.#onClick),
      useListen(this, subContent, "pointerover", this.#onPointerover),
      useListen(this, subContent, "pointerout", this.#onPointerout),
      ...this.#overlay.wireLevel(subContent)
    ])
  }

  #unwireSub(subContent) {
    for (const unlisten of this.#subListeners.get(subContent) ?? []) unlisten()

    this.#subListeners.delete(subContent)
  }

  #onClick = (event) => {
    if (this.#claim(event)) return

    const item = event.target instanceof Element ? event.target.closest(ITEM_SELECTOR) : null

    if (!item || this.#isDisabled(item)) return

    if (item.matches(SUB_TRIGGER_SELECTOR)) this.#pressSubTrigger(item)
    else this.#activate(item)
  }

  #onPointerdown = (event) => {
    this.#lastPress = event.pointerType || "mouse"
  }

  /**
   * A click on a sub-trigger. A touch, pen or assistive-tech activation
   * (a click with no press before it) toggles an open sub closed: those
   * users have no hover-out, so a second tap is their only way to close
   * just this level. A mouse press keeps a hover-opened sub open
   * (Base UI #5824).
   *
   * @param {Element} subTrigger
   */
  #pressSubTrigger(subTrigger) {
    const pointer = this.#lastPress

    this.#lastPress = null

    if (subTrigger.hasAttribute("data-popup-open") && pointer !== "mouse") {
      this.#closeSubTree(subTrigger, { focusTrigger: false })
      return
    }

    this.#showSub(subTrigger, { focusFirst: false })
  }

  // Esc / outside-press arrive as the dismissable layer's dismiss event: the
  // root content's layer closes the menu; a sub-content's layer (the topmost
  // while a sub is open) closes just that level - Esc focuses ITS sub-trigger.
  // A press on the menu's OWN root trigger is the toggle's job, not an
  // outside dismissal: without the veto the pointerdown closes and the
  // trailing click re-opens (the popover trigger-press rule; the menubar
  // coordinator vetoes the same way for bar-wide triggers).
  #onPointerover = (event) => {
    const target = event.target instanceof Element ? event.target : null

    if (!target) return

    // Travel into an open sub keeps its whole chain alive (the grace window).
    for (const subTrigger of this.#ancestorSubTriggers(target)) this.#cancelSubClose(subTrigger)

    const related = event.relatedTarget instanceof Element ? event.relatedTarget : null
    const subTrigger = target.closest(SUB_TRIGGER_SELECTOR)

    if (subTrigger) {
      const hover = event.pointerType !== "touch" // a tap toggles; touch has no hover

      if (hover && (!related || !subTrigger.contains(related))) this.#subPointerEnter(subTrigger)

      this.#pointerHighlight(subTrigger, event)

      return
    }

    // Hovering a plain sibling item schedules the open sub at that level to close.
    const item = target.closest(ITEM_SELECTOR)

    if (!item) return

    const menu = item.closest(MENU_SELECTOR)

    if (!menu) return

    for (const open of this.#openSubTriggersIn(menu, { level: menu })) this.#scheduleSubClose(open)

    this.#pointerHighlight(item, event, menu)
  }

  // Focus follows the pointer (menu semantics): the themes
  // style item highlight through focus: alone - no :hover rule - so hover
  // highlight IS this focus move. A disabled item clears the highlight
  // instead (the menu takes focus back), and touch pointers never
  // hover-highlight (tap semantics).
  #pointerHighlight(item, event, menu = item.closest(MENU_SELECTOR)) {
    if (event.pointerType === "touch") return

    if (this.#isDisabled(item)) menu?.focus()
    else if (document.activeElement !== item) item.focus()
  }

  #onPointerout = (event) => {
    // Touch fires pointerout as the finger lifts: no hover-away to act on.
    if (event.pointerType === "touch") return

    const target = event.target instanceof Element ? event.target : null

    if (!target) return

    const related = event.relatedTarget instanceof Element ? event.relatedTarget : null
    const subTrigger = target.closest(SUB_TRIGGER_SELECTOR)

    if (subTrigger && (!related || !subTrigger.contains(related))) {
      this.#subPointerLeave(subTrigger, related)
    }

    const subContent = target.closest(SUB_CONTENT_SELECTOR)

    if (subContent && (!related || !subContent.contains(related))) {
      const owner = this.#subTriggerFor(subContent)

      if (owner && !(related && owner.contains(related)) && owner.hasAttribute("data-popup-open")) {
        this.#scheduleSubClose(owner)
      }
    }

    // Leaving a plain item for blank space hands focus back to its menu so
    // the hover highlight clears. Item-to-item travel skips
    // this - the entering item's pointerover refocuses anyway - and an open
    // sub-trigger keeps its data-popup-open styling regardless.
    const item = target.closest(ITEM_SELECTOR)

    if (item && !item.matches(SUB_TRIGGER_SELECTOR) && document.activeElement === item &&
        (!related || !related.closest(ITEM_SELECTOR))) {
      item.closest(MENU_SELECTOR)?.focus()
    }
  }

  // --- the layer stack ---

  #activateLayers(content) {
    content.setAttribute("data-poetry--core--focus-scope-trapped-value", String(this.modalValue))
    content.setAttribute(
      "data-poetry--core--dismissable-disable-outside-pointer-events-value", String(this.modalValue)
    )
    this.#wireRoving(content)
  }

  // Menus are roving-focus's DEFAULT mode: vertical, manageTabindex TRUE
  // (items tabindex=-1, real focus roves - the mode Accordion's
  // focus-nav-only flag contrasted against). loop forwards the menu value
  // (default false).
  #wireRoving(element) {
    element.setAttribute(`data-${ROVING}-orientation-value`, "vertical")
    element.setAttribute(`data-${ROVING}-manage-tabindex-value`, "true")
    element.setAttribute(`data-${ROVING}-loop-value`, String(this.loopValue))

    const action = element.getAttribute("data-action") ?? ""

    if (!action.includes(ROVING_ACTION)) {
      element.setAttribute("data-action", `${action} ${ROVING_ACTION}`.trim())
    }
  }


  // --- structural resolution (the DOM is the registry; ids are the seams) ---

  #trigger() {
    for (const candidate of this.element.querySelectorAll(TRIGGER_SELECTOR)) {
      if (!candidate.closest(MENU_SELECTOR)) return candidate
    }

    return null
  }

  #content() {
    const id = this.#trigger()?.getAttribute("aria-controls")

    return id ? document.getElementById(id) : null
  }

  #isOpen() {
    return this.#overlay.isOpen()
  }

  #subContentFor(subTrigger) {
    const id = subTrigger.getAttribute("aria-controls")
    const byId = id ? document.getElementById(id) : null

    return byId ?? subTrigger.closest(SUB_SELECTOR)?.querySelector(SUB_CONTENT_SELECTOR) ?? null
  }

  #subTriggerFor(subContent) {
    if (subContent.id) {
      for (const candidate of document.querySelectorAll(SUB_TRIGGER_SELECTOR)) {
        if (candidate.getAttribute("aria-controls") === subContent.id) return candidate
      }
    }

    return subContent.closest(SUB_SELECTOR)?.querySelector(SUB_TRIGGER_SELECTOR) ?? null
  }

  #subTriggerFrom(event) {
    const origin = event?.currentTarget instanceof Element ? event.currentTarget : event?.target

    return origin instanceof Element ? origin.closest(SUB_TRIGGER_SELECTOR) : null
  }

  // Open sub-triggers within a scope; level restricts to one menu level.
  #openSubTriggersIn(scope, { level = null } = {}) {
    if (!scope) return []

    return Array.from(scope.querySelectorAll(SUB_TRIGGER_SELECTOR)).filter((subTrigger) =>
      subTrigger.hasAttribute("data-popup-open") && (!level || subTrigger.closest(MENU_SELECTOR) === level))
  }

  #ancestorSubTriggers(node) {
    const ancestors = []
    let subContent = node.closest(SUB_CONTENT_SELECTOR)

    while (subContent) {
      const subTrigger = this.#subTriggerFor(subContent)

      if (!subTrigger) break

      ancestors.push(subTrigger)
      subContent = subTrigger.closest(SUB_CONTENT_SELECTOR)
    }

    return ancestors
  }

  // Items of ONE menu level, in DOM order, disabled filtered at query time.
  #itemsOf(menu) {
    return collectionItems(menu, ITEM_SELECTOR).filter((item) => item.closest(MENU_SELECTOR) === menu)
  }

  #enabledItems(menu) {
    return this.#itemsOf(menu).filter((item) => !this.#isDisabled(item))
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
