import { Controller } from "@hotwired/stimulus"
import { useLayers } from "@poetry/controllers/behaviors/layers"
import { useListen, usePartListeners } from "@poetry/controllers/behaviors/listen"
import { useMutation } from "@poetry/controllers/behaviors/mutation"
import { usePortal } from "@poetry/controllers/behaviors/portal"
import { usePresence } from "@poetry/controllers/behaviors/presence"
import { releaseAttributes } from "@poetry/controllers/helpers/morph_guard"
import { resolvePortalContainer } from "@poetry/controllers/helpers/portal"
import { teardown } from "@poetry/controllers/helpers/scope"
import { setState, stateOf } from "@poetry/controllers/helpers/state"
import { tabbableWithin } from "@poetry/controllers/helpers/tabbable"

const TRIGGER_SELECTOR = '[data-slot="hover-card-trigger"]'
const CONTENT_SELECTOR = '[data-slot="hover-card-content"]'

const EVENT_PREFIX = "poetry:hover-card"

const DISMISSABLE = "poetry--core--dismissable"
// The pointerdown latch releases once the press has fully landed: the
// compatibility mouseup (a tap dispatches its mouse events, focus among
// them, AFTER its pointerup - so pointerup is too early), a cancelled
// touch, or any key (keyboard use is never mid-press).
const LATCH_RELEASE_EVENTS = ["mouseup", "pointercancel", "keydown"]
const POPPER_STRATEGY = "data-poetry--core--popper-strategy-value"

/**
 * The HoverCard controller (the popper-consumer trio's thinnest machine):
 * pointer-only enrichment behind a LINK. Two timers (open 600 / close
 * 300, over the trigger+content
 * pair, re-enter cancels - the grace window, no polygon), the touch double-guard
 * (pointerType 'touch' no-ops AND the pointerdown latch swallows the focus a
 * tap or click causes, so a tap keeps its click and just navigates the
 * link - cancelling touchstart would cancel that click with it), the focus
 * mirror (trigger focus opens immediately / blur closes - a keyboard user
 * SEES the card), the per-open TABINDEX STRIP (every tabbable inside is
 * forced tabindex=-1 while the card is open, one the server adds then
 * too, and has its own back once it has closed: keyboard and touch users
 * never reach inside, intentional and contractual - the
 * reachable-elsewhere rule), and the
 * SELECTION HOLD (text selection started in the card keeps it open and
 * suppresses body user-select while dragging, so previews are copyable).
 *
 * NO focus-scope anywhere in the lifecycle: focus never moves in, so there
 * is nothing to trap or restore - the trio's simplest teardown. The
 * token-activated dismissable delivers Esc (topmost-only) + outside press
 * while open. No aria surface is added (no haspopup/expanded/describedby):
 * advertising a keyboard-unreachable surface to AT is worse than silence.
 */
export default class HoverCardController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry:hover-card:closed", "poetry:hover-card:open"]

  static values = {
    // Whether the card is open.
    open: { type: Boolean, default: false },
    // How long the pointer must rest on the trigger, in milliseconds, before the
    // card opens.
    openDelay: { type: Number, default: 600 },
    // How long after the pointer leaves, in milliseconds, before the card closes.
    closeDelay: { type: Number, default: 300 }
  }

  #connected = false
  #openTimer = null
  #closeTimer = null
  #presence = null
  #portal = null
  #layers = null
  #wireContent = null
  #unlatch = null
  // What was taken out of the tab order -> its own tabindex, null for none.
  #stripped = new Map()
  // Ends the watch for what the server adds to an open card.
  #unwatch = null
  #containSelection = false
  #hasSelection = false
  #previousBodyUserSelect = null
  #isPointerDown = false
  #onPointerup = () => this.#handlePointerup()
  #releaseLatch = () => {
    this.#isPointerDown = false
    this.#unlatch?.()
    this.#unlatch = null
  }

  /**
   * Wires the content listeners (portal-safe) and reconciles a
   * server-pinned card (layer + tabindex strip catch up; the DOM wins).
   */
  connect() {
    this.#presence = usePresence(this)
    this.#portal = usePortal(this)
    this.#layers = useLayers(this)

    const content = this.#content()

    this.#wireContent = usePartListeners(this, (part) => this.#listenTo(part))
    if (content) this.#wireContent(content)

    this.#connected = true

    // Reconcile-on-connect: a server-pinned card (open: true) activates the
    // layer + the tabindex strip; the DOM attributes win.
    if (this.#isOpen()) {
      this.#activate(content)
      this.openValue = true
    } else if (this.openValue) {
      this.#show()
    }
  }

  /**
   * Clears every timer, restores suppressed selection, releases the
   * pointer latch, and tears the scope down: the listeners, a pending
   * exit, the layer token and portaled content (restored home, or
   * dropped when the home is gone - never stranded).
   */
  disconnect() {
    this.#connected = false
    this.#clearOpenTimer()
    this.#clearCloseTimer()
    this.#restoreBodyUserSelect() // never strand suppressed selection (teardown contract)
    this.#releaseLatch()
    this.#restoreTabbables()
    teardown(this)
  }

  /**
   * Stimulus value callback - controllable state: pinned previews (Turbo
   * Stream / Outlet ownership).
   *
   * @param {boolean} value
   */
  openValueChanged(value) {
    if (!this.#connected) return

    if (value && !this.#isOpen()) this.#show()
    else if (!value && this.#isOpen()) this.#hide("none")
  }

  // --- trigger actions ---

  /**
   * The trigger's pointerenter action: arms the open timer; touch
   * pointerType is EXCLUDED - a tap navigates the
   * link instead.
   *
   * @param {PointerEvent} event
   */
  pointerEnter(event) {
    if (event.pointerType === "touch") return

    this.#hasSelection = false // the next pointer cycle clears the hold
    this.#clearCloseTimer()

    if (this.#isOpen() || this.#openTimer !== null) return

    this.#openTimer = window.setTimeout(() => {
      this.#openTimer = null
      this.#show()
    }, this.openDelayValue)
  }

  /**
   * The trigger's pointerleave action: cancels a pending open; leaving
   * toward the content keeps the card, anywhere else arms the close
   * grace.
   *
   * @param {PointerEvent} event
   */
  pointerLeave(event) {
    if (event.pointerType === "touch") return

    this.#clearOpenTimer()

    const related = event.relatedTarget instanceof Element ? event.relatedTarget : null

    if (related && this.#content()?.contains(related)) return
    if (this.#isOpen()) this.#scheduleClose()
  }

  /**
   * The trigger's focus action: opens IMMEDIATELY, skipping the timers -
   * a keyboard user sees the preview even though they
   * cannot enter it. Focus a pointer caused (the latch) does not open.
   */
  focusOpen() {
    if (this.#isPointerDown) return

    this.#clearCloseTimer()
    this.#show()
  }

  /** The trigger's blur action: closes immediately. */
  blurClose() {
    this.#clearOpenTimer()

    // Blur closes immediately - the selection hold defers only the
    // pointer-leave path. The close reason for the focus path: trigger-focus.
    if (this.#isOpen()) this.#hide("trigger-focus")
  }

  /**
   * The trigger's pointerdown action - the latch: the focus a tap or a
   * click causes must not open the card (a pointer user never gets a
   * focus-opened card; on touch it would be unreachable), so focusOpen
   * stays shut until the press has landed (LATCH_RELEASE_EVENTS). The
   * event is never cancelled: cancelling touchstart would cancel the
   * tap's click, and the tap must still navigate the link.
   */
  pointerDown() {
    this.#isPointerDown = true
    this.#unlatch?.()

    const unlisten = LATCH_RELEASE_EVENTS.map((type) => useListen(this, document, type, this.#releaseLatch))

    this.#unlatch = () => unlisten.forEach((off) => off())
  }

  // --- open / close ---

  #show() {
    const content = this.#content()

    if (!content || this.#isOpen()) return

    this.#wireContent(content)
    this.#presence.cancel(content)
    this.#clearCloseTimer()

    const trigger = this.#trigger()

    // Portal-on-open: move BEFORE the
    // enter presence (reparenting mid-animation restarts it), re-anchor
    // absolute - static under compositor scroll, transform-immune.
    this.#portal.portal(content, { container: resolvePortalContainer(this.element) })
    this.element.setAttribute(POPPER_STRATEGY, "absolute")

    content.hidden = false
    if (trigger) setState(trigger, "popup-open")
    this.#presence.enter(content)
    this.#activateLayer(content)
    this.#stripTabbables(content)
    this.openValue = true

    queueMicrotask(() => {
      if (!this.#isOpen()) return

      this.dispatch("open", { prefix: EVENT_PREFIX, detail: {} })
    })
  }

  #hide(reason) {
    const content = this.#content()

    if (!content || !this.#isOpen()) return

    this.#clearOpenTimer()
    this.#clearCloseTimer()
    this.#hasSelection = false
    this.#restoreBodyUserSelect()

    const trigger = this.#trigger()

    if (trigger) setState(trigger, "popup-closed")
    this.openValue = false

    this.#presence.exit(content, {
      onRemove: () => {
        content.hidden = true
        this.#restoreTabbables()
        // Home AFTER the exit finished and hidden landed.
        this.#portal.restore(content)
        this.element.setAttribute(POPPER_STRATEGY, "fixed")
        this.#layers.deactivate(content, [DISMISSABLE])
        this.dispatch("closed", { prefix: EVENT_PREFIX, detail: { reason } })
      }
    })
  }

  // Reconcile-on-connect for a server-pinned card: layer + strip catch up.
  #activate(content) {
    if (!content) return

    this.#activateLayer(content)
    this.#stripTabbables(content)

    // ONE FRAME LATE (the tooltip's reconcile rule): portaling before the
    // sibling popper's connect would rob it of its content target before
    // it could cache the node.
    window.requestAnimationFrame(() => {
      if (!this.#connected || !this.#isOpen()) return

      this.#portal.portal(content, { container: resolvePortalContainer(this.element) })
      this.element.setAttribute(POPPER_STRATEGY, "absolute")
    })
  }

  #activateLayer(content) {
    content.setAttribute(`data-${DISMISSABLE}-disable-outside-pointer-events-value`, "false")
    this.#layers.activate(content, [DISMISSABLE])
  }

  /**
   * The tabindex strip (contractual): the card is sighted-pointer-only BY
   * DESIGN - Tab passes straight over its contents, those a stream or a
   * morph brings while it is open among them. The shared tabbable walk
   * already skips disabled/hidden/-1 elements.
   *
   * @param {Element} content - the open card
   */
  #stripTabbables(content) {
    const strip = () => {
      // A radio group is one stop, and the next radio is it once one is out.
      for (let found = tabbableWithin(content); found.length > 0; found = tabbableWithin(content)) {
        for (const element of found) {
          this.#stripped.set(element, element.getAttribute("tabindex"))
          element.setAttribute("tabindex", "-1")
        }
      }
    }

    strip()
    this.#unwatch?.()
    this.#unwatch = useMutation(this, content, strip, {
      childList: true, subtree: true, attributes: true, attributeFilter: ["tabindex", "href", "disabled", "hidden", "inert", "type"]
    })
  }

  /** Gives what the strip took out of the tab order its own place back. */
  #restoreTabbables() {
    this.#unwatch?.()
    this.#unwatch = null

    const restored = [...this.#stripped]
    this.#stripped.clear()
    for (const [element, own] of restored) {
      if (own === null) element.removeAttribute("tabindex")
      else element.setAttribute("tabindex", own)
    }
    // It says what the server said again, so the next morph may change it:
    // asked once the guard has been told of the write.
    queueMicrotask(() => { for (const [element] of restored) releaseAttributes(element, ["tabindex"]) })
  }

  /**
   * Lets a morph write the server's tabindex on what the strip took out,
   * which the watch then takes out again: what it has back on close is
   * the server's last.
   *
   * @param {CustomEvent} event - turbo:before-morph-element
   */
  #morphReaches(event) {
    if (this.#stripped.has(event.target)) releaseAttributes(event.target, ["tabindex"])
  }

  // --- the close grace (the trigger+content pair) ---

  #scheduleClose() {
    this.#clearCloseTimer()
    this.#closeTimer = window.setTimeout(() => {
      this.#closeTimer = null

      // The selection hold: while a selection made from the card exists,
      // pointer-leave does NOT close (the user is reading/copying).
      if (this.#hasSelection) return

      this.#hide("trigger-hover")
    }, this.closeDelayValue)
  }

  #clearOpenTimer() {
    if (this.#openTimer === null) return

    window.clearTimeout(this.#openTimer)
    this.#openTimer = null
  }

  #clearCloseTimer() {
    if (this.#closeTimer === null) return

    window.clearTimeout(this.#closeTimer)
    this.#closeTimer = null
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
      useListen(this, content, "pointerenter", (event) => {
        if (event.pointerType === "touch") return

        this.#clearCloseTimer()
      }),
      useListen(this, content, "pointerleave", (event) => {
        if (event.pointerType === "touch") return

        const related = event.relatedTarget instanceof Element ? event.relatedTarget : null

        if (related && (this.#trigger()?.contains(related) || content.contains(related))) return
        if (this.#isOpen()) this.#scheduleClose()
      }),
      useListen(this, content, "pointerdown", (event) => this.#handleContentPointerdown(event)),
      useListen(this, content, "turbo:before-morph-element", (event) => this.#morphReaches(event)),
      useListen(this, content, `${DISMISSABLE}:dismiss`, this.#onDismiss)
    ]
  }

  // Esc (topmost-only) + pointerdown-outside arrive as the dismissable's
  // dismiss event. Esc/outside ALWAYS close - the selection hold defers
  // only the pointer-leave path. Focus never moved in, so there is nothing
  // to restore.
  #onDismiss = (event) => {
    if (event.target !== this.#content()) return

    const escaped = event.detail?.originalEvent?.type === "keydown"

    this.#hide(escaped ? "escape-key" : "outside-press")
  }

  // --- the selection hold (adapted - source and license in
  //     THIRD_PARTY_NOTICES.md) ---

  // pointerdown ON the content: suppress body user-select (webkit prefix
  // included) so the drag selects only card text; pointerup restores it
  // and, one frame later, records whether a selection exists.
  #handleContentPointerdown(event) {
    if (event.pointerType === "touch") return

    this.#containSelection = true
    this.#suppressBodyUserSelect()
    useListen(this, document, "pointerup", this.#onPointerup, { once: true })
  }

  #handlePointerup() {
    if (!this.#containSelection) return

    this.#containSelection = false
    this.#restoreBodyUserSelect()

    window.setTimeout(() => {
      this.#hasSelection = (document.getSelection()?.toString() ?? "") !== ""
    }, 0)
  }

  #suppressBodyUserSelect() {
    if (this.#previousBodyUserSelect !== null) return

    const { body } = document

    this.#previousBodyUserSelect = {
      userSelect: body.style.userSelect ?? "",
      webkitUserSelect: body.style.webkitUserSelect ?? ""
    }
    body.style.userSelect = "none"
    body.style.webkitUserSelect = "none"
  }

  #restoreBodyUserSelect() {
    if (this.#previousBodyUserSelect === null) return

    const { body } = document

    body.style.userSelect = this.#previousBodyUserSelect.userSelect
    body.style.webkitUserSelect = this.#previousBodyUserSelect.webkitUserSelect
    this.#previousBodyUserSelect = null
    this.#containSelection = false
  }

  // --- structural resolution (the server id pair, portal-safe) ---

  #trigger() {
    return this.element.querySelector(TRIGGER_SELECTOR)
  }

  #content() {
    const triggerId = this.#trigger()?.id

    if (triggerId?.endsWith("-trigger")) {
      const byId = document.getElementById(triggerId.replace(/-trigger$/, "-content"))

      if (byId) return byId
    }

    return this.element.querySelector(CONTENT_SELECTOR)
  }

  #isOpen() {
    const content = this.#content()

    return Boolean(content) && stateOf(content) === "open"
  }

}
