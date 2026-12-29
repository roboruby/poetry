// useSpring: a value that springs to each new target, interrupted and
// retargeted without a jump, written to one CSS property (a custom
// property or an individual transform like `scale`). Under reduced motion
// set() writes the target at once. Teardown removes the property, so the
// element returns to its own style, and so does the Turbo cache, whether
// the spring is still moving or has settled: a snapshot holds no lean and
// no swell.
//
// A value with no unit goes to the engine as the number it is: a numeric
// string is no value to the engine, and the property would land on its
// target in one frame. The engine reads a property the element does not
// carry yet as 0, so a property that rests anywhere else (a scale of 1)
// says so with `from`, and the first spring starts there.
//
// `spring` is a token's name ("snappy", the default) or the spring's own
// numbers, `{ stiffness: 300, damping: 60, mass: 1 }` (mass 1 when left
// out) or "300 60 1", read by the motion policy as a token is. A spring on
// a value from 0 to 1 that is drawn large (a bar across the page) passes
// `restDelta`, how near its target it may stop, or the last step shows.
import { scopeOf } from "@poetry/controllers/helpers/scope"
import { useBeforeCache } from "@poetry/controllers/behaviors/before_cache"
import { useMorphStyle } from "@poetry/controllers/behaviors/morph_settle"
import { loadEngine } from "@poetry/motion/load_engine"
import { prefersReducedMotion, spring, track, release } from "@poetry/motion/policy"

/**
 * A spring on `property` of `element`.
 *
 * @param {Object} controller - the Stimulus controller instance
 * @param {HTMLElement} element - the element whose style it writes
 * @param {string} property - the CSS property (`--tilt-x`, `scale`, ...)
 * @param {{ spring?: string|Object, unit?: string, from?: number, restDelta?: number }} [options] `spring` is a
 *   token's name or `{ stiffness, damping, mass }`; `from` is where the property rests before the first set
 *   (what the stylesheet falls back to); left out, the first spring starts from 0; `restDelta` is how near
 *   the target the spring may stop, the engine's own when left out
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
  const clear = () => {
    halt()
    element.style.removeProperty(property)
  }
  const undo = scope.defer(() => {
    stopped = true
    clear()
  })
  useBeforeCache(controller, clear)
  // A settled spring writes no more frames: a morph would drop it for good.
  useMorphStyle(controller, element, [property])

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
    const transition = spring(options.spring ?? "snappy")
    if (options.restDelta !== undefined) transition.restDelta = options.restDelta
    animation = track(animate(element, { [property]: target }, transition),
      { element, properties: [property], persist: true })
    if (previous) previous.stop()
    await animation.finished
  }

  return { set, stop: undo }
}
