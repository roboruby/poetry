// useLayout: a DOM change animated as a layout transition through the
// engine's animateView (the View Transitions API): reorder a list, add and
// remove items, share an element between two places. The change always
// happens; it animates only when the motion policy allows a view
// transition, so never during a Turbo visit transition, under reduced
// motion, or without the API. `configure` receives the transition before
// it starts, to name its subjects: view.add(selector).enter(...).exit(...).
//
// `spring` runs the transition on a spring instead of a timed ease: a
// token's name or `{ stiffness, damping, mass }`. The browser plays a view
// transition, so the engine writes the spring out as a CSS linear() easing
// over the time it takes to settle; a browser without linear() eases.
import { scopeOf } from "@poetry/controllers/helpers/scope"
import { loadEngine } from "@poetry/motion/load_engine"
import { canAnimateView, spring } from "@poetry/motion/policy"

/**
 * A runner for layout changes during this connect.
 *
 * @param {Object} controller - the Stimulus controller instance
 * @param {{ duration?: number, spring?: string|Object }} [options] - milliseconds for the transition, or the
 *   spring it follows, which wins
 * @returns {(update: () => void, configure?: (view: Object) => void) => Promise<void>} applies `update`, animated when allowed
 */
export function useLayout(controller, options = {}) {
  const scope = scopeOf(controller)
  let stopped = false
  scope.defer(() => {
    stopped = true
  })

  return async (update, configure) => {
    if (stopped || !canAnimateView()) {
      update()
      return
    }
    const { animateView, spring: generator } = await loadEngine()
    if (stopped || !canAnimateView()) {
      update()
      return
    }
    // The view path takes the generator itself: it does not look up a type by name.
    const transition = options.spring
      ? { ...spring(options.spring), type: generator }
      : { duration: (options.duration ?? 300) / 1000 }
    const view = animateView(update, transition)
    configure?.(view)
    await view
  }
}
