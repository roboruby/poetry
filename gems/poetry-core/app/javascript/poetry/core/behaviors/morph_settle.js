// useMorphSettle and useMorphStyle: what a controller wrote on its own
// elements, through a Turbo morph. A morph makes every element it keeps
// say what the server rendered, and the server cannot render what only
// the browser knows: which button has nothing left to scroll to, how far
// a page is scrolled, a mark set on connect. Those attributes are gone
// afterwards, no value has changed and connect does not run again, so
// nothing would write them until the next press.
//
// The attributes are not kept from the morph: what the server changed
// arrives, and then the controller derives its own again from the state
// that stands, as it does on connect. A choice a person can make, which
// may be theirs or the server's, is behaviors/morph_choice's instead.
//
// A morph is synchronous and tells of every element it reaches
// (turbo:before-morph-element, which bubbles), so the first one inside
// the controller's element comes before anything there is written, and a
// microtask queued then runs once all of it is.
import { useListen } from "@poetry/controllers/behaviors/listen"

/**
 * Calls `settle` after every Turbo morph that reached the controller's
 * element or anything in it, until teardown(controller).
 *
 * @param {Object} controller - the Stimulus controller instance
 * @param {(noted: *) => void} settle - writes what is true now, with no
 *   event an app would take for a person's
 * @param {Object} [options]
 * @param {() => *} [options.note] - called before the morph writes
 *   anything; what it answers is handed to `settle`
 */
export function useMorphSettle(controller, settle, { note } = {}) {
  let reached = false

  useListen(controller, controller.element, "turbo:before-morph-element", () => {
    if (reached) return

    reached = true
    const noted = note?.()
    queueMicrotask(() => {
      reached = false
      if (controller.element.isConnected) settle(noted)
    })
  })
}

/**
 * Keeps inline style properties a script wrote on an element through
 * every Turbo morph of the controller's element, until
 * teardown(controller). The rest of the style is the server's, and so is
 * a named property the server's own style now sets.
 *
 * @param {Object} controller - the Stimulus controller instance
 * @param {HTMLElement} element - the controller's element, or one in it
 * @param {string[]} properties - the names, custom properties or others
 */
export function useMorphStyle(controller, element, properties) {
  const written = () => properties
    .map((name) => [name, element.style.getPropertyValue(name)])
    .filter(([, value]) => value !== "")

  useMorphSettle(controller, (before) => {
    for (const [name, value] of before) {
      if (element.style.getPropertyValue(name) === "") element.style.setProperty(name, value)
    }
  }, { note: written })
}
