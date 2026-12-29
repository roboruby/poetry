import { Controller } from "@hotwired/stimulus"
import {
  EMPTY_MESSAGE_SCROLLER_SCROLLABLE,
  EMPTY_MESSAGE_SCROLLER_VISIBILITY_STATE,
  SCROLL_POSITION_EPSILON,
  areScrollStatesEqual,
  areVisibilityStatesEqual,
  getContentBottom,
  getElementScrollTop,
  getElementTop,
  getElementViewportTop,
  getFirstVisibleMessageItem,
  getFlexGap,
  getLastScrollAnchor,
  getMaxScrollTop,
  getMessageScrollerItems,
  getMessageScrollerScrollable,
  getMessageScrollerVisibilityState,
  getNewScrollAnchor,
  getTailSpacerHeight,
  getUnanchoredScrollAnchor,
  hasMultipleNewScrollAnchors
} from "@poetry/controllers/helpers/scroller_geometry"
import { useBeforeCache } from "@poetry/controllers/behaviors/before_cache"
import { useMorphSettle } from "@poetry/controllers/behaviors/morph_settle"
import { HOLD_ATTRIBUTE, answerForPlace, markForReturn, placeBefore } from "@poetry/controllers/helpers/reading_place"
import { UnseenMessages } from "@poetry/controllers/helpers/unseen_messages"
import { scopeOf, teardown } from "@poetry/controllers/helpers/scope"
import { prefersReducedMotion } from "@poetry/controllers/helpers/motion"

// How long (ms) data-autoscrolling stays set during a programmatic scroll
// before clearing. While set, the follow-bottom RELEASE is suppressed so the
// auto-scroll animation cannot release itself.
const AUTOSCROLLING_CLEAR_DELAY = 180

// How long (ms) a place the reader had before the page came back is gone
// to again as the rows are laid out: the ones out of sight take their real
// heights a frame or more after the scroll, and would carry the reader off.
// A reader who scrolls ends it at once.
const PLACE_SETTLE_DELAY = 1000

// The opening-position hold: data-pending-scroll sits on the root and the
// viewport until defaultScrollPosition end / last-anchor is applied (or
// skipped, on an empty transcript), so the dictionary can hide the viewport
// instead of painting the top of the thread and then jumping. The server
// renders the attribute for those two positions (a scroll container always
// opens at the top, and the first paint must not wait for this controller);
// from connect on the controller owns it. Mount-only: a live value change
// re-applies the position without hiding the viewport again.
const HELD_SCROLL_POSITIONS = new Set(["end", "last-anchor"])

// Viewport keys that count as deliberate scroll intent and release follow.
const USER_SCROLL_KEYS = new Set([
  "ArrowDown",
  "ArrowUp",
  "End",
  "Home",
  "PageDown",
  "PageUp",
  " " // Space key.
])

// The chat-transcript scroller (the centerpiece of the Gen-UI surface),
// adapted from an MIT-licensed source (source and license in
// THIRD_PARTY_NOTICES.md) - a component-tree state machine collapsed
// into ONE controller: refs become instance fields,
// useSyncExternalStore stores become data-* attributes + dispatched events
// (the DOM is the store), and registerMessage is DELETED: the
// MutationObserver + data-message-id in DOM order IS registration. Rows are
// content children (Turbo Streams append them; the observer never knows the
// difference). Geometry lives in helpers/scroller_geometry - pure, tested.
//
// Modes (mirrored to data-mode on the root, a poetry addition - a
// value-carrying attribute (like data-swipe-direction); the mode
// set is not part of the presence-pair vocabulary):
//   following-bottom    autoScroll pinned to the latest message
//   free-scrolling      reader scrolled away; position left alone
//   anchored-to-message a turn held at the reading line while a reply streams
//   settling-jump       a programmatic jump animating; intent suppressed
//
// Presence attributes mirrored on the root AND the viewport: data-scrollable
// (which edges have room), data-autoscrolling (a programmatic scroll is
// settling), data-pending-scroll (the opening-position hold, above).
//
// data-new-messages (root) and data-new (the end button) say how many
// messages came below the reader and have not been in sight since; the button
// says it in words too.
//
// Viewport scroll/wheel/touchmove/keydown listeners are wired here (passive
// flags need addEventListener) - do NOT also declare them as data-actions.
// The jump button IS a data-action: click->...#jump.
// The component-facing event namespace (the poetry:<component> rule).
const EVENT_PREFIX = "poetry:message-scroller"

/**
 * The message scroller: a transcript viewport that follows the bottom
 * while the reader is there, releases the follow the moment they scroll
 * up, keeps the reader's place across new messages (the scroll anchor),
 * opens at the position the component asked for (the end, the last
 * anchor, or the top) without a visible jump, and offers a jump-to-latest
 * button while the follow is released, which says how many messages came
 * since. The geometry lives in the
 * scroller_geometry helper; this controller owns the state and the timing.
 */
export default class extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = [
    "poetry:message-scroller:mode", "poetry:message-scroller:pinned", "poetry:message-scroller:scrollable",
    "poetry:message-scroller:unpinned", "poetry:message-scroller:visibility"
  ]

  static targets = ["viewport", "content", "spacer", "button"]
  static values = {
    // Source-faithful default (the contract): the poetry ViewComponent
    // wrapper opts INTO following by rendering the value true.
    autoScroll: { type: Boolean, default: false },
    // Where the transcript opens: end, last-anchor, or top.
    defaultScrollPosition: { type: String, default: "end" }, // start | end | last-anchor
    preserveScrollOnPrepend: { type: Boolean, default: true },
    // Whether the controller observes which messages are visible and reports them.
    trackVisibility: { type: Boolean, default: false },
    // How close to the bottom, in pixels, still counts as at the bottom.
    scrollEdgeThreshold: { type: Number, default: 8 },
    // How much of the previous message, in pixels, stays visible above a
    // scrolled-to message.
    scrollPreviousItemPeek: { type: Number, default: 64 },
    // The space, in pixels, kept between the viewport's top edge and a scrolled-to
    // message.
    scrollMargin: { type: Number, default: 0 }
  }

  /**
   * Builds the ref bag, wires the viewport listeners and the three
   * observers, runs the mount pass (rows counted, defaultScrollPosition
   * applied once), and arms visibility tracking when opted in.
   */
  connect() {
    // The ref bag, as instance fields.
    this.mode = this.autoScrollValue ? "following-bottom" : "free-scrolling"
    this.autoscrolling = false
    this.autoscrollingTimeout = null
    this.stateFrame = null
    this.visibilityFrame = null
    this.itemCount = 0
    this.firstItem = null
    this.streamingTurn = null
    this.prependRestore = null
    this.pendingScrollToMessage = null
    this.defaultScrollPositionApplied = false
    // Where the reader was before the page came back, until they are there.
    this.place = placeBefore(this.element)
    this.placeTimeout = null
    this.unseen = new UnseenMessages(this.place?.last)
    this.pendingScroll = HELD_SCROLL_POSITIONS.has(this.defaultScrollPositionValue) || this.place !== null
    // Layout is known once a resize observation has run (or right away
    // where there is no observer to wait for).
    this.layoutObserved = typeof ResizeObserver === "undefined"
    // The scrollTop the last state commit saw: a release needs a move up from it.
    this.lastScrollTop = 0
    this.spacerHeight = 0
    this.spacerGap = getFlexGap(this.#spacer()?.parentElement ?? null)
    this.handledScrollAnchors = new WeakSet()
    this.visibleMessageIds = new Set()
    this.observedRows = new Set()
    this.visibilityObserver = null
    this.scrollableState = EMPTY_MESSAGE_SCROLLER_SCROLLABLE
    this.visibilityState = EMPTY_MESSAGE_SCROLLER_VISIBILITY_STATE

    // Initial mirror, no transition - events fire on transitions only.
    this.element.dataset.mode = this.mode

    const viewport = this.#viewport()
    this.onScroll = () => this.syncAfterScroll()
    this.onWheel = () => this.userScrollIntent()
    this.onTouchMove = () => this.userScrollIntent()
    this.onKeydown = (event) => this.keydownIntent(event)
    viewport.addEventListener("scroll", this.onScroll, { passive: true })
    viewport.addEventListener("wheel", this.onWheel, { passive: true })
    viewport.addEventListener("touchmove", this.onTouchMove, { passive: true })
    viewport.addEventListener("keydown", this.onKeydown)
    // A press on the scrollbar, before it is dragged.
    this.onPointerdown = () => this.#releasePlace()
    viewport.addEventListener("pointerdown", this.onPointerdown)

    const content = this.#content()
    this.contentObserver = null
    this.viewportResizeObserver = null
    this.contentResizeObserver = null

    // MutationObserver on content: streamed / Turbo-Stream-appended /
    // prepended / removed ROWS. Token growth inside an existing row is the
    // content ResizeObserver's job, not this one's.
    if (content && typeof MutationObserver !== "undefined") {
      this.contentObserver = new MutationObserver(() => this.#handleContentChange())
      this.contentObserver.observe(content, { childList: true })
    }

    // Both observers coalesce onto one frame: the resize handler resizes the
    // tail spacer inside the observed content, and resizing an observed
    // element during delivery fires "ResizeObserver loop completed with
    // undelivered notifications".
    this.resizeFrame = null

    if (typeof ResizeObserver !== "undefined") {
      this.viewportResizeObserver = new ResizeObserver(() => this.#scheduleResize())
      this.viewportResizeObserver.observe(viewport)

      if (content) {
        this.contentResizeObserver = new ResizeObserver(() => this.#scheduleResize())
        this.contentResizeObserver.observe(content)
      }
    }

    // Mount pass: counts rows, applies
    // defaultScrollPosition once, commits scrollable state.
    this.#handleContentChange()

    // The hold releases with the opening position (inside the mount pass),
    // or right away when there is nothing to scroll. A Turbo morph that
    // re-stamps the server's attribute afterwards is stripped by the
    // observer; a restored cache snapshot is held again (helpers/reading_place).
    if (this.itemCount === 0) this.pendingScroll = false
    this.#writePendingScroll()
    this.#observePendingScroll(viewport)
    scopeOf(this).defer(answerForPlace(this.element, () => this.#readingPlace()))
    useBeforeCache(this, () => {
      markForReturn(this.element, viewport, HELD_SCROLL_POSITIONS.has(this.defaultScrollPositionValue))
    })

    if (this.trackVisibilityValue) this.#observeVisibility()

    useMorphSettle(this, () => this.#settle())
    this.started = true
  }

  /**
   * Cancels every frame/timer, disconnects the observers, and unwires the
   * viewport listeners (the body comment holds the stale-id rule).
   */
  disconnect() {
    // Cancel and NULL every frame/timer id - a stale non-null id after a
    // Turbo cache restore / morph reconnect makes the scheduler think a
    // frame is still pending and never reschedule - so teardown nulls,
    // never merely cancels.
    this.started = false

    if (this.stateFrame !== null) {
      window.cancelAnimationFrame(this.stateFrame)
      this.stateFrame = null
    }

    if (this.visibilityFrame !== null) {
      window.cancelAnimationFrame(this.visibilityFrame)
      this.visibilityFrame = null
    }

    if (this.resizeFrame !== null) {
      window.cancelAnimationFrame(this.resizeFrame)
      this.resizeFrame = null
    }

    if (this.autoscrollingTimeout !== null) {
      window.clearTimeout(this.autoscrollingTimeout)
      this.autoscrollingTimeout = null
    }

    this.#releasePlace()
    this.contentObserver?.disconnect()
    this.contentObserver = null
    this.viewportResizeObserver?.disconnect()
    this.viewportResizeObserver = null
    this.contentResizeObserver?.disconnect()
    this.contentResizeObserver = null
    this.visibilityObserver?.disconnect()
    this.visibilityObserver = null
    this.pendingScrollObserver?.disconnect()
    this.pendingScrollObserver = null
    this.observedRows.clear()
    this.visibleMessageIds.clear()

    const viewport = this.#viewport()
    viewport.removeEventListener("scroll", this.onScroll)
    viewport.removeEventListener("wheel", this.onWheel)
    viewport.removeEventListener("touchmove", this.onTouchMove)
    viewport.removeEventListener("keydown", this.onKeydown)
    viewport.removeEventListener("pointerdown", this.onPointerdown)
    teardown(this)
  }

  /**
   * Stimulus value callback: a defaultScrollPosition change re-arms the
   * one-shot apply.
   */
  defaultScrollPositionValueChanged() {
    if (!this.started) return
    this.#releasePlace()
    this.defaultScrollPositionApplied = false
  }

  /**
   * Stimulus value callback: re-pin if we were following.
   */
  autoScrollValueChanged() {
    if (!this.started) return

    if (this.autoScrollValue && this.mode === "following-bottom" && this.itemCount > 0) {
      this.#scrollToEnd({ behavior: "auto" })
      return
    }

    this.#commitScrollState()
  }

  // --- viewport handlers (wired in connect; public for outlet callers) ---

  /**
   * The viewport's scroll handler: commits scrollable state, schedules a
   * visibility sync, and re-captures the prepend anchor.
   */
  syncAfterScroll() {
    this.#commitScrollState()
    this.#scheduleVisibilitySync()
    this.#capturePrependAnchor()
  }

  /**
   * The wheel/touchmove handler: a deliberate gesture releases
   * auto-follow, turn-anchoring, AND an in-flight programmatic jump so
   * re-pinning never fights the reader.
   */
  userScrollIntent() {
    this.#releasePlace()
    if (
      this.mode === "following-bottom" ||
      this.mode === "anchored-to-message" ||
      this.mode === "settling-jump"
    ) {
      this.streamingTurn = null
      this.#setMode("free-scrolling", { reason: "user-intent" })
    }
  }

  /**
   * The viewport's keydown handler: scroll keys count as deliberate
   * intent.
   *
   * @param {KeyboardEvent} event
   */
  keydownIntent(event) {
    if (USER_SCROLL_KEYS.has(event.key)) this.userScrollIntent()
  }

  // --- actions / commands (the useMessageScroller hook surface) ---

  /**
   * The jump button's click action. No-op while inactive; blurs so focus
   * is not stranded on a control about to inert itself.
   *
   * @param {MouseEvent} event
   */
  jump(event) {
    const button = event.currentTarget

    if (button.dataset.active !== "true") return

    button.blur()
    this.#releasePlace()
    if (button.dataset.direction !== "start") this.unseen.clear()

    const behavior = button.dataset.behavior === "auto" ? "auto" : "smooth"

    if (button.dataset.direction === "start") this.#scrollToStart({ behavior })
    else this.#scrollToEnd({ behavior })
  }

  /**
   * Scrolls to the end - callable as a Stimulus action (options via
   * params) or directly with an options object (outlet callers).
   *
   * @param {Event | Object} [eventOrOptions] - behavior: "auto" | "smooth"
   * @returns {boolean} whether a scroll was issued
   */
  scrollToEnd(eventOrOptions = {}) {
    this.#releasePlace()
    return this.#scrollToEnd(this.#optionsFrom(eventOrOptions))
  }

  /**
   * Scrolls to the start (scrollToEnd's calling conventions).
   *
   * @param {Event | Object} [eventOrOptions]
   * @returns {boolean} whether a scroll was issued
   */
  scrollToStart(eventOrOptions = {}) {
    this.#releasePlace()
    return this.#scrollToStart(this.#optionsFrom(eventOrOptions))
  }

  /**
   * scrollToMessage("id", options) programmatically, or as an action with
   * data-...-message-id-param (align/behavior/scrollMargin params pass
   * through).
   *
   * @param {Event | string} eventOrId
   * @param {Object} [options] - align / behavior / scrollMargin
   * @returns {boolean} true when scrolled - or queued (a miss on an empty
   *   transcript queues the request for the next content change)
   */
  scrollToMessage(eventOrId, options) {
    if (typeof eventOrId === "string") return this.#scrollToMessage(eventOrId, options)

    const { messageId, id, ...rest } = this.#optionsFrom(eventOrId)

    return this.#scrollToMessage(messageId ?? id, rest)
  }

  #optionsFrom(eventOrOptions) {
    if (!eventOrOptions) return {}
    if (eventOrOptions.params) return eventOrOptions.params
    if (typeof Event !== "undefined" && eventOrOptions instanceof Event) return {}
    return eventOrOptions
  }

  // --- elements (targets; viewport falls back to the controller root) ---

  #viewport() {
    return this.hasViewportTarget ? this.viewportTarget : this.element
  }

  #content() {
    return this.hasContentTarget ? this.contentTarget : null
  }

  #spacer() {
    return this.hasSpacerTarget ? this.spacerTarget : null
  }

  /**
   * Says again what a Turbo morph took from the root, the viewport, the
   * jump button and the tail spacer: the reader has not moved. What the
   * morph did to the rows is the observers' to answer.
   */
  #settle() {
    this.element.dataset.mode = this.mode
    this.#writeTailSpacer()
    this.#writeStateAttributes(this.scrollableState)
    this.#reanchorToAnchoredMessage()
  }

  // --- mode machine ---

  // Mode transitions were internal-ref writes in source; poetry mirrors them
  // to data-mode and dispatches mode / pinned / unpinned.
  #setMode(next, { reason = "scroll-away" } = {}) {
    const previous = this.mode

    if (previous === next) return

    this.mode = next
    this.element.dataset.mode = next
    this.dispatch("mode", { prefix: EVENT_PREFIX, detail: { from: previous, to: next, mode: next } })

    if (next === "following-bottom") this.dispatch("pinned", { prefix: EVENT_PREFIX })
    if (previous === "following-bottom") this.dispatch("unpinned", { prefix: EVENT_PREFIX, detail: { reason } })
  }

  // Owns the one follow-bottom transition: ARM at the bottom (however you got
  // there), RELEASE on a scroll away (including a scrollbar drag) -
  // suppressed while autoscrolling so a programmatic scroll cannot release
  // itself, and never arming over an in-flight settling-jump. Arming also
  // skips the anchored-to-message hold: the tail spacer makes a freshly
  // anchored turn read as "at the end", and re-arming there would let the
  // first streamed chunk yank the reader off the anchor (the hold hands back
  // to following in #handleResize, once the reply consumes the tail spacer).
  // Only a move UP is a scroll away: content growing past the live edge also
  // reads as "not at the end", and the reader did not move. Nor is a move up
  // that leaves the viewport at the end of its own scroll range: that is the
  // range shrinking under it (a layout that briefly loses its overflow - a
  // full-page capture, a print pass - clamps scrollTop while the rows can
  // still measure below the fold). The resize handler re-pins either way.
  #reconcileFollowMode(scrollable) {
    const viewport = this.#viewport()
    const scrollTop = viewport?.scrollTop ?? 0
    const scrolledUp =
      Boolean(viewport) &&
      scrollTop < this.lastScrollTop - SCROLL_POSITION_EPSILON &&
      scrollTop < getMaxScrollTop(viewport) - SCROLL_POSITION_EPSILON

    this.lastScrollTop = scrollTop

    if (
      this.autoScrollValue &&
      !scrollable.end &&
      !this.place?.id &&
      this.mode !== "settling-jump" &&
      this.mode !== "anchored-to-message"
    ) {
      this.#setMode("following-bottom")
    } else if (this.mode === "following-bottom" && scrollable.end && scrolledUp && !this.autoscrolling) {
      this.#setMode("free-scrolling", { reason: "scroll-away" })
    }
  }

  #commitScrollState() {
    const nextState = getMessageScrollerScrollable({
      content: this.#content(),
      scrollEdgeThreshold: this.scrollEdgeThresholdValue,
      spacer: this.#spacer(),
      viewport: this.#viewport()
    })

    this.#reconcileFollowMode(nextState)

    // While follow-bottom is engaged the scroller is already closing any gap
    // a streamed chunk just opened, so publishing it as scrollable toward the
    // end would strobe the scroll button once per chunk. Reconcile runs on
    // the raw geometry first, so a commit that releases follow still
    // publishes the gap it released over.
    const publishedState = this.mode === "following-bottom" ? { ...nextState, end: false } : nextState

    this.#writeStateAttributes(publishedState)
    this.#writeUnseen()

    if (!areScrollStatesEqual(this.scrollableState, publishedState)) {
      this.scrollableState = publishedState
      this.dispatch("scrollable", { prefix: EVENT_PREFIX, detail: { ...publishedState } })
    }
  }

  #scheduleStateCommit() {
    if (this.stateFrame !== null) return

    this.stateFrame = window.requestAnimationFrame(() => {
      this.stateFrame = null
      this.#commitScrollState()
    })
  }

  #writeStateAttributes(state) {
    const scrollable = [state.start && "start", state.end && "end"].filter(Boolean).join(" ")

    for (const element of new Set([this.element, this.#viewport()])) {
      if (scrollable) element.setAttribute("data-scrollable", scrollable)
      else element.removeAttribute("data-scrollable")

      element.toggleAttribute("data-autoscrolling", this.autoscrolling)
    }

    // The Button part's useSyncExternalStore, collapsed: active = overflow
    // toward the button's direction; inactive => inert + untabbable (no
    // ghost focus stop when the reader is already caught up).
    for (const button of this.buttonTargets) {
      const active = button.dataset.direction === "start" ? state.start : state.end

      button.dataset.active = active ? "true" : "false"
      button.toggleAttribute("inert", !active)

      if (active) button.removeAttribute("tabindex")
      else button.setAttribute("tabindex", "-1")
    }
  }

  // --- what is new to the reader ---

  /**
   * Says how many messages came below the reader. A place still being gone
   * to is not a following end yet.
   */
  #writeUnseen() {
    const content = this.#content()

    if (this.mode === "following-bottom" && !this.place) this.unseen.clear()
    else if (content) this.unseen.look(getMessageScrollerItems(content, this.#spacer()), this.#viewport())

    const { count } = this.unseen

    if (count > 0) this.element.dataset.newMessages = String(count)
    else delete this.element.dataset.newMessages

    for (const button of this.buttonTargets) {
      if (button.dataset.direction !== "start") this.#writeUnseenOn(button, count)
    }
  }

  /**
   * The button's words for the count, seen and as its name. The name it had
   * waits on it, so that a clone Turbo keeps has it too.
   *
   * @param {HTMLElement} button
   * @param {number} count
   */
  #writeUnseenOn(button, count) {
    const words = button.querySelector("[data-slot=message-scroller-new]")

    if (!words) return
    if (count > 0) {
      const text = ((count === 1 && words.dataset.one) || words.dataset.other || "%{count}").replace("%{count}", String(count))

      button.dataset.name ??= button.getAttribute("aria-label") ?? ""
      button.dataset.new = String(count)
      if (words.textContent !== text) words.textContent = text
      button.setAttribute("aria-label", [text, button.dataset.name].filter(Boolean).join(", "))
    } else if (button.dataset.new !== undefined) {
      button.setAttribute("aria-label", button.dataset.name)
      words.textContent = ""
      delete button.dataset.new
      delete button.dataset.name
    }
  }

  // --- visibility (the lazy visibility store, as an explicit opt-in value) ---

  #scheduleVisibilitySync() {
    if (!this.trackVisibilityValue) return
    if (this.visibilityFrame !== null) return

    this.visibilityFrame = window.requestAnimationFrame(() => {
      this.visibilityFrame = null
      this.#commitVisibility()
    })
  }

  #commitVisibility() {
    const nextState = getMessageScrollerVisibilityState({
      content: this.#content(),
      scrollMargin: this.scrollMarginValue,
      scrollPreviousItemPeek: this.scrollPreviousItemPeekValue,
      spacer: this.#spacer(),
      viewport: this.#viewport(),
      visibleMessageIds: this.visibleMessageIds
    })

    if (!areVisibilityStatesEqual(this.visibilityState, nextState)) {
      this.visibilityState = nextState
      this.dispatch("visibility", {
        prefix: EVENT_PREFIX,
        detail: {
          currentAnchorId: nextState.currentAnchorId,
          visibleMessageIds: [...nextState.visibleMessageIds]
        }
      })
    }
  }

  #observeVisibility() {
    if (!this.trackVisibilityValue) return

    if (typeof IntersectionObserver === "undefined") {
      // No observer: getMessageScrollerVisibilityState falls back to rects.
      this.#scheduleVisibilitySync()
      return
    }

    if (!this.visibilityObserver) {
      this.visibilityObserver = new IntersectionObserver(
        (entries) => {
          for (const entry of entries) {
            const messageId = entry.target.dataset.messageId

            if (!messageId) continue

            if (entry.isIntersecting) this.visibleMessageIds.add(messageId)
            else this.visibleMessageIds.delete(messageId)
          }

          this.#scheduleVisibilitySync()
        },
        {
          root: this.#viewport(),
          // Shrink the root's top edge to the reading line so a previous turn
          // peeking in the scrollMargin + peek band is not reported visible,
          // keeping visibleMessageIds consistent with currentAnchorId.
          rootMargin: `${-(this.scrollMarginValue + this.scrollPreviousItemPeekValue)}px 0px 0px 0px`,
          threshold: [0, 0.01, 0.5, 1]
        }
      )
    }

    const content = this.#content()

    if (content) this.#syncObservedRows(getMessageScrollerItems(content, this.#spacer()))

    this.#scheduleVisibilitySync()
  }

  // registerMessage's replacement: childList changes ARE registration.
  #syncObservedRows(items) {
    if (!this.visibilityObserver) return

    for (const element of [...this.observedRows]) {
      if (element.isConnected) continue

      this.visibilityObserver.unobserve(element)
      this.observedRows.delete(element)

      const messageId = element.dataset.messageId
      if (messageId) this.visibleMessageIds.delete(messageId)
    }

    for (const element of items) {
      if (!element.dataset.messageId || this.observedRows.has(element)) continue

      this.visibilityObserver.observe(element)
      this.observedRows.add(element)
    }

    this.#scheduleVisibilitySync()
  }

  // --- content / resize handlers ---

  #handleContentChange() {
    const content = this.#content()

    if (!content) return

    const items = getMessageScrollerItems(content, this.#spacer())
    const previousItemCount = this.itemCount
    const previousFirstItem = this.firstItem

    this.itemCount = items.length
    this.firstItem = items[0] ?? null
    this.unseen.read(items)

    // Every path re-captures the prepend anchor afterward, so each branch
    // just returns. Branch order is LOAD-BEARING, ported verbatim:
    // pending-jump, first-content, prepended, appended, updated.
    this.#reconcileScrollPosition(items, previousItemCount, previousFirstItem)
    this.#capturePrependAnchor()
    this.#syncObservedRows(items)
  }

  #reconcileScrollPosition(items, previousItemCount, previousFirstItem) {
    if (this.#flushPendingScrollToMessage()) return

    if (previousItemCount === 0) {
      if (this.#applyDefaultScrollPosition()) return

      if (items.length > 0 && this.autoScrollValue && this.#scrollToEnd({ behavior: "auto" })) {
        return
      }

      this.#commitScrollState()
      this.#scheduleVisibilitySync()
      return
    }

    const previousFirstItemIndex = previousFirstItem ? items.indexOf(previousFirstItem) : -1
    const didPrepend = this.preserveScrollOnPrependValue && previousFirstItemIndex > 0

    if (didPrepend) {
      // Prepended rows are not new appends. Restore the prior scroll position
      // (a no-op where native scroll anchoring already did it).
      this.#restorePrependedAnchor()
      return
    }

    if (items.length > previousItemCount) {
      const anchor = getNewScrollAnchor(items, previousItemCount)

      if (anchor) {
        // While following the live end, a batch of several anchored turns
        // arriving at once keeps following the end - not yanking back to
        // anchor the first turn of the batch. A single new anchor still
        // moves to the reading line as usual.
        if (
          this.autoScrollValue &&
          this.mode === "following-bottom" &&
          hasMultipleNewScrollAnchors(items, previousItemCount)
        ) {
          this.#scrollToEnd({ behavior: "auto" })
          return
        }

        this.#scrollToElement(anchor, { align: "start" }, { keepPreviousPeek: true })
        this.handledScrollAnchors.add(anchor)
        return
      }
    }

    if (items.length === previousItemCount) {
      // Same row count but an unhandled anchor appeared (attribute added or a
      // morph replaced the node): anchor it once.
      const anchor = getUnanchoredScrollAnchor(items, this.handledScrollAnchors)

      if (anchor) {
        this.#scrollToElement(anchor, { align: "start" }, { keepPreviousPeek: true })
        this.handledScrollAnchors.add(anchor)
        return
      }
    }

    // Appends with no new anchor (and content-only updates) fall through:
    // keep following the end if we still are, otherwise just recommit state.
    if (this.mode === "following-bottom" && this.autoScrollValue) {
      this.#scrollToEnd({ behavior: "auto" })
    } else {
      this.#commitScrollState()
      this.#scheduleVisibilitySync()
    }
  }

  #handleResize() {
    this.layoutObserved = true
    if (!this.defaultScrollPositionApplied && this.#applyDefaultScrollPosition()) return
    if (this.place?.id && this.#goToPlace()) return

    if (this.mode === "following-bottom" && this.autoScrollValue) {
      this.#scrollToEnd({ behavior: "auto" })
      return
    }

    // Hold the anchored turn in place as content below it resizes (a reply
    // streaming in) - otherwise the shrinking content lets the browser clamp
    // scrollTop and the turn drops.
    const previousSpacerHeight = this.spacerHeight

    if (this.#reanchorToAnchoredMessage()) {
      // The reply streaming below the anchor consumes the tail spacer as it
      // grows. Once the last of it is gone the reply has filled the viewport
      // and the reader is at the live edge, so autoScroll hands off from the
      // anchor hold to following the bottom. Requiring the >0 -> 0 transition
      // keeps a turn taller than the viewport (placed with no spacer) held
      // instead of yanked to the end.
      if (this.autoScrollValue && previousSpacerHeight > 0 && this.spacerHeight === 0) {
        this.#scrollToEnd({ behavior: "auto" })
      }

      return
    }

    this.#scheduleStateCommit()
    this.#scheduleVisibilitySync()
  }

  /**
   * Schedules one resize pass per frame, however many observers fired (see
   * connect). The observers deliver right after the layout that resized, so
   * the position read here is the one that layout left (a clamp, a scroll
   * anchor): it becomes the baseline a release is measured from, since the
   * browser moved it, not the reader. A reader's own drag dispatches its
   * scroll event earlier in the frame, so its commit still sees the move.
   */
  #scheduleResize() {
    this.lastScrollTop = this.#viewport()?.scrollTop ?? this.lastScrollTop

    if (this.resizeFrame !== null) window.cancelAnimationFrame(this.resizeFrame)

    this.resizeFrame = window.requestAnimationFrame(() => {
      this.resizeFrame = null
      this.#handleResize()
    })
  }

  #applyDefaultScrollPosition() {
    if (!this.defaultScrollPositionValue || this.defaultScrollPositionApplied || this.itemCount === 0) {
      return false
    }

    let handled = this.#goToPlace()

    if (handled) {
      // The reader is where they were.
    } else if (this.defaultScrollPositionValue === "last-anchor") {
      const content = this.#content()
      const viewport = this.#viewport()
      const anchor = content && viewport
        ? getLastScrollAnchor(getMessageScrollerItems(content, this.#spacer()))
        : null

      if (!content || !viewport || !anchor) {
        handled = this.#scrollToEnd({ behavior: "auto" })
      } else {
        const anchorTop = getElementTop(anchor, viewport)
        const contentBottom = getContentBottom({ content, spacer: this.#spacer(), viewport })
        // A short last turn already fits below the anchor, so opening at the
        // end shows the whole turn without a blank gap beneath it.
        const lastTurnFits = contentBottom - anchorTop <= viewport.clientHeight

        handled = lastTurnFits
          ? this.#scrollToEnd({ behavior: "auto" })
          : this.#scrollToElement(anchor, { align: "start" }, { keepPreviousPeek: true })
      }
    } else {
      handled = this.defaultScrollPositionValue === "end"
        ? this.#scrollToEnd({ behavior: "auto" })
        : this.#scrollToStart({ behavior: "auto" })
    }

    if (!handled) return false

    // Final against a laid-out viewport. A controller can connect before the
    // page's render-blocking stylesheet lands (the document still loading),
    // when the viewport is not yet sized and has nothing to scroll: the
    // position is repeated on the first resize pass, and the opening hold
    // releases there instead.
    const laidOut = this.layoutObserved || document.readyState === "complete" || getMaxScrollTop(this.#viewport()) > 0
    if (laidOut) this.#markDefaultScrollPositionApplied()

    return true
  }

  // --- the reader's place, through a page that comes back ---

  /**
   * Where the reader is, when the opening position would lose it. A turn
   * held at the reading line, and a jump under way, are the scroller's
   * places and not the reader's.
   *
   * @returns {import("@poetry/controllers/helpers/reading_place").ReadingPlace | null}
   */
  #readingPlace() {
    if (this.place) return this.place

    const content = this.#content()
    const viewport = this.#viewport()
    const room = content ? getMaxScrollTop(viewport) : 0

    if (room <= SCROLL_POSITION_EPSILON || this.mode === "anchored-to-message" || this.mode === "settling-jump") return null
    if (this.mode === "following-bottom" || room - viewport.scrollTop <= this.scrollEdgeThresholdValue) {
      return this.defaultScrollPositionValue === "end" ? null : { end: true }
    }
    if (this.defaultScrollPositionValue === "start" && viewport.scrollTop <= SCROLL_POSITION_EPSILON) return null

    const row = getFirstVisibleMessageItem({ content, spacer: this.#spacer(), viewport })

    return row && {
      id: row.dataset.messageId, top: getElementViewportTop(row, viewport),
      last: this.unseen.last
    }
  }

  /**
   * Goes to where the reader was before the page came back.
   *
   * @returns {boolean} false with no such place, or its message gone
   */
  #goToPlace() {
    if (!this.place) return false

    this.placeTimeout ??= window.setTimeout(() => this.#releasePlace(), PLACE_SETTLE_DELAY)
    if (this.place.end) return this.#scrollToEnd({ behavior: "auto" })

    const row = this.#findMessageElement(this.place.id)
    const viewport = this.#viewport()

    if (!row) {
      this.#releasePlace()
      return false
    }

    this.#setTailSpacerHeight(0)
    this.streamingTurn = null
    this.#setMode("free-scrolling", { reason: "user-intent" })
    this.#scrollToPosition(viewport.scrollTop + getElementViewportTop(row, viewport) - this.place.top)
    this.#scheduleVisibilitySync()

    return true
  }

  /** Lets go of the place: the reader is there, or on their way elsewhere. */
  #releasePlace() {
    if (this.placeTimeout !== null) window.clearTimeout(this.placeTimeout)
    this.placeTimeout = null
    this.place = null
  }

  // --- prepend preservation ---

  #capturePrependAnchor() {
    const content = this.#content()
    const viewport = this.#viewport()

    if (!content || !viewport) {
      this.prependRestore = null
      return
    }

    const anchor = getFirstVisibleMessageItem({ content, spacer: this.#spacer(), viewport })

    this.prependRestore = anchor
      ? { element: anchor, viewportTop: getElementViewportTop(anchor, viewport) }
      : null
  }

  #restorePrependedAnchor() {
    const anchor = this.prependRestore
    const viewport = this.#viewport()

    if (!anchor || !viewport || !anchor.element.isConnected) return false

    // Compare the anchor relative to the VIEWPORT, not the content: native
    // scroll anchoring leaves the viewport-relative position unchanged, so
    // this is a no-op where the browser already handled the prepend and only
    // corrects the scroll where it did not (e.g. Safari) - without trusting a
    // capability flag, which some engines report incorrectly.
    const nextViewportTop = getElementViewportTop(anchor.element, viewport)
    const delta = nextViewportTop - anchor.viewportTop

    if (Math.abs(delta) <= SCROLL_POSITION_EPSILON) return false

    viewport.scrollTop += delta
    anchor.viewportTop = getElementViewportTop(anchor.element, viewport)
    this.#scheduleStateCommit()
    this.#scheduleVisibilitySync()

    return true
  }

  // --- the opening-position hold ---

  #markDefaultScrollPositionApplied() {
    this.defaultScrollPositionApplied = true

    if (!this.pendingScroll) return

    this.pendingScroll = false
    this.#writePendingScroll()
  }

  #writePendingScroll() {
    for (const element of [this.element, this.#viewport()]) {
      if (!element) continue

      if (this.pendingScroll) element.setAttribute(HOLD_ATTRIBUTE, "")
      else element.removeAttribute(HOLD_ATTRIBUTE)
    }
  }

  // A Turbo morph re-stamps the server-rendered attribute onto the live
  // elements after the position already applied: strip it. Never re-add
  // through this path - an inline script that scrolled and released the
  // hold before connect must keep its release.
  #observePendingScroll(viewport) {
    if (typeof MutationObserver === "undefined") return

    this.pendingScrollObserver = new MutationObserver(() => {
      if (!this.pendingScroll) this.#writePendingScroll()
    })

    for (const element of [this.element, viewport]) {
      this.pendingScrollObserver.observe(element, {
        attributes: true,
        attributeFilter: [HOLD_ATTRIBUTE]
      })
    }
  }

  // --- scroll commands (mechanics, split from the policy above as in source) ---

  #setAutoScrolling(autoscrolling) {
    if (this.autoscrollingTimeout !== null) {
      window.clearTimeout(this.autoscrollingTimeout)
      this.autoscrollingTimeout = null
    }

    if (this.autoscrolling !== autoscrolling) {
      this.autoscrolling = autoscrolling
      this.#commitScrollState()
    }

    if (autoscrolling) {
      this.autoscrollingTimeout = window.setTimeout(() => {
        this.autoscrollingTimeout = null
        this.autoscrolling = false
        this.#commitScrollState()
      }, AUTOSCROLLING_CLEAR_DELAY)
    }
  }

  // Tail spacer: fakes scroll room below a short anchored turn. Clamped >= 0,
  // ceil'd; visible it gets a negative marginTop compensating the content
  // flex gap so it adds no phantom row gap; hidden at 0.
  #setTailSpacerHeight(height) {
    if (!this.#spacer()) return

    const nextHeight = Math.max(0, Math.ceil(height))

    if (this.spacerHeight === nextHeight) return

    this.spacerHeight = nextHeight
    this.#writeTailSpacer()
  }

  /** Gives the tail spacer the height it stands at. */
  #writeTailSpacer() {
    const spacer = this.#spacer()

    if (!spacer) return

    spacer.hidden = this.spacerHeight === 0
    spacer.style.height = `${this.spacerHeight}px`
    spacer.style.marginTop = this.spacerHeight > 0 ? `${-this.spacerGap}px` : ""
  }

  // A smooth jump lands at once where motion is reduced: the system's
  // preference, or data-motion on <html> (helpers/motion.js). Follow moves
  // are already behavior: auto in source - this only downgrades requested
  // smooth jumps.
  #resolveBehavior(behavior) {
    return behavior === "smooth" && prefersReducedMotion() ? "auto" : behavior
  }

  #scrollToPosition(scrollTop, { behavior = "auto", autoscrolling = false } = {}) {
    const viewport = this.#viewport()

    if (!viewport) return

    const nextScrollTop = Math.max(0, scrollTop)

    // Scrolls within epsilon snap without animating (zoom/HiDPI rounding).
    if (Math.abs(viewport.scrollTop - nextScrollTop) <= SCROLL_POSITION_EPSILON) {
      viewport.scrollTop = nextScrollTop
      this.#commitScrollState()
      return
    }

    if (autoscrolling) this.#setAutoScrolling(true)

    if (typeof viewport.scrollTo === "function") {
      viewport.scrollTo({ top: nextScrollTop, behavior: this.#resolveBehavior(behavior) })
    } else {
      viewport.scrollTop = nextScrollTop
    }

    this.#scheduleStateCommit()
  }

  #scrollToStart({ behavior = "auto" } = {}) {
    if (!this.#viewport()) return false

    this.#setTailSpacerHeight(0)
    this.streamingTurn = null
    this.#setMode("free-scrolling", { reason: "user-intent" })
    this.#scrollToPosition(0, { behavior })
    this.#scheduleVisibilitySync()

    return true
  }

  #scrollToEnd({ behavior = "auto" } = {}) {
    const viewport = this.#viewport()

    if (!viewport) return false

    this.#setTailSpacerHeight(0)
    this.streamingTurn = null
    this.#setMode(this.autoScrollValue ? "following-bottom" : "free-scrolling", {
      reason: "user-intent"
    })
    this.#scrollToPosition(getMaxScrollTop(viewport), { autoscrolling: true, behavior })
    this.#scheduleVisibilitySync()

    return true
  }

  #scrollToElement(element, { align = "start", behavior = "auto", scrollMargin = this.scrollMarginValue } = {}, { keepPreviousPeek = false } = {}) {
    const content = this.#content()
    const viewport = this.#viewport()

    if (!content || !viewport || !content.contains(element)) return false

    this.#releasePlace()
    const scrollTop = getElementScrollTop({
      align,
      element,
      // keepPreviousPeek adds the peek to the start margin - the reading line.
      scrollMargin: keepPreviousPeek ? scrollMargin + this.scrollPreviousItemPeekValue : scrollMargin,
      spacer: this.#spacer(),
      viewport
    })

    const nextSpacerHeight = getTailSpacerHeight({
      content,
      scrollTop,
      spacer: this.#spacer(),
      viewport
    })

    this.#setTailSpacerHeight(nextSpacerHeight)
    // Seed the prepend anchor with the jump target so a prepend landing before
    // this scroll settles still preserves the jumped-to row; once settled,
    // syncAfterScroll re-captures it from the first visible row.
    this.prependRestore = {
      element,
      viewportTop: getElementViewportTop(element, viewport)
    }

    this.streamingTurn = keepPreviousPeek ? element : null
    this.#setMode(keepPreviousPeek ? "anchored-to-message" : "settling-jump")

    this.#scrollToPosition(scrollTop, { behavior })
    this.#scheduleVisibilitySync()

    return true
  }

  // Re-run the anchored placement (recompute spacer + scrollTop) so the turn
  // holds the reading line as content below it grows or shrinks.
  #reanchorToAnchoredMessage() {
    const element = this.streamingTurn

    if (!element || !element.isConnected || this.mode !== "anchored-to-message") {
      return false
    }

    return this.#scrollToElement(element, { align: "start" }, { keepPreviousPeek: true })
  }

  // The target row may not be mounted yet (async transcript / lazy frame).
  // A miss on an empty transcript queues the request, flushed on the next
  // content change. An explicit jump marks the mount default as applied so
  // defaultScrollPosition does not override it.
  #scrollToMessage(messageId, options) {
    const element = this.#findMessageElement(messageId)

    if (!element) {
      if (this.itemCount === 0) {
        this.pendingScrollToMessage = { messageId, options }
        this.#markDefaultScrollPositionApplied()

        return true
      }

      return false
    }

    this.#markDefaultScrollPositionApplied()

    if (this.#scrollToElement(element, options)) {
      this.pendingScrollToMessage = null
      return true
    }

    this.pendingScrollToMessage = { messageId, options }

    return true
  }

  #flushPendingScrollToMessage() {
    const pending = this.pendingScrollToMessage

    if (!pending) return false

    const element = this.#findMessageElement(pending.messageId)

    if (!element) return false

    if (!this.#scrollToElement(element, pending.options)) return false

    this.pendingScrollToMessage = null
    this.#markDefaultScrollPositionApplied()

    return true
  }

  // Rows register through the DOM, not a Map: look the id up in DOM order.
  #findMessageElement(messageId) {
    const content = this.#content()

    if (!content || !messageId) return null

    for (const item of getMessageScrollerItems(content, this.#spacer())) {
      if (item.dataset.messageId === messageId) return item
    }

    return null
  }
}
