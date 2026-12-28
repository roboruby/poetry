// Whether motion is reduced for this page: what the controllers ask before
// they tween a chart. The motion stylesheet (poetry-charts.css) reads the
// same two things for the entrances it draws, so a chart is of one mind.
//
// - data-motion on <html> is the app's own setting and is read first:
//   "reduce" stills whatever the system says, and "full" keeps motion
//   for a person whose system asks for less. (data-motion on a chart's
//   SVG is something else: the state its motion is in.)
// - Otherwise the system's preference, the prefers-reduced-motion media
//   query. Where there is no matchMedia (an engine with no layout)
//   nothing is reduced.
//
// It is the policy of poetry-core's controllers and of the motion gem,
// held here so the charts' JavaScript needs neither. The answer is asked
// for at the moment of moving and never kept, since either can change
// while a page is open. An engine that has to be told beforehand (a canvas
// adapter) is told again by watchReducedMotion.

const REDUCE_QUERY = "(prefers-reduced-motion: reduce)"

/**
 * Whether motion is reduced for this page right now.
 *
 * @returns {boolean}
 */
export function prefersReducedMotion() {
  const setting = document.documentElement.dataset.motion
  if (setting === "reduce") return true
  if (setting === "full") return false
  return typeof window.matchMedia === "function" && window.matchMedia(REDUCE_QUERY).matches
}

/**
 * Calls back each time the answer above changes while the page is open:
 * the page's own setting written, changed or taken away, or the system's
 * preference where the page says nothing.
 *
 * @param {Function} changed - called with whether motion is reduced now
 * @returns {Function} stops the watching
 */
export function watchReducedMotion(changed) {
  let reduced = prefersReducedMotion()
  const ask = () => {
    const now = prefersReducedMotion()
    if (now === reduced) return
    reduced = now
    changed(now)
  }
  const page = new MutationObserver(ask)
  page.observe(document.documentElement, { attributes: true, attributeFilter: ["data-motion"] })
  const system = typeof window.matchMedia === "function" ? window.matchMedia(REDUCE_QUERY) : null
  system?.addEventListener("change", ask)

  return () => {
    page.disconnect()
    system?.removeEventListener("change", ask)
  }
}
