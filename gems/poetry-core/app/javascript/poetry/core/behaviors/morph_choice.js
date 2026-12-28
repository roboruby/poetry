// useMorphChoice: a control whose choice is written in several places -
// a value on its root, marks and aria on its parts, a hidden input that
// posts - through a Turbo morph. The morph guard (helpers/morph_guard.js)
// answers for one attribute or one form control at a time; the value on
// the root is an attribute like any other to it, so the server's landed
// there and the controller wrote it over the person's choice everywhere.
//
// Here the whole choice is decided once, as the morph reaches the root
// and before anything in it is written, by the guard's own rule: what
// differs from the server's last render is the person's and stays, what
// does not follows the server. The attributes the decision names land on
// the root in place of the server's, and once the morph has passed the
// controller writes the choice to every part, with no event: no one
// chose anything. A morph is synchronous, so a microtask queued as it
// reaches the root runs after it. A value callback may come before that
// microtask; a controller whose callback writes, or tells an app, asks
// morphUnderway first.
import { useListen } from "@poetry/controllers/behaviors/listen"

// controller -> the attributes the morph under way leaves on its root.
const underway = new WeakMap()

/**
 * Whether a morph has reached the controller's element and its choice is
 * not yet settled.
 *
 * @param {Object} controller - the Stimulus controller instance
 * @returns {boolean}
 */
export function morphUnderway(controller) {
  return underway.has(controller)
}

/**
 * Settles a controller's choice through every morph of its element, until
 * teardown(controller).
 *
 * @param {Object} controller - the Stimulus controller instance
 * @param {Object} options
 * @param {(served: Element) => Record<string, string | null>} options.choose -
 *   given the element the server rendered for this one, the attributes
 *   its root ends with by name; null for one it ends without
 * @param {() => void} options.settle - writes the choice the root now
 *   says to every part, with no event
 */
export function useMorphChoice(controller, { choose, settle }) {
  const { element } = controller

  useListen(controller, element, "turbo:before-morph-element", (event) => {
    const served = event.detail?.newElement

    if (event.target !== element || !served) return

    const chosen = choose(served)

    underway.set(controller, chosen)
    queueMicrotask(() => {
      // A second morph in the same task decided again.
      if (underway.get(controller) !== chosen) return

      underway.delete(controller)
      if (event.defaultPrevented || !element.isConnected) return

      for (const name of Object.keys(chosen)) write(element, name, chosen[name])
      settle()
    })
  })

  useListen(controller, element, "turbo:before-morph-attribute", (event) => {
    const chosen = underway.get(controller)
    const name = event.detail?.attributeName

    if (event.target !== element || !chosen || !Object.hasOwn(chosen, name)) return

    event.preventDefault()
    write(element, name, chosen[name])
  })
}

/**
 * Makes an attribute say a value, or nothing.
 *
 * @param {Element} element
 * @param {string} name
 * @param {string | null} value
 */
function write(element, name, value) {
  if (element.getAttribute(name) === value) return

  if (value === null) element.removeAttribute(name)
  else element.setAttribute(name, value)
}
