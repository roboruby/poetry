// useListen: a DOM listener that lives for one connect. Replaces the
// hand-rolled `#wired` list seven controllers copied: the listener is
// added now and removed at teardown(controller), newest first.
import { scopeOf } from "@poetry/controllers/helpers/scope"

/**
 * Adds `listener` to `target` for the controller's current connect.
 *
 * @param {Object} controller - the Stimulus controller instance
 * @param {EventTarget} target - the element, document or window to listen on
 * @param {string} type - the event type
 * @param {EventListener} listener - the handler
 * @param {AddEventListenerOptions | boolean} [options] - addEventListener's options
 * @returns {() => void} removes the listener early; teardown removes it otherwise
 */
export function useListen(controller, target, type, listener, options) {
  return scopeOf(controller).listen(target, type, listener, options)
}

/**
 * Listeners on a part that a live update may replace while the
 * controller's root stays: a morph that finds a new id on a closed popup
 * puts another in its place, and one nobody listens to would open and
 * hear no key, no press and no Escape. What this returns is called with
 * the part whenever it is about to matter, and listens to each part once.
 *
 * @param {Object} controller - the Stimulus controller instance
 * @param {(part: Element) => Array<() => void>} listen - adds the
 *   listeners to a part; returns what removes them (useListen's)
 * @returns {(part: Element) => void}
 */
export function usePartListeners(controller, listen) {
  let current = null
  let unlisten = []

  return (part) => {
    if (current === part) return

    for (const undo of unlisten) undo()
    current = part
    unlisten = listen(part)
  }
}
