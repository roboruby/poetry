import { Controller } from "@hotwired/stimulus"
import { directionOf } from "@poetry/controllers/helpers/direction"
import { isImeKeydown } from "@poetry/controllers/helpers/escape"
import { setState } from "@poetry/controllers/helpers/state"
import { enterPresence, exitPresence, flushPendingExits } from "@poetry/controllers/helpers/presence"
import { useBeforeCache } from "@poetry/controllers/behaviors/before_cache"
import { useListen } from "@poetry/controllers/behaviors/listen"
import { placeInMorphs } from "@poetry/controllers/helpers/morph_panels"
import { scopeOf, teardown } from "@poetry/controllers/helpers/scope"

const TRIGGER_SELECTOR = '[data-slot="navigation-menu-trigger"]'
const PANEL_SELECTOR = '[data-slot="navigation-menu-content"]'
const ITEM_SELECTOR = '[data-slot="navigation-menu-item"]'
const POSITIONER_SELECTOR = '[data-slot="navigation-menu-positioner"]'
const POPUP_SELECTOR = '[data-slot="navigation-menu-popup"]'
const VIEWPORT_SELECTOR = '[data-slot="navigation-menu-viewport"]'

/**
 * The NavigationMenu coordinator (the viewport=false mode): a
 * DISCLOSURE BAR, not a menu - Tab moves through triggers and links
 * normally, arrows are convenience navigation, nothing traps. Each item's
 * panel is its own popup positioned under the item; this controller owns
 * what per-item popovers can't: ONE panel open at a time, hover intent
 * (open/close delays so diagonal travel into a panel doesn't flicker),
 * Esc + focus-out + outside-press closing, and the vocabulary writes
 * (data-popup-open on the trigger - the chevron's rotation hook - and the
 * presence-driven open/closed pair on the panel).
 *
 * THE VIEWPORT MODE: when the markup ships the shared
 * positioner > popup > viewport shell (viewport: true), panels are
 * lazily ADOPTED into the viewport on first activation (the Rails
 * stand-in for a portal - server-rendered content stays in
 * place until JS activates) and the composite MORPHS: the popper
 * re-anchors to the active trigger (full floating-ui) while CSS
 * transitions the positioner's insets, the popup's --popup-width/height
 * pin old -> new across two frames so width/height transition, panels
 * slide by data-activation-direction (new trigger vs old - travel
 * direction drives the slide), and data-instant suppresses transitions
 * on cold opens. Vars reset to auto after the animations finish (the
 * auto-size reset via getAnimations().finished).
 */
export default class NavigationMenuController extends Controller {
  static values = {
    // How long the pointer must rest on a trigger, in milliseconds, before its
    // panel opens.
    openDelay: { type: Number, default: 50 },
    // How long after the pointer leaves, in milliseconds, before the panel closes.
    closeDelay: { type: Number, default: 150 }
  }

  #openValue = null
  #arrived = false // the open panel was opened by the pointer's arrival, not yet by a press
  #timer = null
  #cancelExit = new Map() // value -> abandon-this-panel's-exit (per panel, not global)
  #cancelPopupExit = null // abandon the shared popup's exit, while one runs
  #unlistenOutsidePress = null
  #sizeGeneration = 0

  /**
   * Subscribes the before-cache close (the body comment holds the zombie
   * rules).
   */
  connect() {
    // Close before Turbo snapshots: an open panel serialized into the
    // cache restores with data-open (viewport-mode panels also serialize
    // adopted into the shared viewport). The explicit flush completes the
    // exit THIS close just started, regardless of listener order (the
    // dismissable layer's pattern).
    useBeforeCache(this, () => {
      if (this.#openValue === null) return
      this.#clearTimer()
      this.#close()
      flushPendingExits()
    })

    scopeOf(this).defer(placeInMorphs(this.element, {
      active: () => Boolean(this.#viewport()?.querySelector(PANEL_SELECTOR)),
      place: (served, hold) => this.#placeServed(served, hold),
      close: () => {
        this.#clearTimer()
        this.#close()
        flushPendingExits()
      }
    }))

    // A morph or stream that removes the OPEN trigger's item takes the
    // per-item panel with it but leaves an adopted viewport panel behind,
    // and either way the bar still counts itself open: close as if the
    // trigger had been dismissed, and drop any adopted panel no trigger
    // owns any more.
    if (typeof MutationObserver !== "undefined") {
      const observer = new MutationObserver(() => this.#reconcileRemovedItems())

      observer.observe(this.element, { childList: true, subtree: true })
      scopeOf(this).defer(() => observer.disconnect())
    }
  }

  /**
   * Clears the timer and tears the scope down (the outside-press and
   * before-cache listeners, the items observer).
   */
  disconnect() {
    this.#clearTimer()
    this.#unbindOutsidePress()
    teardown(this)
  }

  /**
   * Each trigger's click action - immediate, cancels hover intent. A
   * pointer that presses a trigger has arrived on it first, and its
   * arrival may have opened the panel already: that press agrees with it
   * and leaves the panel open, and the next one closes it. A click with no
   * pointer behind it (a key, a script) says what it wants by itself.
   *
   * @param {MouseEvent} event
   */
  toggle(event) {
    const value = this.#valueFrom(event)
    if (value === null || this.#disabled(value)) return

    this.#clearTimer()
    if (this.#openValue !== value) {
      this.#open(value)
    } else if (this.#arrived && event.detail > 0) {
      this.#arrived = false
    } else {
      this.#close()
    }
  }

  /**
   * Each ITEM's pointerenter action (the panel lives inside its item, so
   * moving into the panel never schedules a close): arms hover intent -
   * instant switch while the bar is already open, the open delay on cold
   * entry. Touch is click's job.
   *
   * @param {PointerEvent} event
   */
  scheduleOpen(event) {
    if (event.pointerType === "touch") return // touch is click's job

    const value = this.#valueFrom(event)
    if (value === null || this.#disabled(value)) return
    if (value === this.#openValue) {
      this.#clearTimer() // re-entering the open item cancels a pending close
      return
    }

    // Instant switch while the bar is already open (the mega-menu feel);
    // intent delay only on cold entry.
    this.#schedule(() => {
      this.#open(value)
      this.#arrived = true
    }, this.#openValue === null ? this.openDelayValue : 0)
  }

  /**
   * Each ITEM's pointerleave action: arms the close grace.
   *
   * @param {PointerEvent} event
   */
  scheduleClose(event) {
    if (event.pointerType === "touch") return
    if (this.#openValue === null) return

    this.#schedule(() => this.#close(), this.closeDelayValue)
  }

  /**
   * The shared positioner's pointerenter action - in viewport mode the
   * panel no longer lives inside its item, so entering the popup must
   * cancel a pending close.
   */
  cancelClose() {
    this.#clearTimer()
  }

  /**
   * The root's keydown action: Escape closes and refocuses the trigger;
   * ArrowLeft/Right move between the bar's stops (triggers and top-level
   * links), each to the stop on its side: under dir="rtl" the next one is
   * to the left.
   *
   * @param {KeyboardEvent} event
   */
  keydown(event) {
    if (event.key === "Escape") {
      if (isImeKeydown(event)) return
      if (this.#openValue === null) return

      const trigger = this.#triggerFor(this.#openValue)
      this.#close()
      trigger?.focus()
      event.preventDefault()
      return
    }

    // ArrowDown on a trigger opens its panel and is consumed; focus stays
    // on the trigger (Tab enters the panel). A top-level link is not a
    // trigger and keeps the key.
    if (event.key === "ArrowDown") {
      const trigger = event.target instanceof Element ? event.target.closest(TRIGGER_SELECTOR) : null
      const value = this.#valueFrom(event)
      if (!trigger || value === null || this.#disabled(value)) return

      event.preventDefault()
      this.#clearTimer()
      if (this.#openValue !== value) this.#open(value)
      return
    }

    if (event.key !== "ArrowLeft" && event.key !== "ArrowRight") return

    const stops = this.#arrowStops()
    const index = stops.indexOf(event.target)
    if (index === -1) return

    const onward = directionOf(this.element) === "rtl" ? "ArrowLeft" : "ArrowRight"
    const next = stops[index + (event.key === onward ? 1 : -1)]
    if (!next) return

    event.preventDefault()
    next.focus()
  }

  /**
   * The root's focusout action - a disclosure closes when focus leaves it
   * entirely (never traps).
   *
   * @param {FocusEvent} event
   */
  focusLeft(event) {
    const next = event.relatedTarget

    if (next instanceof Element && this.element.contains(next)) return

    this.#clearTimer()
    this.#close()
  }

  #open(value) {
    if (this.#openValue === value) return

    const previous = this.#openValue
    let from = null
    if (this.#viewport()) this.#stampDirection(previous, value)
    // A popup still on its way out is drawn already: it changes its panel as
    // an open one does, and comes back from where it is.
    if (this.#viewport() && (previous !== null || this.#cancelPopupExit)) {
      // The popup is as large as the panel in it, and a panel is lifted out
      // of flow as its exit begins: the size the popup changes from is read
      // while the panel that is leaving still gives it one. Read after, an
      // auto-sized popup measures 0 by 0 and grows out of nothing.
      from = this.#popupSize()
    }
    if (previous !== null) this.#hidePanel(previous)

    this.#openValue = value
    this.#arrived = false
    const trigger = this.#triggerFor(value)
    const panel = this.#panelFor(value)

    if (trigger) {
      trigger.setAttribute("aria-expanded", "true")
      setState(trigger, "popup-open")
      setState(trigger, "open")
    }
    if (panel) {
      // Re-opening THIS panel mid-close: abandon only its own exit (a
      // sibling's pending exit must still run onRemove and hide it).
      this.#cancelExit.get(value)?.()
      this.#cancelExit.delete(value)
      if (this.#viewport()) {
        this.#showInViewport(panel, trigger, from)
      } else {
        panel.hidden = false
        enterPresence(panel)
      }
    }
    this.#bindOutsidePress()
  }

  /**
   * Before a morph: the server renders every panel in its item. Those
   * this bar has adopted are put in the server's viewport, in the same
   * order, and the shell around them keeps the size and the place it was
   * given.
   *
   * @param {Element} served - the server's root
   * @param {(part: Element) => void} hold - keeps the state of a part
   */
  #placeServed(served, hold) {
    const viewport = served.querySelector(VIEWPORT_SELECTOR)
    const adopted = [...this.#viewport().querySelectorAll(PANEL_SELECTOR)]
    if (!viewport) return

    for (const panel of adopted) {
      const next = panel.id ? served.querySelector(`#${CSS.escape(panel.id)}`) : null
      if (!next) continue

      viewport.append(next)
      hold(panel)
    }
    for (const selector of [POSITIONER_SELECTOR, POPUP_SELECTOR]) hold(this.element.querySelector(selector))
    for (const trigger of this.#triggers()) hold(trigger)
  }

  /**
   * Every trigger of the bar.
   *
   * @returns {Element[]}
   */
  #triggers() {
    return [...this.element.querySelectorAll(TRIGGER_SELECTOR)]
  }

  #reconcileRemovedItems() {
    const viewport = this.#viewport()
    if (viewport) {
      for (const panel of viewport.querySelectorAll("[data-viewport-panel]")) {
        if (!this.#ownerOf(panel)) panel.remove()
      }
    }
    if (this.#openValue === null || this.#triggerFor(this.#openValue)) return

    this.#clearTimer()
    this.#close()
  }

  // The trigger whose aria-controls names this adopted panel, if it still
  // exists.
  #ownerOf(panel) {
    if (!panel.id) return null

    return this.#triggers()
      .find((trigger) => trigger.getAttribute("aria-controls") === panel.id) ?? null
  }

  #close() {
    if (this.#openValue === null) return

    const panel = this.#panelFor(this.#openValue)
    if (panel && this.#viewport()) this.#holdPopup(panel)
    this.#hidePanel(this.#openValue)
    this.#openValue = null
    this.#unbindOutsidePress()
    this.#closeViewport(panel)
  }

  // -- the morphing viewport -----------------------------------------------

  #viewport() {
    return this.element.querySelector(VIEWPORT_SELECTOR)
  }

  // from: the size the popup is drawn at, with the panel that is leaving
  // or on its own way out; null on a cold open.
  #showInViewport(panel, trigger, from) {
    const viewport = this.#viewport()
    const positioner = this.element.querySelector(POSITIONER_SELECTOR)
    const popup = this.element.querySelector(POPUP_SELECTOR)
    const cold = from === null
    this.#cancelPopupExit?.()
    this.#cancelPopupExit = null

    // Lazy adoption: the server-rendered panel moves from its item into
    // the shared viewport on FIRST activation (the portal's Rails
    // stand-in - no-JS content stays in place until JS activates).
    if (panel.parentElement !== viewport) {
      panel.setAttribute("data-viewport-panel", "")
      viewport.appendChild(panel)
    }

    // The size choreography: pin the popup to the OLD size (read before
    // the outgoing panel began to leave), reveal the new panel, measure
    // its natural size (it sizes intrinsically), then pin the NEW size a
    // frame later so width/height transition.
    //
    // The starting style goes on while the panel is still display:none, so
    // the measure's style flush computes it as the panel's FIRST style. Put
    // on after the flush, a panel that is drawn at rest would move toward
    // its starting style and turn back two frames later.
    const fresh = panel.hidden
    if (fresh) panel.setAttribute("data-starting-style", "")
    panel.hidden = false
    const nextWidth = panel.offsetWidth
    const nextHeight = panel.offsetHeight

    if (cold) {
      this.#stampInstant(positioner, popup) // no transition on a cold open
      this.#pinSize(positioner, popup, nextWidth, nextHeight)
      this.#scheduleSizeReset(positioner, popup)
    } else {
      // Pin old, pin new a frame later (the width/height transition), and
      // only THEN arm the settle reset - armed alongside the OLD pin it
      // samples getAnimations before the transition exists, resets to auto
      // synchronously, and the late new-size pin sticks forever (the D3
      // Chrome-proof catch: the morph never ran).
      // A close, or a newer change, in those two frames has the last word.
      const generation = ++this.#sizeGeneration
      this.#pinSize(positioner, popup, from.width, from.height)
      this.#nextFrame(() => {
        if (generation !== this.#sizeGeneration) return

        this.#pinSize(positioner, popup, nextWidth, nextHeight)
        this.#nextFrame(() => {
          if (generation === this.#sizeGeneration) this.#scheduleSizeReset(positioner, popup)
        })
      })
    }

    // A cold open enters the popup too, and for the same reason its
    // starting style is on before the positioner is unhidden. A popup that
    // is already open only changes its panel.
    if (cold) enterPresence(popup)
    else setState(popup, "open")
    positioner.hidden = false
    enterPresence(panel)
    // A panel shown again while it is still leaving runs on from where it is.
    if (!fresh) panel.removeAttribute("data-starting-style")
    this.#anchorPopper(trigger)
  }

  // The popup's box as it is laid out now.
  #popupSize() {
    const popup = this.element.querySelector(POPUP_SELECTOR)
    return { width: popup.offsetWidth, height: popup.offsetHeight }
  }

  // Holds the popup as it is drawn, before the panel in it begins to
  // leave. A panel that leaves is lifted out of flow, and a popup sized by
  // it would fall to nothing with its exit still to run. The way the last
  // change of panel traveled is over: a panel that closes with its popup
  // goes with it, and slides nowhere of its own.
  #holdPopup(panel) {
    const { width, height } = this.#popupSize()
    this.#sizeGeneration += 1 // a reset still to come would let go of it
    this.#pinSize(
      this.element.querySelector(POSITIONER_SELECTOR), this.element.querySelector(POPUP_SELECTOR), width, height
    )
    panel.removeAttribute("data-activation-direction")
  }

  // The popup leaves through the presence helper, in the ending style its
  // theme gives it, and the positioner is hidden once it has. A theme that
  // gives it none has nothing to run, though the dictionary declares a
  // transition that would be waited for, and the positioner is hidden at
  // once; so is one whose panel left the page with its trigger.
  #closeViewport(panel) {
    const positioner = this.element.querySelector(POSITIONER_SELECTOR)
    const popup = this.element.querySelector(POPUP_SELECTOR)
    if (!positioner || positioner.hidden) return

    const hide = () => {
      this.#cancelPopupExit = null
      positioner.hidden = true
      this.#pinAuto(positioner, popup)
    }
    const cancel = exitPresence(popup, { onRemove: hide })
    if (positioner.hidden) return

    if (panel && this.#leaves(popup)) {
      this.#cancelPopupExit = cancel
    } else {
      cancel()
      hide()
    }
  }

  // Whether the popup runs anything on its way out but a change of size,
  // which a change of panel may have left behind. Where the browser cannot
  // say, what the styles declare is waited for.
  #leaves(popup) {
    if (typeof popup.getAnimations !== "function") return true

    return popup.getAnimations().some((animation) => !["width", "height"].includes(animation.transitionProperty))
  }

  // The popper (full floating-ui) re-anchors to the active
  // trigger; the positioner's inset transition gives the slide.
  #anchorPopper(trigger) {
    if (!trigger) return

    const popper =
      this.application.getControllerForElementAndIdentifier(this.element, "poetry--core--popper")
    popper?.setAnchorElement(trigger)
  }

  // data-activation-direction: which way the activation traveled (the new
  // trigger relative to the old); outgoing AND incoming panels wear it so
  // the starting/ending-style slides read one direction. An activation that
  // came from no other trigger, or from one straight above or below,
  // traveled neither way: what an earlier change left on the panels is
  // taken off, or a panel opened by itself would slide in from the side
  // that change went.
  #stampDirection(previousValue, nextValue) {
    const previous = previousValue === null ? null : this.#triggerFor(previousValue)
    const next = this.#triggerFor(nextValue)
    const delta = previous && next ? next.getBoundingClientRect().left - previous.getBoundingClientRect().left : 0

    for (const value of [previousValue, nextValue]) {
      const panel = value === null ? null : this.#panelFor(value)
      if (delta === 0) panel?.removeAttribute("data-activation-direction")
      else panel?.setAttribute("data-activation-direction", delta > 0 ? "right" : "left")
    }
  }

  // Pin the shared size vars (popup + positioner move together).
  #pinSize(positioner, popup, width, height) {
    popup.style.setProperty("--popup-width", `${width}px`)
    popup.style.setProperty("--popup-height", `${height}px`)
    positioner.style.setProperty("--positioner-width", `${width}px`)
    positioner.style.setProperty("--positioner-height", `${height}px`)
  }

  // The auto-size reset: once the morph settles the vars return
  // to auto, so later content growth isn't clipped. A newer activation
  // cancels a stale reset (the generation counter).
  #scheduleSizeReset(positioner, popup) {
    const generation = ++this.#sizeGeneration
    const reset = () => {
      if (generation !== this.#sizeGeneration) return

      this.#pinAuto(positioner, popup)
    }

    if (typeof popup.getAnimations === "function") {
      const animations = popup.getAnimations()
      if (animations.length > 0) {
        Promise.allSettled(animations.map((animation) => animation.finished)).then(reset)
        return
      }
    }
    reset()
  }

  #pinAuto(positioner, popup) {
    popup.style.setProperty("--popup-width", "auto")
    popup.style.setProperty("--popup-height", "auto")
    positioner.style.setProperty("--positioner-width", "auto")
    positioner.style.setProperty("--positioner-height", "auto")
  }

  // data-instant suppresses the positioner/popup transitions for one
  // painted frame (cold opens must not animate from nothing).
  #stampInstant(positioner, popup) {
    positioner.setAttribute("data-instant", "")
    popup.setAttribute("data-instant", "")
    this.#nextFrame(() => this.#nextFrame(() => {
      positioner.removeAttribute("data-instant")
      popup.removeAttribute("data-instant")
    }))
  }

  #nextFrame(callback) {
    if (typeof requestAnimationFrame === "function") requestAnimationFrame(callback)
    else callback()
  }

  #hidePanel(value) {
    const trigger = this.#triggerFor(value)
    const panel = this.#panelFor(value)

    if (trigger) {
      trigger.setAttribute("aria-expanded", "false")
      setState(trigger, "popup-closed")
      setState(trigger, "closed")
    }
    if (panel) {
      this.#cancelExit.set(value, exitPresence(panel, {
        onRemove: () => {
          panel.hidden = true
          this.#cancelExit.delete(value)
        }
      }))
    }
  }

  // Outside press closes - bound only while open (no idle listener).
  #bindOutsidePress() {
    if (this.#unlistenOutsidePress) return

    this.#unlistenOutsidePress = useListen(this, document, "pointerdown", (event) => {
      // The dismissable layer's press rules: a disconnected target says
      // nothing about WHERE the press landed (the false-dismiss class);
      // composedPath is fixed at dispatch, so a press on a node an inner
      // handler removed still counts as inside; and the top layer
      // (toasts) sits above every dismissal surface by fiat.
      if (!(event.target instanceof Element) || !event.target.isConnected) return
      if (event.composedPath().includes(this.element)) return
      if (event.target.closest("[data-poetry-top-layer]")) return

      this.#clearTimer()
      this.#close()
    })
  }

  #unbindOutsidePress() {
    this.#unlistenOutsidePress?.()
    this.#unlistenOutsidePress = null
  }

  #schedule(action, delay) {
    this.#clearTimer()
    this.#timer = window.setTimeout(() => {
      this.#timer = null
      action()
    }, delay)
  }

  #clearTimer() {
    if (this.#timer === null) return

    window.clearTimeout(this.#timer)
    this.#timer = null
  }

  #valueFrom(event) {
    const origin = event.target instanceof Element ? event.target : null
    const item = origin?.closest(ITEM_SELECTOR)

    return item?.dataset.value ?? null
  }

  #triggerFor(value) {
    return this.#itemFor(value)?.querySelector(TRIGGER_SELECTOR) ?? null
  }

  // A disabled trigger (native disabled, data-disabled) never opens its
  // panel - not by click, not by hover - and the arrows step over it.
  #disabled(value) {
    return this.#triggerFor(value)?.disabled === true
  }

  // An adopted panel (viewport mode) no longer lives inside its item -
  // the trigger's aria-controls id finds it wherever it moved.
  #panelFor(value) {
    const inItem = this.#itemFor(value)?.querySelector(PANEL_SELECTOR)
    if (inItem) return inItem

    const id = this.#triggerFor(value)?.getAttribute("aria-controls")
    return id ? document.getElementById(id) : null
  }

  #itemFor(value) {
    return [...this.element.querySelectorAll(ITEM_SELECTOR)]
      .find((item) => item.dataset.value === value) ?? null
  }

  // Arrow stops: every enabled trigger and top-level link in the bar, DOM order.
  #arrowStops() {
    return [...this.element.querySelectorAll(
      `${TRIGGER_SELECTOR}, [data-slot="navigation-menu-list"] > ${ITEM_SELECTOR} > a`
    )].filter((stop) => !stop.disabled)
  }
}
