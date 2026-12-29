// What a chart's controllers draw or write is not in the server's render
// of it, so a Turbo morph takes it away: a morph makes every element it
// keeps say what the server sent, no value has changed, and connect does
// not run again. afterMorph lets a controller say it once more.
//
// A morph is synchronous and tells of every element it reaches
// (turbo:before-morph-element, which bubbles), so the first one inside
// the chart comes before anything there is written, and a microtask
// queued then runs once all of it is.
//
// It is what poetry-core's behaviors/morph_settle.js does, held here so
// the charts' JavaScript needs none of that gem's.

/**
 * Calls `settle` after every Turbo morph that reached an element or
 * anything in it.
 *
 * @param {Element} element
 * @param {(noted: *) => void} settle - writes what is true now, and tells no one
 * @param {() => *} [note] - called before the morph writes anything; what
 *   it answers is handed to `settle`
 * @returns {() => void} stops
 */
export function afterMorph(element, settle, note) {
  let reached = false
  const listener = () => {
    if (reached) return

    reached = true
    const noted = note?.()
    queueMicrotask(() => {
      reached = false
      if (element.isConnected) settle(noted)
    })
  }

  element.addEventListener("turbo:before-morph-element", listener)
  return () => element.removeEventListener("turbo:before-morph-element", listener)
}
