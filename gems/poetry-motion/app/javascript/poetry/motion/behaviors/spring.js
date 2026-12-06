// useSpring: a value that springs to each new target, interrupted and
// retargeted without a jump, written to one CSS property (a custom
// property or an individual transform like `scale`). Under reduced motion
// set() writes the target at once. Teardown removes the property, so the
// element returns to its own style.
//
// A value with no unit goes to the engine as the number it is: a numeric
// string is no value to the engine, and the property would land on its
// target in one frame. The engine reads a property the element does not
// carry yet as 0, so a property that rests anywhere else (a scale of 1)
// says so with `from`, and the first spring starts there.
//
// `spring` is a token's name ("snappy", the default) or the spring's own
// numbers, `{ stiffness: 300, damping: 60, mass: 1 }` (mass 1 when left
// out) or "300 60 1", read by the motion policy as a token is.
import { scopeOf } from "@poetry/controllers/helpers/scope"
import { loadEngine } from "@poetry/motion/load_engine"
import { prefersReducedMotion, spring, track, release } from "@poetry/motion/policy"

/**
 * A spring on `property` of `element`.
 *
 * @param {Object} controller - the Stimulus controller instance
 * @param {HTMLElement} element - the element whose style it writes
 * @param {string} property - the CSS property (`--tilt-x`, `scale`, ...)
 * @param {{ spring?: string|Object, unit?: string, from?: number }} [options] `spring` is a token's name or
*   `{ stiffness, damping, mass }`; `from` is where the property rests
*   before the first set (what the stylesheet falls back to); left out, the first spring starts from 0
 * @returns {{ set: (value: number) => Promise<void>, stop: () => void }}
 */
export function useSpring(controller, element, property, options = {}) {
  const scope = scopeOf(controller)
  const unit = options.unit ?? ""
  let animation = null
  let stopped = false

  const withUnit = (value) => (unit === "" ? value : `${value}${unit}`)
const write = (value) => element.style.setProperty(property, `${value}${unit}`)
  const halt = () => {
    if (animation) release(animation)
    animation = null
  }
  const undo = scope.defer(() => {
    stopped = true
    halt()
    element.style.removeProperty(property)
  })

  const set = async (value) => {
    if (stopped) return
    if (prefersReducedMotion()) {
      halt()
      write(value)
      return
    }
    const { animate } = await loadEngine()
    if (stopped) return
    const previous = animation
    const resting = options.from !== undefined && element.style.getPropertyValue(property) === ""
    const target = resting ? [withUnit(options.from), withUnit(value)] : withUnit(value)
    animation = track(animate(element, { [property]: target }, spring(options.spring ?? "snappy")),
      { element, properties: [property], persist: true })
    if (previous) previous.stop()
    await animation.finished
  }

  return { set, stop: undo }
}
