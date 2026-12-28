import { setState } from "@poetry/controllers/helpers/state"
import { onBeforeCache } from "@poetry/controllers/helpers/turbo_cache"

// Presence: the mount/unmount animation convention - a helper, not a
// controller (no element ownership here). Exit flips the pair to
// data-closed and HOLDS the node in the DOM until its CSS exit animation /
// transition finishes, then hands removal back to the caller via onRemove
// (this module never removes DOM); enter just flips the pair to data-open
// so the data-open: animation runs. State writes go through setState so
// poetry:state-change fires like every other state flip.

// Grace (ms) added to the computed animation/transition time before the
// safety timeout fires - animationend can lag the declared duration.
const EXIT_TIMEOUT_GRACE = 100

// Safety net (ms) when a duration cannot be computed (an animation is
// declared but reports zero length): never strand a closed node in the DOM.
const EXIT_TIMEOUT_FALLBACK = 1000

// How many more times the safety timeout looks, a grace apart, while the
// exit is still running. A busy machine draws an exit's first frame late,
// and the time the exit was given counts from before that frame.
const EXIT_TIMEOUT_LOOKS = 10

// Exits waiting on their CSS animation. A Turbo snapshot must never
// capture one mid-flight: the owner's onRemove (hidden + layer-controller
// removal) would land AFTER the cache is taken, so the restored page
// resurrects a live layer - the click-dead restore class. Every pending
// exit is flushed synchronously at turbo:before-cache; the dismissable
// layer also flushes explicitly after dispatching its before-cache
// dismiss, so exits STARTED by that dismiss complete in the same tick
// regardless of listener order.
const pendingExits = new Set()

/**
 * Settles every exit still waiting on its CSS animation, synchronously
 * (each runs its onRemove). Wired to turbo:before-cache at module load;
 * the dismissable layer also calls it directly (see above).
 */
export function flushPendingExits() {
  for (const flush of [...pendingExits]) flush()
}

if (typeof document !== "undefined") onBeforeCache(flushPendingExits)

/**
 * The measured-entry/exit hook (the Accordion contract's height
 * mechanism): height keyframes cannot animate to auto, so the keyframe
 * chain reads a CSS var instead. This measures the settled box -
 * temporarily unhiding the element and suppressing its animations so
 * scrollHeight reports the real content height - writes "<n>px" to the
 * custom property, then restores exactly what it changed.
 *
 * @param {HTMLElement} element
 * @param {Object} [options]
 * @param {string} [options.property="--poetry-presence-height"] -
 *   overridable because the vendored keyframes read
 *   --accordion-panel-height
 * @returns {number} the measured height (px)
 */
export function measurePresence(element, { property = "--poetry-presence-height" } = {}) {
  const wasHidden = element.hidden
  const previousAnimation = element.style.animation

  if (wasHidden) element.hidden = false
  element.style.animation = "none" // a mid-flight keyframe must not skew the measure

  const height = element.scrollHeight
  element.style.setProperty(property, `${height}px`)

  element.style.animation = previousAnimation
  if (wasHidden) element.hidden = true

  return height
}

/**
 * Runs the entry: flips the pair to data-open (through setState, so the
 * state-change event fires) wearing data-starting-style for exactly one
 * painted frame after the flip (the two-frame trick below), so CSS
 * transitions can animate FROM the starting declarations. No poetry class
 * consumes the attribute yet - it ships so a future theme layer can adopt
 * the transition idiom without touching JS.
 *
 * The attribute has to be part of the FIRST style the browser gives the
 * element. One that is styled as it is shown (a native dialog inside
 * showModal(), a panel measured right after it is unhidden) is at rest by
 * the time this runs, moves toward the starting style and turns back two
 * frames later: its caller puts the attribute on before showing it.
 *
 * @param {HTMLElement} element
 * @param {Object} [options]
 * @param {boolean} [options.measure=false] - measure BEFORE the pair
 *   flips, so the entry keyframe can consume the var from its first frame
 * @param {string} [options.property] - forwarded to
 *   {@link measurePresence}
 * @returns {HTMLElement} the element
 */
export function enterPresence(element, { measure = false, property } = {}) {
  if (measure) measurePresence(element, { property })

  element.removeAttribute("data-ending-style") // an interrupted exit must not linger
  element.setAttribute("data-starting-style", "")
  setState(element, "open")

  if (typeof requestAnimationFrame === "function") {
    // Two frames: the first paints WITH the attribute, the removal lands
    // on the next - the transition sees both endpoints.
    requestAnimationFrame(() => {
      requestAnimationFrame(() => element.removeAttribute("data-starting-style"))
    })
  } else {
    element.removeAttribute("data-starting-style") // no rAF (bare interpreter): inert either way
  }

  return element
}

/**
 * Runs the exit: flips the pair to data-closed and HOLDS the node in the
 * DOM until its CSS exit animation/transition finishes, then hands
 * removal back to the caller (this module never removes DOM). onRemove
 * runs at most once, on the first of animationend / transitionend (on the
 * element itself, not a child and not one of its pseudo-elements) or the
 * safety timeout, which waits on (a second at most) for an exit still
 * running - or synchronously when no exit animation exists.
 * data-ending-style rides the whole exit.
 *
 * @param {HTMLElement} element
 * @param {Object} [options]
 * @param {() => void} [options.onRemove] - the caller's removal step
 * @param {boolean} [options.measure=false] - measure while the element is
 *   STILL VISIBLE, before the flip to "closed" starts the exit keyframe
 * @param {string} [options.property] - forwarded to
 *   {@link measurePresence}
 * @returns {() => void} cancel() - abandons the wait WITHOUT calling
 *   onRemove (an exit interrupted by a re-open)
 */
export function exitPresence(element, { onRemove, measure = false, property } = {}) {
  if (measure) measurePresence(element, { property })

  // The exit-window hook: data-ending-style rides the whole exit
  // and leaves with the node's removal (or an interrupting re-open).
  element.setAttribute("data-ending-style", "")
  setState(element, "closed")

  if (!hasExitAnimation(element)) {
    element.removeAttribute("data-ending-style")
    onRemove?.()
    return () => {}
  }

  let settled = false
  let timeout = null
  let looks = 0

  const cleanup = () => {
    element.removeEventListener("animationend", settle)
    element.removeEventListener("transitionend", settle)
    if (timeout !== null) window.clearTimeout(timeout)
    pendingExits.delete(flush)
  }

  const settle = (event) => {
    if (event && event.target !== element) return // a child's animation is not ours
    // Nor is a pseudo-element's: what a ::backdrop, a ::before or an
    // ::after runs ends with an event whose target is the element, and a
    // backdrop that fades faster than its dialog leaves would end the exit
    // with the dialog still on its way out.
    if (event?.pseudoElement) return
    if (settled) return

    settled = true
    cleanup()
    element.removeAttribute("data-ending-style")
    onRemove?.()
  }

  const flush = () => settle()

  const expire = () => {
    if (looks < EXIT_TIMEOUT_LOOKS && stillRunning(element)) {
      looks += 1
      timeout = window.setTimeout(expire, EXIT_TIMEOUT_GRACE)
    } else {
      settle()
    }
  }

  element.addEventListener("animationend", settle)
  element.addEventListener("transitionend", settle)
  timeout = window.setTimeout(expire, exitTimeoutFor(element))
  pendingExits.add(flush)

  // getAnimations().finished is the robust end-detection: it resolves for
  // transitions AND keyframes symmetrically and needs no duration math.
  // Kept ALONGSIDE the listener+timeout paths - jsdom and the dommy tier
  // don't implement getAnimations, and settle() is idempotent.
  if (typeof element.getAnimations === "function") {
    const animations = element.getAnimations()
    if (animations.length > 0) {
      Promise.allSettled(animations.map((animation) => animation.finished))
        .then(() => settle())
    }
  }

  return () => {
    settled = true
    cleanup()
    element.removeAttribute("data-ending-style")
  }
}

/**
 * How long the element's declared motion runs (ms): the longer of its
 * animation and transition, delays included, plus the end-event grace;
 * 0 when it declares none.
 *
 * @param {HTMLElement} element
 * @returns {number} the wait before the motion has surely finished
 */
export function presenceMotionMs(element) {
  const style = getComputedStyle(element)
  const total = Math.max(
    maxTimeMs(style.animationDuration) + maxTimeMs(style.animationDelay),
    maxTimeMs(style.transitionDuration) + maxTimeMs(style.transitionDelay)
  )
  return total > 0 ? total + EXIT_TIMEOUT_GRACE : 0
}

// jsdom (and a bare node) report animationName as "" - treat it as "none".
function hasExitAnimation(element) {
  const style = getComputedStyle(element)
  const animated = (style.animationName || "none") !== "none"
  const transitioned = maxTimeMs(style.transitionDuration) > 0
  return animated || transitioned
}

/**
 * Whether the element runs an animation or a transition that will end by
 * itself. One that repeats for ever or follows a scroll is no exit, and
 * where getAnimations is missing nothing is known to run.
 * @param {Element} element the part that is closing
 * @returns {boolean} true while an exit runs
 */
function stillRunning(element) {
  if (typeof element.getAnimations !== "function") return false

  return element.getAnimations().some((animation) => (
    animation.playState === "running" && animation.timeline === document.timeline &&
      animation.effect?.getComputedTiming().endTime !== Infinity
  ))
}

function exitTimeoutFor(element) {
  const style = getComputedStyle(element)
  const total = Math.max(
    maxTimeMs(style.animationDuration) + maxTimeMs(style.animationDelay),
    maxTimeMs(style.transitionDuration) + maxTimeMs(style.transitionDelay)
  )
  return total > 0 ? total + EXIT_TIMEOUT_GRACE : EXIT_TIMEOUT_FALLBACK
}

// Longest entry of a comma-separated CSS time list: "0.2s, 50ms" -> 200.
function maxTimeMs(value = "") {
  return Math.max(0, ...String(value).split(",").map((time) => {
    const parsed = parseFloat(time)
    if (Number.isNaN(parsed)) return 0
    return time.trim().endsWith("ms") ? parsed : parsed * 1000
  }))
}
