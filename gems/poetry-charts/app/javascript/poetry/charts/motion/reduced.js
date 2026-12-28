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
// while a page is open.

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
