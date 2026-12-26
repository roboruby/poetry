import DialogController from "@poetry/controllers/dialog_controller"
import { announce } from "@poetry/controllers/helpers/announce"
import { isImeKeydown } from "@poetry/controllers/helpers/escape"
import { prefersReducedMotion } from "@poetry/controllers/helpers/motion"
import { enterPresence, exitPresence } from "@poetry/controllers/helpers/presence"

const SWIPE_SLOP = 4 // px before a drag counts (clicks stay clicks)
const DISMISS_PROGRESS = 0.5 // released past halfway -> dismiss
const DISMISS_VELOCITY = 0.5 // px/ms toward dismissal -> flick-dismiss
const STATIONARY_PX = 1 // a move shorter than this is a stationary sample
const MIN_SAMPLE_MS = 4 // near-simultaneous samples cannot spike the velocity
const MAX_VELOCITY_AGE_MS = 80 // a release after a hold carries no flick
const MIN_STRENGTH = 0.25 // even a full swipe animates the remainder briefly
const PRESS_CLICK_MS = 500 // a click this soon after a press on the handle is that press's own

const INTERACTIVE = "button, a[href], input, select, textarea, [contenteditable], [role=button]"
const HANDLE = '[data-slot="drawer-swipe-handle"]'

// Where motion is reduced the drawer does not give against its open
// edge: for a person who asked the system for less motion, and where
// the app says so with data-motion on <html> (helpers/motion.js).
const still = () => prefersReducedMotion()

/**
 * The Drawer: the dialog machinery + the swipe-to-dismiss gesture.
 * Everything hard about the OVERLAY is inherited (native <dialog> platform
 * trap, backdrop-click discrimination, scroll lock, hotkey); this subclass
 * adds the two things a drawer is:
 *
 *   * ANIMATED presence - the first consumer of the presence helpers:
 *     enter rides the data-starting-style two-frame trick (a transition
 *     from --closed-transform), exit HOLDS the dialog through the
 *     data-ending-style transition before the native close() (the
 *     presence-hold close the sheet styling depends on).
 *   * The SWIPE - pointer-captured drag along the dismiss direction,
 *     writing the swipe CSS-var contract onto the <dialog> (::backdrop
 *     inherits from its originating element, so the overlay fade rides the
 *     same vars): --drawer-swipe-movement-x/y (px toward dismissal),
 *     --drawer-swipe-progress (0..1), data-swiping while tracking
 *     (duration-0 - the drawer follows the finger), and on release either
 *     a snap-back or a dismissal whose exit duration scales with
 *     --drawer-swipe-strength (mostly-swiped closes fast).
 *
 * A sheet with snap points rests at preset heights, and a drag is never
 * the only way between them: its handle is a button. A press, Enter or
 * Space moves the sheet to the next point and from the highest back to
 * the first, the arrows, Home and End move it a point at a time, each
 * move is said to a screen reader, and a control that takes focus below
 * the window raises the sheet to its highest point.
 *
 * With the overscroll value a drag against the open edge gives: past
 * that edge the drawer moves by the square root of the pointer's
 * distance, the backdrop stays as it is, and a release there always
 * springs back, whichever way the pointer was moving. The give is decided
 * once, at the press: always from the handle, elsewhere only where
 * nothing between the press and the dialog can still scroll that way, and
 * never for a person who asked for reduced motion. The dictionary
 * continues the drawer's surface beyond the edge, so no gap shows.
 *
 * Deferred with the rest of the stack machinery (see the Drawer style):
 * nested-drawer stacking.
 */
export default class DrawerController extends DialogController {
  static values = {
    // The dismissal direction.
    direction: { type: String, default: "down" },
    // modal: false opens with show() instead of
    // showModal() - no top layer, no ::backdrop, no focus trap, no
    // scroll lock. The page behind stays fully interactive.
    modal: { type: Boolean, default: true },
    // snapPoints: preset resting heights for a bottom
    // sheet (direction down only), ascending: fractions of the full
    // height (0..1] or CSS lengths ("31rem", "400px"). The popup runs
    // full-height (the dictionary's data-snap-points sizing) and
    // --drawer-snap-point-offset hides the rest; opens at the first
    // point, drags move between points, below the first dismisses.
    snapPoints: { type: Array, default: [] },
    // What a screen reader hears when the sheet moves to another snap
    // point; {point} and {count} are filled in ("Height 2 of 3").
    snapAnnouncement: { type: String, default: "" },
    // overscroll: a drag against the open edge gives a little and
    // springs back on release. Off, the drawer stops at that edge.
    overscroll: { type: Boolean, default: false }
  }

  #swipe = null
  // When a press on the handle last moved the sheet: the click the browser
  // fires after that press is the same act, and is not counted twice.
  #pressStepAt = -Infinity
  // Where the last press landed (inside the panel or on the backdrop) -
  // the click that follows a press is never a backdrop dismissal when the
  // press started inside, however far the pointer travelled since.
  #pressInside = false
  #closing = false
  #snapIndex = 0

  /**
   * Opens per the modal value: showModal() plus the scroll lock, or the
   * non-modal show() (no top layer - the component pins the panel; the
   * body comment). The starting style is on the dialog BEFORE it is
   * shown and the first snap offset lands BEFORE the enter transition
   * starts, then the animated entry runs.
   */
  open() {
    // The browser works out the dialog's style inside showModal() and
    // show(), to find what to focus. The starting style has to be part of
    // that first style: put on after it, the drawer is already at rest,
    // moves toward its closed place and turns back two frames later.
    this.dialogTarget.setAttribute("data-starting-style", "")
    if (this.modalValue) {
      this.dialogTarget.showModal()
      this.lockScroll()
    } else {
      // show() skips the top layer, so the UA :modal positioning is
      // gone too - the component pins the panel with fixed/inset
      // classes instead. close() stays balanced: unlockScroll no-ops
      // through the instance #locked flag when nothing was locked.
      this.dialogTarget.show()
    }
    // The first snap offset must be in place BEFORE the enter transition
    // starts, so the sheet slides up to its compact peek, not to full.
    if (this.#snapping()) this.#applySnap(0)
    enterPresence(this.dialogTarget)
  }

  /**
   * The non-modal Escape exit (the component wires this keydown action
   * only when modal is false): a non-modal dialog never fires cancel, so
   * Esc needs its own path while focus is inside; modal drawers ride the
   * native cancel.
   *
   * @param {KeyboardEvent} event
   */
  escapeClose(event) {
    if (this.modalValue) return
    // isImeKeydown: an Escape canceling IME composition must never dismiss.
    if (event.key !== "Escape" || event.defaultPrevented || isImeKeydown(event)) return

    event.preventDefault()
    this.close()
  }

  /**
   * Closes through the animated exit (data-ending-style), then the
   * native close(), the unlock, and the swipe-var reset. The native
   * cancel event (Esc) routes through here so state stays in sync.
   *
   * @param {Event} [event] - the native cancel event, when Esc drove it
   */
  close(event) {
    if (event?.type === "cancel") event.preventDefault() // route Esc through the animated path
    if (this.#closing) return

    this.#closing = true
    exitPresence(this.dialogTarget, {
      onRemove: () => {
        this.#closing = false
        this.#resetSwipeVars()
        this.dialogTarget.close()
        this.unlockScroll()
      }
    })
  }

  /**
   * The inherited backdrop click, minus the ghost: a press that started
   * inside the panel can end over the backdrop (a drag against the
   * clamp, a slip off an inner control) and the click the browser then
   * fires is a backdrop click by target and coordinates, never by intent.
   *
   * @param {MouseEvent} event
   */
  backdropClose(event) {
    if (this.#pressInside) return

    super.backdropClose(event)
  }

  // The dialog's own inside test (a press on the backdrop targets the
  // <dialog> too - only the rect tells them apart).
  #insidePanel(event) {
    const rect = this.dialogTarget.getBoundingClientRect()

    return rect.top <= event.clientY && event.clientY <= rect.bottom &&
      rect.left <= event.clientX && event.clientX <= rect.right
  }

  // --- the swipe -----------------------------------------------------------

  /**
   * The <dialog>'s pointerdown action: arms the swipe - always from the
   * handle; elsewhere only when the press is not on a control and no
   * scrollable child still scrolls toward the gesture.
   *
   * @param {PointerEvent} event
   */
  swipeStart(event) {
    this.#pressInside = this.#insidePanel(event)
    if (event.button !== 0 && event.pointerType === "mouse") return
    if (this.#closing) return

    const target = event.target instanceof Element ? event.target : null
    if (!target) return

    // A drag may start on the handle ALWAYS; elsewhere it must not steal
    // from controls or from content that still scrolls toward the gesture.
    const onHandle = Boolean(target.closest(HANDLE))
    if (!onHandle) {
      if (target.closest(INTERACTIVE)) return
      if (this.#scrollBlocks(target)) return
    }

    this.#swipe = {
      onHandle,
      // Whether this drag gives past the open edge: decided here, once.
      gives: this.overscrollValue && !still() && (onHandle || !this.#scrollsAway(target)),
      pointerId: event.pointerId,
      startX: event.clientX, startY: event.clientY,
      lastPosition: this.#along(event), lastTime: event.timeStamp,
      velocity: 0, movement: 0, past: false, dragging: false, stationary: false
    }
    this.dialogTarget.setPointerCapture(event.pointerId)
  }

  /**
   * The captured pointermove action: past the slop, tracks the drag -
   * writing the swipe CSS vars (the finger-following, duration-0 window)
   * and the release velocity.
   *
   * @param {PointerEvent} event
   */
  swipeMove(event) {
    const swipe = this.#swipe
    if (!swipe || event.pointerId !== swipe.pointerId) return

    const start = this.#axis() === "y" ? swipe.startY : swipe.startX
    // Snap-pointed sheets drag BOTH ways: negative movement (up to the
    // current offset) expands toward fuller points. Plain drawers keep
    // the toward-dismissal clamp.
    const floor = this.#snapping() ? -this.#currentSnapOffset() : 0
    const travel = this.#sign() * (this.#along(event) - start)
    // Past the open edge a drawer that gives moves by the square root of
    // the distance (100px of pointer is 10px of drawer); one that does
    // not stops at the edge.
    const past = swipe.gives ? Math.max(0, floor - travel) : 0
    const movement = Math.max(floor, travel) - Math.sqrt(past)

    if (!swipe.dragging) {
      // Where the drawer gives, the slop is the pointer's own travel: the
      // damped figure would ask for 16px of it before the drag began.
      if (Math.abs(swipe.gives ? travel : movement) < SWIPE_SLOP) return

      swipe.dragging = true
      this.dialogTarget.setAttribute("data-swiping", "")
    }

    const position = this.#along(event)
    const elapsed = event.timeStamp - swipe.lastTime
    if (elapsed > 0) {
      // Some Android devices send one stationary move just before the
      // release: skip a single one so it cannot zero a real flick (a
      // second in a row is a hold and does zero it - Base UI #5658).
      const stationary = Math.abs(position - swipe.lastPosition) < STATIONARY_PX
      const skip = stationary && !swipe.stationary
      swipe.stationary = stationary

      if (!skip) {
        swipe.velocity = (this.#sign() * (position - swipe.lastPosition)) / Math.max(elapsed, MIN_SAMPLE_MS)
        swipe.lastPosition = position
        swipe.lastTime = event.timeStamp
      }
    }

    swipe.movement = movement
    swipe.past = past > 0
    this.#writeSwipeVars(movement)
  }

  /**
   * The pointerup action - release physics: dismiss past half the travel
   * or on a flick (exit duration scaled by the remaining travel), else
   * snap back; snap-pointed sheets settle between their points instead.
   *
   * @param {PointerEvent} event
   * @returns {void} early exits hand a helper's (undefined) result back
   */
  swipeEnd(event) {
    const swipe = this.#swipe
    if (!swipe || event.pointerId !== swipe.pointerId) return

    this.#swipe = null
    if (!swipe.dragging) {
      // A press on the handle that never became a drag is a click on it.
      // The dialog holds the pointer, so the browser's own click may not
      // reach the handle: the press is answered here.
      if (swipe.onHandle && this.#snapping() && !this.#closing) {
        this.#pressStepAt = performance.now()
        this.#moveToSnap(this.#nextSnap())
      }
      return
    }
    // The last moving sample is stale after a hold: no flick.
    if (event.timeStamp - swipe.lastTime > MAX_VELOCITY_AGE_MS) swipe.velocity = 0
    if (swipe.past) return this.#springBack()
    if (this.#snapping()) return this.#settleSnap(swipe)

    const progress = swipe.movement / this.#size()

    if (progress >= DISMISS_PROGRESS || swipe.velocity >= DISMISS_VELOCITY) {
      // The exit transition covers the REMAINING travel - scale it so a
      // mostly-swiped drawer closes fast (the strength contract).
      const strength = Math.max(MIN_STRENGTH, Math.min(1, 1 - progress))
      this.dialogTarget.style.setProperty("--drawer-swipe-strength", String(strength))
      this.dialogTarget.removeAttribute("data-swiping")
      this.close()
    } else {
      // Snap back: re-enable the transition FIRST, then move home.
      this.dialogTarget.removeAttribute("data-swiping")
      requestAnimationFrame(() => this.#writeSwipeVars(0))
    }
  }

  /**
   * The pointercancel action: abandons the drag and snaps home.
   *
   * @param {PointerEvent} event
   */
  swipeCancel(event) {
    const swipe = this.#swipe
    if (!swipe || event.pointerId !== swipe.pointerId) return

    this.#swipe = null
    this.dialogTarget.removeAttribute("data-swiping")
    this.#writeSwipeVars(0)
  }

  /**
   * A release past the open edge: the drawer goes back to that edge, and a
   * sheet with snap points to its highest. Never a dismissal and never a
   * step to another point, whichever way the pointer was moving.
   */
  #springBack() {
    this.dialogTarget.removeAttribute("data-swiping")
    requestAnimationFrame(() => {
      if (this.#snapping()) this.#applySnap(this.snapPointsValue.length - 1)
      this.#writeSwipeVars(0)
    })
  }

  // --- snap points -----------------------------------------------------------

  /**
   * The handle's click action: moves the sheet to its next snap point, and
   * from the highest back to the first. Enter and Space on the handle
   * arrive here as a click, and so does an assistive technology's press. A
   * pointer's press was answered when it was released, so the click that
   * follows it is let go.
   *
   * @param {Event} [event] - the click
   */
  stepSnap(event) {
    if (!this.#snapping() || this.#closing) return
    if (event && performance.now() - this.#pressStepAt < PRESS_CLICK_MS) return

    this.#moveToSnap(this.#nextSnap())
  }

  /**
   * The handle's keydown action: the up arrow raises the sheet a point and
   * the down arrow lowers it, Home rests it at the first point and End at
   * the highest. No key takes it past either end, so none dismisses it.
   *
   * @param {KeyboardEvent} event
   */
  snapKeydown(event) {
    if (!this.#snapping() || this.#closing) return

    const last = this.snapPointsValue.length - 1
    const target = { ArrowUp: this.#snapIndex + 1, ArrowDown: this.#snapIndex - 1, Home: 0, End: last }[event.key]
    if (target === undefined) return

    event.preventDefault()
    this.#moveToSnap(Math.min(last, Math.max(0, target)))
  }

  /**
   * The dialog's focusin action on a sheet with snap points: a control
   * that takes focus below the window is brought into view by raising the
   * sheet to its highest point. The part of a sheet under the window
   * cannot be scrolled to, so focus there would go unseen. The control is
   * judged by where it is once the sheet rests: a sheet on its way in
   * holds everything below the window for a moment.
   *
   * @param {FocusEvent} event
   */
  revealFocused(event) {
    if (!this.#snapping() || this.#closing) return

    const target = event.target instanceof Element ? event.target : null
    if (!target || target.closest(HANDLE)) return
    if (target.getBoundingClientRect().bottom - this.#belowRest() <= window.innerHeight) return

    this.#moveToSnap(this.snapPointsValue.length - 1)
  }

  /**
   * How far below its resting place the sheet is drawn at this moment
   * (px): on its way in it comes up from under the window, and between two
   * points it is part of the way.
   *
   * @returns {number} 0 for a sheet at rest, and where the drawn place cannot be read
   */
  #belowRest() {
    if (typeof DOMMatrixReadOnly !== "function") return 0

    const drawn = getComputedStyle(this.dialogTarget).transform
    if (!drawn || drawn === "none") return 0

    return new DOMMatrixReadOnly(drawn).m42 - this.#currentSnapOffset()
  }

  #snapping() {
    return this.directionValue === "down" && this.snapPointsValue.length > 0
  }

  // A point is a fraction of the full (100dvh) height, or a CSS length
  // in px/rem (e.g. ["31rem", 1]).
  #snapVisible(point, height) {
    if (typeof point === "number") return point * height

    const value = parseFloat(point)
    if (String(point).endsWith("rem")) {
      const rootSize = parseFloat(getComputedStyle(document.documentElement).fontSize) || 16
      return value * rootSize
    }
    return value
  }

  // Hidden-height offsets, one per point: index 0 (the compact peek)
  // hides the most; the last point shows the most.
  #snapOffsets() {
    const height = this.#size()
    return this.snapPointsValue.map((point) => {
      return Math.max(0, height - Math.min(height, this.#snapVisible(point, height)))
    })
  }

  #currentSnapOffset() {
    return parseFloat(this.dialogTarget.style.getPropertyValue("--drawer-snap-point-offset")) || 0
  }

  #applySnap(index) {
    this.#snapIndex = index
    this.dialogTarget.style.setProperty("--drawer-snap-point-offset", `${this.#snapOffsets()[index]}px`)
    this.dialogTarget.setAttribute("data-snap-index", String(index))
  }

  /**
   * The point after the current one; after the highest, the first.
   *
   * @returns {number} a snap point's index
   */
  #nextSnap() {
    return (this.#snapIndex + 1) % this.snapPointsValue.length
  }

  /**
   * Rests the sheet at a point without a drag and says so. The
   * transition is the one a released drag settles with.
   *
   * @param {number} index - the snap point to rest at
   */
  #moveToSnap(index) {
    if (index === this.#snapIndex) return

    this.#applySnap(index)
    this.#writeSwipeVars(0)

    const words = this.snapAnnouncementValue
    if (words === "") return

    announce(words.replace("{point}", String(index + 1)).replace("{count}", String(this.snapPointsValue.length)))
  }

  // Release physics between points: a flick moves one point in its
  // direction (past the first point -> dismiss); a slow release settles
  // on the nearest point, or dismisses once it sits past half the
  // compact peek's visible height (the plain drawer's threshold, taken
  // against the peek rather than the full sheet).
  #settleSnap(swipe) {
    const height = this.#size()
    const offsets = this.#snapOffsets()
    const position = this.#currentSnapOffset() + swipe.movement
    const peekVisible = Math.max(1, height - offsets[0])
    let target

    if (Math.abs(swipe.velocity) >= DISMISS_VELOCITY) {
      target = this.#snapIndex + (swipe.velocity > 0 ? -1 : 1)
    } else {
      target = offsets.reduce((best, offset, index) => {
        return Math.abs(position - offset) < Math.abs(position - offsets[best]) ? index : best
      }, 0)
      if (position - offsets[0] >= peekVisible * DISMISS_PROGRESS) target = -1
    }

    this.dialogTarget.removeAttribute("data-swiping")
    if (target < 0) {
      const progress = Math.min(1, Math.max(0, (position - offsets[0]) / peekVisible))
      const strength = Math.max(MIN_STRENGTH, Math.min(1, 1 - progress))
      this.dialogTarget.style.setProperty("--drawer-swipe-strength", String(strength))
      this.close()
    } else {
      const index = Math.min(target, offsets.length - 1)
      requestAnimationFrame(() => {
        this.#applySnap(index)
        this.#writeSwipeVars(0)
      })
    }
  }

  // --- geometry --------------------------------------------------------------

  #axis() {
    return this.directionValue === "left" || this.directionValue === "right" ? "x" : "y"
  }

  // +1 when dismissal increases the coordinate (down/right), -1 otherwise.
  #sign() {
    return this.directionValue === "down" || this.directionValue === "right" ? 1 : -1
  }

  #along(event) {
    return this.#axis() === "y" ? event.clientY : event.clientX
  }

  #size() {
    const dialog = this.dialogTarget
    return Math.max(1, this.#axis() === "y" ? dialog.offsetHeight : dialog.offsetWidth)
  }

  #writeSwipeVars(movement) {
    const dialog = this.dialogTarget
    dialog.style.setProperty(`--drawer-swipe-movement-${this.#axis()}`, `${movement}px`)
    // Progress measures travel toward DISMISSAL only: for snap-pointed
    // sheets that travel starts at the compact peek (expanded positions
    // clamp to 0, so the backdrop never fades while snapping fuller);
    // for plain drawers the base is 0 and this stays movement / size.
    const dismissBase = this.#snapping() ? this.#snapOffsets()[0] : 0
    const travel = Math.max(1, this.#size() - dismissBase)
    const progress = (this.#currentSnapOffset() + movement - dismissBase) / travel
    dialog.style.setProperty("--drawer-swipe-progress", String(Math.min(1, Math.max(0, progress))))
  }

  #resetSwipeVars() {
    const dialog = this.dialogTarget
    dialog.style.removeProperty("--drawer-swipe-movement-x")
    dialog.style.removeProperty("--drawer-swipe-movement-y")
    dialog.style.removeProperty("--drawer-swipe-progress")
    dialog.style.removeProperty("--drawer-swipe-strength")
    dialog.style.removeProperty("--drawer-snap-point-offset")
    dialog.removeAttribute("data-snap-index")
    dialog.removeAttribute("data-swiping")
  }

  // Content that can still scroll TOWARD the gesture owns the pointer: a
  // down-swipe must not fire while a scrollable child is scrolled down
  // (the user is scrolling back up), and symmetrically for the others.
  #scrollBlocks(target) {
    for (let node = target; node && node !== this.dialogTarget; node = node.parentElement) {
      if (this.#axis() === "y") {
        if (node.scrollHeight > node.clientHeight) {
          if (this.directionValue === "down" && node.scrollTop > 0) return true
          if (this.directionValue === "up" &&
              node.scrollTop + node.clientHeight < node.scrollHeight) return true
        }
      } else if (node.scrollWidth > node.clientWidth) {
        if (this.directionValue === "right" && node.scrollLeft > 0) return true
        if (this.directionValue === "left" &&
            node.scrollLeft + node.clientWidth < node.scrollWidth) return true
      }
    }
    return false
  }

  /**
   * Whether content between the press and the dialog can still scroll away
   * from dismissal. A drag that way belongs to that content, so the drawer
   * does not give under it. Only a box that scrolls counts: one whose
   * content merely overflows it has nowhere to scroll to.
   *
   * @param {Element} target - where the press landed
   * @returns {boolean}
   */
  #scrollsAway(target) {
    const vertical = this.#axis() === "y"
    // Dismissal toward the start of the axis (up, left) leaves the scroll
    // back to that start as the way away from it.
    const toStart = this.#sign() < 0

    for (let node = target; node && node !== this.dialogTarget; node = node.parentElement) {
      const style = getComputedStyle(node)
      if (!/(auto|scroll|overlay)/.test(vertical ? style.overflowY : style.overflowX)) continue

      const offset = vertical ? node.scrollTop : node.scrollLeft
      const room = vertical ? node.scrollHeight - node.clientHeight : node.scrollWidth - node.clientWidth
      if (toStart ? offset > 0 : offset < room) return true
    }
    return false
  }
}
