// Whether motion is reduced for this page: what a script asks before it
// moves something by itself, a scroll it would animate, a row it would
// slide, a sheet that would give. A stylesheet cannot still those. The
// rule that stills what the styles move (tokens/aliases.css) reads the
// same two things, so a page is of one mind.
//
// - data-motion on <html> is the app's own setting and is read first:
//   "reduce" stills whatever the system says, and "full" keeps motion
//   for a person whose system asks for less.
// - Otherwise the system's preference, the prefers-reduced-motion media
//   query. Where there is no matchMedia (an engine with no layout)
//   nothing is reduced.
//
// It is the motion gem's own policy, in core: the two read the same
// attribute and the same query, in the same order. The answer is asked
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
