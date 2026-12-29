// useServedText: the text an effect plays over, through a Turbo morph.
// Typewriter and Scramble write over the server's text while they play
// and put it back at the end; a morph writes the server's text there in
// the middle of that, or after it, and it may be another text by then.
import { scopeOf } from "@poetry/controllers/helpers/scope"
import { useListen } from "@poetry/controllers/behaviors/listen"

/**
 * Holds the text the server rendered last in `display`, until
 * teardown(controller). It is read as the morph reaches the element, so
 * an effect that ends in the middle of the morph puts the new one back.
 *
 * @param {Object} controller - the Stimulus controller instance
 * @param {HTMLElement} display - the element the effect writes to
 * @param {(changed: boolean) => void} onServed - called each time a morph
 *   has written the server's text there, before the browser draws, with
 *   whether it is another than before
 * @returns {{ text: string }} the server's text now
 */
export function useServedText(controller, display, onServed) {
  const held = { text: display.textContent }
  let listening = true

  scopeOf(controller).defer(() => { listening = false })
  useListen(controller, controller.element, "turbo:before-morph-element", (event) => {
    const served = event.detail?.newElement
    if (event.target !== display || !served) return

    const before = held.text
    held.text = served.textContent
    // A morph is synchronous, so a microtask runs once it has passed.
    queueMicrotask(() => {
      if (event.defaultPrevented) held.text = before
      else if (listening) onServed(held.text !== before)
    })
  })

  return held
}
