// useOverlay: the popup machine the layered overlays share (popover,
// menu, select, combobox): show and hide sequencing, the late portal on
// reconcile, the layer tokens, the dismiss, interact-outside and
// auto-focus vetoes, and the focus-restore suppression rule. The
// policies that make each component itself stay in the controller and
// come in as hooks: how the content and the trigger resolve, which
// layers go on, what happens on open, what to settle before a hide, how
// the open event reads. Rendered markup and sequencing are what the six
// controllers did by hand; this is the skeleton, not the product.
import { useTimeout } from "@poetry/controllers/behaviors/interval"
import { useLayers } from "@poetry/controllers/behaviors/layers"
import { useListen, usePartListeners } from "@poetry/controllers/behaviors/listen"
import { usePortal } from "@poetry/controllers/behaviors/portal"
import { usePresence } from "@poetry/controllers/behaviors/presence"
import { resolvePortalContainer } from "@poetry/controllers/helpers/portal"
import { setState, stateOf } from "@poetry/controllers/helpers/state"

const POPPER_STRATEGY = "data-poetry--core--popper-strategy-value"
const DISMISS_EVENT = "poetry--core--dismissable:dismiss"
const INTERACT_OUTSIDE_EVENT = "poetry--core--dismissable:interact-outside"
const MOUNT_AUTO_FOCUS_EVENT = "poetry--core--focus-scope:mount-auto-focus"
const UNMOUNT_AUTO_FOCUS_EVENT = "poetry--core--focus-scope:unmount-auto-focus"

/**
 * The overlay machine for one controller, over the controller's
 * current scope (its behaviors tear down with `teardown(controller)`).
 *
 * @param {Object} controller - the Stimulus controller instance; reads
 *   and writes `openValue`, dispatches through `controller.dispatch`
 * @param {Object} options
 * @param {() => Element | null} options.content - the popup element
 * @param {() => Element | null} options.trigger - the element whose
 *   press toggles the popup, the interact-outside veto's inside
 * @param {() => Element | null} [options.expander] - the element that
 *   carries aria-expanded and the popup-open state; the trigger by default
 * @param {string[]} options.layers - the layer controllers the content
 *   wears while open
 * @param {string} options.eventPrefix - the prefix of the open and closed events
 * @param {() => boolean} [options.modal] - whether the popup is modal;
 *   decides the suppression of focus restore after an outside press
 * @param {boolean} [options.reasons=false] - whether the content carries
 *   data-open-reason and data-open-seed while open
 * @param {boolean} [options.expandedWhenPresent=false] - write
 *   aria-expanded only when the expander already carries it
 * @param {boolean} [options.vetoMountAutoFocus=false] - keep focus-scope
 *   from moving focus on mount (the controller places it itself)
 * @param {(content: Element) => Array<() => void>} [options.listen] -
 *   the controller's own listeners on the content, on each content the
 *   root comes to have; returns what removes them
 * @param {(content: Element) => void} [options.activateLayers] - writes
 *   the layer values before the tokens go on; the tokens go on either way
 * @param {(content: Element, strategy: string) => void} [options.strategy]
 *   - writes the popper strategy; the root's attribute by default
 * @param {(content: Element, open: Object) => void} [options.onOpen] -
 *   runs on the microtask after a show, before the open event
 * @param {(reason: string, seed: string | null) => Object} [options.openDetail]
 *   - the open event's detail
 * @param {(content: Element, reason: string) => void} [options.beforeHide]
 *   - settles what a hide must settle first (sub levels, a typeahead)
 * @param {(content: Element) => void} [options.beforeExit] - runs after
 *   the state flips closed and before the exit presence starts
 * @param {(content: Element) => void} [options.onHidden] - runs once the
 *   exit finished and the content is home, before the closed event
 * @param {(content: Element) => void} [options.onPinned] - runs after the
 *   late portal of content that was open at connect (a server-rendered
 *   open), once it sits where an open on a press would have put it
 * @param {(origin: Element) => boolean} [options.insideAlso] - more
 *   elements an outside press must not dismiss from (a chips field)
 * @param {(node: Element) => Element | null} [options.levelTrigger] - the
 *   trigger of a level wired with wireLevel (a submenu's sub-trigger): a
 *   press on it is that level's toggle, not an outside press
 * @param {(event: Event) => void} [options.onDismiss] - sees every
 *   dismiss event on the content before the machine acts
 * @param {boolean} [options.returnLostFocus=false] - after a press
 *   outside closed the popup, follow the press to its end and give
 *   focus found on nothing, or still in the closed popup, to the trigger,
 *   or to the expander where there is no trigger
 * @param {(target: Element, escaped: boolean) => void} [options.onDismissElsewhere]
 *   - a dismiss from a node inside the content that is not the content
 * @returns {Object} the machine: connect, show, hide, isOpen, portalPinned
 */
export function useOverlay(controller, options) {
  const presence = usePresence(controller)
  const portal = usePortal(controller)
  const layers = useLayers(controller)
  const element = controller.element
  const content = options.content
  const trigger = options.trigger
  const expander = options.expander ?? trigger
  const modal = options.modal ?? (() => false)
  const setStrategy = options.strategy ?? ((_content, strategy) => element.setAttribute(POPPER_STRATEGY, strategy))
  const openDetail = options.openDetail ?? ((reason, seed) => (seed ? { reason, seed } : { reason }))

  let connected = false
  let suppressRestore = false

  const isOpen = () => {
    const node = content()

    return Boolean(node) && stateOf(node) === "open"
  }

  const activateLayers = (node) => {
    options.activateLayers?.(node)
    layers.activate(node, options.layers)
  }

  // The reconcile path portals ONE FRAME LATE: connect order within a
  // boot is unordered, and portaling before the sibling popper's connect
  // would rob it of its content target before it could cache the node.
  const portalPinned = (node) => {
    window.requestAnimationFrame(() => {
      if (!connected || !isOpen()) return

      portal.portal(node, { container: resolvePortalContainer(element) })
      setStrategy(node, "absolute")
      options.onPinned?.(node)
    })
  }

  const show = (reason, { seed = null, focus = true } = {}) => {
    const node = content()

    if (!node || isOpen()) return

    wire(node)
    presence.cancel(node)
    suppressRestore = false

    const opener = expander()

    // Portal-on-open: move BEFORE the enter presence (reparenting
    // mid-animation restarts it), re-anchor absolute - static under
    // compositor scroll, transform-immune.
    portal.portal(node, { container: resolvePortalContainer(element) })
    setStrategy(node, "absolute")

    node.hidden = false
    if (options.reasons) {
      node.setAttribute("data-open-reason", reason)
      if (seed) node.setAttribute("data-open-seed", seed)
      else node.removeAttribute("data-open-seed")
    }
    if (opener && (!options.expandedWhenPresent || opener.hasAttribute("aria-expanded"))) {
      opener.setAttribute("aria-expanded", "true")
    }
    if (opener) setState(opener, "popup-open")
    presence.enter(node)
    activateLayers(node)
    controller.openValue = true

    queueMicrotask(() => {
      if (!isOpen()) return

      options.onOpen?.(node, { reason, seed, focus })
      controller.dispatch("open", { prefix: options.eventPrefix, detail: openDetail(reason, seed) })
    })
  }

  const hide = (reason, { restoreFocus = true } = {}) => {
    const node = content()

    if (!node || !isOpen()) return

    options.beforeHide?.(node, reason)
    suppressRestore = !restoreFocus || (reason === "outside-press" && !modal())

    const opener = expander()

    if (opener && (!options.expandedWhenPresent || opener.hasAttribute("aria-expanded"))) {
      opener.setAttribute("aria-expanded", "false")
    }
    if (opener) setState(opener, "popup-closed")
    if (options.reasons) {
      node.removeAttribute("data-open-reason")
      node.removeAttribute("data-open-seed")
    }
    options.beforeExit?.(node)
    controller.openValue = false

    presence.exit(node, {
      onRemove: () => {
        node.hidden = true
        // Home AFTER the exit finished and hidden landed; focus return is
        // focus-scope's ref-based job, indifferent to the move.
        portal.restore(node)
        setStrategy(node, "fixed")
        layers.deactivate(node, options.layers)
        options.onHidden?.(node)
        controller.dispatch("closed", { prefix: options.eventPrefix, detail: { reason } })
      }
    })
  }

  // A press on the popup's OWN trigger is the toggle's job, not an
  // outside press: veto the dismissal so the toggle can close it. A wired
  // level (a submenu) vetoes a press on its own trigger the same way.
  const onInteractOutside = (event) => {
    const root = event.target === content()
    const owner = root ? trigger() : options.levelTrigger?.(event.target)

    if (!owner) return

    const origin = event.detail?.originalEvent?.target

    if (!(origin instanceof Element)) return
    if (owner.contains(origin) || (root && options.insideAlso?.(origin))) event.preventDefault()
  }

  // Focus on nothing, or still in the popup that closed, goes to the
  // trigger, or, where a popup has none (a field of chips), to the
  // control that says it is expanded. A popup the same press opened again (a second right-click
  // on a context menu's surface) keeps the focus it took.
  const returnLostFocus = () => {
    if (isOpen()) return

    const active = document.activeElement

    if (active && active !== document.body && !content()?.contains(active)) return

    ;(trigger() ?? expander())?.focus({ preventScroll: true })
  }

  // A press outside closes the popup and then lands on the page: on a
  // control, which takes focus and keeps it, or on nothing focusable,
  // where the browser leaves focus on the page body. So it takes focus
  // from the trigger a moment after a modal popup's close returned it
  // there (under the scrim every press lands on nothing), and a popup
  // that is not modal, whose close returns nothing, drops the focus it
  // held as it hides. The press is followed to its end, and focus then
  // found on nothing is given to the trigger: after the release and
  // never before, since focus moved while the button is down ends a
  // selection the press began. A finger's press moves focus only once it
  // has lifted, just ahead of its click, so the click is waited for too.
  // A new press ends the watch.
  const followOutsidePress = () => {
    const settle = () => useTimeout(controller, returnLostFocus, 0)
    const stop = () => {
      for (const unlisten of watch) unlisten()
    }
    const last = () => {
      stop()
      settle()
    }
    const watch = [
      useListen(controller, window, "pointerup", settle, { capture: true }),
      useListen(controller, window, "pointercancel", last, { capture: true }),
      useListen(controller, window, "click", last, { capture: true }),
      useListen(controller, window, "pointerdown", stop, { capture: true })
    ]
  }

  const onDismiss = (event) => {
    const target = event.target instanceof Element ? event.target : null

    if (!target) return

    options.onDismiss?.(event)

    const cause = event.detail?.originalEvent?.type
    const escaped = cause === "keydown"

    if (target !== content()) {
      options.onDismissElsewhere?.(target, escaped)
      return
    }

    if (options.returnLostFocus && cause === "pointerdown") followOutsidePress()
    hide(escaped ? "escape-key" : "outside-press")
  }

  const onMountAutoFocus = (event) => {
    if (event.target === content()) event.preventDefault()
  }

  const onUnmountAutoFocus = (event) => {
    if (event.target === content() && suppressRestore) event.preventDefault()
  }

  const wire = usePartListeners(controller, (node) => [
    useListen(controller, node, DISMISS_EVENT, onDismiss),
    useListen(controller, node, INTERACT_OUTSIDE_EVENT, onInteractOutside),
    useListen(controller, node, UNMOUNT_AUTO_FOCUS_EVENT, onUnmountAutoFocus),
    ...(options.vetoMountAutoFocus ? [useListen(controller, node, MOUNT_AUTO_FOCUS_EVENT, onMountAutoFocus)] : []),
    ...(options.listen?.(node) ?? [])
  ])

  return {
    /**
     * Wires the content's listeners now; `connect()` reconciles later.
     * A content the root is given afterwards is wired as it opens.
     * @returns {void}
     */
    wire() {
      const node = content()

      if (node) wire(node)
    },
    /**
     * Marks the machine connected and reconciles: server-open content
     * adopts the layer stack and re-portals one frame late (the DOM
     * wins); an open value with closed markup shows.
     * @param {Object} [initial] - the show call for an open value
     * @param {string} [initial.reason="trigger-press"]
     * @param {boolean} [initial.focus=true]
     * @returns {void}
     */
    connect({ reason = "trigger-press", focus = true } = {}) {
      connected = true

      const node = content()

      if (isOpen()) {
        if (node) {
          activateLayers(node)
          portalPinned(node)
        }
        controller.openValue = true
      } else if (controller.openValue) {
        show(reason, { focus })
      }
    },
    /**
     * Marks the machine disconnected; the behaviors tear down with the
     * controller's scope.
     * @returns {void}
     */
    disconnect() {
      connected = false
    },
    /**
     * Whether the machine has connected and not yet disconnected.
     * @returns {boolean}
     */
    connected: () => connected,
    show,
    hide,
    isOpen,
    portalPinned,
    // The behaviors under the machine, for a controller with more levels
    // than the root popup (a menu's sub levels ride the same instances,
    // so teardown restores them newest first, subs before the root).
    presence,
    portal,
    layers,
    /**
     * Wires the dismiss and interact-outside handlers onto another node
     * (a portaled sub level, which no longer bubbles through the root);
     * a dismiss from it reaches `onDismissElsewhere`.
     * @param {Element} node
     * @returns {Array<() => void>} the unlisten handles
     */
    wireLevel(node) {
      return [
        useListen(controller, node, DISMISS_EVENT, onDismiss),
        useListen(controller, node, INTERACT_OUTSIDE_EVENT, onInteractOutside)
      ]
    }
  }
}
